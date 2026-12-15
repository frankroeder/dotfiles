#!/usr/bin/env bash
# asahi-writing-tools capture against fake hyprctl / wl-paste / wl-copy: the real clipboard, history
# and windows are never touched. run goes to a fake curl (no API call): the request body and the SSE parsing.
set -euo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
fail=0
pass() { printf 'ok  %s\n' "$1"; }
fail_at() { printf 'FAIL %s\n' "$1"; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export FAKE="$tmp" XDG_RUNTIME_DIR="$tmp/run" PATH="$tmp/bin:$PATH"
unset ANTHROPIC_API_KEY ASAHI_WRITING_OLLAMA_URL ASAHI_WRITING_OLLAMA_MODEL OLLAMA_TOKEN ASAHI_WRITING_OLLAMA_CTX
mkdir -p "$tmp/bin" "$tmp/run"
# No interactive zsh reaches the real ~/.local.zsh: settings come only from this test.
printf '#!/bin/sh\n:\n' >"$tmp/bin/zsh"
# The clipboard before capture: a browser copy (text/html offered first) that must come back.
printf 'text/html\ntext/plain;charset=utf-8\n' >"$tmp/types"
printf 'OLD-CLIPBOARD' >"$tmp/clip"

cat >"$tmp/bin/wl-paste" <<'EOF'
#!/bin/sh
case "$*" in
  *--list-types*) cat "$FAKE/types" ;;
  *) cat "$FAKE/clip" ;;
esac
EOF
cat >"$tmp/bin/wl-copy" <<'EOF'
#!/bin/sh
echo "wl-copy $*" >>"$FAKE/calls"
case "$*" in *--clear*) : >"$FAKE/clip"; exit 0 ;; esac
cat >"$FAKE/clip"
EOF
# dispatch = the Ctrl+C sent to the window: the app copies its selection (with a trailing newline).
cat >"$tmp/bin/hyprctl" <<'EOF'
#!/bin/sh
case "$1" in
  activewindow) if [ -n "${FAKE_NOWIN:-}" ]; then echo '{}'; else echo '{"address":"0xabc","class":"org.mozilla.firefox"}'; fi ;;
  cursorpos) echo '{"x":10,"y":20}' ;;
  dispatch)
    flag=no; [ -e "$XDG_RUNTIME_DIR/asahi-cliphist/skip" ] && flag=yes
    echo "dispatch skip=$flag $*" >>"$FAKE/calls"
    printf 'line one\n' >"$FAKE/clip"
    ;;
esac
EOF
# jq logs an argv that holds the selection (argv is ps-visible: the text must come on stdin).
cat >"$tmp/bin/jq" <<EOF
#!/bin/sh
case "\$*" in *"line one"*|*SECRET-SEL-42*) echo "\$*" >>"\$FAKE/jq-argv-leak" ;; esac
exec $(command -v jq) "\$@"
EOF
chmod +x "$tmp/bin/"*

out="$("$ROOT/asahi-writing-tools" capture)"
[ "$(jq -c .text <<<"$out")" = '"line one\n"' ] \
  && pass "capture keeps the selection's trailing newline" || fail_at "capture text: $out"
grep -q 'dispatch skip=yes' "$tmp/calls" && pass "cliphist skip flag is set before the Ctrl+C" \
  || fail_at "skip flag missing at Ctrl+C: $(cat "$tmp/calls")"
tail -n 1 "$tmp/calls" | grep -qx 'wl-copy --sensitive --type text/plain;charset=utf-8' \
  && [ "$(cat "$tmp/clip")" = OLD-CLIPBOARD ] && pass "old clipboard restored as UTF-8 text, --sensitive" \
  || fail_at "restore: $(tail -n 1 "$tmp/calls") clip=$(cat "$tmp/clip")"

out="$(FAKE_NOWIN=1 "$ROOT/asahi-writing-tools" capture || true)"
jq -e '.text == "" and .address == ""' <<<"$out" >/dev/null 2>&1 \
  && pass "no focused window: capture still prints JSON" || fail_at "no window: '$out'"

# Fake curl: keeps the request body, argv and header files; answers with a short SSE stream.
cat >"$tmp/bin/curl" <<'EOF'
#!/bin/sh
data=""; prev=""; : >"$FAKE/headers"
echo "$*" >"$FAKE/argv"
for a in "$@"; do
  [ "$prev" = "--data-binary" ] && data="$a"
  case "$prev$a" in -H@*) cat "${a#@}" >>"$FAKE/headers" ;; esac
  prev="$a"
done
case "$data" in
  "@"*) cat "${data#@}" >"$FAKE/request" ;;
esac
printf 'event: content_block_delta\ndata: {"type":"content_block_delta","delta":{"type":"text_delta","text":"term: x"}}\n\n'
printf 'data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}\n'
EOF
chmod +x "$tmp/bin/curl"
out="$(ANTHROPIC_API_KEY=fake "$ROOT/asahi-writing-tools" run define "Fernweh")"
[ "$out" = '{"delta":"term: x"}'$'\n''{"stop":"end_turn"}' ] && pass "run streams {delta} / {stop} lines" || fail_at "run output: $out"
grep -q ' https://api.anthropic.com/v1/messages ' "$tmp/argv" && grep -qx 'x-api-key: fake' "$tmp/headers" \
  && jq -e '.model == "claude-haiku-5-5"' "$tmp/request" >/dev/null && pass "no Ollama URL: Anthropic, x-api-key" \
  || fail_at "anthropic: $(cat "$tmp/argv") | $(jq -c .model "$tmp/request")"
jq -e '(.system | startswith("You are a pocket dictionary")) and (.system | contains("never translate") | not)
  and .messages[0].content == "<text>\nFernweh\n</text>"' "$tmp/request" >/dev/null \
  && pass "define sends the Look Up prompt, not the edit rules" || fail_at "define request: $(cat "$tmp/request")"
ANTHROPIC_API_KEY=fake "$ROOT/asahi-writing-tools" run proofread "x" >/dev/null
jq -e '.system | startswith("You edit the text") and contains("Proofread:")' "$tmp/request" >/dev/null \
  && pass "proofread keeps the edit rules + its instruction" || fail_at "proofread request: $(cat "$tmp/request")"
ANTHROPIC_API_KEY=fake "$ROOT/asahi-writing-tools" run nope "x" >/dev/null 2>&1 && fail_at "unknown mode accepted" \
  || pass "unknown mode refused"
printf 'Fernweh\n\n' | ANTHROPIC_API_KEY=fake "$ROOT/asahi-writing-tools" run define >/dev/null
jq -e '.messages[0].content == "<text>\nFernweh\n\n\n</text>"' "$tmp/request" >/dev/null \
  && pass "stdin text works, trailing newlines kept" || fail_at "stdin request: $(cat "$tmp/request")"

ANTHROPIC_API_KEY=fake "$ROOT/asahi-writing-tools" run proofread "SECRET-SEL-42" >/dev/null
[ ! -e "$tmp/jq-argv-leak" ] && grep -q SECRET-SEL-42 "$tmp/request" \
  && pass "capture / run never put the selection on jq's argv" || fail_at "jq argv: $(cat "$tmp/jq-argv-leak" 2>&1)"

# Ollama backend: the same Messages request at its /v1/messages, Bearer token only in the header file.
export ASAHI_WRITING_OLLAMA_URL=http://ollama.test:11434/ ASAHI_WRITING_OLLAMA_MODEL=m1 OLLAMA_TOKEN=tok-secret
out="$("$ROOT/asahi-writing-tools" run define "Fernweh")"
[ "$out" = '{"delta":"term: x"}'$'\n''{"stop":"end_turn"}' ] && pass "ollama streams {delta} / {stop}" || fail_at "ollama output: $out"
grep -q ' http://ollama.test:11434/v1/messages ' "$tmp/argv" && grep -qx 'Authorization: Bearer tok-secret' "$tmp/headers" \
  && ! grep -q tok-secret "$tmp/argv" && ! grep -q x-api-key "$tmp/headers" \
  && pass "ollama: URL joined, Bearer token via header file only" \
  || fail_at "ollama argv/headers: $(cat "$tmp/argv") | $(cat "$tmp/headers")"
jq -e '.model == "m1" and .stream and (.system | startswith("You are a pocket dictionary"))
  and .messages[0].content == "<text>\nFernweh\n</text>"' "$tmp/request" >/dev/null \
  && pass "ollama request: its model, same body" || fail_at "ollama request: $(cat "$tmp/request")"
out="$(ASAHI_WRITING_OLLAMA_MODEL= "$ROOT/asahi-writing-tools" run proofread "x")"
jq -e '.error | test("ASAHI_WRITING_OLLAMA_MODEL")' <<<"$out" >/dev/null && pass "ollama: no default model, {error}" \
  || fail_at "ollama without model: $out"
# A long selection past a self-hosted server's context: an error, no request; ollama.com and a bigger CTX pass.
long=$(printf 'word %.0s' $(seq 2000))
rm -f "$tmp/request"
out="$("$ROOT/asahi-writing-tools" run proofread "$long")"
jq -e '.error | test("Ollama context")' <<<"$out" >/dev/null && [ ! -e "$tmp/request" ] \
  && pass "ollama: past the context, {error} and no request" || fail_at "ollama long: $out"
ASAHI_WRITING_OLLAMA_CTX=16384 "$ROOT/asahi-writing-tools" run proofread "$long" >/dev/null
[ -e "$tmp/request" ] && pass "ollama: a server with 16k context takes it" || fail_at "ollama 16k refused"
rm -f "$tmp/request"
ASAHI_WRITING_OLLAMA_URL=https://ollama.com "$ROOT/asahi-writing-tools" run proofread "$long" >/dev/null
[ -e "$tmp/request" ] && pass "ollama.com: no context guard" || fail_at "ollama.com refused"
unset ASAHI_WRITING_OLLAMA_URL ASAHI_WRITING_OLLAMA_MODEL OLLAMA_TOKEN

# Nothing in the env (qs/Hyprland): one interactive zsh answers on fd 3, chatter on stdout is dropped.
printf '#!/bin/sh\necho "zshrc chatter"\nprintf "\\nhttp://from-zsh:11434\\nzsh-model\\nzsh-tok\\n" >&3\n' >"$tmp/bin/zsh"
chmod +x "$tmp/bin/zsh"
out="$("$ROOT/asahi-writing-tools" run define "Fernweh")"
grep -q 'http://from-zsh:11434/v1/messages' "$tmp/argv" && grep -qx 'Authorization: Bearer zsh-tok' "$tmp/headers" \
  && jq -e '.model == "zsh-model"' "$tmp/request" >/dev/null && [ "$(tail -n 1 <<<"$out")" = '{"stop":"end_turn"}' ] \
  && pass "settings from an interactive zsh pick the Ollama backend" || fail_at "zsh settings: $(cat "$tmp/argv") | $out"
# The URL in the session env, model + token only in zsh: both read (the env value wins).
out="$(ASAHI_WRITING_OLLAMA_URL=http://from-env:11434 "$ROOT/asahi-writing-tools" run define "Fernweh")"
grep -q 'http://from-env:11434/v1/messages' "$tmp/argv" && jq -e '.model == "zsh-model"' "$tmp/request" >/dev/null \
  && pass "a setting in the env still reads the rest from zsh" || fail_at "env + zsh: $(cat "$tmp/argv") | $out"
printf '#!/bin/sh\n:\n' >"$tmp/bin/zsh"
out="$("$ROOT/asahi-writing-tools" run define "x")"
jq -e '.error | test("ANTHROPIC_API_KEY")' <<<"$out" >/dev/null && pass "no settings anywhere: {error}" || fail_at "no settings: $out"

if [ "$fail" -ne 0 ]; then
  echo "asahi_writing_tools_test.sh: FAILED"
  exit 1
fi
echo "asahi_writing_tools_test.sh: all ok"
