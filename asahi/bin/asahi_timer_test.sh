#!/usr/bin/env bash
# Tests for `asahi-timer add` with a fake `date` (fixed "now"), systemd-run and notify-send (no unit started): a clock
# time that passed rings tomorrow at that wall-clock time, also across a DST change (Europe/Berlin 2027-03-27 10:00,
# @09:00 → 03-28 09:00: +86400 s gave 10:00), one still ahead rings today, a duration is --on-active seconds.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XDG_RUNTIME_DIR="$tmp/run" FAKE="$tmp/fake" REAL_DATE="$(command -v date)" PATH="$tmp/bin:$PATH" TZ=Europe/Berlin
mkdir -p "$XDG_RUNTIME_DIR" "$FAKE" "$tmp/bin"
# "Now" = $FAKE_NOW; a -d string other than @epoch is read on its day.
cat >"$tmp/bin/date" <<'FAKE'
#!/usr/bin/env bash
if [ "${1:-}" != -d ]; then exec "$REAL_DATE" -d "$FAKE_NOW" "$@"; fi
d=$2; shift 2
[[ $d == @* ]] || d="${FAKE_NOW% *} $d"
exec "$REAL_DATE" -d "$d" "$@"
FAKE
cat >"$tmp/bin/systemd-run" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$FAKE/run"
FAKE
printf '#!/bin/sh\n' >"$tmp/bin/notify-send"
chmod +x "$tmp/bin"/*

# when <now> <duration>: the --on-* argument systemd-run got
when() { rm -f "$FAKE/run"; FAKE_NOW=$1 "$ROOT/asahi-timer" add "$2" tea >/dev/null; grep -sE '^--on-(calendar|active)=' "$FAKE/run" || true; }

got=$(when "2027-03-27 10:00" @09:00)
[ "$got" = "--on-calendar=2027-03-28 09:00:00" ] && pass "passed: tomorrow 09:00 across DST start" || fail_at "DST start: '$got'"
got=$(when "2026-10-24 10:00" @09:00)
[ "$got" = "--on-calendar=2026-10-25 09:00:00" ] && pass "passed: tomorrow 09:00 across DST end" || fail_at "DST end: '$got'"
got=$(when "2027-03-27 08:00" @09:00)
[ "$got" = "--on-calendar=2027-03-27 09:00:00" ] && pass "ahead: today" || fail_at "today: '$got'"
got=$(when "2027-03-27 08:00" 10m)
[ "$got" = "--on-active=600" ] && pass "duration: --on-active" || fail_at "duration: '$got'"
got=$(when "2027-03-27 08:00" 1:08; when "2027-03-27 08:00" 08m; when "2027-03-27 08:00" 1h09m)
[ "$got" = $'--on-active=68\n--on-active=480\n--on-active=4140' ] && pass "08 / 09 read as decimal (bash took them for octal)" \
  || fail_at "08 / 09: '$got'"

exit $fail
