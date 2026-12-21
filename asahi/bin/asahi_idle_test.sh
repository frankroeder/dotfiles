#!/usr/bin/env bash
# asahi-idle against stub siblings and fake hyprctl / busctl / systemctl / pgrep / loginctl /
# notify-send / sleep / date. Nothing live: no DPMS, backlight, lock or suspend.
set -euo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
fake="$tmp/fake"
mkdir -p "$bin" "$fake" "$tmp/run" "$tmp/state"
cp "$ROOT/asahi-idle" "$ROOT/asahi-claude-activity" "$bin/"
cp -r "$ROOT/lib" "$bin/"
run="$tmp/run"
idle_log="$tmp/state/asahi/idle.log"
edp='[{"name":"eDP-1","disabled":false,"dpmsStatus":false}]'
export CALLS="$tmp/calls" XDG_RUNTIME_DIR="$run" XDG_STATE_HOME="$tmp/state" PATH="$fake:$PATH"
export FAKE_LID=false FAKE_MON="$edp" WAKE_AFTER=100 ASAHI_PSY_DIR="$tmp/psy"
# On AC: saver at 150, dim at 300, lock + off at 900 (the real /sys would make the test follow the charger).
mkdir -p "$tmp/psy/ac" "$tmp/psy/macsmc-battery" && echo Mains >"$tmp/psy/ac/type" && echo 1 >"$tmp/psy/ac/online"
# Fake / for the sleep mode (mark, modes).
export ASAHI_SYS_ROOT="$tmp/root"
mkdir -p "$tmp/root/sys/power" && echo "[s2idle] deep" >"$tmp/root/sys/power/mem_sleep"

# Siblings log their call; clamshell / stay-awake status follow flag files.
for s in asahi-screensaver asahi-dpms asahi-idle-brightness; do
  printf '#!/bin/sh\necho "%s $*" >>"$CALLS"\n' "$s" >"$bin/$s"
done
printf '#!/bin/sh\n[ -e "$XDG_RUNTIME_DIR/clamshell" ]\n' >"$bin/asahi-clamshell"
printf '#!/bin/sh\n[ -e "$XDG_RUNTIME_DIR/stay-awake" ]\n' >"$bin/asahi-stay-awake"

printf '#!/bin/sh\n[ ! -e "$XDG_RUNTIME_DIR/hypr-dead" ] || exit 4\nif [ "$1" = activewindow ]; then printf "%%s\\n" "${FAKE_ACTIVE:-null}"; elif [ "$1" = clients ]; then printf "%%s\\n" "${FAKE_CLIENTS:-[]}"; else printf "%%s\\n" "$FAKE_MON"; fi\n' >"$fake/hyprctl"
printf '#!/bin/sh\necho "b $FAKE_LID"\n' >"$fake/busctl"
printf '#!/bin/sh\n[ "${FAKE_LOCKED:-1}" = 1 ]\n' >"$fake/pgrep"
printf '#!/bin/sh\necho "loginctl $*" >>"$CALLS"\n' >"$fake/loginctl"
printf '#!/bin/sh\necho "notify $*" >>"$CALLS"\n' >"$fake/notify-send"
# Records a suspend (manual sleep; idle must never call it).
cat >"$fake/systemctl" <<'EOF'
#!/bin/sh
if [ "$1" = suspend ]; then echo "systemctl suspend" >>"$CALLS"; fi
exit 0
EOF
# Instant; records its argument; the WAKE_AFTER-th call is input (touches the wake stamp); runs
# $run/on-sleep-<secs> if present (the sleep-drain tests move the clock and the gauge there).
cat >"$fake/sleep" <<'EOF'
#!/bin/sh
echo "$1" >>"$XDG_RUNTIME_DIR/sleeps"
[ "$(wc -l <"$XDG_RUNTIME_DIR/sleeps")" = "$WAKE_AFTER" ] && touch "$XDG_RUNTIME_DIR/asahi-idle-wake"
[ -x "$XDG_RUNTIME_DIR/on-sleep-$1" ] && "$XDG_RUNTIME_DIR/on-sleep-$1"
exit 0
EOF
# `date +%s` reads $run/now while it exists; everything else is the real date.
cat >"$fake/date" <<'EOF'
#!/bin/sh
if [ "$1" = +%s ] && [ -s "$XDG_RUNTIME_DIR/now" ]; then cat "$XDG_RUNTIME_DIR/now"; else exec /usr/bin/date "$@"; fi
EOF
chmod +x "$bin"/asahi-* "$fake"/*
idle() { : >"$CALLS"; rm -f "$run/sleeps"; "$bin/asahi-idle" "$@"; }

touch "$run/asahi-idle-locking"
idle wake
[ ! -s "$CALLS" ] && grep -q 'wake ignored: lock surface' "$idle_log" \
  && pass "fresh locking flag: wake does nothing" || fail_at "wake under the lock surface: $(cat "$CALLS")"
rm -f "$run/asahi-idle-locking"

FAKE_LID=true
idle wake
grep -q 'asahi-dpms on' "$CALLS" && fail_at "lid closed, no clamshell: wake lit the panel" \
  || pass "lid closed, no clamshell: wake keeps the panel dark"
grep -q 'asahi-screensaver stop' "$CALLS" && pass "lid closed: wake still stops the saver" \
  || fail_at "lid closed: saver left running under the lock"
touch "$run/clamshell"
idle wake
grep -q 'asahi-dpms on' "$CALLS" && ! grep -q restore "$CALLS" \
  && pass "clamshell: wake lights the external, keeps the closed panel's backlight" || fail_at "clamshell wake: $(cat "$CALLS")"
rm -f "$run/clamshell"
FAKE_LID=false
idle wake
grep -q 'asahi-dpms on' "$CALLS" && grep -q 'asahi-idle-brightness restore' "$CALLS" \
  && pass "lid open: wake runs dpms on + restore" || fail_at "lid open wake: $(cat "$CALLS")"

FAKE_LID=true
idle keys
[ ! -s "$CALLS" ] && pass "keys with the lid closed does nothing" || fail_at "keys under a closed lid: $(cat "$CALLS")"
FAKE_LID=false
idle keys
grep -q 'keyboard-restore' "$CALLS" && pass "keys with the lid open relights the keyboard" || fail_at "keys: $(cat "$CALLS")"

touch "$run/stay-awake"
idle at 150
[ ! -s "$CALLS" ] && grep -q 'skipped: stay-awake' "$idle_log" && pass "stay-awake skips the step" || fail_at "stay-awake: $(cat "$CALLS")"
rm -f "$run/stay-awake"

FAKE_MON='[{"name":"FALLBACK","disabled":false,"dpmsStatus":true}]'
idle sleep && grep -q 'systemctl suspend' "$CALLS" \
  && pass "FALLBACK is not an external: manual sleep suspends" || fail_at "FALLBACK sleep: $(cat "$CALLS")"
FAKE_MON='[{"name":"eDP-1","disabled":false,"dpmsStatus":true},{"name":"HDMI-A-1","disabled":false,"dpmsStatus":true}]'
if idle sleep; then fail_at "manual sleep with HDMI on must exit 1"; fi
grep -q 'notify.*Sleep blocked' "$CALLS" && ! grep -q 'systemctl suspend' "$CALLS" \
  && pass "external on: manual sleep is blocked with a notification" || fail_at "blocked sleep: $(cat "$CALLS")"
FAKE_MON=$edp

# AC: the saver at 150 s, dim under it at 300 s, lock + dark at 900 s; locked by hand the display goes dark at once.
lit='[{"name":"eDP-1","disabled":false,"dpmsStatus":true}]'
FAKE_MON=$lit FAKE_LOCKED=0 idle at 150
grep -q 'asahi-screensaver start' "$CALLS" && ! grep -q -e 'asahi-dpms off' -e lock-session -e 'brightness dim' "$CALLS" \
  && pass "AC: the saver starts, no dim, no lock, display on" || fail_at "AC saver: $(cat "$CALLS")"
FAKE_LOCKED=0 idle at 300
grep -q 'asahi-idle-brightness dim' "$CALLS" && ! grep -q -e 'asahi-dpms off' -e 'asahi-screensaver' "$CALLS" \
  && pass "AC at 5 min: dims under the saver" || fail_at "AC at 300: $(cat "$CALLS")"
FAKE_LOCKED=0 idle at 600
[ ! -s "$CALLS" ] && pass "AC at 10 min: nothing (no second dim)" || fail_at "AC at 600: $(cat "$CALLS")"
FAKE_LOCKED=0 idle at 900
grep -q 'asahi-screensaver stop' "$CALLS" && grep -q 'asahi-dpms off' "$CALLS" && grep -q lock-session "$CALLS" \
  && pass "AC at 15 min: saver stopped, locked, display off" || fail_at "AC off: $(cat "$CALLS")"
idle at 150
grep -q 'asahi-dpms off' "$CALLS" && ! grep -q 'asahi-screensaver start' "$CALLS" \
  && pass "AC, locked by hand: the display goes dark" || fail_at "AC locked: $(cat "$CALLS")"
# Lock after on power (Screensaver pane → idle-lock-ac): 10 min keeps the dim at 5, 5 min drops it; junk = 15 min.
lock_ac="$tmp/state/asahi/idle-lock-ac"
mkdir -p "${lock_ac%/*}" && echo 600 >"$lock_ac"
FAKE_LOCKED=0 idle at 300
grep -q 'asahi-idle-brightness dim' "$CALLS" && ! grep -q lock-session "$CALLS" && pass "lock after 10 min: still dims at 5 min" \
  || fail_at "lock 600 at 300: $(cat "$CALLS")"
FAKE_LOCKED=0 idle at 600
grep -q lock-session "$CALLS" && grep -q 'asahi-dpms off' "$CALLS" && pass "lock after 10 min: locks + off at 10 min" \
  || fail_at "lock 600 at 600: $(cat "$CALLS")"
echo 300 >"$lock_ac"
FAKE_LOCKED=0 idle at 300
grep -q lock-session "$CALLS" && ! grep -q 'brightness dim' "$CALLS" && pass "lock after 5 min: locks at 5 min, no dim first" \
  || fail_at "lock 300: $(cat "$CALLS")"
[ "$(idle modes | grep '^idle_ac=')" = "idle_ac=150 0 300 300" ] && pass "lock after 5 min: modes shows the steps" \
  || fail_at "lock 300 modes: $(idle modes | grep '^idle_ac=')"
echo 42 >"$lock_ac"
[ "$(idle modes | grep '^idle_ac=')" = "idle_ac=150 300 900 900" ] && pass "lock after: an unknown value keeps 15 min" \
  || fail_at "lock junk modes: $(idle modes | grep '^idle_ac=')"
rm -f "$lock_ac"
# Battery: dim at 150, lock + display off at 300; idle never suspends (the off loop ends on input, the 100th fake sleep).
echo 0 >"$tmp/psy/ac/online"
FAKE_LOCKED=0 idle at 150
grep -q 'asahi-idle-brightness dim' "$CALLS" && ! grep -q 'asahi-dpms off' "$CALLS" \
  && pass "battery: the dim threshold dims" || fail_at "battery dim: $(cat "$CALLS")"
idle at 150
grep -q 'asahi-dpms off' "$CALLS" && ! grep -q 'asahi-idle-brightness dim' "$CALLS" \
  && pass "battery, locked: the dim threshold turns the display off" || fail_at "locked dim: $(cat "$CALLS")"
FAKE_LOCKED=0 idle at 300
grep -q 'loginctl lock-session' "$CALLS" && grep -q 'asahi-dpms off' "$CALLS" && ! grep -q 'systemctl suspend' "$CALLS" \
  && pass "battery: off locks and darkens, no idle sleep" || fail_at "battery off: $(cat "$CALLS")"
# Hyprland dies while the display is dark: the loop ends without a wake (it kept the lock file into the next session).
printf '#!/bin/sh\ntouch "$XDG_RUNTIME_DIR/hypr-dead"\n' >"$run/on-sleep-5" && chmod +x "$run/on-sleep-5"
FAKE_LOCKED=0 idle at 300
grep -q 'off ends: no Hyprland' "$idle_log" && ! grep -q 'asahi-dpms on' "$CALLS" && [ "$(grep -cx 5 "$run/sleeps")" = 1 ] \
  && pass "a dead Hyprland ends the off loop" || fail_at "dead Hyprland: $(cat "$CALLS") $(grep -cx 5 "$run/sleeps") waits"
rm -f "$run/on-sleep-5" "$run/hypr-dead"

# A fullscreen window (he may be watching): no saver, dim at 10 min, lock + off at 15, on both sources; under the lock the
# usual steps; on an external display nothing at all.
export FAKE_ACTIVE='{"fullscreen":2}'
for ac in 1 0; do
  echo $ac >"$tmp/psy/ac/online"
  FAKE_LOCKED=0 idle at 150; a=$(cat "$CALLS")
  FAKE_LOCKED=0 idle at 300; a="$a$(cat "$CALLS")"
  FAKE_LOCKED=0 idle at 600; b=$(cat "$CALLS")
  FAKE_LOCKED=0 idle at 900
  [ -z "$a" ] && [ "$b" = "asahi-idle-brightness dim" ] && grep -q lock-session "$CALLS" && grep -q 'asahi-dpms off' "$CALLS" \
    && pass "fullscreen (AC $ac): nothing until the dim at 10 min, lock + off at 15" || fail_at "fullscreen AC $ac: $a / $b / $(cat "$CALLS")"
done
idle at 150
grep -q 'asahi-dpms off' "$CALLS" && pass "fullscreen under the lock: the display still goes dark" || fail_at "locked fullscreen: $(cat "$CALLS")"
FAKE_MON='[{"id":0,"name":"eDP-1","disabled":false,"dpmsStatus":true},{"id":1,"name":"HDMI-A-1","disabled":false,"dpmsStatus":true}]'
FAKE_ACTIVE='{"fullscreen":2,"monitor":1}' FAKE_LOCKED=0 idle at 900
[ ! -s "$CALLS" ] && pass "fullscreen on the external display (projecting): no step" || fail_at "fullscreen external: $(cat "$CALLS")"
FAKE_ACTIVE='{"fullscreen":2,"monitor":0}' FAKE_LOCKED=0 idle at 600
grep -q 'asahi-idle-brightness dim' "$CALLS" && pass "docked, fullscreen on the laptop panel: dims at 10 min" || fail_at "docked dim: $(cat "$CALLS")"
FAKE_ACTIVE='{"fullscreen":2,"monitor":0}' FAKE_LOCKED=0 idle at 900
grep -q lock-session "$CALLS" && grep -q 'asahi-dpms off' "$CALLS" \
  && pass "docked, fullscreen on the laptop panel: lock + off at 15 min" || fail_at "docked off: $(cat "$CALLS")"
FAKE_MON='[{"id":2,"name":"FALLBACK","disabled":false,"dpmsStatus":true}]'
FAKE_ACTIVE='{"fullscreen":2,"monitor":2}' FAKE_LOCKED=0 idle at 900
grep -q lock-session "$CALLS" && pass "fullscreen on FALLBACK (external just unplugged) is no projecting: locks" ||
  fail_at "FALLBACK fullscreen: $(cat "$CALLS")"
FAKE_MON=$edp
export FAKE_ACTIVE='{"fullscreen":1}'
FAKE_LOCKED=0 idle at 150
grep -q 'asahi-idle-brightness dim' "$CALLS" && pass "maximized is not fullscreen: dims" || fail_at "maximized: $(cat "$CALLS")"
echo 1 >"$tmp/psy/ac/online"
unset FAKE_ACTIVE

# mark before sleep; the first wake after resume logs the drain 90 s later (the gauge reads high right
# after resume), minus the awake draw meanwhile; a sleep on the charger is tagged and not corrected.
bat="$tmp/psy/macsmc-battery"
drained() { for _ in $(seq 30); do grep -q "$1" "$idle_log" && return 0; /usr/bin/sleep 0.1; done; return 1; }
echo 0 >"$tmp/psy/ac/online"
echo 1000000 >"$run/now"; echo 50000000 >"$bat/energy_now"
idle mark
echo 1007380 >"$run/now"; echo 49800000 >"$bat/energy_now"
printf '#!/bin/sh\necho 1007470 >%s/now; echo 49000000 >%s/energy_now; echo -6000000 >%s/power_now\n' "$run" "$bat" "$bat" >"$run/on-sleep-90"
chmod +x "$run/on-sleep-90"
idle wake
drained 'slept 2h3m, used 0.85 Wh (0.41 W) in s2idle$' && [ ! -e "$run/asahi-idle-sleep-mark" ] \
  && pass "sleep drain: read 90 s after the wake, minus the awake draw" || fail_at "sleep drain: $(tail -n 2 "$idle_log")"
echo 1 >"$tmp/psy/ac/online"
echo 2000000 >"$run/now"; echo 40000000 >"$bat/energy_now"
idle mark
[ "$(cat "$run/asahi-idle-sleep-mark")" = "2000000 40000000 s2idle ac" ] && pass "mark records time, charge, sleep mode, charger" \
  || fail_at "mark: $(cat "$run/asahi-idle-sleep-mark")"
echo 2003600 >"$run/now"
printf '#!/bin/sh\necho 2003690 >%s/now; echo 41000000 >%s/energy_now\n' "$run" "$bat" >"$run/on-sleep-90"
idle wake
drained 'slept 1h0m on AC, gained 1.00 Wh in s2idle$' && pass "sleep on the charger: tagged, no awake correction" \
  || fail_at "AC sleep: $(tail -n 2 "$idle_log")"
grep -q 'Slept without' "$CALLS" && fail_at "woke locked, yet a no-lock card" || pass "wake after a locked sleep: no card"
# The lock did not come up before sleep (omarchy-system-sleep-lock's report): a critical card at wake.
idle mark
FAKE_LOCKED=0 idle wake
grep -q 'notify -a idle -u critical Slept without the lock screen' "$CALLS" && grep -q 'woke without a lock' "$idle_log" \
  && pass "wake after a sleep without the lock: critical card" || fail_at "no-lock wake: $(cat "$CALLS")"
idle wake
/usr/bin/sleep 0.3
[ "$(grep -c ' slept ' "$idle_log")" = 2 ] && pass "a later wake logs no sleep" || fail_at "$(grep slept "$idle_log")"
rm -f "$run/now" "$run/on-sleep-90"
idle why >/dev/null && pass "why is read-only and exits 0" || fail_at "why exited non-zero"
# why --json (Battery pane card): stay-awake, a logind idle block (a delay is no hold), nothing else here.
cat >"$fake/systemd-inhibit" <<'SI'
#!/bin/sh
echo '[{"who":"mpv","comm":"mpv","what":"idle","why":"Playing video","mode":"block"},{"who":"UPower","comm":"upowerd","what":"sleep","why":"Pause","mode":"delay"}]'
SI
chmod +x "$fake/systemd-inhibit"
: >"$run/stay-awake"
json=$(idle why --json)
if jq -e 'length == 2 and .[0].kind == "stay-awake" and .[1] == {kind: "inhibitor", who: "mpv", why: "Playing video", what: "idle"}' <<<"$json" >/dev/null; then
  pass "why --json: stay-awake and logind blocks as rows (delays left out)"
else
  fail_at "why --json: $json"
fi
rm -f "$run/stay-awake" "$fake/systemd-inhibit"
# modes (Battery pane's Sleep card) on a fake tree: the device tree sits behind a symlink like /proc/device-tree (find
# stopped at it: "tested" stayed empty), next = the other installed kernel whose tree for this board has the flag.
sys="$tmp/root2"
mkdir -p "$sys/sys/power" "$sys/sys/module/apple_sleep/parameters" "$sys/sys/firmware/dt/soc/sleep" "$sys/proc" \
  "$sys/usr/lib/modules/9.9.8-old/dtb/apple" "$sys/usr/lib/modules/9.9.9-new/dtb/apple"
echo "s2idle [deep]" >"$sys/sys/power/mem_sleep"
echo "freeze mem" >"$sys/sys/power/state"
echo N >"$sys/sys/module/apple_sleep/parameters/deep"
printf 'apple,j414s\0apple,t6020\0apple,arm-platform\0' >"$sys/sys/firmware/dt/compatible"
: >"$sys/sys/firmware/dt/soc/sleep/apple,sleep-tested"
ln -s ../sys/firmware/dt "$sys/proc/device-tree"
echo plain >"$sys/usr/lib/modules/9.9.8-old/dtb/apple/t6020-j414s.dtb"
echo "apple,sleep-tested" >"$sys/usr/lib/modules/9.9.9-new/dtb/apple/t6020-j414s.dtb"
out=$(ASAHI_SYS_ROOT="$sys" idle modes)
grep -qx 'mem_sleep=s2idle \[deep\]' <<<"$out" && grep -qx 'state=freeze mem' <<<"$out" && grep -qx 'disk=' <<<"$out" \
  && grep -qx 'deep=N' <<<"$out" && grep -q '^tested=.*/apple,sleep-tested$' <<<"$out" && grep -qx 'next=9.9.9-new' <<<"$out" \
  && grep -qx 'idle_battery=0 150 300 300' <<<"$out" && grep -qx 'idle_ac=150 300 900 900' <<<"$out" && grep -qx 'source=ac' <<<"$out" \
  && pass "modes: sleep properties, the tested flag behind the symlink, the kernel that brings it" || fail_at "modes: $out"
idle release 'x; rm -rf /' 2>/dev/null && fail_at "release took a bad sender" || pass "release refuses anything but a portal sender id"

# Claude Code hooks: one marker per session_id (sanitized), silent, exit 0.
claude() { printf '{"session_id":"%s","hook_event_name":"x"}' "$2" | "$bin/asahi-claude-activity" "$1"; }
out=$(claude start s1; claude beat '../s2'; claude beat s1)
[ -z "$out" ] && [ -e "$run/claude-activity/s1" ] && [ -e "$run/claude-activity/s2" ] \
  && pass "claude-activity: silent, a marker per session (path stripped)" || fail_at "claude markers: $out $(ls "$run/claude-activity")"
claude stop s2
[ -e "$run/claude-activity/s1" ] && [ ! -e "$run/claude-activity/s2" ] && pass "claude-activity stop: drops its marker only" \
  || fail_at "claude stop: $(ls "$run/claude-activity")"
# A failing jq: only the fast path can still read session_id (the full one would mark ppid-<pid>).
mkdir -p "$tmp/nojq" && printf '#!/bin/sh\nexit 1\n' >"$tmp/nojq/jq" && chmod +x "$tmp/nojq/jq"
touch -d '-10 minutes' "$run/claude-activity/s1"; PATH="$tmp/nojq:$PATH" claude beat s1
[ -n "$(find "$run/claude-activity/s1" -newermt '-1 minute')" ] && [ -z "$(ls "$run/claude-activity" | grep ppid-)" ] \
  && pass "claude-activity beat: the fast path touches a live marker" || fail_at "claude beat fast path: $(ls -l "$run/claude-activity")"
echo nonsense | "$bin/asahi-claude-activity" beat && [ -e "$run/claude-activity/ppid-$$" ] && rm "$run/claude-activity/ppid-$$" \
  && pass "claude-activity: no session_id falls back to the caller's pid, exit 0" || fail_at "claude fallback: $(ls "$run/claude-activity")"
# Waiting (Notification hook): `start` notes the focused window, `wait` marks the session unless that window has the
# focus; the bar's line names the newest ("<n>\t<project>\t<address>"); the session's next hook clears it.
wclaude() { printf '{"session_id":"%s","cwd":"/home/u/proj"}' "$2" | "$bin/asahi-claude-activity" "$1"; }
FAKE_ACTIVE='{"address":"0xaa"}' wclaude start w1
FAKE_ACTIVE='{"address":"0xaa"}' wclaude wait w1
[ ! -e "$run/claude-activity.waiting" ] && pass "claude wait: its window has the focus, nothing shown" \
  || fail_at "claude wait focused: $(cat "$run/claude-activity.waiting")"
out=$(FAKE_ACTIVE='{"address":"0xbb"}' wclaude wait w1)
[ -z "$out" ] && [ "$(cat "$run/claude-activity.waiting")" = $'1\tproj\t0xaa' ] && pass "claude wait: silent, the bar's line has project + window" \
  || fail_at "claude wait: $out $(cat "$run/claude-activity.waiting" 2>&1)"
wclaude beat w1
[ ! -e "$run/claude-activity.waiting" ] && pass "claude wait: cleared by the session's next hook" || fail_at "claude wait not cleared"
wclaude stop w1
# A terminal closed while its session waited (no hook): `status` drops the wait once its window is gone.
FAKE_ACTIVE='{"address":"0xaa"}' wclaude start w2
FAKE_ACTIVE='{"address":"0xbb"}' wclaude wait w2
FAKE_CLIENTS='[{"address":"0xaa"}]' "$bin/asahi-claude-activity" status >/dev/null || true
[ -e "$run/claude-activity.waiting" ] && pass "claude wait: kept while its window lives" || fail_at "claude wait dropped with its window alive"
FAKE_CLIENTS='[{"address":"0xcc"}]' "$bin/asahi-claude-activity" status >/dev/null || true
[ ! -e "$run/claude-activity.waiting" ] && pass "claude wait: dropped once its window is gone" || fail_at "claude wait outlived its window"
wclaude stop w2
# The last window closed (clients = []): dropped too. No window at `start`: no address, kept.
FAKE_ACTIVE='{"address":"0xaa"}' wclaude start w3
FAKE_ACTIVE='{"address":"0xbb"}' wclaude wait w3
FAKE_CLIENTS='[]' "$bin/asahi-claude-activity" status >/dev/null || true
[ ! -e "$run/claude-activity.waiting" ] && pass "claude wait: dropped when the last window closed" || fail_at "claude wait kept with no windows"
wclaude stop w3
FAKE_ACTIVE='null' wclaude start w4
FAKE_ACTIVE='{"address":"0xbb"}' wclaude wait w4
FAKE_CLIENTS='[{"address":"0xcc"}]' "$bin/asahi-claude-activity" status >/dev/null || true
[ -e "$run/claude-activity.waiting" ] && pass "claude wait: no window noted, kept" || fail_at "claude wait without a window dropped"
wclaude stop w4
# macOS (shared settings.json and dotfiles): hooks do nothing, status says none.
mkdir -p "$tmp/mac" && printf '#!/bin/sh\necho Darwin\n' >"$tmp/mac/uname" && chmod +x "$tmp/mac/uname"
PATH="$tmp/mac:$PATH" claude start m1
if [ ! -e "$run/claude-activity/m1" ] && ! PATH="$tmp/mac:$PATH" "$bin/asahi-claude-activity" status >/dev/null; then
  pass "claude-activity off Linux: no marker, status none"
else
  fail_at "claude-activity on macOS"
fi
if [ "$fail" -ne 0 ]; then
  echo "asahi_idle_test.sh: FAILED"
  exit 1
fi
echo "asahi_idle_test.sh: all ok"
