#!/usr/bin/env bash
# asahi-vpn-openconnect against fake nmcli / openconnect: a login hands the session to nmcli's passwd-file and keeps the
# username, a refused login exits 2 with the server's words, an unreachable gateway exits 1.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
cat >"$tmp/bin/nmcli" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "-g vpn.data connection show uuid u1") echo 'cookie-flags = 2, gateway = vpn.example.org, protocol = anyconnect, useragent = AnyConnect' ;;
  "-g vpn.user-name connection show uuid u1") cat "$FAKE_DIR/user" 2>/dev/null || true ;;
  "connection modify uuid u1 vpn.user-name "*) printf '%s' "${!#}" >"$FAKE_DIR/user" ;;
  "connection up uuid u1 passwd-file "*) cat "${!#}" >"$FAKE_DIR/secrets" ;;
  *) exit 1 ;;
esac
EOF
cat >"$tmp/bin/openconnect" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$FAKE_DIR/oc-args"
read -r pw
printf '%s' "$pw" >"$FAKE_DIR/oc-pass"
echo 'POST https://vpn.example.org/' >&2
case "$FAKE_OC" in
  ok)
    printf "COOKIE='webvpn=abc'\nHOST='10.0.0.1'\nCONNECT_URL='https://vpn.example.org/'\nFINGERPRINT='pin-sha256:xyz'\nRESOLVE='vpn.example.org:10.0.0.1'\n" ;;
  refused)
    printf 'Please enter your username and password:\nLogin failed.\nPlease enter your username and password:\nUser input required in non-interactive mode\nFailed to complete authentication\n' >&2
    exit 1 ;;
  down)
    echo 'Failed to connect to vpn.example.org:443: Network is unreachable' >&2
    exit 1 ;;
  twofactor)
    printf 'Please enter your username and password:\nPlease enter your one-time code:\n' >&2
    printf 'User input required in non-interactive mode\nFailed to complete authentication\n' >&2
    exit 1 ;;
esac
EOF
printf '#!/bin/sh\nprintf "%%s|" "$@" >>"$FAKE_DIR/card"\n' >"$tmp/bin/notify-send"
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH" FAKE_DIR="$tmp"

rc=0
printf 'pa ss\n' | FAKE_OC=ok "$ROOT/asahi-vpn-openconnect" u1 alice || rc=$?
[ "$rc" = 0 ] && pass "login exits 0" || fail_at "login exit $rc"
[ "$(cat "$tmp/oc-pass")" = "pa ss" ] && pass "password reaches openconnect on stdin" || fail_at "password: $(cat "$tmp/oc-pass")"
grep -q -- '--user=alice' "$tmp/oc-args" && grep -q -- '--useragent=AnyConnect' "$tmp/oc-args" \
  && grep -q -- '--protocol=anyconnect' "$tmp/oc-args" && grep -q 'vpn.example.org$' "$tmp/oc-args" \
  && pass "profile options passed on" || fail_at "args: $(cat "$tmp/oc-args")"
grep -q -- 'pa ss' "$tmp/oc-args" && fail_at "password in argv" || pass "password not in argv"
expected=$'vpn.secrets.cookie:webvpn=abc\nvpn.secrets.gateway:https://vpn.example.org/\nvpn.secrets.gwcert:pin-sha256:xyz\nvpn.secrets.resolve:vpn.example.org:10.0.0.1'
[ "$(cat "$tmp/secrets")" = "$expected" ] && pass "session secrets in passwd-file" || fail_at "secrets: $(cat "$tmp/secrets")"
[ "$(cat "$tmp/user")" = alice ] && pass "username kept in the profile" || fail_at "user-name not saved"

rm -f "$tmp/secrets"
rc=0
err=$(printf 'wrong\n' | FAKE_OC=refused "$ROOT/asahi-vpn-openconnect" u1 alice 2>&1) || rc=$?
[ "$rc" = 2 ] && pass "refused login exits 2" || fail_at "refused exit $rc"
[ "$err" = "Login failed." ] && pass "server's message, no chatter" || fail_at "refused message: $err"
[ -e "$tmp/card" ] && fail_at "a card while the pane reads" || pass "no card while the pane reads"
# The pane gone (its pipe closed, SIGPIPE ignored as in a systemd unit): the failure is a card, the exit code stays.
rc=0
FAKE_OC=refused python3 -c 'import os, subprocess, sys
r, w = os.pipe(); os.close(r)
sys.exit(subprocess.run(sys.argv[1:], input=b"wrong\n", stdout=w, stderr=w, restore_signals=False).returncode)' \
  "$ROOT/asahi-vpn-openconnect" u1 alice || rc=$?
[ "$rc" = 2 ] && [ "$(cat "$tmp/card" 2>/dev/null)" = "-a|Network|VPN failed|Login failed.|" ] \
  && pass "a failure after the pane went is a card" || fail_at "card: rc $rc, $(cat "$tmp/card" 2>/dev/null)"
[ -e "$tmp/secrets" ] && fail_at "nmcli ran after a refused login" || pass "no activation after a refused login"

rc=0
err=$(printf 'x\n' | FAKE_OC=down "$ROOT/asahi-vpn-openconnect" u1 alice 2>&1) || rc=$?
[ "$rc" = 1 ] && pass "unreachable gateway exits 1" || fail_at "down exit $rc"
case "$err" in *"Network is unreachable"*) pass "network error shown" ;; *) fail_at "down message: $err" ;; esac

rc=0
printf 'x\n' | FAKE_OC=twofactor "$ROOT/asahi-vpn-openconnect" u1 alice 2>/dev/null || rc=$?
[ "$rc" = 1 ] && pass "a second form (no refusal) exits 1, no re-ask" || fail_at "second form exit $rc"

exit "$fail"
