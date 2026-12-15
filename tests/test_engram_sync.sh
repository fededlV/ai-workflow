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
