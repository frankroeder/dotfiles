#!/usr/bin/env bash
# Tests for asahi-projects: a scratch HOME with tiny repos (an older clean one, a newer changed one ahead of its
# upstream, a worktree's .git file) and repos it must skip (hidden folder, node_modules, four levels down). A fake git
# answers `log` / `status` from fixture files (no commits made).

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" FIX="$tmp/fix" PATH="$tmp/bin:$PATH"
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$FIX" "$tmp/bin"
cat >"$tmp/bin/git" <<'EOF'
#!/usr/bin/env bash
# git -C <repo> log|status …: the fixture of that repo's folder name; no fixture = not a repo (128).
f="$FIX/$(basename "$2").$3"
[ -f "$f" ] && cat "$f" || exit 128
EOF
chmod +x "$tmp/bin/git"
repo() {   # <dir> <last commit> <status lines>
  mkdir -p "$1/.git"
  echo "$2" >"$FIX/$(basename "$1").log"
  printf '%b' "$3" >"$FIX/$(basename "$1").status"
}
repo "$HOME/Documents/old" 1700000000 '# branch.oid 1\n# branch.head main\n# branch.upstream origin/main\n# branch.ab +0 -0\n'
repo "$HOME/code/new" 1800000000 '# branch.oid 2\n# branch.head feature\n# branch.ab +1 -0\n1 .M N... 100644 100644 100644 a b f\n? x\n'
mkdir -p "$HOME/code/wt" && echo "gitdir: $HOME/code/new/.git/worktrees/wt" >"$HOME/code/wt/.git"
echo 1750000000 >"$FIX/wt.log"
printf '# branch.head (detached)\n# branch.ab +0 -2\n' >"$FIX/wt.status"
repo "$HOME/.cache/plugin" 1900000000 '# branch.head main\n'
repo "$HOME/code/web/node_modules/pkg" 1900000000 '# branch.head main\n'
repo "$HOME/a/b/c/deep" 1900000000 '# branch.head main\n'

out=$("$ROOT/asahi-projects")
want=$(printf '1800000000\tfeature\t1\t1\t0\t%s\n1750000000\t(detached)\t0\t0\t2\t%s\n1700000000\tmain\t0\t0\t0\t%s' \
  "$HOME/code/new" "$HOME/code/wt" "$HOME/Documents/old")
[ "$out" = "$want" ] && pass "newest commit first; branch, changed, ahead / behind; hidden / node_modules / too deep skipped" \
  || fail_at "got: $out"
json=$("$ROOT/asahi-projects" --json | jq -c '.[0]')
want='{"path":"'"$HOME"'/code/new","name":"new","branch":"feature","dirty":true,"ahead":1,"behind":0,"last":1800000000}'
[ "$json" = "$want" ] && pass "--json fields" || fail_at "json: $json"
printf '# branch.head feature\n' >"$FIX/new.status"
[ "$("$ROOT/asahi-projects" | head -n1 | cut -f3)" = 1 ] && pass "within a minute: the cached list" || fail_at "cache"
touch -d '2 minutes ago' "$XDG_RUNTIME_DIR/asahi-projects.tsv"
[ "$("$ROOT/asahi-projects" | head -n1 | cut -f3)" = 0 ] && pass "older cache: rescanned" || fail_at "rescan"
# A backslash in a path stays as is (awk -v made "a\nb" a line break: --json failed, no repo listed at all).
repo "$HOME/code/a\nb" 1600000000 '# branch.head main\n'
touch -d '2 minutes ago' "$XDG_RUNTIME_DIR/asahi-projects.tsv"
[ "$("$ROOT/asahi-projects" --json | jq -r 'map(.path) | last')" = "$HOME/code/a\nb" ] && pass "a backslash in a path" \
  || fail_at "backslash: $("$ROOT/asahi-projects" --json 2>&1)"
rm -rf "${HOME:?}"/* "$XDG_RUNTIME_DIR/asahi-projects.tsv"
[ "$("$ROOT/asahi-projects" --json)" = "[]" ] && pass "no repos: []" || fail_at "empty"

[ "$fail" = 0 ] && echo "all passed"
exit "$fail"
