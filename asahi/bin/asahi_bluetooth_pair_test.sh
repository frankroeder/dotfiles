#!/usr/bin/env bash
# Tests for asahi-bluetooth-pair with a fake bluetoothctl (no radio touched): numeric comparison is confirmed and the
# code shown in the status file, a PIN request gets a 6-digit PIN that is both typed and shown (also when the prompt is
# redrawn), a failed pair exits 1 without trust; agent / default-agent / pairable on come first, pairable off last; the
# status file goes at the end. BlueZ 5.88 output: a coloured `Passkey:` split by typed digits and a `PIN code:` line
# stay shown, a passkey request is refused at once, paired without a bond is enough unless the device is HID.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XDG_RUNTIME_DIR="$tmp/run" FAKE="$tmp/fake" PATH="$tmp/bin:$PATH" ASAHI_BT_PAIR_TIMEOUT=8
mkdir -p "$XDG_RUNTIME_DIR" "$FAKE" "$tmp/bin"
cat >"$tmp/bin/bluetoothctl" <<'FAKE'
#!/usr/bin/env bash
# One-shot calls: info / trust / connect. Interactive (no args): read commands, play $FAKE/mode at `pair`.
case "${1:-}" in
  info) [ -e "$FAKE/paired" ] && echo "	Paired: yes" || echo "	Paired: no"
        [ -e "$FAKE/bonded" ] && echo "	Bonded: yes" || echo "	Bonded: no"
        cat "$FAKE/info" 2>/dev/null; exit 0 ;;
  trust|connect) echo "$1" >>"$FAKE/calls"; exit 0 ;;
esac
# The status file once the script had time to read what was printed.
snap() { for _ in $(seq 50); do [ -e "$XDG_RUNTIME_DIR/asahi-bt-pair.json" ] && break; sleep 0.1; done
         sleep 0.6; cp "$XDG_RUNTIME_DIR/asahi-bt-pair.json" "$FAKE/seen.json" 2>/dev/null; }
pin_prompt='\e[1;39m[agent] Enter PIN code: \e[0m'
while IFS= read -r cmd; do
  echo "$cmd" >>"$FAKE/cmds"
  case "$cmd" in
    "pair "*)
      case "$(cat "$FAKE/mode")" in
        confirm) printf '[agent] Confirm passkey 482913 (yes/no): '; IFS= read -r a; echo "$a" >>"$FAKE/cmds"
                 [ "$a" = yes ] && { touch "$FAKE/bonded"; echo "Pairing successful"; } ;;
        # A line printed while the prompt waits: readline clears the prompt, prints, draws the prompt again.
        pin) printf '%b\r\e[K\r[CHG] Device 11:22:33:44:55:66 RSSI: -60\n%b' "$pin_prompt" "$pin_prompt"
             IFS= read -r a; echo "$a" >>"$FAKE/cmds"; snap
             touch "$FAKE/bonded"; echo "Pairing successful" ;;
        # DisplayPasskey once, then again after two digits were typed on the device.
        passkey) printf '\e[0;91m[agent]\e[0m Passkey: \e[1;30m%s\e[1;37m%s\n\e[0m' "" 482913 48 2913; snap
                 touch "$FAKE/bonded"; echo "Pairing successful" ;;
        pincode) printf '\e[0;91m[agent]\e[0m PIN code: 135790\n'; snap; touch "$FAKE/bonded"; echo "Pairing successful" ;;
        askpasskey) printf 'Request passkey\n\e[1;39m[agent] Enter passkey (number in 0-999999): \e[0m'
                    IFS= read -r a; echo "$a" >>"$FAKE/cmds"; echo "Failed to pair: org.bluez.Error.AuthenticationRejected" ;;
        nobond) touch "$FAKE/paired"; echo "Pairing successful" ;;
        fail) echo "Failed to pair: org.bluez.Error.AuthenticationFailed" ;;
      esac ;;
    quit) exit 0 ;;
  esac
done
FAKE
chmod +x "$tmp/bin/bluetoothctl"
M=AA:BB:CC:DD:EE:FF
reset() { rm -f "$FAKE"/{cmds,calls,bonded,paired,info,seen.json}; echo "$1" >"$FAKE/mode"; }

reset confirm
if "$ROOT/asahi-bluetooth-pair" "$M" 2>/dev/null; then pass "confirm: exit 0"; else fail_at "confirm: exit $?"; fi
[ "$(head -n 4 "$FAKE/cmds" | tr '\n' '|')" = "agent KeyboardDisplay|default-agent|pairable on|pair $M|" ] && pass "agent before pair" || fail_at "order: $(cat "$FAKE/cmds")"
grep -qx yes "$FAKE/cmds" && pass "passkey confirmed" || fail_at "no yes"
[ "$(tail -n 2 "$FAKE/cmds" | head -n 1)" = "pairable off" ] && pass "pairable off at the end" || fail_at "tail: $(tail -n 3 "$FAKE/cmds")"
[ "$(tr '\n' ' ' <"$FAKE/calls")" = "trust connect " ] && pass "trust + connect after the bond" || fail_at "calls: $(cat "$FAKE/calls" 2>/dev/null)"
[ ! -e "$XDG_RUNTIME_DIR/asahi-bt-pair.json" ] && pass "status file removed" || fail_at "status left"

reset pin
"$ROOT/asahi-bluetooth-pair" "$M" 2>/dev/null || fail_at "pin: exit $?"
pin=$(sed -n 5p "$FAKE/cmds")
[[ "$pin" =~ ^[0-9]{6}$ ]] && pass "PIN typed: 6 digits" || fail_at "pin: '$pin'"
grep -q "\"state\":\"type\",\"code\":\"$pin\"" "$FAKE/seen.json" 2>/dev/null && pass "PIN shown to type" || fail_at "seen: $(cat "$FAKE/seen.json" 2>/dev/null)"

shown() { grep -q "\"state\":\"type\",\"code\":\"$1\"" "$FAKE/seen.json" 2>/dev/null; }
reset passkey
"$ROOT/asahi-bluetooth-pair" "$M" 2>/dev/null || fail_at "passkey: exit $?"
shown 482913 && pass "coloured passkey kept while typed" || fail_at "seen: $(cat "$FAKE/seen.json" 2>/dev/null)"

reset pincode
"$ROOT/asahi-bluetooth-pair" "$M" 2>/dev/null || fail_at "pincode: exit $?"
shown 135790 && pass "PIN code line shown" || fail_at "seen: $(cat "$FAKE/seen.json" 2>/dev/null)"

reset askpasskey
t0=$SECONDS
if "$ROOT/asahi-bluetooth-pair" "$M" 2>/dev/null; then fail_at "passkey request: exit 0"; else pass "passkey request: exit 1"; fi
took=$((SECONDS - t0))
grep -qx no "$FAKE/cmds" && [ "$took" -lt 4 ] && pass "passkey request refused at once" || fail_at "answer: $(tr '\n' '|' <"$FAKE/cmds"), ${took}s"

reset nobond
"$ROOT/asahi-bluetooth-pair" "$M" 2>/dev/null && pass "paired, no bond: exit 0" || fail_at "nobond: exit $?"
[ "$(tr '\n' ' ' 2>/dev/null <"$FAKE/calls")" = "trust connect " ] && pass "trust + connect, no bond" || fail_at "no trust + connect"

reset nobond
printf '\tIcon: input-keyboard\n' >"$FAKE/info"
if ASAHI_BT_PAIR_TIMEOUT=2 "$ROOT/asahi-bluetooth-pair" "$M" 2>/dev/null; then fail_at "HID, no bond: exit 0"; else pass "HID, no bond: exit 1"; fi
[ ! -e "$FAKE/calls" ] && pass "no trust for an unbonded keyboard" || fail_at "calls: $(cat "$FAKE/calls")"

reset fail
if "$ROOT/asahi-bluetooth-pair" "$M" 2>/dev/null; then fail_at "fail: exit 0"; else pass "failed pair: exit 1"; fi
[ ! -e "$FAKE/calls" ] && pass "no trust after a failure" || fail_at "calls: $(cat "$FAKE/calls")"

exit $fail
