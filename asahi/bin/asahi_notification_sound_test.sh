#!/usr/bin/env bash
# asahi-notification-sound with faked paplay / mpv: which sound plays, and when a Claude Code hook stays silent.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/run" "$tmp/state/asahi" "$tmp/sounds"
touch "$tmp/sounds/message.oga" "$tmp/sounds/window-attention.oga"
printf '#!/bin/sh\necho "paplay ${1##*/}" >>"%s/played"; exit "${PAPLAY_RC:-0}"\n' "$tmp" >"$tmp/bin/paplay"
printf '#!/bin/sh\nfor a; do :; done; echo "mpv ${a##*/}" >>"%s/played"\n' "$tmp" >"$tmp/bin/mpv"
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH" XDG_RUNTIME_DIR="$tmp/run" XDG_STATE_HOME="$tmp/state" ASAHI_SOUND_DIR="$tmp/sounds"
# play <args>: what was played in $got
play() { : >"$tmp/played"; "$ROOT/asahi-notification-sound" "$@"; rc=$?; got=$(tr '\n' ' ' <"$tmp/played"); }
fresh() { rm -f "$tmp/run/asahi-notification-sound"; }
dnd() { printf '{"dnd":%s,"dndUntil":%s}' "$1" "$2" >"$tmp/state/asahi/notifications.json"; }
want() { [ "$rc" = 0 ] && [ "$got" = "$1" ] && pass "$2" || fail_at "$2: rc $rc, played [$got]"; }

play; want "paplay message.oga " "no name: message"
play window-attention; want "paplay window-attention.oga " "a named sound, right after another"
PAPLAY_RC=1 play; want "paplay message.oga mpv message.oga " "paplay fails: mpv"
play no-such-sound; want "" "an unknown name: silent, no error"

fresh; play --hook window-attention; want "paplay window-attention.oga " "hook: plays (no notification state yet)"
fresh; (sleep 0.2; "$ROOT/asahi-notification-sound") & play --hook window-attention; wait
want "paplay message.oga " "hook: the toast for the same event rings alone"
touch -d '10 seconds ago' "$tmp/run/asahi-notification-sound"; play --hook; want "paplay message.oga " "hook: an older sound does not count"
fresh; dnd true 0; play --hook; want "" "hook: silent under Do Not Disturb"
play; want "paplay message.oga " "Do Not Disturb: the timer still rings"
fresh; dnd true 1000; play --hook; want "paplay message.oga " "hook: a Do Not Disturb that ran out is over"
[ "$fail" = 0 ] && echo "all passed"
exit "$fail"
