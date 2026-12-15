#!/usr/bin/env bash
# Spec 021 S21.3–S21.6: review runner, receipts, diff construction and secret gate (mock Gemini only).
set -euo pipefail
export AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off PYTHONDONTWRITEBYTECODE=1
unset AI_WORKFLOW_SPECS_DIR AI_WORKFLOW_PROMPTS_DIR AI_WORKFLOW_ROOT

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AI_WF="$REPO_ROOT/bin/ai-workflow"
PASS_COUNT=0
FAIL_COUNT=0
pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }
check() { # check <description> <command...>
    local label="$1"; shift
    if "$@"; then pass "$label"; else fail "$label (rc=${RC:-} out='${OUT:-}' err='${ERR:-}')"; fi
}

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"
git config --global user.email t@example.com
git config --global user.name T
git config --global init.defaultBranch main

R="$TMP/repo"
git init -q "$R"
cd "$R"
printf 'base\n' > app.txt
printf 'ignored/\n' > .gitignore
git add -A && git commit -qm init
"$AI_WF" new-spec demo >/dev/null
SPEC="$R/specs/demo/spec.md"
HANDOFF="$R/specs/demo/handoff.md"
STATE="$R/.git/ai-workflow/reviews/demo"

run() { # run <review args...>
    RC=0
    OUT="$("$AI_WF" review "$@" 2>"$TMP/err")" || RC=$?
    ERR="$(cat "$TMP/err")"
}
set_field() { # set_field <file> <name> <value>
    sed -i "s#^- \*\*$2:\*\*.*#- **$2:** \`$3\`#" "$1"
}

# --- S21.6: status and receipts ---
run status demo
check "S21.6: status reports missing receipts" test "$RC:$OUT" = "0:challenge: missing verdict=- round=- failed_rounds=0
audit: missing verdict=- round=- failed_rounds=0"
bad_ok=1
for slug in nope ../demo Demo -x ""; do
    run status -- "$slug"
    [ "$RC" -eq 2 ] || { bad_ok=0; echo "slug '$slug' rc=$RC" >&2; }
done
check "S21.6: unknown and unsafe slugs exit 2" test "$bad_ok" -eq 1

hash_of() {
    python3 -B - "$REPO_ROOT" "$1" << 'PY'
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1] + "/bin/lib")
import review_runner as rr
print(rr.content_hash(rr.Spec.load(rr.Repo.find(Path.cwd()), "demo"), sys.argv[2]))
PY
}
mkdir -p "$STATE"
receipt() { # receipt <kind> <hash> <verdict> <failed_rounds>
    printf '{"schema_version":1,"slug":"demo","kind":"%s","content_sha256":"%s","verdict":"%s","round":2,"failed_rounds":%s,"prompt":"p","created":"c"}' \
        "$1" "$2" "$3" "$4" > "$STATE/$1.json"
}
receipt challenge "$(hash_of challenge)" READY 0
set_field "$SPEC" Status Approved
set_field "$SPEC" "Approved By" human
set_field "$SPEC" "Approval Date" 2026-12-15
run status demo
check "S21.6: approving a spec keeps its challenge receipt current" grep -Fxq "challenge: current verdict=READY round=2 failed_rounds=0" <<< "$OUT"
printf '\nThe line\n- **Status:** text\n' >> "$R/specs/demo/tasks.md"
run status demo
check "S21.6: editing tasks.md makes the receipt stale" grep -Fxq "challenge: stale verdict=READY round=2 failed_rounds=0" <<< "$OUT"
printf '{"schema_version":1' > "$STATE/challenge.json"
run status demo
check "S21.6: a corrupt receipt is invalid" grep -Fxq "challenge: invalid verdict=- round=- failed_rounds=0" <<< "$OUT"
rm -f "$STATE/challenge.json"

# --- S21.3 / S21.4a / S21.5: challenge ---
cat > "$TMP/agy" << 'MOCK'
#!/usr/bin/env bash
echo call >> "$MOCK_CALLS"
printf '%s\0' "$@" > "$MOCK_ARGV"
[ -n "${MOCK_SLEEP:-}" ] && sleep "$MOCK_SLEEP"
[ -n "${MOCK_FAIL:-}" ] && { printf '{"conversation_id":"c","status":"ERROR","response":""}\n'; exit 0; }
jq -cn --arg r "$MOCK_RESPONSE" '{conversation_id:"conv-x",status:"SUCCESS",response:$r}'
MOCK
chmod +x "$TMP/agy"
export AI_DELEGATE_AGY_BIN="$TMP/agy" MOCK_CALLS="$TMP/calls" MOCK_ARGV="$TMP/argv" MOCK_RESPONSE=""
calls() { if [ -f "$MOCK_CALLS" ]; then wc -l < "$MOCK_CALLS" | tr -d ' '; else echo 0; fi; }
reset() { rm -rf "$STATE" "$MOCK_CALLS" "$MOCK_ARGV"; git -C "$R" checkout -q -- . 2>/dev/null || true; }

set_field "$SPEC" Status Draft
set_field "$SPEC" Tier "Tier 3 (Critical)"
git add -A && git commit -qm spec

MOCK_RESPONSE=$'Looks fine\nREVIEW_VERDICT: READY\n' run challenge demo
ready_ok() {
    [ "$RC" -eq 0 ] && grep -Fq "Looks fine" <<< "$OUT" \
        && jq -e '.verdict == "READY" and .round == 1 and .failed_rounds == 0 and .prompt == "architect/spec-challenge@v3"' "$STATE/challenge.json" >/dev/null \
        && grep -Eq '^\| challenge-r1 \| gemini \|' "$HANDOFF" \
        && grep -Eq '^\| challenge-r1 \| architect/spec-challenge@v3 \|.*\| READY \|$' "$HANDOFF" \
        && [ "$(grep -c 'Status:.*Draft' "$SPEC")" -eq 1 ] \
        && [ "$(stat -c '%a' "$STATE" 2>/dev/null || stat -f '%Lp' "$STATE")" = 700 ]
}
check "S21.3: READY exits 0, writes a receipt, records the verdict and leaves Status alone" ready_ok
run status demo
check "S21.6: the new receipt is current" grep -Fxq "challenge: current verdict=READY round=1 failed_rounds=0" <<< "$OUT"

unparsed_ok=1
for resp in "NOT READY FOR APPROVAL" $'REVIEW_VERDICT: READY\ntrailing' "REVIEW_VERDICT: PASS" "Verdict REVIEW_VERDICT: READY" "REVIEW_VERDICT: READY."; do
    reset
    MOCK_RESPONSE="$resp" run challenge demo
    if [ "$RC" -ne 7 ] || [ -e "$STATE/challenge.json" ]; then unparsed_ok=0; echo "accepted: $resp (rc=$RC)" >&2; fi
done
reset
MOCK_FAIL=1 run challenge demo
[ "$RC" -eq 7 ] && [ ! -e "$STATE/challenge.json" ] || unparsed_ok=0
check "S21.5: unparseable or failed reviews exit 7 without a receipt" test "$unparsed_ok" -eq 1

MOCK_RESPONSE="REVIEW_VERDICT: NOT_READY" run challenge demo
retry_ok() {
    [ "$RC" -eq 1 ] && grep -Eq '^\| challenge-r2 .*\| NOT_READY \|$' "$HANDOFF" \
        && grep -Eq '^\| challenge-r1 \| architect.*\| - \|$' "$HANDOFF" \
        && ! tr '\0' '\n' < "$MOCK_ARGV" | grep -Fxq -- --conversation \
        && jq -e '.round == 2 and .failed_rounds == 1' "$STATE/challenge.json" >/dev/null
}
check "S21.3: a retry after a failed attempt uses a new attempt ID and session" retry_ok
export MOCK_RESPONSE="REVIEW_VERDICT: NOT_READY"
run challenge demo
run challenge demo
before="$(calls)"
run challenge demo
limit_ok() { [ "$RC" -eq 9 ] && grep -Fq "REVIEW_ROUND_LIMIT" <<< "$ERR" && [ "$(calls)" = "$before" ]; }
check "S21.3: the fourth consecutive failed round exits 9 without calling Gemini" limit_ok
MOCK_RESPONSE="REVIEW_VERDICT: READY" run challenge demo --force-round
check "S21.3: --force-round runs, and READY resets the failure count" jq -e '.verdict == "READY" and .failed_rounds == 0' "$STATE/challenge.json"

before="$(calls)"
usage_ok=1
expect_usage() { if [ "$RC" -ne 2 ] || [ "$(calls)" != "$before" ]; then usage_ok=0; echo "$1 rc=$RC $ERR" >&2; fi; }
set_field "$SPEC" Status Approved; run challenge demo; expect_usage "approved"
set_field "$SPEC" Status Draft
set_field "$SPEC" Tier "Tier 2 (Feature) | Tier 3 (Critical)"; run challenge demo; expect_usage "ambiguous tier"
set_field "$SPEC" Tier "Tier 1"; run challenge demo; expect_usage "tier 1"
set_field "$SPEC" Tier "Tier 3"
mv "$HANDOFF" "$TMP/h"; run challenge demo; expect_usage "missing handoff"; mv "$TMP/h" "$HANDOFF"
run challenge; expect_usage "missing slug"
check "S21.3: wrong status, tier, files or arguments exit 2 without calling Gemini" test "$usage_ok" -eq 1

secret="AKIA$(printf 'B%.0s' {1..16})"
printf '%s\n' "$secret" >> "$HANDOFF"
run challenge demo
secret_ok() { [ "$RC" -eq 2 ] && grep -Fq "REVIEW_SECRET_DETECTED" <<< "$ERR" && grep -Fq "specs/demo/handoff.md:" <<< "$ERR" && ! grep -Fq "$secret" <<< "$OUT$ERR" && [ "$(calls)" = "$before" ]; }
check "S21.3: a secret in the spec files blocks the review without printing it" secret_ok
reset

MOCK_SLEEP=3 MOCK_RESPONSE="REVIEW_VERDICT: READY" "$AI_WF" review challenge demo >/dev/null 2>&1 &
bg=$!
for _ in $(seq 50); do [ -f "$MOCK_CALLS" ] && break; sleep 0.1; done
run challenge demo
lock_ok() { [ "$RC" -eq 2 ] && grep -Fq "REVIEW_IN_PROGRESS" <<< "$ERR"; }
check "S21.3: a concurrent review exits 2 (REVIEW_IN_PROGRESS)" lock_ok
wait "$bg" || true
reset

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
