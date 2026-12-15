#!/usr/bin/env bash
# Tests for asahi-stay-awake: the flag in a scratch XDG_RUNTIME_DIR (never the session's).

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XDG_RUNTIME_DIR="$tmp"
sa="$ROOT/asahi-stay-awake"
flag="$tmp/asahi-stay-awake"

"$sa" status && fail_at "off at start" || pass "off at start"
"$sa" toggle && "$sa" status && [ ! -s "$flag" ] && pass "toggle: on, open-ended (empty flag)" || fail_at "toggle on"
"$sa" toggle; "$sa" status && fail_at "toggle off" || pass "toggle: off again"
"$sa" until $(($(date +%s) + 3600)) && "$sa" status && pass "until <epoch>: on while it lies ahead" || fail_at "timed on"
"$sa" until $(($(date +%s) - 1))
if "$sa" status; then fail_at "ended one still on"
elif [ -e "$flag" ]; then pass "ended: status says off, read-only (the flag stays for expire)"
else fail_at "status removed the ended flag"; fi
"$sa" toggle && "$sa" status && [ ! -s "$flag" ] && pass "toggle on an ended flag: on, open-ended" || fail_at "toggle ended"
"$sa" on && "$sa" status && pass "on: open-ended" || fail_at "on"
if "$sa" until soon 2>/dev/null; then fail_at "until soon accepted"
elif [ ! -s "$flag" ]; then pass "until <not a number>: refused, flag untouched"
else fail_at "bad until wrote"; fi
"$sa" off; "$sa" status && fail_at "off" || pass "off"

# expire (the bar at a timed end): a copy beside a fake asahi-restart-app that logs its call.
mkdir -p "$tmp/bin"
cp "$sa" "$tmp/bin/" && cp -r "$ROOT/lib" "$tmp/bin/"
printf '#!/bin/sh\necho "$* quiet=$ASAHI_RESTART_QUIET" >>"%s/restarts"\n' "$tmp" >"$tmp/bin/asahi-restart-app"
chmod +x "$tmp/bin/asahi-restart-app"
"$sa" until $(($(date +%s) - 1))
"$tmp/bin/asahi-stay-awake" expire; "$tmp/bin/asahi-stay-awake" expire
[ ! -e "$flag" ] && [ "$(cat "$tmp/restarts")" = "hypridle quiet=1" ] && pass "expire: ended flag gone, hypridle restarted once (quietly)" \
  || fail_at "expire: flag $(ls "$flag" 2>&1), restarts [$(cat "$tmp/restarts" 2>&1)]"
rm -f "$tmp/restarts"
"$sa" until $(($(date +%s) + 3600)); "$tmp/bin/asahi-stay-awake" expire
[ -e "$flag" ] && [ ! -e "$tmp/restarts" ] && pass "expire before the end: flag kept, no restart" || fail_at "early expire"
"$sa" on; "$tmp/bin/asahi-stay-awake" expire
[ -e "$flag" ] && [ ! -e "$tmp/restarts" ] && pass "expire on an open-ended flag: kept, no restart" || fail_at "open-ended expire"
"$sa" off

exit "$fail"
