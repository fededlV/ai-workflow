#!/usr/bin/env bash
# Spec 025 S25.1a, S25.1b, S25.1i, S25.4a: `ai-workflow memory save` end to end (mock engram, throwaway HOME).
set -euo pipefail
unset AI_WORKFLOW_ENGRAM ENGRAM_PROJECT

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLI="$REPO_ROOT/bin/ai-workflow"
PASS_COUNT=0
FAIL_COUNT=0
pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" ENGRAM_DATA_DIR="$TMP/engram"
mkdir -p "$HOME" "$ENGRAM_DATA_DIR" "$TMP/mock" "$TMP/caller" "$TMP/target"

cat > "$TMP/mock/engram" << 'MOCK'
#!/usr/bin/env bash
[ "${MOCK_MODE:-}" = "fail" ] && exit 3
printf '%s\0' "$@" "cwd=$PWD" > "$MOCK_ARGS"
MOCK
chmod +x "$TMP/mock/engram"
export MOCK_ARGS="$TMP/args"
export PATH="$TMP/mock:$PATH"

run() { # run <args...> ; stdin passed through, run from a cwd outside the repository
    RC=0
    OUT="$(cd "$TMP/caller" && "$CLI" "$@" 2>"$TMP/err")" || RC=$?
    ERR="$(cat "$TMP/err")"
}
args() { tr '\0' '\n' < "$MOCK_ARGS" 2>/dev/null; }
check() { if "${@:2}"; then pass "$1"; else fail "$1 (rc=$RC out='$OUT' err='$ERR' args='$(args)')"; fi; }

rm -f "$MOCK_ARGS"
run memory save --topic arch/x --title X --type architecture < <(printf 'What: x\n')
want="$(printf '%s\n' save X "What: x" --type architecture --topic arch/x "cwd=$TMP/caller")"
check "S25.1a: memory save works from a cwd outside the repository" \
    test "$RC:$OUT:$(args)" = "0:SAVED topic=arch/x type=architecture:$want"

rm -f "$MOCK_ARGS"
run memory save --topic arch/x --title X --project p1 --cwd "$TMP/target" <<< "body"
want="$(printf '%s\n' save X body --type decision --project p1 --topic arch/x "cwd=$TMP/target")"
check "S25.1b: --project and --cwd reach engram" test "$RC:$(args)" = "0:$want"

rm -f "$MOCK_ARGS"
run memory save --topic a --title t --type bogus <<< "body"
check "S25.1: invalid input exit code 2 passes through the dispatcher" test "$RC:${ERR%%:*}" = "2:ERROR"
MOCK_MODE=fail run memory save --topic a --title t <<< "body"
check "S25.1: engram failure exit code 4 passes through the dispatcher" test "$RC" -eq 4
AI_WORKFLOW_ENGRAM=off run memory save --topic a --title t <<< "body"
check "S25.1: disabled exit code 5 passes through the dispatcher" test "$RC" -eq 5

run help
check "S25.1i: help lists memory save" grep -Fq "memory save" <<< "$OUT"
run memory
check "S25.1i: 'memory' without a subcommand exits 1 with usage on stderr" test "$RC:$(grep -c 'usage' <<< "$ERR")" = "1:1"
run memory bogus
check "S25.1i: an unknown memory subcommand exits 1 with usage on stderr" test "$RC:$(grep -c 'usage' <<< "$ERR")" = "1:1"

RULE="$REPO_ROOT/rules/claude-workflow-block.md"
check "S25.4a: the Claude rule block names the memory adapter on exactly one line" \
    test "$(grep -c 'ai-workflow memory save' "$RULE")" -eq 1

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
