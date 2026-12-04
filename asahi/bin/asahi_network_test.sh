#!/usr/bin/env bash
# Smoke tests for asahi-network age format + JSON keys. No NM writes.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NET="$ROOT/asahi-network"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

eq() {
  local got="$1" expected="$2" msg="$3"
  if [ "$got" = "$expected" ]; then pass "$msg"
  else fail_at "$msg got=$got expected=$expected"
  fi
}

eq "$("$NET" --fmt-age 0)" "0m" "0s → 0m"
eq "$("$NET" --fmt-age 59)" "0m" "59s → 0m"
eq "$("$NET" --fmt-age 60)" "1m" "60s → 1m"
eq "$("$NET" --fmt-age 3599)" "59m" "3599s → 59m"
eq "$("$NET" --fmt-age 3600)" "1h 0m" "3600s → 1h 0m"
eq "$("$NET" --fmt-age 5400)" "1h 30m" "5400s → 1h 30m"
eq "$("$NET" --fmt-age 86400)" "1d 0h" "1d"
eq "$("$NET" --fmt-age $((2 * 86400 + 5 * 3600)))" "2d 5h" "2d 5h"
eq "$("$NET" --fmt-channel 2412)" "1" "2412 → channel 1"
eq "$("$NET" --fmt-channel 2484)" "14" "2484 → channel 14"
eq "$("$NET" --fmt-channel 5180)" "36" "5180 → channel 36"
eq "$("$NET" --fmt-channel 5320.0)" "64" "iw's 5320.0 → channel 64"
eq "$("$NET" --fmt-channel 5745)" "149" "5745 → channel 149"
eq "$("$NET" --fmt-channel 5955)" "1" "5955 → 6 GHz channel 1"
eq "$("$NET" --fmt-channel 2400)" "0" "off-band → 0"

out=$("$NET" || true)
if echo "$out" | jq -e 'has("vpn") and has("vpnSince") and has("vpnName")' >/dev/null; then
  pass "live JSON has vpn / vpnSince / vpnName"
else
  fail_at "live JSON missing vpn keys: $out"
fi
# BarData.qml reads text / name / vpn* / connectivity, NetworkPane.qml the tooltip + connectivity + metered*: nothing else.
echo "$out" | jq -e 'keys == ["connectivity", "metered", "meteredBytes", "name", "text", "tooltip", "vpn", "vpnName", "vpnSince", "vpnUuid"]' \
  >/dev/null \
  && pass "live JSON has only the read keys" || fail_at "live JSON keys: $out"
echo "$out" | jq -e '.connectivity | IN("full", "limited", "portal", "none", "unknown")' >/dev/null \
  && pass "connectivity is a known NM state" || fail_at "connectivity value: $out"

# Metered default route (a phone hotspot) on a fake NetworkManager; `lo` stands in for the Wi-Fi device (it has counters
# on every machine). FAKE_METERED = NM's answer, FAKE_CON = the activation's D-Bus path.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/run"
cat >"$tmp/bin/nmcli" <<'EOF'
#!/bin/sh
case "$*" in
  *"DEVICE,TYPE,STATE,CONNECTION dev status") echo "lo:wifi:connected:iPhone" ;;
  *"CONNECTIVITY,METERED general") echo "full:$FAKE_METERED" ;;
  *"GENERAL.METERED,GENERAL.CON-PATH dev show") printf 'GENERAL.DEVICE:eth9\nGENERAL.METERED:no\nGENERAL.CON-PATH:/nm/1\n\n'
    printf 'GENERAL.DEVICE:lo\nGENERAL.METERED:%s\nGENERAL.CON-PATH:%s\n' "$FAKE_METERED" "$FAKE_CON" ;;
  *"IN-USE,SIGNAL dev wifi list"*) echo "*:82" ;;
  *"GENERAL.CONNECTION dev show lo") echo "iPhone" ;;
esac
EOF
printf '#!/bin/sh\n' >"$tmp/bin/iw"
chmod +x "$tmp/bin"/*
hotspot() { PATH="$tmp/bin:$PATH" XDG_RUNTIME_DIR="$tmp/run" FAKE_METERED="$1" FAKE_CON="$2" "$NET" "${@:3}"; }
eq "$(hotspot "yes (guessed)" /nm/7 | jq -c '[.name, .metered, .meteredBytes]')" '["iPhone",true,0]' "hotspot: metered, counted from the first sight"
eq "$(cut -d' ' -f1 "$tmp/run/asahi-metered")" "/nm/7" "baseline keyed by the activation"
read -r _ base <"$tmp/run/asahi-metered"
echo "/nm/7 $((base - 1500000000))" >"$tmp/run/asahi-metered"
if [ "$(hotspot yes /nm/7 --bar | jq '.metered and .meteredBytes >= 1500000000')" = true ]; then
  pass "same activation: bytes since its baseline (--bar too)"
else
  fail_at "metered bytes: $(hotspot yes /nm/7 --bar)"
fi
eq "$(hotspot yes /nm/8 | jq -c '.meteredBytes')" "0" "a new activation starts at 0"
eq "$(hotspot "no (guessed)" /nm/8 | jq -c '[.metered, .meteredBytes]')" '[false,0]' "not metered: no count"

# The active VPN profile's uuid rides along ("" for an external tunnel): a fake nmcli, no NetworkManager.
fake=$(mktemp -d)
trap 'rm -rf "$tmp" "$fake"' EXIT
cat >"$fake/nmcli" <<'EOF'
#!/bin/sh
case "$*" in
  *"NAME,UUID,TYPE,ACTIVE connection show")
    echo 'Office:1111-aa:802-3-ethernet:yes'
    [ "$FAKE_VPN" = nm ] && echo 'WG\: Home:2222-bb:wireguard:yes'
    echo 'Old VPN:3333-cc:vpn:no' ;;
  *"dev status")
    echo 'enp1s0:ethernet:connected:Office'
    [ "$FAKE_VPN" = external ] && echo 'vpn0:tun:connected (externally):vpn0' ;;
  *"CONNECTIVITY,METERED general") echo "full:no" ;;
esac
exit 0
EOF
chmod +x "$fake/nmcli"
vpn_of() { FAKE_VPN=$1 PATH="$fake:$PATH" "$NET" --bar | jq -r '[.vpn, .vpnName, .vpnUuid, .name] | join("|")'; }
eq "$(vpn_of nm)" "true|WG: Home|2222-bb|Office" "NM profile up: its name (escaped colon) and uuid"
eq "$(vpn_of external)" "true|vpn0||Office" "external tunnel: no uuid"
eq "$(vpn_of none)" "false|||Office" "no VPN: no uuid"

# The pane opens the same URL the NM probe hits, or the portal never intercepts it.
conf_uri=$(sed -n 's/^uri=//p' "$ROOT/../NetworkManager/conf.d/asahi-connectivity.conf")
pane_url=$(sed -n 's/.*portalUrl: "\(http[^"]*\)".*/\1/p' "$ROOT/../quickshell/remix/modules/launcher/panes/NetworkPane.qml")
eq "$pane_url" "$conf_uri" "pane portalUrl == NM probe uri"

qml="$ROOT/../quickshell/remix/modules/bar/components/Network.qml"
if grep -q 'font.pixelSize: Style.barFontGlyphTall' "$qml" && grep -q 'visible: root.vpnUp' "$qml" && grep -q 'root.vpnName' "$qml"; then
  pass "Network.qml shows the VPN shield (and its name when granted) while the VPN is up"
else
  fail_at "Network.qml missing the VPN glyph"
fi

if [ "$fail" -ne 0 ]; then
  echo "$fail failed"
  exit 1
fi
echo "all passed"
