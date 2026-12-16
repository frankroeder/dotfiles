#!/usr/bin/env bash
# Smoke tests for asahi-nightlight. Mocked hyprctl; no live CTM writes.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NL="$ROOT/asahi-nightlight"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin" "$tmp/state"
printf '6000\n' >"$tmp/temp"
: >"$tmp/log"

cat >"$tmp/hyprsunset.conf" <<'EOF'
profile {
    time = 07:00
    identity = true
}
# profile {
#     time = 20:00
#     temperature = 1500
# }
EOF

cat >"$tmp/bin/hyprctl" <<EOF
#!/bin/sh
echo "\$*" >> "$tmp/log"
if [ "\$1" = hyprsunset ] && [ "\$2" = identity ]; then
  echo ok
  exit 0
fi
if [ "\$1" = hyprsunset ] && [ "\$2" = temperature ]; then
  if [ -n "\${3:-}" ]; then
    printf '%s\n' "\$3" > "$tmp/temp"
    echo ok
    exit 0
  fi
  cat "$tmp/temp"
  exit 0
fi
exit 0
EOF
chmod +x "$tmp/bin/hyprctl"

cat >"$tmp/bin/pgrep" <<'EOF'
#!/bin/sh
[ "${1:-}" = "-x" ] && [ "${2:-}" = "hyprsunset" ]
EOF
chmod +x "$tmp/bin/pgrep"

cat >"$tmp/bin/notify-send" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$tmp/bin/notify-send"

run() {
  PATH="$tmp/bin:$PATH" \
    ASAHI_STATE_DIR="$tmp/state" \
    ASAHI_NIGHTLIGHT_STATE="$tmp/state/nightlight.json" \
    ASAHI_NIGHTLIGHT_CONF="$tmp/hyprsunset.conf" \
    ASAHI_NIGHTLIGHT_TRIES=3 \
    ASAHI_NIGHTLIGHT_SETTLE=0 \
    XDG_CONFIG_HOME="$tmp/config" \
    "$NL" "$@"
}

run nope >/dev/null 2>&1 && fail_at "bad cmd should fail" || pass "usage"

: >"$tmp/log"
printf '6000\n' >"$tmp/temp"
rm -f "$tmp/state/nightlight.json"
run toggle
eq_temp=$(cat "$tmp/temp")
[ "$eq_temp" = "1500" ] && pass "toggle on → 1500 from conf" || fail_at "toggle on got=$eq_temp"
on=$(jq -r '.on' "$tmp/state/nightlight.json")
[ "$on" = "true" ] && pass "state on after warm" || fail_at "state on=$on"
grep -q 'hyprsunset temperature 1500' "$tmp/log" && pass "set 1500" || fail_at "no temperature 1500 in log"
grep -q 'hyprsunset identity' "$tmp/log" && fail_at "identity on first toggle" || pass "no identity on warm"

: >"$tmp/log"
run toggle
on=$(jq -r '.on' "$tmp/state/nightlight.json")
[ "$on" = "false" ] && pass "state off after identity" || fail_at "state on=$on"
grep -q 'hyprsunset identity' "$tmp/log" && pass "off → identity" || fail_at "no identity on off"
grep -q 'hyprsunset temperature 6500' "$tmp/log" && fail_at "off set 6500" || pass "off does not set 6500"
# identity leaves reported K unchanged
[ "$(cat "$tmp/temp")" = "1500" ] && pass "reported K still 1500 after identity" || fail_at "temp=$(cat "$tmp/temp")"

# warmer / cooler (the bar chip's wheel): only while on, 250 K steps, clamped, and the next toggle-on keeps it.
: >"$tmp/log"
run cooler
[ ! -s "$tmp/log" ] && pass "cooler while off: nothing" || fail_at "cooler while off: $(cat "$tmp/log")"
run toggle; run cooler; run cooler
[ "$(jq -r '.temperature' "$tmp/state/nightlight.json")" = 2000 ] && pass "cooler twice: 1500 → 2000 K" || fail_at "cooler: $(cat "$tmp/state/nightlight.json")"
run toggle; run toggle
[ "$(cat "$tmp/temp")" = 2000 ] && pass "off and on again keeps the chosen 2000 K" || fail_at "re-on temp=$(cat "$tmp/temp")"
# One run per wheel gesture (n notches); runs at once queue (flock) instead of fighting over the temperature.
run cooler 3
[ "$(jq -r '.temperature' "$tmp/state/nightlight.json")" = 2750 ] && pass "cooler 3: 2000 → 2750 K in one run" || fail_at "cooler 3: $(cat "$tmp/state/nightlight.json")"
: >"$tmp/notified"
printf '#!/bin/sh\necho "$*" >>"%s/notified"\n' "$tmp" >"$tmp/bin/notify-send"
run warmer & run warmer & run warmer & wait
[ "$(jq -r '.temperature' "$tmp/state/nightlight.json")" = 2000 ] && [ "$(cat "$tmp/temp")" = 2000 ] && [ ! -s "$tmp/notified" ] \
  && pass "three runs at once: all three steps land, no failure card" || fail_at "parallel: $(cat "$tmp/state/nightlight.json") temp=$(cat "$tmp/temp") notified=[$(cat "$tmp/notified")]"
printf '#!/bin/sh\nexit 0\n' >"$tmp/bin/notify-send"
# hyprsunset not running: the launched daemon must not inherit the run's lock (fd 9) — it would hold it for its whole
# life and every later run would wait. A copy beside a fake asahi-launch reports whether fd 9 reached it.
mkdir -p "$tmp/copy"
cp "$NL" "$tmp/copy/asahi-nightlight"
printf '#!/bin/sh\nif [ -e /proc/$$/fd/9 ]; then echo leaked; else echo closed; fi >"%s/fd9"\necho "$*" >"%s/launched"\n' "$tmp" "$tmp" \
  >"$tmp/copy/asahi-launch"
printf '#!/bin/sh\nexit 1\n' >"$tmp/copy/pgrep"
chmod +x "$tmp/copy/"*
PATH="$tmp/copy:$tmp/bin:$PATH" ASAHI_STATE_DIR="$tmp/state2" ASAHI_NIGHTLIGHT_STATE="$tmp/state2/nightlight.json" \
  ASAHI_NIGHTLIGHT_CONF="$tmp/hyprsunset.conf" ASAHI_NIGHTLIGHT_TRIES=1 ASAHI_NIGHTLIGHT_SETTLE=0 \
  "$tmp/copy/asahi-nightlight" toggle >/dev/null 2>&1 || true
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$tmp/fd9" ] && break; sleep 0.1; done
[ "$(cat "$tmp/fd9" 2>/dev/null)" = closed ] && pass "a started hyprsunset does not hold the lock" || fail_at "fd 9: $(cat "$tmp/fd9" 2>/dev/null)"
[ "$(cat "$tmp/launched" 2>/dev/null)" = "hyprsunset -i" ] && pass "a started hyprsunset starts untinted (-i)" \
  || fail_at "launched: $(cat "$tmp/launched" 2>/dev/null)"
for _ in 1 2 3 4 5; do run warmer; done
[ "$(jq -r '.temperature' "$tmp/state/nightlight.json")" = 1000 ] && pass "warmer clamps at 1000 K" || fail_at "warmer clamp: $(cat "$tmp/state/nightlight.json")"
# set <K> (the bar popup's slider): exact temperature, clamped; turns it on when off; junk refused.
run set 3250
[ "$(jq -r '.temperature' "$tmp/state/nightlight.json")" = 3250 ] && [ "$(cat "$tmp/temp")" = 3250 ] && pass "set 3250 K" || fail_at "set: $(cat "$tmp/state/nightlight.json")"
run set 9000
[ "$(jq -r '.temperature' "$tmp/state/nightlight.json")" = 6000 ] && pass "set clamps at 6000 K" || fail_at "set clamp: $(cat "$tmp/state/nightlight.json")"
run toggle; run set 2500
[ "$(jq -r '.on' "$tmp/state/nightlight.json")" = true ] && [ "$(cat "$tmp/temp")" = 2500 ] && pass "set while off turns it on at 2500 K" || fail_at "set off: $(cat "$tmp/state/nightlight.json")"
run set 'x;id' && fail_at "set junk accepted" || pass "set refuses junk"
run toggle

# schedule (the popup's switch / steppers): on at once inside the window, never off outside it (a toggle holds until the
# boundary); the timer's `auto` still turns it off there. Fake systemctl: no unit reaches the live user manager.
printf '#!/bin/sh\necho "systemctl $*" >>"%s/log"\n' "$tmp" >"$tmp/bin/systemctl"
chmod +x "$tmp/bin/systemctl"
run toggle
: >"$tmp/log"
ASAHI_NIGHTLIGHT_NOW=14:00 run schedule 21:00 07:00
[ "$(jq -r '.on' "$tmp/state/nightlight.json")" = true ] && ! grep -q 'hyprsunset identity' "$tmp/log" \
  && grep -q 'enable --now asahi-nightlight.timer' "$tmp/log" && [ -f "$tmp/config/systemd/user/asahi-nightlight.timer" ] \
  && pass "schedule outside its window: timer set, the light stays on" \
  || fail_at "schedule outside: $(cat "$tmp/state/nightlight.json") / $(cat "$tmp/log")"
ASAHI_NIGHTLIGHT_NOW=14:00 run auto
[ "$(jq -r '.on' "$tmp/state/nightlight.json")" = false ] && pass "auto outside the window: off" \
  || fail_at "auto outside: $(cat "$tmp/state/nightlight.json")"
ASAHI_NIGHTLIGHT_NOW=22:30 run schedule 21:00 07:00
[ "$(jq -r '.on' "$tmp/state/nightlight.json")" = true ] && [ "$(cat "$tmp/temp")" = 2500 ] \
  && pass "schedule inside its window: on at the last warmth" \
  || fail_at "schedule inside: $(cat "$tmp/state/nightlight.json")"
# schedule sun: today's sunset → sunrise from the zone's coordinates (zone1970.tab), offline; each `auto` moves the times.
sun() { TZ=Europe/Berlin ASAHI_NIGHTLIGHT_ZONE=/usr/share/zoneinfo/Europe/Berlin ASAHI_NIGHTLIGHT_DATE=$1 ASAHI_NIGHTLIGHT_NOW=$2 run "${@:3}"; }
sun 2026-12-15 12:00 schedule sun
[ "$(cat "$tmp/state/nightlight-schedule")" = "15:53 08:10 sun" ] \
  && grep -q 'OnCalendar=\*-\*-\* 15:53:00' "$tmp/config/systemd/user/asahi-nightlight.timer" \
  && pass "schedule sun: Berlin, Dec 15 = 15:53 → 08:10" || fail_at "schedule sun: $(cat "$tmp/state/nightlight-schedule")"
sun 2026-06-21 22:00 auto
[ "$(cat "$tmp/state/nightlight-schedule")" = "21:33 04:43 sun" ] && [ "$(jq -r '.on' "$tmp/state/nightlight.json")" = true ] \
  && pass "auto moves a sun schedule (Jun 21 = 21:33 → 04:43), on at 22:00" || fail_at "auto sun: $(cat "$tmp/state/nightlight-schedule")"
ASAHI_NIGHTLIGHT_ZONE=/usr/share/zoneinfo/Arctic/Longyearbyen ASAHI_NIGHTLIGHT_DATE=2026-12-15 run schedule sun 2>/dev/null \
  && fail_at "schedule sun in polar night accepted" || pass "schedule sun refuses polar night"
run schedule off
[ ! -e "$tmp/state/nightlight-schedule" ] && pass "schedule off" || fail_at "schedule off left $(cat "$tmp/state/nightlight-schedule")"
run toggle

cat >"$tmp/hyprsunset.conf" <<'EOF'
profile { identity = true }
profile { temperature = 1800 }
EOF
rm -f "$tmp/state/nightlight.json"
: >"$tmp/log"
run toggle
[ "$(cat "$tmp/temp")" = "1800" ] && pass "conf temperature 1800" || fail_at "got=$(cat "$tmp/temp")"

# Temperature command succeeds but the reported K never moves.
cat >"$tmp/bin/hyprctl" <<EOF
#!/bin/sh
echo "\$*" >> "$tmp/log"
if [ "\$1" = hyprsunset ] && [ "\$2" = temperature ] && [ -z "\${3:-}" ]; then
  cat "$tmp/temp"
  exit 0
fi
exit 0
EOF
chmod +x "$tmp/bin/hyprctl"
rm -f "$tmp/state/nightlight.json"
printf '6000\n' >"$tmp/temp"
rc=0
run toggle || rc=$?
[ "$rc" -ne 0 ] && pass "failed apply exits non-zero" || fail_at "failed apply rc=$rc"
if [ -f "$tmp/state/nightlight.json" ] && [ "$(jq -r '.on' "$tmp/state/nightlight.json")" = "true" ]; then
  fail_at "failed apply wrote on=true"
else
  pass "failed apply does not record on"
fi

bind="$ROOT/../hypr/conf.d/bindings.lua"
if grep -q 'asahi-nightlight' "$bind"; then
  fail_at "nightlight still bound (menu-only now)"
else
  pass "no nightlight bind"
fi
actions="$ROOT/../quickshell/remix/modules/launcher/LauncherWindow.qml"
if grep -q 'key: "nightlight"' "$actions"; then
  pass "nightlight in Launcher Actions"
else
  fail_at "nightlight missing from Launcher Actions"
fi
if grep -q 'temperature = 1500' "$ROOT/../hypr/hyprsunset.conf"; then
  pass "conf night temp 1500"
else
  fail_at "hyprsunset.conf missing temperature = 1500"
fi
# No profile: hyprsunset applies one itself every day at its time (07:00 identity ended a later schedule early).
if grep -q '^[[:space:]]*profile' "$ROOT/../hypr/hyprsunset.conf"; then
  fail_at "hyprsunset.conf has a profile"
else
  pass "conf: no profile"
fi
# Login (autostart.lua): hyprsunset -i; the last session's "on" is reset in place, the chosen warmth stays.
login=$(sed -n 's/^ *hl.exec_cmd(\[\[\(.*nightlight.json.*\)\]\])$/\1/p' "$ROOT/../hypr/conf.d/autostart.lua")
mkdir -p "$tmp/home/.local/state/asahi"
echo '{"on":true,"temperature":2750}' >"$tmp/home/.local/state/asahi/nightlight.json"
printf '#!/bin/sh\necho "hyprsunset $*" >>"%s/log"\n' "$tmp" >"$tmp/bin/hyprsunset"
chmod +x "$tmp/bin/hyprsunset"
: >"$tmp/log"
HOME="$tmp/home" PATH="$tmp/bin:$PATH" sh -c "$login"
[ "$(cat "$tmp/home/.local/state/asahi/nightlight.json")" = '{"on":false,"temperature":2750}' ] && [ "$(cat "$tmp/log")" = "hyprsunset -i" ] \
  && pass "login: hyprsunset -i, off kept at 2750 K" || fail_at "login: $(cat "$tmp/home/.local/state/asahi/nightlight.json") / $(cat "$tmp/log")"

# A schedule needs two different times (equal = on all day); refused before any unit is written.
if PATH="$tmp/bin:$PATH" XDG_CONFIG_HOME="$tmp/cfg" ASAHI_STATE_DIR="$tmp/state3" "$NL" schedule 21:00 21:00 2>/dev/null; then
  fail_at "schedule with equal times accepted"
elif [ -e "$tmp/state3/nightlight-schedule" ] || [ -e "$tmp/cfg/systemd/user/asahi-nightlight.timer" ]; then
  fail_at "refused schedule still wrote state"
else
  pass "schedule refuses equal times"
fi

if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "all ok"
