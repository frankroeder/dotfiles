#!/usr/bin/env bash
# Smart-click snap: smallest rect under the pointer, not the monitor. The shell's picker first (fake qs), slurp after.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CAP="$ROOT/asahi-capture-region"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat >"$tmp/hyprctl" <<'EOF'
#!/bin/sh
case "$*" in
  "monitors -j")
    printf '%s\n' '[{"focused":true,"x":0,"y":0,"width":2000,"height":1200,"scale":2,"transform":0,"activeWorkspace":{"id":1}}]'
    ;;
  "clients -j")
    printf '%s\n' '[{"workspace":{"id":1},"hidden":false,"at":[100,80],"size":[200,150]}]'
    ;;
  *) exit 1 ;;
esac
EOF

cat >"$tmp/slurp" <<'EOF'
#!/bin/sh
cat >/dev/null
: >"$SLURP_RAN"
printf '%s\n' "$SLURP_OUT"
EOF
# The real pkill would cancel a live slurp picker ("second invocation cancels").
printf '#!/bin/sh\nexit 1\n' >"$tmp/pkill"
# Fake shell picker (never the live one): QS_ANSWER unset = no shell (exit 1); else QS_REPLY (default "ok", then the
# answer into the FIFO). `region cancel` prints QS_CANCEL. Every call goes to QS_LOG.
cat >"$tmp/qs" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$QS_LOG"
case "$*" in *" region cancel "*) printf '%s\n' "${QS_CANCEL:-}"; exit 0 ;; esac
[ -n "${QS_ANSWER+x}" ] || exit 1
for a; do fifo=$a; done
printf '%s\n' "$*" >"$QS_ARGS"
[ "${QS_REPLY-ok}" != ok ] || printf '%s\n' "$QS_ANSWER" >"$fifo"
printf '%s\n' "${QS_REPLY-ok}"
EOF
chmod +x "$tmp/hyprctl" "$tmp/slurp" "$tmp/pkill" "$tmp/qs" "$CAP"
export QS_ARGS="$tmp/qs.args" QS_LOG="$tmp/qs.log" SLURP_RAN="$tmp/slurp.ran" XDG_RUNTIME_DIR="$tmp"

run() {
  PATH="$tmp:$PATH" SLURP_OUT="$1" "$CAP" smart
}

got=$(run "120,90 2x2")
[ "$got" = "100,80 200x150" ] && pass "click inside window snaps to window" || fail_at "window snap got=$got"

got=$(run "10,10 1x1")
[ "$got" = "0,0 1000x600" ] && pass "click on empty monitor snaps to monitor" || fail_at "monitor snap got=$got"

got=$(run "100,80 50x40")
[ "$got" = "100,80 50x40" ] && pass "real drag is kept" || fail_at "drag got=$got"

got=$(PATH="$tmp:$PATH" QS_ANSWER="5,6 70x80" SLURP_OUT="1,1 9x9" "$CAP" smart)
[ "$got" = "5,6 70x80" ] && pass "shell picker answers, slurp not asked" || fail_at "picker got=$got"
grep -q "region pick shot " "$QS_ARGS" && pass "bare call opens on the Shot chip" || fail_at "args $(cat "$QS_ARGS")"

rc=0
got=$(PATH="$tmp:$PATH" QS_ANSWER="" SLURP_OUT="1,1 9x9" "$CAP" region) || rc=$?
[ "$rc" = 1 ] && [ -z "$got" ] && pass "picker cancelled: exit 1, no slurp" || fail_at "cancel rc=$rc got=$got"

rm -f "$SLURP_RAN"
rc=0
got=$(PATH="$tmp:$PATH" QS_ANSWER="" QS_REPLY=cancelled SLURP_OUT="1,1 9x9" "$CAP" region) || rc=$?
[ "$rc" = 1 ] && [ -z "$got" ] && [ ! -e "$SLURP_RAN" ] && pass "the key again (picker says cancelled): exit 1, no slurp" ||
  fail_at "again rc=$rc got=$got slurp=$([ -e "$SLURP_RAN" ] && echo ran)"

: >"$QS_LOG"
got=$(PATH="$tmp:$PATH" QS_ANSWER="" QS_REPLY="" SLURP_OUT="100,80 50x40" "$CAP" region </dev/null)
[ "$got" = "100,80 50x40" ] && grep -q " region cancel $tmp/asahi-region\." "$QS_LOG" &&
  pass "no ok from the picker: its own pick cancelled, then slurp" || fail_at "no-ok got=$got log=$(cat "$QS_LOG")"

# A display shot (Super+F12) while a pick is up: the picker goes, no shot of it; without one it shoots as before.
: >"$tmp/asahi-region.test1"
rc=0
got=$(PATH="$tmp:$PATH" QS_CANCEL=cancelled "$CAP" fullscreen) || rc=$?
[ "$rc" = 1 ] && [ -z "$got" ] && pass "fullscreen while the picker is up cancels it" || fail_at "fullscreen over picker rc=$rc got=$got"
got=$(PATH="$tmp:$PATH" QS_CANCEL="" "$CAP" fullscreen)
[ "$got" = "0,0 1000x600" ] && pass "a stale pick FIFO without a picker still shoots" || fail_at "stale fifo got=$got"
rm -f "$tmp/asahi-region.test1"

# Like decode_region: the pick runs in a $(…) subshell of the capture.
for c in asahi-cmd-ocr asahi-cmd-qr asahi-cmd-screenshot; do
  printf '#!/bin/bash\nsel=$("%s" region || true)\necho "$sel"\n' "$CAP" >"$tmp/$c"
  chmod +x "$tmp/$c"
done
PATH="$tmp:$PATH" QS_ANSWER="1,2 3x4" "$tmp/asahi-cmd-ocr" >/dev/null
grep -q "region pick ocr " "$QS_ARGS" && pass "OCR caller opens on the OCR chip" || fail_at "args $(cat "$QS_ARGS")"
PATH="$tmp:$PATH" QS_ANSWER="1,2 3x4" "$tmp/asahi-cmd-qr" >/dev/null
grep -q "region pick qr " "$QS_ARGS" && pass "QR caller opens on the QR chip" || fail_at "args $(cat "$QS_ARGS")"
PATH="$tmp:$PATH" QS_ANSWER="1,2 3x4" "$tmp/asahi-cmd-screenshot" smart --clip >/dev/null
grep -q "region pick clip " "$QS_ARGS" && pass "screenshot --clip opens on the Clip chip" || fail_at "args $(cat "$QS_ARGS")"
PATH="$tmp:$PATH" QS_ANSWER="1,2 3x4" "$tmp/asahi-cmd-screenshot" smart >/dev/null
grep -q "region pick shot " "$QS_ARGS" && pass "plain screenshot opens on the Shot chip" || fail_at "args $(cat "$QS_ARGS")"

got=$(PATH="$tmp:$PATH" QS_ANSWER="9,9 9x9" ASAHI_SHOT_GEOMETRY="7,8 30x40" "$CAP" region)
[ "$got" = "7,8 30x40" ] && pass "ASAHI_SHOT_GEOMETRY passes through (the picker's Tab re-run)" || fail_at "env got=$got"

got=$(PATH="$tmp:$PATH" QS_ANSWER="9,9 9x9" "$CAP" fullscreen)
[ "$got" = "0,0 1000x600" ] && pass "fullscreen never opens the picker" || fail_at "fullscreen got=$got"
got=$(PATH="$tmp:$PATH" QS_ANSWER="9,9 9x9" SLURP_OUT="100,80 200x150" "$CAP" windows)
[ "$got" = "100,80 200x150" ] && pass "windows (Super+F10) stays slurp -r, no picker" || fail_at "windows got=$got"

if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "all ok"
