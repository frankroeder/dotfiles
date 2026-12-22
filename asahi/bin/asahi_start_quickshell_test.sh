#!/usr/bin/env bash
# asahi-start-quickshell keep against a fake qs (it exits with the crash status; no real signal, no core). Never the live shell.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
check() { if [ "$2" = "$3" ]; then printf 'ok  %s\n' "$1"; else printf 'FAIL %s (got %s, want %s)\n' "$1" "$2" "$3"; fail=1; fi; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/run" "$tmp/state/quickshell"
# Each run takes the next status from $tmp/plan and counts itself.
cat >"$tmp/bin/qs" <<EOF
#!/bin/sh
echo run >>"$tmp/runs"
rc=\$(head -n 1 "$tmp/plan"); sed -i 1d "$tmp/plan"
exit "\${rc:-0}"
EOF
printf '#!/bin/sh\necho "$*" >>"%s/notify"\n' "$tmp" >"$tmp/bin/hyprctl"
printf '#!/bin/sh\n' >"$tmp/bin/sleep"
chmod +x "$tmp/bin/"*
python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$tmp/run/wayland-9"

keep() {   # <statuses…> → number of runs
  printf '%s\n' "$@" >"$tmp/plan"
  : >"$tmp/runs"; : >"$tmp/notify"
  PATH="$tmp/bin:$PATH" XDG_RUNTIME_DIR="$tmp/run" WAYLAND_DISPLAY="${DISPLAY_NAME:-wayland-9}" XDG_STATE_HOME="$tmp/state" \
    timeout 20 "$ROOT/asahi-start-quickshell" keep remix
  wc -l <"$tmp/runs"
}
check "a crash starts it again, an exit ends it" "$(keep 139 0)" 2
check "an abort counts as a crash" "$(keep 134 0)" 2
check "a kill (restart script) is no crash" "$(keep 143)" 1
check "SIGKILL is no crash" "$(keep 137)" 1
check "a failed start is no crash" "$(keep 255)" 1
check "the third crash in a minute gives up" "$(keep 139 139 139 139)" 3
check "giving up says so" "$(grep -c 'keeps crashing' "$tmp/notify")" 1
check "no display left: no restart" "$(DISPLAY_NAME=wayland-gone keep 139 0)" 1

# Every IPC call says --any-display: an instance is found by QT_QPA_PLATFORM + display otherwise. A shell started from a
# terminal then answered no Hyprland bind (panels, volume card), and scripts from a terminal or a unit never found it.
bare=$(cd "$ROOT/.." && grep -rnE -- '-c (remix|screensaver) ipc [^-]' bin hypr quickshell Thunar | grep -v '_test\.')
check "every qs ipc call uses --any-display" "$bare" ""

[ "$fail" = 0 ] && echo "asahi_start_quickshell_test.sh: all ok" || exit 1
