#!/usr/bin/env bash
# Tests for asahi-bluetooth-pair with a fake bluetoothctl (no radio touched): numeric comparison is confirmed and the
# code shown in the status file, a PIN request gets a 6-digit PIN that is both typed and shown, a failed pair exits 1
# without trust; agent / default-agent / pairable on come first, pairable off last; the status file goes at the end.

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
  info) [ -e "$FAKE/bonded" ] && echo "	Bonded: yes" || echo "	Bonded: no"; exit 0 ;;
  trust|connect) echo "$1" >>"$FAKE/calls"; exit 0 ;;
esac
while IFS= read -r cmd; do
  echo "$cmd" >>"$FAKE/cmds"
  case "$cmd" in
    "pair "*)
      case "$(cat "$FAKE/mode")" in
        confirm) printf '[agent] Confirm passkey 482913 (yes/no): '; IFS= read -r a; echo "$a" >>"$FAKE/cmds"
                 [ "$a" = yes ] && { touch "$FAKE/bonded"; echo "Pairing successful"; } ;;
        pin) printf '[agent] Enter PIN code: '; IFS= read -r a; echo "$a" >>"$FAKE/cmds"
             cp "$XDG_RUNTIME_DIR/asahi-bt-pair.json" "$FAKE/seen.json" 2>/dev/null
             touch "$FAKE/bonded"; echo "Pairing successful" ;;
        fail) echo "Failed to pair: org.bluez.Error.AuthenticationFailed" ;;
      esac ;;
    quit) exit 0 ;;
  esac
done
FAKE
chmod +x "$tmp/bin/bluetoothctl"
M=AA:BB:CC:DD:EE:FF
reset() { rm -f "$FAKE"/{cmds,calls,bonded,seen.json}; echo "$1" >"$FAKE/mode"; }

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

reset fail
if "$ROOT/asahi-bluetooth-pair" "$M" 2>/dev/null; then fail_at "fail: exit 0"; else pass "failed pair: exit 1"; fi
[ ! -e "$FAKE/calls" ] && pass "no trust after a failure" || fail_at "calls: $(cat "$FAKE/calls")"

exit $fail
