#!/usr/bin/env bash
# Smoke tests for asahi-hdmi. No live DRM/Hyprland writes.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

HOT="$ROOT/asahi-hdmi"
chmod +x "$HOT"

"$HOT" 2>/dev/null && fail_at "no-arg should fail" || pass "usage"
"$HOT" added eDP-1 2>/dev/null && fail_at "eDP name should fail" || pass "non-HDMI name"

drm="$tmp/drm"
mkdir -p "$drm/card1-HDMI-A-1" "$tmp/bin"
printf 'disconnected\n' >"$drm/card1-HDMI-A-1/status"
mon_json="$tmp/mon.json"
kw_log="$tmp/eval.log"
: >"$kw_log"
printf '[{"name":"eDP-1","disabled":false}]\n' >"$mon_json"

cat >"$tmp/bin/hyprctl" <<EOF
#!/bin/sh
if [ "\$1" = monitors ]; then
  cat "$mon_json"
  exit 0
fi
if [ "\$1" = eval ]; then
  shift
  printf '%s\n' "\$*" >> "$kw_log"
  exit 0
fi
[ "\$1" = reload ] && echo reload >> "$kw_log"
exit 0
EOF
chmod +x "$tmp/bin/hyprctl"
# DisplayPrompt's IPC (never the live shell) and asahi-clamshell (never the real backlight / logind).
qs_log="$tmp/qs.log"
: >"$qs_log"
cat >"$tmp/bin/qs" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$qs_log"
EOF
cat >"$tmp/bin/clamshell" <<EOF
#!/bin/sh
[ "\$1" = status ] && exec test -e "$tmp/clamshell.flag"
printf 'clamshell %s\n' "\$1" >> "$kw_log"
EOF
chmod +x "$tmp/bin/qs" "$tmp/bin/clamshell"

mkdir -p "$tmp/run"

run() {
  PATH="$tmp/bin:$PATH" ASAHI_DRM_PATH="$drm" ASAHI_HDMI_SETTLE_S=0 XDG_RUNTIME_DIR="$tmp/run" ASAHI_HDMI_WAIT_S=0 \
    ASAHI_SCALE_DIR="$tmp/scales" ASAHI_LAYOUT_FILE="$tmp/layout.json" ASAHI_CLAMSHELL="$tmp/bin/clamshell" "$HOT" "$@"
}

dell='[{"name":"eDP-1","disabled":false},{"name":"HDMI-A-1","disabled":true,"description":"Dell Inc. DELL P2723DE ABC1234"}]'

: >"$kw_log"
run off
grep -qx 'hl.monitor({ output = "HDMI-A-1", disabled = true })' "$kw_log" \
  || fail_at "off disables HDMI (got $(tr '\n' ' ' <"$kw_log"))"
pass "off disables HDMI"

printf 'connected\n' >"$drm/card1-HDMI-A-1/status"
printf '%s\n' "$dell" >"$mon_json"
: >"$kw_log"
run added
grep -q 'disabled = false' "$kw_log" || fail_at "added must pass disabled = false"
grep -q 'mode = "2560x1440@59.95100"' "$kw_log" \
  || fail_at "added uses Dell mode (got $(tr '\n' ' ' <"$kw_log"))"
grep -q 'position = "-2048x-170"' "$kw_log" \
  || fail_at "Dell sits left of eDP-1, bottoms aligned at the monitors.lua eDP scale 2 (got $(tr '\n' ' ' <"$kw_log"))"
pass "added enables Dell with disabled = false"

mkdir -p "$tmp/scales"
printf '1.333334\n' >"$tmp/scales/eDP-1"
: >"$kw_log"
run added
grep -q 'position = "-2048x321"' "$kw_log" \
  || fail_at "Dell y follows a saved eDP scale 4/3 (got $(tr '\n' ' ' <"$kw_log"))"
pass "Dell bottoms follow a saved eDP scale (4/3)"
rm -f "$tmp/scales/eDP-1"

printf '[{"name":"HDMI-A-1","disabled":true,"description":"LG Electronics LG ULTRAFINE"}]\n' >"$mon_json"
: >"$kw_log"
run on
grep -q '3840x2160@60.000' "$kw_log" || fail_at "LG layout (got $(tr '\n' ' ' <"$kw_log"))"
grep -q 'position = "-2048x-360"' "$kw_log" \
  || fail_at "LG abuts eDP-1 at logical 2048 (got $(tr '\n' ' ' <"$kw_log"))"
grep -q 'scale = 1.875' "$kw_log" || fail_at "LG scale 1.875 (got $(tr '\n' ' ' <"$kw_log"))"
pass "on uses LG layout from description"

printf 'disconnected\n' >"$drm/card1-HDMI-A-1/status"
: >"$kw_log"
run added
grep -qx 'hl.monitor({ output = "HDMI-A-1", disabled = true })' "$kw_log" \
  || fail_at "added unplug during settle disables (got $(tr '\n' ' ' <"$kw_log"))"
pass "added unplug during settle disables"

printf 'connected\n' >"$drm/card1-HDMI-A-1/status"
printf '%s\n' "$dell" >"$mon_json"
: >"$kw_log"
run sync
grep -q 'disabled = false' "$kw_log" || fail_at "sync enables when HDMI is still disabled"
pass "sync enables connected-but-disabled HDMI"

printf '[{"name":"HDMI-A-1","disabled":false,"description":"Dell Inc. DELL P2723DE ABC1234","x":-2048,"y":-170,"scale":1.25}]\n' >"$mon_json"
: >"$kw_log"
run sync
if grep -q . "$kw_log"; then
  fail_at "sync no-op when Dell layout already matches (got $(tr '\n' ' ' <"$kw_log"))"
else
  pass "sync no-op when already enabled"
fi

printf '[{"name":"HDMI-A-1","disabled":false,"description":"Dell Inc. DELL P2723DE ABC1234","x":-2048,"y":-360,"scale":1.875}]\n' >"$mon_json"
: >"$kw_log"
run sync
grep -q 'position = "-2048x-170"' "$kw_log" && grep -q 'scale = 1.25' "$kw_log" \
  || fail_at "sync must not keep UltraFine geometry on the Dell (got $(tr '\n' ' ' <"$kw_log"))"
grep -q -- '-360' "$kw_log" && fail_at "Dell sync must not keep LG y (got $(tr '\n' ' ' <"$kw_log"))"
pass "sync reapplies Dell layout after LG leftover"

printf '[{"name":"HDMI-A-1","disabled":false,"description":"LG Electronics LG ULTRAFINE","x":0,"y":-1152,"scale":1.25,"availableModes":["3840x2160@60.00Hz","2560x1440@59.95Hz"]}]\n' >"$mon_json"
: >"$kw_log"
run sync
grep -q 'position = "-2048x-360"' "$kw_log" && grep -q 'scale = 1.875' "$kw_log" \
  || fail_at "sync must restore UltraFine left-of-eDP (got $(tr '\n' ' ' <"$kw_log"))"
pass "sync reapplies LG layout after Dell leftover"

# Stale LG name after a Dell plug: 4K is not in the mode list.
printf '[{"name":"HDMI-A-1","disabled":true,"description":"LG Electronics LG ULTRAFINE 000ABC123456","availableModes":["2560x1440@59.95Hz","1920x1080@60.00Hz"]}]\n' >"$mon_json"
: >"$kw_log"
run sync
grep -q 'disabled = false' "$kw_log" || fail_at "stale LG name still enables"
grep -q 'mode = "2560x1440@59.95100"' "$kw_log" \
  || fail_at "stale LG name uses Dell 1440p (got $(tr '\n' ' ' <"$kw_log"))"
grep -q '3840x2160' "$kw_log" && fail_at "must not 4K when that mode is missing"
pass "stale LG description with Dell modes uses 1440p"

printf '[{"name":"HDMI-A-1","disabled":true,"description":"LG Electronics LG ULTRAFINE 000ABC123456","availableModes":["3840x2160@60.00Hz","2560x1440@59.95Hz"]}]\n' >"$mon_json"
: >"$kw_log"
run on
grep -q 'mode = "3840x2160@60.000"' "$kw_log" \
  || fail_at "real UltraFine keeps 4K (got $(tr '\n' ' ' <"$kw_log"))"
grep -q 'cm = "edid", bitdepth = 10' "$kw_log" \
  || fail_at "UltraFine edid needs 10 bpc (got $(tr '\n' ' ' <"$kw_log"))"
pass "UltraFine with 4K in modes keeps 4K"

printf 'connected\n' >"$drm/card1-HDMI-A-1/status"
printf '%s\n' "$dell" >"$mon_json"
: >"$kw_log"
PATH="$tmp/bin:$PATH" ASAHI_DRM_PATH="$drm" ASAHI_HDMI_SETTLE_S=1 \
  ASAHI_SCALE_DIR="$tmp/scales" XDG_RUNTIME_DIR="$tmp/run" "$HOT" added HDMI-A-1 &
first=$!
sleep 0.15
run removed
wait "$first" || true
# removed bumps gen so the in-flight added must not enable afterwards.
if grep -q 'disabled = false' "$kw_log"; then
  fail_at "unplug cancels in-flight added (got $(tr '\n' ' ' <"$kw_log"))"
else
  pass "unplug cancels in-flight added"
fi

cfg="$ROOT/../hypr/conf.d/monitors.lua"
grep -q 'local gated = { "HDMI-A-1", "DP-1", "DP-2", "DP-3", "DP-4", "DP-5", "DP-6" }' "$cfg" \
  && grep -q 'hl.monitor { output = n, disabled = true }' "$cfg" \
  || fail_at "monitors.lua must disable HDMI-A-1 and every USB-C DP-n"
grep -q 'asahi-hdmi' "$cfg" || fail_at "monitors.lua must call asahi-hdmi"
grep -A4 'ULTRAFINE' "$cfg" | grep -q -- '-2048x-360' \
  || fail_at "monitors.lua LG position must match asahi-hdmi"
grep -A4 'P2723DE' "$cfg" | grep -q -- '-2048x-170' \
  || fail_at "monitors.lua Dell position must match asahi-hdmi"
# One default eDP scale: the scripts' fallback (edp_scale) is the monitors.lua rule's.
edp_default=$(ASAHI_SCALE_DIR="$tmp/none" bash -c '. "$1"; edp_scale' _ "$ROOT/lib/common.sh")
grep -A4 'output = "eDP-1"' "$cfg" | grep -q "scale = $edp_default\.0," \
  || fail_at "lib/common.sh edp_scale default ($edp_default) must be the monitors.lua eDP-1 scale"
pass "monitors.lua disables HDMI and DP-n until asahi-hdmi"

grep -q 'asahi-hdmi sync' "$ROOT/../hypr/conf.d/autostart.lua" \
  && pass "autostart.lua runs asahi-hdmi sync" \
  || fail_at "autostart.lua missing asahi-hdmi sync"

lua_out=$(lua "$ROOT/../hypr/monitors_test.lua" 2>&1) \
  && pass "monitors.lua hotplug hooks (monitors_test.lua)" \
  || fail_at "monitors_test.lua: $(grep -v '^ok' <<<"$lua_out" | tr '\n' ' ')"

login="$ROOT/../systemd/logind.conf.d/90-asahi-sleep.conf"
udev="$ROOT/../udev/99-asahi-hdmi-lid-inhibit.rules"
unit="$ROOT/../systemd/system/asahi-hdmi-lid-inhibit.service"
inst="$ROOT/../../install/components.sh"
grep -q '^LidSwitchIgnoreInhibited=no' "$login" || fail_at "need LidSwitchIgnoreInhibited=no"
grep -q '^HandleLidSwitch=' "$login" && fail_at "must not set HandleLidSwitch"
grep -q 'KERNEL=="card\[0-9\]\*", ENV{HOTPLUG}=="1"' "$udev" || fail_at "udev must match the card's HOTPLUG uevent (connectors get none)"
grep -q 'card\*-HDMI-A-\*/status /sys/class/drm/card\*-DP-\*/status' "$udev" || fail_at "udev must re-check HDMI-A and USB-C DP"
grep -q 'systemd-run --no-block --collect --on-active=' "$udev" || fail_at "udev must re-check later (sysfs status is stale inside RUN)"
grep -q eDP "$udev" && fail_at "udev must not mention eDP"
grep -q 'systemctl --no-block start asahi-hdmi-lid-inhibit.service' "$udev" \
  && grep -q 'systemctl --no-block stop asahi-hdmi-lid-inhibit.service' "$udev" \
  || fail_at "udev must start lid-inhibit while an external is connected and stop it otherwise"
grep -q 'card\*-DP-\*/status' "$unit" || fail_at "lid-inhibit ExecCondition must cover USB-C DP"
grep -q 'handle-lid-switch' "$unit" || fail_at "unit must inhibit handle-lid-switch"
grep -q 'ExecStart=.*--why=[^ ]* --mode' "$unit" || fail_at "unit --why must be one token (systemd splits on spaces)"
grep -q 'ExecCondition=.*HDMI-A-\*/status' "$unit" || fail_at "unit must gate on HDMI status at boot"
grep -q 'WantedBy=multi-user.target' "$unit" || fail_at "lid-inhibit must be enabled at boot"
grep -q 99-asahi-hdmi-lid-inhibit "$inst" || fail_at "asahi-logind must install lid-inhibit"
grep -q 'systemctl enable asahi-hdmi-lid-inhibit' "$inst" || fail_at "asahi-logind must enable lid-inhibit"
pass "HDMI lid-inhibit: udev holds handle-lid-switch, logind honors it"

# HDMI unplugged: Hyprland must not keep a leftover enabled output.
printf 'disconnected\n' >"$drm/card1-HDMI-A-1/status"
printf '[{"name":"HDMI-A-1","disabled":false,"description":"Dell Inc. DELL P2723DE ABC1234","x":0,"y":-1152,"scale":1.25}]\n' >"$mon_json"
: >"$kw_log"
run sync
grep -q 'disabled = true' "$kw_log" \
  || fail_at "sync must disable HDMI when DRM is disconnected (got $(tr '\n' ' ' <"$kw_log"))"
pass "sync disables HDMI when DRM is disconnected"

# Kept position (Displays pane drag + Keep): used while the scales match, dropped by reset.
printf 'connected\n' >"$drm/card1-HDMI-A-1/status"
printf '[{"name":"eDP-1","disabled":false,"scale":2},{"name":"HDMI-A-1","disabled":false,"description":"Dell Inc. DELL P2723DE ABC1234","x":1512,"y":0,"scale":1.25,"availableModes":["2560x1440@59.95Hz"]}]\n' >"$mon_json"
rm -f "$tmp/layout.json"
run save HDMI-A-1 1512x0 && [ -s "$tmp/layout.json" ] || fail_at "save should write the layout file"
: >"$kw_log"
run on
grep -q 'position = "1512x0"' "$kw_log" || fail_at "on should use the kept position (got $(tr '\n' ' ' <"$kw_log"))"
run save HDMI-A-1 'x;rm' 2>/dev/null && fail_at "save must reject a bad position" || true
run reset HDMI-A-1
: >"$kw_log"
run on
grep -q 'position = "-2048x' "$kw_log" || fail_at "reset should restore the derived position (got $(tr '\n' ' ' <"$kw_log"))"
pass "kept position: save, on, reset"

# USB-C DP: same settle-then-enable as HDMI. drm status is this connector, not HDMI's.
# eDP scale 2 -> Dell bottom-aligned at y = -170.
mkdir -p "$drm/card1-DP-1" "$tmp/scales"
printf 'disconnected\n' >"$drm/card1-HDMI-A-1/status"
printf 'connected\n' >"$drm/card1-DP-1/status"
printf '2\n' >"$tmp/scales/eDP-1"
printf '[{"name":"eDP-1","disabled":false,"scale":2},{"name":"DP-1","disabled":true,"description":"Dell Inc. DELL P2723DE ABC1234","x":-2048,"y":321,"scale":1.25,"availableModes":["2560x1440@59.95Hz"]}]\n' >"$mon_json"
: >"$kw_log"
run added DP-1
grep -q 'output = "DP-1"' "$kw_log" && grep -q 'disabled = false' "$kw_log" \
  && grep -q 'position = "-2048x-170"' "$kw_log" \
  || fail_at "added DP-1 enables the Dell at -2048x-170 (got $(tr '\n' ' ' <"$kw_log"))"
pass "added DP-1 enables from DP status, not HDMI"

printf '[{"name":"eDP-1","disabled":false,"scale":2},{"name":"DP-1","disabled":false,"description":"Dell Inc. DELL P2723DE ABC1234","x":-2048,"y":321,"scale":1.25,"availableModes":["2560x1440@59.95Hz"]}]\n' >"$mon_json"
: >"$kw_log"
run place DP-1
grep -qx 'hl.monitor({ output = "DP-1", position = "-2048x-170", scale = 1.25 })' "$kw_log" \
  || fail_at "place DP-1 should move the Dell to -2048x-170 at scale 1.25 (got $(tr '\n' ' ' <"$kw_log"))"
run save DP-1 -2048x-100 && run place DP-1 && grep -q 'position = "-2048x-100"' "$kw_log" \
  || fail_at "place DP-1 should use the kept position"
pass "DP-1: place derives / keeps the position"

# Scale 1 kept layout, no scale file: do not apply the 1.25 anchor (x=-2048 overlaps).
rm -f "$tmp/scales/DP-1"
printf '2\n' >"$tmp/scales/eDP-1"
printf '%s\n' '{"Dell Inc. DELL P2723DE ABC1234":{"key":"1.000@2.000","pos":"-2560x-458"}}' >"$tmp/layout.json"
printf '[{"name":"eDP-1","disabled":false,"scale":2},{"name":"DP-1","disabled":false,"description":"Dell Inc. DELL P2723DE ABC1234","x":-2048,"y":0,"scale":1,"width":2560,"height":1440,"availableModes":["2560x1440@59.95Hz"]}]\n' >"$mon_json"
: >"$kw_log"
run place DP-1
grep -qx 'hl.monitor({ output = "DP-1", position = "-2560x-458", scale = 1.000 })' "$kw_log" \
  || fail_at "place must restore scale 1 with its kept position (got $(tr '\n' ' ' <"$kw_log"))"
pass "DP-1 scale 1 kept layout is not placed at the 1.25 anchor"

# New-display prompt: one `display plugged` per plug (a reload's fresh Lua state runs `added` again), forgotten
# once the connector reads disconnected.
rm -f "$tmp/run"/asahi-hdmi.seen.*
printf 'disconnected\n' >"$drm/card1-DP-1/status"
printf 'connected\n' >"$drm/card1-HDMI-A-1/status"
printf '%s\n' "$dell" >"$mon_json"
: >"$qs_log"
run added
grep -qx -- '-c remix ipc --any-display call display plugged HDMI-A-1' "$qs_log" || fail_at "plug pings DisplayPrompt (got $(tr '\n' ' ' <"$qs_log"))"
: >"$qs_log"
run added
grep -q . "$qs_log" && fail_at "a second added (reload) must not ping (got $(tr '\n' ' ' <"$qs_log"))"
run off  # Monitors pane / laptop only: cable still in
run added
grep -q . "$qs_log" && fail_at "off with the cable in is no unplug (got $(tr '\n' ' ' <"$qs_log"))"
printf 'disconnected\n' >"$drm/card1-HDMI-A-1/status"
run removed
grep -qx -- '-c remix ipc --any-display call display unplugged HDMI-A-1' "$qs_log" || fail_at "unplug pings unplugged (got $(tr '\n' ' ' <"$qs_log"))"
printf 'connected\n' >"$drm/card1-HDMI-A-1/status"
: >"$qs_log"
run added
grep -q 'display plugged HDMI-A-1' "$qs_log" || fail_at "replug pings again"
pass "plug ping: once per plug, not on reload"

# Remembered mode: per description, beside the kept position; save and reset keep it.
rm -f "$tmp/layout.json"
[ "$(run recall HDMI-A-1 | jq -r '"\(.label)|\(.mode)"')" = "Dell Inc. DELL P2723DE ABC1234|" ] || fail_at "unknown screen recalls no mode"
run remember HDMI-A-1 bogus 2>/dev/null && fail_at "remember must reject an unknown mode"
run remember HDMI-A-1 mirror
printf '[{"name":"eDP-1","disabled":false,"scale":2},{"name":"HDMI-A-1","disabled":false,"model":"DELL P2723DE","description":"Dell Inc. DELL P2723DE ABC1234","x":-2048,"y":-170,"scale":1.25}]\n' >"$mon_json"
[ "$(run recall HDMI-A-1)" = '{"name":"HDMI-A-1","label":"DELL P2723DE","mode":"mirror"}' ] \
  || fail_at "recall gives model + mode (got $(run recall HDMI-A-1))"
run save HDMI-A-1 -2048x-100
jq -e '.["Dell Inc. DELL P2723DE ABC1234"] | .mode == "mirror" and .pos == "-2048x-100"' "$tmp/layout.json" >/dev/null \
  || fail_at "save keeps the mode (got $(cat "$tmp/layout.json"))"
run reset HDMI-A-1
jq -e '.["Dell Inc. DELL P2723DE ABC1234"] == { mode: "mirror" }' "$tmp/layout.json" >/dev/null \
  || fail_at "reset drops the position, keeps the mode (got $(cat "$tmp/layout.json"))"
pass "remember / recall: mode per screen, save and reset keep it"

# A mode pick kept in the Displays pane: on / sync bring that mode back at its scale, a reset drops it.
rm -f "$tmp/layout.json" "$tmp/scales"/*
lg43() {  # width height rate x scale [availableModes]
  printf '[{"name":"eDP-1","disabled":false,"scale":2},{"name":"HDMI-A-1","disabled":false,"description":"LG Electronics LG ULTRAFINE 1","width":%s,"height":%s,"refreshRate":%s,"x":%s,"y":-360,"scale":%s,"availableModes":%s}]\n' \
    "$1" "$2" "$3" "$4" "$5" "${6:-[\"3840x2160@60.00Hz\",\"2560x1440@59.95Hz\",\"3840x2160@30.00Hz\"]}" >"$mon_json"
}
lg43 2560 1440 59.951 -2560 1
run keep HDMI-A-1
jq -e '.["LG Electronics LG ULTRAFINE 1"] == { key: "1.000000@2.000", pos: "-2560x-360", res: "2560x1440@59.951" }' "$tmp/layout.json" >/dev/null \
  || fail_at "keep saves mode, scale and position (got $(cat "$tmp/layout.json"))"
: >"$kw_log"
run sync
grep -q . "$kw_log" && fail_at "sync leaves a live kept mode alone (got $(tr '\n' ' ' <"$kw_log"))"
lg43 3840 2160 60 -2048 1.875
run sync
grep -q 'mode = "2560x1440@59.951", position = "-2560x-360", scale = 1.000000, cm = "edid"' "$kw_log" \
  || fail_at "sync brings the kept mode back (got $(tr '\n' ' ' <"$kw_log"))"
# Another scale since (session file), or another eDP scale: the mode stays, the position is derived from its width.
mkdir -p "$tmp/scales"
printf '1.25\n' >"$tmp/scales/HDMI-A-1"
: >"$kw_log"
run on
grep -q 'mode = "2560x1440@59.951", position = "-2048x-360", scale = 1.25,' "$kw_log" \
  || fail_at "a later scale keeps the mode (got $(tr '\n' ' ' <"$kw_log"))"
rm -f "$tmp/scales/HDMI-A-1"
printf '1.6\n' >"$tmp/scales/eDP-1"
: >"$kw_log"
run on
grep -q 'mode = "2560x1440@59.951", position = "-2560x-360", scale = 1.000000,' "$kw_log" \
  || fail_at "another eDP scale keeps the mode and its scale (got $(tr '\n' ' ' <"$kw_log"))"
rm -f "$tmp/scales/eDP-1"
# Same size and scale, another rate.
lg43 3840 2160 30 -2048 1.875
run keep HDMI-A-1
lg43 3840 2160 60 -2048 1.875
: >"$kw_log"
run sync
grep -q 'mode = "3840x2160@30"' "$kw_log" || fail_at "sync sees a rate-only difference (got $(tr '\n' ' ' <"$kw_log"))"
# A cable that no longer offers it: the panel's own mode.
lg43 2560 1440 59.951 -2560 1
run keep HDMI-A-1
lg43 3840 2160 60 0 1.875 '["3840x2160@60.00Hz"]'
: >"$kw_log"
run on
grep -q 'mode = "3840x2160@60.000", position = "-2048x-360", scale = 1.875,' "$kw_log" \
  || fail_at "a mode the sink lacks is not forced, nor its scale and position (got $(tr '\n' ' ' <"$kw_log"))"
# The size at another rate only: not that mode either (Hyprland would try the kept rate as a custom modeline).
lg43 2560 1440 143.973 -2560 1
run keep HDMI-A-1
lg43 3840 2160 60 0 1.875 '["3840x2160@60.00Hz","2560x1440@59.95Hz"]'
: >"$kw_log"
run on
grep -q 'mode = "3840x2160@60.000", position = "-2048x-360", scale = 1.875,' "$kw_log" \
  || fail_at "a rate the sink lacks is not forced (got $(tr '\n' ' ' <"$kw_log"))"
# Arranged on that mode: the position holds, the mode pick goes.
run save HDMI-A-1 100x200
jq -e '.["LG Electronics LG ULTRAFINE 1"] == { key: "1.875000@2.000", pos: "100x200" }' "$tmp/layout.json" >/dev/null \
  || fail_at "a position kept on another mode drops the pick (got $(cat "$tmp/layout.json"))"
# A scale that does not divide in decimals: the right edge meets eDP-1, no 1 px overlap, also from the stored key.
lg43 3840 2160 30 -2304 1.666667
run keep HDMI-A-1
printf '1.6\n' >"$tmp/scales/eDP-1"
: >"$kw_log"
run on
grep -q 'mode = "3840x2160@30", position = "-2304x-360", scale = 1.666667,' "$kw_log" \
  || fail_at "1.666667 lands on eDP-1's edge (got $(tr '\n' ' ' <"$kw_log"))"
rm -f "$tmp/scales/eDP-1"
printf '2\n' >"$tmp/scales/HDMI-A-1"
run reset HDMI-A-1
[ -e "$tmp/scales/HDMI-A-1" ] && fail_at "reset drops the scale picked with the mode"
jq -e '. == {}' "$tmp/layout.json" >/dev/null || fail_at "reset drops the kept mode (got $(cat "$tmp/layout.json"))"
lg43 3840 2160 60 0 1.875
sed -i 's/"name":"HDMI-A-1","disabled":false/"name":"HDMI-A-1","disabled":true/' "$mon_json"
run keep HDMI-A-1 2>/dev/null && fail_at "keep must refuse an output that is off"
pass "kept mode pick: keep, sync, on, reset"
printf '[{"name":"eDP-1","disabled":false,"scale":2},{"name":"HDMI-A-1","disabled":false,"model":"DELL P2723DE","description":"Dell Inc. DELL P2723DE ABC1234","x":-2048,"y":-170,"scale":1.25}]\n' >"$mon_json"

# Modes: one step from extend; never zero outputs.
: >"$kw_log"
run mode HDMI-A-1 mirror
grep -qx 'hl.monitor({ output = "HDMI-A-1", mirror = "eDP-1" })' "$kw_log" || fail_at "mirror evals mirror only (got $(tr '\n' ' ' <"$kw_log"))"
: >"$kw_log"
run mode HDMI-A-1 laptop
grep -qx 'hl.monitor({ output = "HDMI-A-1", disabled = true })' "$kw_log" || fail_at "laptop disables the external (got $(tr '\n' ' ' <"$kw_log"))"
: >"$kw_log"
run mode HDMI-A-1 external 2>/dev/null && fail_at "external refuses an unlit output"
grep -q 'clamshell close' "$kw_log" && fail_at "no clamshell close onto an unlit external"
printf 'enabled\n' >"$drm/card1-HDMI-A-1/enabled"
run mode HDMI-A-1 external
grep -qx 'clamshell close' "$kw_log" || fail_at "external = asahi-clamshell close (got $(tr '\n' ' ' <"$kw_log"))"
printf '[{"name":"eDP-1","disabled":true},{"name":"HDMI-A-1","disabled":false,"description":"Dell Inc. DELL P2723DE ABC1234"}]\n' >"$mon_json"
: >"$kw_log"
run mode HDMI-A-1 laptop 2>/dev/null && fail_at "laptop refused while eDP-1 is off"
run mode HDMI-A-1 mirror 2>/dev/null && fail_at "mirror refused while eDP-1 is off"
grep -q . "$kw_log" && fail_at "eDP-1 off: no eval (got $(tr '\n' ' ' <"$kw_log"))"
: >"$tmp/clamshell.flag"
printf '[{"name":"eDP-1","disabled":false},{"name":"HDMI-A-1","disabled":false,"description":"Dell Inc. DELL P2723DE ABC1234"}]\n' >"$mon_json"
run mode HDMI-A-1 laptop 2>/dev/null && fail_at "clamshell flag: extend first"
rm -f "$tmp/clamshell.flag"
printf '[{"name":"eDP-1","disabled":false},{"name":"HDMI-A-1","disabled":false,"mirrorOf":"eDP-1","description":"Dell Inc. DELL P2723DE ABC1234"}]\n' >"$mon_json"
: >"$kw_log"
run mode HDMI-A-1 extend 2>/dev/null || true
grep -qx reload "$kw_log" || fail_at "extend from mirror reloads (got $(tr '\n' ' ' <"$kw_log"))"
run mode HDMI-A-1 laptop 2>/dev/null && fail_at "mirror -> laptop: extend first"
printf '%s\n' "$dell" >"$mon_json"
: >"$kw_log"
run mode HDMI-A-1 extend 2>/dev/null || true
grep -q 'output = "HDMI-A-1", disabled = false' "$kw_log" || fail_at "extend from laptop enables (got $(tr '\n' ' ' <"$kw_log"))"
printf 'disconnected\n' >"$drm/card1-HDMI-A-1/status"
run mode HDMI-A-1 extend 2>/dev/null && fail_at "mode refuses an unplugged output"
pass "mode: extend / mirror / laptop / external guards"

if [ "$fail" -ne 0 ]; then
  echo "asahi_hdmi_test.sh: FAILED"
  exit 1
fi
echo "asahi_hdmi_test.sh: all ok"
