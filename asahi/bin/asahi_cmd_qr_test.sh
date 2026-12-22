#!/usr/bin/env bash
# asahi-cmd-qr / asahi-cmd-ocr with faked grim, zbarimg, tesseract, wl-copy, notify-send: what is copied, when a link gets
# its button, which languages are read.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
printf '#!/bin/sh\necho png\n' >"$tmp/bin/grim"
printf '#!/bin/sh\ncat >/dev/null; printf "%%s\\n" "$QR"\n' >"$tmp/bin/zbarimg"
printf '#!/bin/sh\necho "$*" >"%s/clip.args"; cat >"%s/clip"\n' "$tmp" "$tmp" >"$tmp/bin/wl-copy"
printf '#!/bin/sh\necho "$*" >>"%s/notify"; case "$*" in *open=*) echo "$ANSWER" ;; esac\n' "$tmp" >"$tmp/bin/notify-send"
printf '#!/bin/sh\nshift; echo "$*" >"%s/opened"\n' "$tmp" >"$tmp/bin/uwsm-app"
printf '#!/bin/sh\n[ "$1" = --list-langs ] && { printf "List:\\n%%b" "$LANGS"; exit 0; }\ncat >/dev/null; echo "$*" >"%s/tess"; echo text\n' "$tmp" >"$tmp/bin/tesseract"
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH" ASAHI_SHOT_GEOMETRY="0,0 10x10" ANSWER="" QR="" LANGS=""

# qr <payload> <answer on the card>: the card's text in $card, the opened link in $opened
qr() {
  rm -f "$tmp/notify" "$tmp/opened" "$tmp/clip"
  QR="$1" ANSWER="$2" "$ROOT/asahi-cmd-qr" >/dev/null 2>&1
  for _ in $(seq 40); do
    [ -s "$tmp/notify" ] && { [ "$2" != open ] || [ -s "$tmp/opened" ]; } && break
    sleep 0.05
  done
  card=$(cat "$tmp/notify" 2>/dev/null); opened=$(cat "$tmp/opened" 2>/dev/null)
}
qr "https://example.org/join?t=SECRET" open
if [ "$opened" = "xdg-open https://example.org/join?t=SECRET" ] && [[ $card == *"Open link"*example.org && $card != *SECRET* ]] \
  && [ "$(cat "$tmp/clip")" = "https://example.org/join?t=SECRET" ] && grep -q -- --sensitive "$tmp/clip.args"; then
  pass "a web link: Open button, the card names only the host, copied as sensitive"
else fail_at "link: opened [$opened] card [$card]"; fi
qr "https://example.org/" ""
[ -z "$opened" ] && pass "card closed: nothing opens" || fail_at "closed: opened [$opened]"
for p in "otpauth://totp/x?secret=ABC" "WIFI:T:WPA;S:net;P:SECRET;;" "https://bank.com@evil.example/" 'https://evil.example\.bank.com/' \
  "javascript:alert(1)" $'https://a.example/\nhttps://b.example/'; do
  qr "$p" ""
  [[ $card != *open=* && $card == *"QR code copied to clipboard"* ]] && pass "no button: ${p%%$'\n'*}" || fail_at "button for [$p]: [$card]"
done

LANGS="eng\nosd\n" "$ROOT/asahi-cmd-ocr" >/dev/null 2>&1; a=$(cat "$tmp/tess")
LANGS="deu\neng\n" "$ROOT/asahi-cmd-ocr" >/dev/null 2>&1; b=$(cat "$tmp/tess")
[[ $a == *" -l eng --dpi"* && $b == *" -l eng+deu --dpi"* ]] && pass "OCR reads German too once its data is installed" || fail_at "ocr langs [$a] [$b]"
[ "$fail" = 0 ] && echo "all passed"
exit "$fail"
