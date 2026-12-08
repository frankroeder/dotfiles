#!/usr/bin/env bash
# asahi-airplane against a fake rfkill + bluetoothctl (radios in a file, never /dev/rfkill) and a scratch
# XDG_RUNTIME_DIR: on blocks all, Bluetooth powered down through BlueZ first; off brings back only what was on.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
# $FAKE_DIR/radios: one device per line, "<type> <soft> <hard>".
cat >"$tmp/bin/rfkill" <<'EOF'
#!/usr/bin/env bash
echo "rfkill $*" >>"$FAKE_DIR/log"
r="$FAKE_DIR/radios"
case "$1" in
  -rn)  # -rn -o COL,COL
    awk -v cols="$3" 'BEGIN { col["TYPE"] = 1; col["SOFT"] = 2; col["HARD"] = 3; k = split(cols, c, ",") }
      { s = $col[c[1]]; for (i = 2; i <= k; i++) s = s " " $col[c[i]]; print s }' "$r" ;;
  block|unblock) awk -v t="$2" -v s="${1}ed" '$1 == t || t == "all" { $2 = s } { print }' "$r" >"$r.new" && mv "$r.new" "$r" ;;
esac
EOF
cat >"$tmp/bin/bluetoothctl" <<'EOF'
#!/usr/bin/env bash
echo "bluetoothctl $*" >>"$FAKE_DIR/log"
case "$*" in
  list) echo "Controller AA:BB:CC:DD:EE:FF hci0 [default]" ;;
  "show AA:BB:CC:DD:EE:FF") if grep -q '^bluetooth unblocked' "$FAKE_DIR/radios"; then echo "Powered: yes"; else echo "Powered: no"; fi ;;
esac
EOF
chmod +x "$tmp/bin/rfkill" "$tmp/bin/bluetoothctl"
export PATH="$tmp/bin:$PATH" FAKE_DIR="$tmp" XDG_RUNTIME_DIR="$tmp"
[ "$(command -v rfkill)" = "$tmp/bin/rfkill" ] || { echo "fake rfkill not first in PATH: refusing"; exit 1; }
ap="$ROOT/asahi-airplane"
radios() { printf '%s\n' "$@" >"$tmp/radios"; : >"$tmp/log"; }
state() { tr '\n' ' ' <"$tmp/radios" | sed 's/ $//'; }

radios "wlan unblocked unblocked" "bluetooth unblocked unblocked"
"$ap" status && fail_at "off at start" || pass "status: off while a radio is up"
"$ap" on && [ "$(state)" = "wlan blocked unblocked bluetooth blocked unblocked" ] && "$ap" status &&
  pass "on: every radio blocked" || fail_at "on ($(state))"
bt=$(grep -n -m1 '^bluetoothctl power off' "$tmp/log" | cut -d: -f1 || true)
blk=$(grep -n -m1 '^rfkill block' "$tmp/log" | cut -d: -f1 || true)
[ -n "$bt" ] && [ -n "$blk" ] && [ "$bt" -lt "$blk" ] && pass "Bluetooth powered off through BlueZ before any rfkill block" ||
  fail_at "BlueZ first ($(tr '\n' ';' <"$tmp/log"))"
: >"$tmp/log"
"$ap" on && ! grep -q 'block\|power' "$tmp/log" && grep -qx 'wlan unblocked' "$tmp/asahi-airplane" &&
  pass "on again: nothing done, the memory kept" || fail_at "on twice"
"$ap" off && [ "$(state)" = "wlan unblocked unblocked bluetooth unblocked unblocked" ] && [ ! -e "$tmp/asahi-airplane" ] &&
  pass "off: both back, the memory dropped" || fail_at "off ($(state))"
"$ap" status && fail_at "status after off" || pass "status: off again"

radios "wlan unblocked unblocked" "bluetooth blocked unblocked"
"$ap" toggle && "$ap" status && ! grep -q '^bluetoothctl' "$tmp/log" &&
  pass "toggle on with Bluetooth already off: BlueZ not asked" || fail_at "toggle on"
"$ap" toggle && [ "$(state)" = "wlan unblocked unblocked bluetooth blocked unblocked" ] &&
  pass "toggle off: back as it was, Bluetooth stays off" || fail_at "toggle off ($(state))"

radios "wlan blocked unblocked" "bluetooth blocked unblocked"
"$ap" status && pass "every radio blocked = on, however it got there" || fail_at "blocked one by one"
"$ap" off && [ "$(state)" = "wlan unblocked unblocked bluetooth unblocked unblocked" ] &&
  pass "off with nothing remembered (a reboot): all back" || fail_at "off without memory ($(state))"

radios "wlan unblocked blocked" "bluetooth blocked unblocked"
"$ap" status && pass "a hard-blocked radio counts as off" || fail_at "hard block"
: >"$tmp/radios"
"$ap" status && fail_at "no radio at all" || pass "no radio at all: not airplane mode"
rc=0; "$ap" bogus 2>/dev/null || rc=$?
[ "$rc" = 2 ] && pass "usage: exit 2" || fail_at "usage (rc=$rc)"

if [ "$fail" -ne 0 ]; then
  echo "asahi_airplane_test.sh: FAILED"
  exit 1
fi
echo "asahi_airplane_test.sh: all ok"
