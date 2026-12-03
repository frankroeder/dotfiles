#!/usr/bin/env bash
# Tests for asahi-usb-storage (LUKS list / unlock / lock / eject). Fake lsblk + udisksctl; no disk, no udisks.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PATH="$tmp:$PATH" BUSY="$tmp/busy" LOG="$tmp/log" KEY="$tmp/key" UNLOCKED="$tmp/unlocked" JSON="$tmp/lsblk.json"

cat >"$tmp/lsblk" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "-J -b -o "*) cat "$JSON" ;;
  "-lnpo PATH,TYPE /dev/sda1") echo "/dev/sda1 part"; if [ -e "$UNLOCKED" ]; then echo "/dev/mapper/luks-1 crypt"; fi ;;
  "-no MOUNTPOINT /dev/mapper/luks-1") echo "/run/media/u/Backup" ;;
  "-lnpo PATH,MOUNTPOINT /dev/sda") printf '/dev/sda\n/dev/sda1\n/dev/mapper/luks-1 /run/media/u/Backup\n' ;;
  "-lnpo PATH,FSTYPE /dev/sda") printf '/dev/sda\n/dev/sda1 crypto_LUKS\n/dev/mapper/luks-1 exfat\n' ;;
esac
EOF
cat >"$tmp/udisksctl" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$LOG"
if [ "$1" = unmount ] && [ -e "$BUSY" ]; then
  echo "Error unmounting /dev/mapper/luks-1: GDBus.Error:org.freedesktop.UDisks2.Error.DeviceBusy: Error unmounting /dev/mapper/luks-1: target is busy" >&2
  exit 1
fi
if [ "$1" = unlock ]; then
  cat >"$KEY"
  if [ "$(cat "$KEY")" != hunter2 ]; then
    echo "Error unlocking /dev/sda1: GDBus.Error:org.freedesktop.UDisks2.Error.Failed: Failed to activate device: Incorrect passphrase." >&2
    exit 1
  fi
  touch "$UNLOCKED"
  echo "Unlocked /dev/sda1 as /dev/dm-0."
fi
EOF
# A shell in a terminal and an editor hold the stick (pids 41 / 42; 41's parent 40 is the terminal).
cat >"$tmp/fuser" <<'EOF'
#!/usr/bin/env bash
echo "/run/media/u/Backup:" >&2; echo " 41 42 41"
EOF
cat >"$tmp/ps" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "-o comm= -p 41") echo zsh ;; "-o comm= -p 42") echo nvim ;; "-o ppid= -p 41") echo "   40" ;; "-o comm= -p 40") echo ghostty ;;
esac
EOF
chmod +x "$tmp/lsblk" "$tmp/udisksctl" "$tmp/fuser" "$tmp/ps"

disk() {
  printf '{"blockdevices":[{"name":"sda","path":"/dev/sda","tran":"usb","type":"disk","size":1000,"hotplug":true,'
  printf '"vendor":"Samsung","model":"T7",'
  printf '"children":[{"name":"sda1","path":"/dev/sda1","type":"part","fstype":"crypto_LUKS","size":999,"children":%s},' "$1"
  printf '{"name":"sda2","path":"/dev/sda2","type":"part","fstype":"vfat","label":"EFI","size":1,"mountpoints":[null]}]}]}\n'
}
disk null >"$JSON"
out=$("$ROOT/asahi-usb-storage" list)
[ "$(jq -c '.[0].partitions[0] | [.crypt, .clear, .fstype, .mount]' <<<"$out")" = '[true,"","crypto_LUKS",""]' ] \
  && pass "locked LUKS partition: crypt, no cleartext" || fail_at "locked: $out"
[ "$(jq -c '.[0].partitions[1] | [.crypt, .clear, .fstype]' <<<"$out")" = '[false,"","vfat"]' ] \
  && pass "plain partition unchanged" || fail_at "plain: $out"
disk '[{"name":"luks-1","path":"/dev/mapper/luks-1","type":"crypt","fstype":"exfat","label":"Backup","size":998,
  "mountpoints":["/run/media/u/Backup"],"fssize":990,"fsused":500,"fsavail":490}]' >"$JSON"
out=$("$ROOT/asahi-usb-storage" list)
[ "$(jq -c '.[0].partitions[0] | [.crypt, .clear, .fstype, .label, .mount, .size, .used]' <<<"$out")" \
  = '[true,"/dev/mapper/luks-1","exfat","Backup","/run/media/u/Backup",990,500]' ] \
  && pass "unlocked LUKS partition: the cleartext filesystem's facts" || fail_at "unlocked: $out"

if err=$(printf 'nope' | "$ROOT/asahi-usb-storage" unlock /dev/sda1 2>&1); then fail_at "wrong passphrase exits 0"
else pass "wrong passphrase exits 1"; fi
[ "$err" = "Wrong passphrase" ] && pass "wrong passphrase message" || fail_at "message: $err"
: >"$LOG"
printf 'hunter2' | "$ROOT/asahi-usb-storage" unlock /dev/sda1 >/dev/null
[ "$(wc -c <"$KEY")" -eq 7 ] && pass "passphrase on stdin as is (no newline)" || fail_at "key bytes: $(wc -c <"$KEY")"
grep -q hunter2 "$LOG" && fail_at "passphrase in udisksctl argv" || pass "passphrase never in argv"
[ "$(sed -n 2p "$LOG")" = "mount --no-user-interaction -b /dev/mapper/luks-1" ] && pass "unlock mounts the cleartext device" \
  || fail_at "after unlock: $(cat "$LOG")"

: >"$LOG"
"$ROOT/asahi-usb-storage" lock /dev/sda1
[ "$(tr '\n' '|' <"$LOG")" = "unmount --no-user-interaction -b /dev/mapper/luks-1|lock --no-user-interaction -b /dev/sda1|" ] \
  && pass "lock: unmount, then lock" || fail_at "lock: $(cat "$LOG")"
: >"$LOG"
"$ROOT/asahi-usb-storage" eject /dev/sda >/dev/null
[ "$(tail -n 2 "$LOG" | tr '\n' '|')" = "lock --no-user-interaction -b /dev/sda1|power-off --no-user-interaction -b /dev/sda|" ] \
  && pass "eject locks LUKS before power-off" || fail_at "eject: $(cat "$LOG")"
: >"$LOG"; touch "$BUSY"
if err=$("$ROOT/asahi-usb-storage" eject /dev/sda 2>&1 >/dev/null); then fail_at "busy eject: exit 0"; else pass "busy eject exits 1"; fi
[ "$err" = "Still in use by zsh (ghostty), nvim: close it, then Eject again" ] && pass "busy eject names the blockers" || fail_at "busy: $err"
grep -q power-off "$LOG" && fail_at "power-off after a busy unmount" || pass "no power-off while busy"
rm -f "$BUSY"

if [ "$fail" -ne 0 ]; then
  echo "$fail failed"
  exit 1
fi
echo "all passed"
