#!/usr/bin/env python3
"""Fetch Claude OAuth usage for sketchybar ccu.lua and asahi-ccu.

One account per `$HOME/.claude*` directory. Auth is that dir's
`.credentials.json` (`claudeAiOauth.accessToken`); `~/.claude` also checks the
macOS Keychain service "Claude Code-credentials". The plan comes from the same
entry (`subscriptionType`, `rateLimitTier`). The email comes from
`<dir>/.claude.json`, and from `~/.claude.json` for the default `~/.claude`.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from ccu_common import emit, load_cache, save_cache, short_error

OAUTH_URL = "https://api.anthropic.com/api/oauth/usage"
KEYCHAIN_SERVICE = "Claude Code-credentials"
CACHE_DIR = Path.home() / ".cache" / "sketchybar"
CACHE_PATH = CACHE_DIR / "claude_usage.json"
CACHE_TTL_SEC = 90
COOLDOWN_PATH = CACHE_DIR / "claude_usage.cooldown"
COOLDOWN_SEC = 300  # skip refetch after 429; dual-bar polls otherwise hammer OAuth


def oauth_from_json(data: dict[str, Any]) -> dict[str, Any] | None:
  oauth = data.get("claudeAiOauth")
  if isinstance(oauth, dict) and oauth.get("accessToken"):
    return oauth
  if data.get("access_token"):
    return {"accessToken": data["access_token"]}
  return None


def account_id(config: Path) -> str:
  """`.claude` -> `claude`, `.claude_robo` / `.claude-work` -> `claude_robo` / `claude_work`."""
  name = config.name
  if name == ".claude":
    return "claude"
  tail = name[len(".claude"):].lstrip("._-")
  safe = re.sub(r"[^A-Za-z0-9]+", "_", tail).strip("_").lower()
  return f"claude_{safe}" if safe else "claude"


def account_tag(email: Any, account_id_: str) -> str:
  """Short chip label: the email's local part, else the dir suffix."""
  text = str(email or "")
  local = text.split("@", 1)[0].strip() if "@" in text else ""
  if local:
    return local
  if account_id_.startswith("claude_"):
    return account_id_[len("claude_"):]
  return account_id_


def config_dirs(home: Path | None = None) -> list[Path]:
  """`$HOME/.claude*` directories, default `~/.claude` first."""
  root = home or Path.home()
  found = [p for p in root.glob(".claude*") if p.is_dir()]
  found.sort(key=lambda p: (p.name != ".claude", p.name))
  return found


def keychain_oauth() -> dict[str, Any] | None:
  try:
    out = subprocess.check_output(
      ["security", "find-generic-password", "-s", KEYCHAIN_SERVICE, "-w"],
      stderr=subprocess.DEVNULL,
      text=True,
    ).strip()
  except (subprocess.CalledProcessError, FileNotFoundError, OSError):
    return None
  try:
    return oauth_from_json(json.loads(out))
  except json.JSONDecodeError:
    return None


def load_oauth(config: Path | None = None) -> dict[str, Any] | None:
  config = config or (Path.home() / ".claude")
  # Keychain is the macOS store for the default dir only. Other dirs keep their own file.
  if config == Path.home() / ".claude":
    oauth = keychain_oauth()
    if oauth:
      return oauth
  cred = config / ".credentials.json"
  if not cred.is_file():
    return None
  try:
    return oauth_from_json(json.loads(cred.read_text()))
  except (json.JSONDecodeError, OSError):
    return None


def plan_label(subscription: Any, tier: Any) -> str | None:
  """subscriptionType + rateLimitTier -> "Max 20x", "Pro", "Team · Max 5x"."""
  sub = str(subscription or "").strip().title()
  m = re.search(r"max_(\d+x)", str(tier or ""))
  usage = f"Max {m.group(1)}" if m else ""
  if sub == "Max" and usage:
    return usage
  if sub and usage:
    return f"{sub} · {usage}"
  return sub or usage or None


def read_email(path: Path) -> str | None:
  try:
    acct = json.loads(path.read_text()).get("oauthAccount") or {}
  except (OSError, json.JSONDecodeError, AttributeError):
    return None
  email = acct.get("emailAddress") if isinstance(acct, dict) else None
  return str(email) if email else None


def account_email(config: Path | None = None) -> str | None:
  """`<dir>/.claude.json`, then `~/.claude.json` for the default dir."""
  config = config or (Path.home() / ".claude")
  email = read_email(config / ".claude.json")
  if email:
    return email
  if config.name == ".claude":
    return read_email(config.parent / ".claude.json")
  return None


def signed_in(home: Path | None = None) -> list[tuple[Path, dict[str, Any]]]:
  """`(dir, oauth)` for each signed-in account. The same email twice keeps the first dir (`~/.claude`)."""
  seen: set[str] = set()
  out: list[tuple[Path, dict[str, Any]]] = []
  for config in config_dirs(home):
    oauth = load_oauth(config)
    if not oauth:
      continue
    email = (account_email(config) or "").strip().lower()
    if email:
      if email in seen:
        continue
      seen.add(email)
    out.append((config, oauth))
  return out


def signed_in_dirs(home: Path | None = None) -> list[Path]:
  return [config for config, _oauth in signed_in(home)]


def reset_unix(iso: str | None) -> int | None:
  if not iso:
    return None
  dt = datetime.fromisoformat(iso.replace("Z", "+00:00"))
  return int(dt.timestamp())


def format_reset(iso: str | None) -> str | None:
  if not iso:
    return None
  dt = datetime.fromisoformat(iso.replace("Z", "+00:00"))
  secs = (dt - datetime.now(timezone.utc)).total_seconds()
  if secs <= 0:
    return "now"
  days = int(secs // 86400)
  hours = int((secs % 86400) // 3600)
  minutes = int((secs % 3600) // 60)
  if days > 0:
    return f"{days}d {hours}h"
  if hours > 0:
    return f"{hours}h {minutes}m"
  return f"{minutes}m"


def limit_label(item: dict[str, Any]) -> str:
  scope = item.get("scope") or {}
  model = (scope.get("model") or {}).get("display_name") if isinstance(scope, dict) else None
  if model:
    return str(model)
  kind = item.get("kind") or ""
  if kind == "session":
    return "Session"
  if kind == "weekly_all":
    return "Weekly"
  if kind == "weekly_scoped":
    return "Scoped"
  return str(kind)


def parse_limit(item: dict[str, Any]) -> dict[str, Any] | None:
  kind = item.get("kind")
  percent = item.get("percent")
  if kind is None or percent is None:
    return None
  used = float(percent)
  resets_at = item.get("resets_at")
  return {
    "kind": str(kind),
    "group": item.get("group"),
    "label": limit_label(item),
    "used": used,
    "remaining": max(0.0, 100.0 - used),

    "severity": item.get("severity"),
    "resets_at": resets_at,
    "reset_unix": reset_unix(resets_at),
    "reset_text": format_reset(resets_at),
    "active": bool(item.get("is_active")),
    "model": ((item.get("scope") or {}).get("model") or {}).get("display_name")
    if isinstance(item.get("scope"), dict)
    else None,
  }


def parse_window(data: dict[str, Any], key: str, label: str, kind: str) -> dict[str, Any] | None:
  block = data.get(key)
  if not isinstance(block, dict) or block.get("utilization") is None:
    return None
  used = float(block["utilization"])
  resets_at = block.get("resets_at")
  return {
    "kind": kind,
    "group": None,
    "label": label,
    "used": used,
    "remaining": max(0.0, 100.0 - used),

    "severity": None,
    "resets_at": resets_at,
    "reset_unix": reset_unix(resets_at),
    "reset_text": format_reset(resets_at),
    "active": kind == "session",
    "model": None,
  }


def fetch_oauth_usage(token: str, cool_path: Path) -> tuple[dict[str, Any] | None, str | None]:
  req = urllib.request.Request(
    OAUTH_URL,
    headers={
      "Authorization": f"Bearer {token}",
      "anthropic-beta": "oauth-2025-04-20",
      "Accept": "application/json",
    },
  )
  try:
    with urllib.request.urlopen(req, timeout=20) as resp:
      return json.loads(resp.read()), None
  except urllib.error.HTTPError as exc:
    body = exc.read().decode("utf-8", errors="replace")
    err = short_error(f"http_{exc.code}: {body[:120]}")
    if exc.code == 429 or "rate_limit" in err:
      start_cooldown(cool_path)
    return None, err
  except Exception as exc:  # noqa: BLE001
    return None, short_error(str(exc))


def build_payload(data: dict[str, Any]) -> dict[str, Any]:
  limits: list[dict[str, Any]] = []
  for item in data.get("limits") or []:
    if isinstance(item, dict):
      lim = parse_limit(item)
      if lim:
        limits.append(lim)

  # Prefer limits[]; fall back to top-level windows.
  if not limits:
    for key, label, kind in (
      ("five_hour", "Session", "session"),
      ("seven_day", "Weekly", "weekly_all"),
      ("seven_day_opus", "Opus", "weekly_opus"),
      ("seven_day_sonnet", "Sonnet", "weekly_sonnet"),
    ):
      win = parse_window(data, key, label, kind)
      if win:
        limits.append(win)

  by_kind = {lim["kind"]: lim for lim in limits}
  scoped = next((lim for lim in limits if lim["kind"] == "weekly_scoped"), None)

  return {
    "source": "oauth",
    "error": None,
    "limits": limits,
    "session": by_kind.get("session"),
    "weekly": by_kind.get("weekly_all"),
    "scoped": scoped,
  }


def build_error(error: str) -> dict[str, Any]:
  return {
    "source": "oauth",
    "error": short_error(error),
    "limits": [],
    "session": None,
    "weekly": None,
    "scoped": None,
  }


def cache_files(account_id_: str) -> tuple[Path, Path]:
  """Default account keeps the old cache path. Each other account has its own."""
  if account_id_ == "claude":
    return CACHE_PATH, COOLDOWN_PATH
  return CACHE_DIR / f"claude_usage.{account_id_}.json", CACHE_DIR / f"claude_usage.{account_id_}.cooldown"


def start_cooldown(path: Path) -> None:
  try:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(str(datetime.now(timezone.utc).timestamp()))
  except OSError:
    pass


def in_cooldown(path: Path) -> bool:
  if not path.is_file():
    return False
  try:
    ts = float(path.read_text().strip())
  except (OSError, ValueError):
    return False
  age = datetime.now(timezone.utc).timestamp() - ts
  return 0 <= age < COOLDOWN_SEC


def stamp(payload: dict[str, Any], config: Path, account_id_: str) -> dict[str, Any]:
  out = dict(payload)
  out["id"] = account_id_
  if not out.get("email"):
    out["email"] = account_email(config)
  return out


def fetch_account(config: Path, oauth: dict[str, Any] | None = None) -> dict[str, Any]:
  aid = account_id(config)
  cache_path, cool_path = cache_files(aid)
  if in_cooldown(cool_path):
    cached = load_cache(cache_path, CACHE_TTL_SEC)
    if cached is not None:
      return stamp(cached, config, aid)
    return stamp(build_error("rate_limited"), config, aid)
  if oauth is None:
    oauth = load_oauth(config)
  if not oauth:
    return stamp(build_error("no_oauth: Claude Code credentials missing"), config, aid)
  data, err = fetch_oauth_usage(str(oauth["accessToken"]), cool_path)
  if data is None:
    # Prefer last-good cache on transient failures (esp. 429).
    cached = load_cache(cache_path, CACHE_TTL_SEC)
    if cached is not None:
      return stamp(cached, config, aid)
    return stamp(build_error(err or "fetch_failed"), config, aid)
  payload = build_payload(data)
  payload["plan"] = plan_label(oauth.get("subscriptionType"), oauth.get("rateLimitTier"))
  payload["email"] = account_email(config)
  payload["id"] = aid
  save_cache(cache_path, payload)
  return payload


def fetch_accounts(home: Path | None = None) -> list[dict[str, Any]]:
  return [fetch_account(config, oauth) for config, oauth in signed_in(home)]


def fetch_accounts_result() -> dict[str, Any]:
  """Dict wrapper so asahi-ccu's call_helper (dict-only) can take the list."""
  return {"accounts": fetch_accounts()}


def fetch_usage() -> dict[str, Any]:
  """The `~/.claude` account when it is signed in, else the first other account.

  Sketchybar's one card uses this. asahi-ccu calls `fetch_accounts` and shows each.
  """
  accounts = fetch_accounts()
  for acct in accounts:
    if acct.get("id") == "claude":
      return acct
  if accounts:
    return accounts[0]
  return build_error("no_oauth: Claude Code credentials missing")


def main() -> int:
  payload = fetch_usage()
  emit(payload)
  return 0 if not payload.get("error") else 1


if __name__ == "__main__":
  sys.exit(main())
