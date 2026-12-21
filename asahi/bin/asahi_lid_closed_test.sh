#!/usr/bin/env bash
# asahi-lid-closed against a fake busctl. Never reads the live lid.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
cat >"$tmp/bin/busctl" <<'EOF'
#!/bin/sh
printf '%s\n' "$FAKE_LID"
EOF
chmod +x "$tmp/bin/busctl" "$ROOT/asahi-lid-closed"

run() {
  FAKE_LID=$1 BUSCTL="$tmp/bin/busctl" "$ROOT/asahi-lid-closed"
}

out=$(run "b true"); rc=$?
[ "$rc" = 0 ] && [ "$out" = closed ] && pass "shut lid exits 0" || fail_at "shut lid: rc=$rc out=$out"
out=$(run "b false"); rc=$?
[ "$rc" = 1 ] && [ "$out" = open ] && pass "open lid exits 1" || fail_at "open lid: rc=$rc out=$out"
out=$(FAKE_LID= BUSCTL="$tmp/missing" "$ROOT/asahi-lid-closed"); rc=$?
[ "$rc" = 1 ] && [ "$out" = open ] && pass "no answer leaves Touch ID on" || fail_at "no busctl: rc=$rc out=$out"

[ "$fail" = 0 ] && echo "asahi_lid_closed_test.sh: all ok" || exit 1
