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
chmod +x "$tmp/bin/busctl"

# The gate runs as root from PAM: /usr/bin/busctl is fixed in it, so the test swaps the path in a copy.
gate() { sed "s|/usr/bin/busctl|$1|" "$ROOT/asahi-lid-closed" >"$tmp/gate"; }
grep -q '/usr/bin/busctl' "$ROOT/asahi-lid-closed" && pass "busctl by absolute path" || fail_at "busctl from PATH"
gate "$tmp/bin/busctl"
run() { FAKE_LID=$1 sh "$tmp/gate"; }

out=$(run "b true"); rc=$?
[ "$rc" = 0 ] && [ "$out" = closed ] && pass "shut lid exits 0" || fail_at "shut lid: rc=$rc out=$out"
out=$(run "b false"); rc=$?
[ "$rc" = 1 ] && [ "$out" = open ] && pass "open lid exits 1" || fail_at "open lid: rc=$rc out=$out"
gate "$tmp/missing"
out=$(run ""); rc=$?
[ "$rc" = 1 ] && [ "$out" = open ] && pass "no answer leaves Touch ID on" || fail_at "no busctl: rc=$rc out=$out"

[ "$fail" = 0 ] && echo "asahi_lid_closed_test.sh: all ok" || exit 1
