#!/usr/bin/env bash
# asahi-transcode with a fake ffmpeg: the copy lands beside the original; a failed run says so, leaves no half file and
# keeps an older copy.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/a dir"
cat >"$tmp/bin/ffmpeg" <<'EOF'
#!/bin/bash
echo half >"${@: -1}"
if [ -n "${FFMPEG_FAIL:-}" ]; then echo "first line" >&2; echo "No space left on device" >&2; exit 1; fi
echo whole >"${@: -1}"
EOF
printf '#!/bin/sh\necho "$*" >>"%s/notify"\n' "$tmp" >"$tmp/bin/notify-send"
printf '#!/bin/sh\ncat >"%s/clip"\n' "$tmp" >"$tmp/bin/wl-copy"
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH"
in="$tmp/a dir/rec.one.mp4"
echo video >"$in"

out=$("$ROOT/asahi-transcode" "$in" gif)
if [ "$out" = "$tmp/a dir/rec.one.gif" ] && [ "$(cat "$out")" = whole ] && [ "$(cat "$tmp/clip")" = "$out" ]; then
  pass "gif beside the original, path copied"
else fail_at "gif: out [$out] clip [$(cat "$tmp/clip")]"; fi
out=$("$ROOT/asahi-transcode" "$in" 1080p)
[ "$out" = "$tmp/a dir/rec.one-1080p.mp4" ] && [ "$(cat "$out")" = whole ] && pass "1080p copy" || fail_at "1080p: [$out]"

: >"$tmp/notify"; rc=0
FFMPEG_FAIL=1 "$ROOT/asahi-transcode" "$in" gif >/dev/null 2>&1 || rc=$?
if [ "$rc" = 1 ] && grep -q "Conversion failed No space left on device" "$tmp/notify" && [ "$(cat "$tmp/a dir/rec.one.gif")" = whole ] \
  && [ "$(ls -A "$tmp/a dir" | wc -l)" = 3 ]; then
  pass "a failed run: a card with ffmpeg's last line, the older copy kept, nothing left over"
else fail_at "failure: rc=$rc notify [$(cat "$tmp/notify")] files [$(ls -A "$tmp/a dir")]"; fi
[ "$fail" = 0 ] && echo "all passed"
exit "$fail"
