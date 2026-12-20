#!/usr/bin/env bash
# Spec 021 S21.8: deterministic, fail-open Engram saves (isolated ENGRAM_DATA_DIR, never the real store).
set -euo pipefail
unset AI_WORKFLOW_ENGRAM ENGRAM_PROJECT

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SYNC="$REPO_ROOT/bin/lib/engram_sync.py"
PASS_COUNT=0
FAIL_COUNT=0
pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" ENGRAM_DATA_DIR="$TMP/engram"
mkdir -p "$HOME" "$ENGRAM_DATA_DIR" "$TMP/mock" "$TMP/one" "$TMP/two"

cat > "$TMP/mock/engram" << 'MOCK'
#!/usr/bin/env bash
[ "${MOCK_MODE:-}" = "fail" ] && exit 3
[ "${MOCK_MODE:-}" = "hang" ] && sleep 30
printf '%s\0' "$@" "cwd=$PWD" > "$MOCK_ARGS"
MOCK
chmod +x "$TMP/mock/engram"
export MOCK_ARGS="$TMP/args"
PATH_MOCK="$TMP/mock:$PATH"

run() { # run <cwd> <topic> <title> ; content on stdin
    RC=0
    ERR="$(PATH="$PATH_MOCK" python3 -B "$SYNC" --cwd "$1" --topic "$2" --title "$3" 2>&1 >/dev/null)" || RC=$?
}

rm -f "$MOCK_ARGS"
run "$TMP/one" sdlc/demo/audit "demo: audit PASS" < <(printf '**What**: $(touch %s/pwned) `id`' "$TMP")
want="$(printf '%s\n' save "demo: audit PASS" "**What**: \$(touch $TMP/pwned) \`id\`" --type decision --topic sdlc/demo/audit "cwd=$TMP/one")"
if [ "$RC" -eq 0 ] && [ -z "$ERR" ] && [ "$(tr '\0' '\n' < "$MOCK_ARGS")" = "$want" ] && [ ! -e "$TMP/pwned" ]; then
    pass "S21.8: saves from the repository directory with a stable topic and no shell interpretation"
else
    fail "S21.8: unexpected save (rc=$RC err='$ERR' args='$(tr '\0' '\n' < "$MOCK_ARGS" 2>/dev/null)')"
fi

run "$TMP/one" sdlc/demo/audit "long" < <(python3 -c 'print("x" * 9000)')
len="$(python3 -c 'import sys; print(len(open(sys.argv[1]).read().split("\0")[2]))' "$MOCK_ARGS")"
[ "$len" -eq 8000 ] && pass "S21.8: content is capped at 8000 characters" || fail "S21.8: content length is $len"

skip_ok=1
expect_skip() { # expect_skip <label>
    if [ "$RC" -ne 0 ] || [ -e "$MOCK_ARGS" ] || [ "$(grep -c 'WARN: ENGRAM_SYNC_SKIPPED' <<< "$ERR")" -ne 1 ]; then
        fail "S21.8: $1 should skip with one warning (rc=$RC err='$ERR')"
        skip_ok=0
    fi
}
for mode in fail; do
    rm -f "$MOCK_ARGS"
    export MOCK_MODE=$mode
    run "$TMP/one" sdlc/demo/audit t <<< body
    expect_skip "$mode"
done
export MOCK_MODE=hang
rm -f "$MOCK_ARGS"
start=$SECONDS
run "$TMP/one" sdlc/demo/audit t <<< body
expect_skip "hang"
[ $((SECONDS - start)) -le 7 ] || { fail "S21.8: hang was not cut at 5 seconds"; skip_ok=0; }
unset MOCK_MODE
secret="AKIA$(printf 'A%.0s' {1..16})"
run "$TMP/one" sdlc/demo/audit t <<< "key $secret"
expect_skip "secret"
grep -Fq "$secret" <<< "$ERR" && { fail "S21.8: secret value leaked in the warning"; skip_ok=0; }
RC=0
ERR="$(PATH="/usr/bin:/bin" python3 -B "$SYNC" --cwd "$TMP/one" --topic sdlc/demo/audit --title t 2>&1 >/dev/null <<< body)" || RC=$?
expect_skip "missing engram"
[ "$skip_ok" -eq 1 ] && pass "S21.8: failure, timeout, secret and missing binary all warn and exit 0"

export AI_WORKFLOW_ENGRAM=off
run "$TMP/one" sdlc/demo/audit t <<< body
unset AI_WORKFLOW_ENGRAM
if [ "$RC" -eq 0 ] && [ -z "$ERR" ] && [ ! -e "$MOCK_ARGS" ]; then
    pass "S21.8: AI_WORKFLOW_ENGRAM=off disables saves silently"
else
    fail "S21.8: off switch failed (rc=$RC err='$ERR')"
fi

# --- Spec 025 S25.1 / S25.2: strict `memory-save` entry point ---
mkdir -p "$TMP/badmock"
printf '#!/nonexistent/interp\n' > "$TMP/badmock/engram"
chmod +x "$TMP/badmock/engram"
ms() { # ms <args...> ; content on stdin, run from $TMP/one
    RC=0
    OUT="$(cd "$TMP/one" && PATH="${MS_PATH:-$PATH_MOCK}" python3 -B "$SYNC" memory-save "$@" 2>"$TMP/ms_err")" || RC=$?
    ERR="$(cat "$TMP/ms_err")"
}
args() { tr '\0' '\n' < "$MOCK_ARGS" 2>/dev/null; }
one_line() { [ -n "$ERR" ] && [ "$(printf '%s\n' "$ERR" | wc -l)" -eq 1 ]; }
rejected() { # rejected <rc> <stderr prefix>
    [ "$RC" -eq "$1" ] && [ -z "$OUT" ] && one_line && [[ "$ERR" == "$2"* ]] && [ ! -e "$MOCK_ARGS" ]
}
case_ok() { if "${@:2}"; then pass "$1"; else fail "$1 (rc=$RC out='$OUT' err='$ERR' args='$(args)')"; fi; }

rm -f "$MOCK_ARGS"
ms --topic arch/x --title X --type architecture < <(printf 'What: x\n')
want="$(printf '%s\n' save X "What: x" --type architecture --topic arch/x "cwd=$TMP/one")"
case_ok "S25.1a: saves, prints SAVED and passes exact argv from the caller cwd" \
    test "$RC:$OUT:$ERR:$(args)" = "0:SAVED topic=arch/x type=architecture::$want"

rm -f "$MOCK_ARGS"
ms --topic arch/x --title=X --project p1 --cwd "$TMP/two" <<< "body"
want="$(printf '%s\n' save X body --type decision --project p1 --topic arch/x "cwd=$TMP/two")"
case_ok "S25.1b/S25.1c: --project, --cwd, --opt=value and the decision default" test "$RC:$(args)" = "0:$want"

rm -f "$MOCK_ARGS"
ms --topic arch/x --title -T < <(printf -- '- What: x')
want="$(printf '%s\n' save " -T" " - What: x" --type decision --topic arch/x "cwd=$TMP/one")"
case_ok "S25.1h: dash-leading title and content get one leading space" test "$RC:$(args)" = "0:$want"
rm -f "$MOCK_ARGS"
ms --topic arch/x --title=-T <<< "body"
case_ok "S25.1h: --title=-T works too" test "$RC:$(args | sed -n 2p)" = "0: -T"
rm -f "$MOCK_ARGS"
ms --topic arch/x --title -h <<< "body"
case_ok "S25.1: -h in value position is a title, not help" test "$RC:$(args | sed -n 2p)" = "0: -h"

rm -f "$MOCK_ARGS"
ms -h <<< "body"
case_ok "S25.1: -h prints usage to stdout and exits 0" test "$RC:${OUT%% *}:$([ -e "$MOCK_ARGS" ] && echo called)" = "0:usage::"

long="$(python3 -c 'print("y" * 8000)')"
rm -f "$MOCK_ARGS"
ms --topic arch/x --title t <<< "$long"
len="$(python3 -c 'import sys; print(len(open(sys.argv[1]).read().split("\0")[2]))' "$MOCK_ARGS" 2>/dev/null || echo none)"
case_ok "S25.1d: trailing newlines are stripped before the 8000-character limit" test "$RC:$len" = "0:8000"

bad_ok=1
bad() { # bad <label> <args...> ; stdin from $BAD_IN
    rm -f "$MOCK_ARGS"
    ms "${@:2}" < <(printf '%b' "${BAD_IN-body}")
    if ! rejected 2 "ERROR:"; then bad_ok=0; echo "not rejected: $1 (rc=$RC out='$OUT' err='$ERR')" >&2; fi
}
bad "missing topic" --title t
bad "missing title" --topic a
bad "blank title" --topic a --title "   "
bad "invalid topic" --topic "Bad Topic" --title t
bad "topic with trailing newline" --topic $'a\n' --title t
bad "invalid type" --topic a --title t --type bogus
bad "empty project" --topic a --title t --project ""
bad "dash project" --topic a --title t --project -x
bad "empty cwd" --topic a --title t --cwd ""
bad "missing cwd" --topic a --title t --cwd "$TMP/nonexistent"
bad "unknown flag" --topic a --title t --bogus x
bad "abbreviated flag" --top a --title t
bad "positional" --topic a --title t extra
bad "repeated option" --topic a --topic b --title t
bad "option without value" --topic a --title
BAD_IN='  \n' bad "blank content" --topic a --title t
BAD_IN="$(python3 -c 'print("z" * 8001)')" bad "oversized content" --topic a --title t
BAD_IN='a\0b' bad "NUL in content" --topic a --title t
case_ok "S25.1c/S25.1d: invalid input exits 2 with one ERROR line and never calls engram" test "$bad_ok" -eq 1
rm -f "$MOCK_ARGS"; ms --topic a --title t --type bogus <<< body
case_ok "S25.1c: unknown type names --type" grep -Fq "ERROR: invalid --type" <<< "$ERR"
rm -f "$MOCK_ARGS"; ms --topic a --title t $'--bad\nAKIAZZZZZZZZZZZZZZZZ' <<< body
case_ok "S25.1d: an unknown option with a newline gives one line and echoes nothing of it" \
    test "$(rejected 2 'ERROR:' && echo ok):$(grep -c 'AKIA' <<< "$ERR")" = "ok:0"
rm -f "$MOCK_ARGS"; start=$SECONDS
RC=0; OUT="$(cd "$TMP/one" && PATH="$PATH_MOCK" timeout 10 python3 -B "$SYNC" memory-save --topic a < /dev/zero 2>"$TMP/ms_err")" || RC=$?
ERR="$(cat "$TMP/ms_err")"
case_ok "S25.1d: arguments are checked before stdin is read" test "$(rejected 2 'ERROR:' && echo ok):$(( SECONDS - start <= 3 ))" = "ok:1"
rm -f "$MOCK_ARGS"; ms --topic a --title t < <(printf '\xff\xfe bad')
case_ok "S25.1d: content that is not UTF-8 exits 2" rejected 2 "ERROR:"

secret="AKIA$(printf 'A%.0s' {1..16})"
rm -f "$MOCK_ARGS"; ms --topic a --title t <<< "key $secret"
case_ok "S25.1e: secret in content is refused with exit 3 and no leak" \
    test "$(rejected 3 'REFUSED: secret pattern detected (redacted)' && echo ok):$ERR" = "ok:REFUSED: secret pattern detected (redacted)"
rm -f "$MOCK_ARGS"; ms --topic a --title t --project "$secret" <<< "body"
case_ok "S25.1e: secret in project is refused" rejected 3 "REFUSED:"
rm -f "$MOCK_ARGS"; ms --topic a --title "key $secret" <<< "body"
case_ok "S25.1e: secret in title is refused" rejected 3 "REFUSED:"
lower_secret="sk-$(printf 'a%.0s' {1..24})"
rm -f "$MOCK_ARGS"; ms --topic "$lower_secret" --title t <<< "body"
case_ok "S25.1e: secret in a valid-looking topic is refused" rejected 3 "REFUSED:"

rm -f "$MOCK_ARGS"; MOCK_MODE=fail ms --topic a --title t <<< body
case_ok "S25.1f: engram exit code is reported as exit 4" test "$RC:$OUT:$ERR" = "4::ERROR: engram save failed: exit 3"
rm -f "$MOCK_ARGS"; start=$SECONDS; MOCK_MODE=hang ms --topic a --title t <<< body
case_ok "S25.1f: a hang is cut at the budget and reported as timeout" \
    test "$RC:$OUT:$ERR:$(( SECONDS - start <= 7 ))" = "4::ERROR: engram save failed: timeout:1"
MS_PATH="$TMP/badmock:/usr/bin:/bin" ms --topic a --title t <<< body
case_ok "S25.1f: an OSError at spawn is reported by class name" test "$RC:$OUT:$ERR" = "4::ERROR: engram save failed: FileNotFoundError"
MS_PATH="/usr/bin:/bin" ms --topic a --title t <<< body
case_ok "S25.1f: a missing engram is reported as not installed" test "$RC:$OUT:$ERR" = "4::ERROR: engram save failed: not installed"

rm -f "$MOCK_ARGS"; AI_WORKFLOW_ENGRAM=off ms --topic a --title t <<< "key $secret"
case_ok "S25.1g: AI_WORKFLOW_ENGRAM=off exits 5 before the secret scan" rejected 5 "SKIPPED: AI_WORKFLOW_ENGRAM=off"
rm -f "$MOCK_ARGS"; AI_WORKFLOW_ENGRAM=off ms --topic a <<< body
case_ok "S25.1: argument errors come before the off switch" rejected 2 "ERROR:"

rm -f "$MOCK_ARGS"
run "$TMP/one" sdlc/demo/audit t <<< "- bullet"
case_ok "S25.2a: closure saves also protect dash-leading content" test "$RC:$(args | sed -n 3p)" = "0: - bullet"
RC=0
ERR="$(PATH="$TMP/badmock:/usr/bin:/bin" python3 -B "$SYNC" --cwd "$TMP/one" --topic sdlc/demo/audit --title t 2>&1 >/dev/null <<< body)" || RC=$?
case_ok "S25.2a: closure saves stay fail-open on OSError" test "$RC:$(grep -c 'WARN: ENGRAM_SYNC_SKIPPED' <<< "$ERR")" = "0:1"

REAL="$(command -v engram || true)"
if [ -n "$REAL" ]; then
    for r in one two; do
        git init -q "$TMP/$r"
        git -C "$TMP/$r" remote add origin "https://example.com/acme/sync-$r.git"
    done
    for body in first second; do
        python3 -B "$SYNC" --cwd "$TMP/one" --topic sdlc/demo/audit --title "demo" <<< "upsertprobe $body"
    done
    python3 -B "$SYNC" --cwd "$TMP/two" --topic sdlc/demo/audit --title "demo" <<< "upsertprobe other"
    one="$(engram search upsertprobe --project sync-one 2>&1)"
    two="$(engram search upsertprobe --project sync-two 2>&1)"
    if grep -Fq "Found 1 " <<< "$one" && grep -Fq "upsertprobe second" <<< "$one" \
        && grep -Fq "Found 1 " <<< "$two" && grep -Fq "upsertprobe other" <<< "$two"; then
        pass "S21.8: real engram keeps one observation per topic and separates projects with the same slug"
    else
        fail "S21.8: real engram upsert failed (one='$one' two='$two')"
    fi
else
    echo "SKIP: engram is not installed; real upsert check not run"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
