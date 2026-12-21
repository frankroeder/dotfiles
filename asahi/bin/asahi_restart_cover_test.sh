#!/bin/bash
# The restart still: source checks only. Never runs asahi-restart-quickshell (it kills the live shell).
set -u
root="$(dirname "$(readlink -f "$0")")"
script="$root/asahi-restart-quickshell"
qml="$root/../quickshell/remix/restart-cover.qml"
fail() { echo "FAIL $1" >&2; exit 1; }

bash -n "$script" || fail "restart script syntax"
[ -f "$qml" ] || fail "restart-cover.qml missing"

pat=$(sed -n "s/.*grep -qa -- '\\(.*\\)'.*/\\1/p" "$script")
[ -n "$pat" ] || fail "no exclusion pattern"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf 'qs\0-p\0/x/remix/lock.qml\0' >"$tmp/lock"
printf 'qs\0-p\0/x/restart-cover.qml\0' >"$tmp/cover"
printf 'qs\0-c\0remix\0' >"$tmp/shell"
grep -qa -- "$pat" "$tmp/lock" || fail "lock would be killed"
grep -qa -- "$pat" "$tmp/cover" || fail "cover would be killed"
if grep -qa -- "$pat" "$tmp/shell"; then fail "the remix shell would be spared"; fi

# reveal_cover() is the definition. The bare call must follow the new-shell launch.
awk '
  /^reveal_cover\(\)/ { indef = 1 }
  indef && /^\}/ { indef = 0; next }
  indef { next }
  /asahi-start-quickshell/ { start = NR }
  /"namespace": "asahi-bar"/ { bar = NR }
  $0 ~ /^reveal_cover$/ { call = NR }
  END { exit !(start > 0 && bar > start && call > bar) }
' "$script" || fail "reveal_cover must run once the new shell's bar is up"
grep -q 'WlrLayershell.namespace: "asahi-bar"$' "$root/../quickshell/remix/shell.qml" || fail "the bar's namespace changed"

grep -q 'qs -p "$cover_qml"' "$script" || fail "cover is not launched"
grep -q 'interval: 4000' "$qml" || fail "4s failsafe"
grep -q 'interval: 2000' "$qml" || fail "2s give-up"
grep -q 'mask: Region {}' "$qml" || fail "clicks must pass through"
grep -q 'asahi-restart-cover.sock' "$qml" || fail "socket path"
if grep -q 'python3 -c' "$script"; then fail "reveal must not be python3 -c"; fi

echo "asahi_restart_cover_test.sh: all ok"
