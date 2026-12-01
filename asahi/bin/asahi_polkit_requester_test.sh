#!/usr/bin/env bash
# Tests for asahi-polkit-requester: throwaway processes named pkexec (a copy of sleep) and claude (a sh script), started
# from a subshell that exits, so their parent is not this test (which may itself run under Claude Code).

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'for p in $(cat "$tmp/pids" 2>/dev/null); do pkill -P "$p" || true; kill "$p" 2>/dev/null || true; done; rm -rf "$tmp"' EXIT
cp "$(command -v sleep)" "$tmp/pkexec"
printf '#!/bin/sh\n"%s/pkexec" 10\n' "$tmp" >"$tmp/claude"
chmod +x "$tmp/claude"
start() { ( env -u CLAUDECODE "$@" & echo $! >>"$tmp/pids" ); sleep 0.3; }
stop() { for p in $(cat "$tmp/pids"); do pkill -P "$p" || true; kill "$p" 2>/dev/null || true; done; : >"$tmp/pids"; }

start "$tmp/pkexec" 10
[ -z "$("$ROOT/asahi-polkit-requester")" ] && pass "your own pkexec: nothing" || fail_at "plain pkexec named claude"
stop; start "$tmp/claude"
[ "$("$ROOT/asahi-polkit-requester")" = claude ] && pass "pkexec under a claude process: claude" || fail_at "claude ancestor missed"
stop; start env CLAUDECODE=1 sh -c '"$1" 10; true' sh "$tmp/pkexec"
[ "$("$ROOT/asahi-polkit-requester")" = claude ] && pass "CLAUDECODE=1 in its parent: claude" || fail_at "CLAUDECODE missed"
stop

[ "$fail" = 0 ] && echo "all passed"
exit "$fail"
