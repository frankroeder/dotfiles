#!/usr/bin/env bash
# Tests for asahi-captive-portal. Fake xdg-open / browser / hyprctl + nmcli (portal, then full); no browser, no NM.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XDG_RUNTIME_DIR="$tmp/rt"
mkdir -p "$XDG_RUNTIME_DIR"
echo 0 >"$tmp/calls"

# Every launch notes whether it got the script's lock (fd 9): a browser started there held it for its whole life.
cat >"$tmp/xdg-open" <<'EOF'
#!/usr/bin/env bash
echo "$1" >>"$OPENED"
[ -e /proc/$$/fd/9 ] && echo "xdg-open held the lock" >>"$FD9" || true
EOF
cat >"$tmp/nmcli" <<'EOF'
#!/usr/bin/env bash
n=$(cat "$COUNT")
echo $((n + 1)) >"$COUNT"
[ "$n" -ge 2 ] && echo full || echo portal
EOF
chmod +x "$tmp/xdg-open" "$tmp/nmcli"
# xdg-open path first (no desktop entry); the browser-window path at the end.
export PATH="$tmp:$PATH" OPENED="$tmp/opened" COUNT="$tmp/calls" ASAHI_PORTAL_BROWSER=no-such-browser FD9="$tmp/fd9"

"$ROOT/asahi-captive-portal" http://example.invalid/check.txt
[ "$(cat "$OPENED")" = "http://example.invalid/check.txt" ] && pass "opens the given URL" || fail_at "opened: $(cat "$OPENED" 2>/dev/null)"
[ "$(cat "$COUNT")" -ge 3 ] && pass "waits through portal until full" || fail_at "nmcli calls: $(cat "$COUNT")"

if "$ROOT/asahi-captive-portal" 2>/dev/null; then fail_at "missing URL exits 0"; else pass "missing URL errors"; fi

# Contended lock: a second click only resurfaces the page (the opener backgrounds xdg-open: poll).
: >"$OPENED"
flock -n "$XDG_RUNTIME_DIR/asahi-captive-portal.lock" \
  "$ROOT/asahi-captive-portal" http://example.invalid/check.txt
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ -s "$OPENED" ] && break
  sleep 0.2
done
[ "$(cat "$OPENED")" = "http://example.invalid/check.txt" ] && pass "contended lock resurfaces page" \
  || fail_at "resurface opened: $(cat "$OPENED" 2>/dev/null)"

# Dead launcher: xdg-open failing exits 1 instead of waiting forever.
cat >"$tmp/xdg-open" <<'EOF'
#!/usr/bin/env bash
exit 3
EOF
echo 0 >"$COUNT"
if "$ROOT/asahi-captive-portal" http://example.invalid/check.txt 2>/dev/null; then
  fail_at "failed xdg-open exits 0"
else
  pass "failed xdg-open exits 1"
fi

# Default browser: a new window (--new-window), floated / sized / centred and closed by its address once NM says full.
mkdir -p "$tmp/share/applications"
printf '[Desktop Entry]\nExec=%s/fake-browser --flag @@u %%u @@\n[Desktop Action new-window]\nExec=nope\n' "$tmp" >"$tmp/share/applications/fake.desktop"
echo '[{"class":"fake","address":"0xold"},{"class":"other","address":"0xnew0"}]' >"$tmp/clients"
cat >"$tmp/fake-browser" <<'EOF2'
#!/usr/bin/env bash
echo "$*" >"$OPENED"
[ -e /proc/$$/fd/9 ] && echo "the browser held the lock" >>"$FD9"
echo '[{"class":"fake","address":"0xold"},{"class":"other","address":"0xnew0"},{"class":"Fake","address":"0xportal"}]' >"$CLIENTS"
EOF2
cat >"$tmp/hyprctl" <<'EOF2'
#!/usr/bin/env bash
case "$1" in clients) cat "$CLIENTS" ;; dispatch) echo "$2" >>"$DISPATCHED" ;; esac
EOF2
chmod +x "$tmp/fake-browser" "$tmp/hyprctl"
echo 0 >"$COUNT"; : >"$tmp/dispatched"
ASAHI_PORTAL_BROWSER=fake.desktop XDG_DATA_HOME="$tmp/share" CLIENTS="$tmp/clients" DISPATCHED="$tmp/dispatched" \
  "$ROOT/asahi-captive-portal" http://example.invalid/check.txt
[ "$(cat "$OPENED")" = "--flag --new-window http://example.invalid/check.txt" ] && pass "default browser, new window" \
  || fail_at "browser args: $(cat "$OPENED")"
grep -q 'window.float({ action = "enable", window = "address:0xportal" })' "$tmp/dispatched" \
  && grep -q 'window.resize({ x = 900, y = 700, relative = false, window = "address:0xportal" })' "$tmp/dispatched" \
  && pass "its new window floats at 900x700" || fail_at "dispatched: $(cat "$tmp/dispatched")"
[ "$(tail -n 1 "$tmp/dispatched")" = 'hl.dsp.window.close({ window = "address:0xportal" })' ] && pass "that window closed once online" \
  || fail_at "not closed: $(tail -n 1 "$tmp/dispatched")"
grep -q '0xold\|0xnew0' "$tmp/dispatched" && fail_at "touched another window" || pass "other windows untouched"
# No browser running: a cold Firefox restores the session first, its first new window is his — leave every window be.
echo '[{"class":"other","address":"0xnew0"}]' >"$tmp/clients"
echo 0 >"$COUNT"; : >"$tmp/dispatched"
ASAHI_PORTAL_BROWSER=fake.desktop XDG_DATA_HOME="$tmp/share" CLIENTS="$tmp/clients" DISPATCHED="$tmp/dispatched" \
  "$ROOT/asahi-captive-portal" http://example.invalid/check.txt
[ ! -s "$tmp/dispatched" ] && pass "cold start: no window floated or closed" || fail_at "cold start dispatched: $(cat "$tmp/dispatched")"
[ ! -s "$tmp/fd9" ] && pass "no launch holds the lock (9>&-)" || fail_at "$(sort -u "$tmp/fd9")"

if [ "$fail" -ne 0 ]; then
  echo "$fail failed"
  exit 1
fi
echo "all passed"
