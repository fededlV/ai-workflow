#!/usr/bin/env bash
# Spec 005 verification suite: S5.2–S5.3 (Prompt golden-set evals, path-traversal guard,
# stubbed-PATH zero-API --dry-run, mock runner scoring, --record, and 2-strike review indicator).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AI_WF="$REPO_ROOT/bin/ai-workflow"
export AI_WORKFLOW_ROOT="$REPO_ROOT"

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP_BASE="$(mktemp -d)"
trap 'rm -rf "$TMP_BASE"' EXIT

# Stub claude, gemini, agy on PATH to prove --dry-run never calls external APIs
STUB_BIN="$TMP_BASE/stub_bin"
mkdir -p "$STUB_BIN"
for cli in claude gemini agy; do
    cat > "$STUB_BIN/$cli" << 'EOF'
#!/usr/bin/env bash
echo "ERROR: external CLI should NEVER be invoked during --dry-run" >&2
exit 99
EOF
    chmod +x "$STUB_BIN/$cli"
done

# S5.2(a): Valid --dry-run exits 0 in < 500ms without invoking stubbed CLIs
start_ns="$(date +%s%N)"
set +e
dry_out="$(PATH="$STUB_BIN:$PATH" "$AI_WF" prompts eval reviewer/adversarial-diff-review --dry-run 2>&1)"
dry_rc=$?
set -e
end_ns="$(date +%s%N)"
elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))
if [ "$dry_rc" -eq 0 ] && [ "$elapsed_ms" -lt 500 ] && printf '%s' "$dry_out" | grep -Fq "DRY_RUN_OK"; then
    pass "S5.2(a): prompts eval --dry-run exits 0 in ${elapsed_ms}ms (<500ms) with 0 external calls"
else
    fail "S5.2(a): prompts eval --dry-run failed (rc=$dry_rc, ${elapsed_ms}ms, out=$dry_out)"
fi

# S5.2(b): Path traversal ../etc/passwd exits 3 (PROMPT_NOT_FOUND)
set +e
trav_out="$("$AI_WF" prompts eval ../etc/passwd --dry-run 2>&1)"
trav_rc=$?
set -e
if [ "$trav_rc" -eq 3 ] && printf '%s' "$trav_out" | grep -Fq "PROMPT_NOT_FOUND"; then
    pass "S5.2(b): path traversal ../etc/passwd exits 3 (PROMPT_NOT_FOUND)"
else
    fail "S5.2(b): expected rc=3 PROMPT_NOT_FOUND, got rc=$trav_rc out=$trav_out"
fi

# S5.2(c): Malformed JSONL fixture exits 4 (EVAL_SCHEMA_ERROR)
BAD_EVALS="$TMP_BASE/bad_evals"
mkdir -p "$BAD_EVALS/reviewer"
printf '{not valid json\n' > "$BAD_EVALS/reviewer/adversarial-diff-review.jsonl"
set +e
bad_out="$(AI_WORKFLOW_EVALS_DIR="$BAD_EVALS" "$AI_WF" prompts eval reviewer/adversarial-diff-review --dry-run 2>&1)"
bad_rc=$?
set -e
if [ "$bad_rc" -eq 4 ] && printf '%s' "$bad_out" | grep -Fq "EVAL_SCHEMA_ERROR"; then
    pass "S5.2(c): malformed JSONL exits 4 (EVAL_SCHEMA_ERROR)"
else
    fail "S5.2(c): expected rc=4 EVAL_SCHEMA_ERROR, got rc=$bad_rc out=$bad_out"
fi

# Prepare isolated prompts copy with v1 (accepted, eval=5/5) and v2 (pending_review)
TMP_PROMPTS="$TMP_BASE/prompts"
mkdir -p "$TMP_PROMPTS/reviewer"
cat > "$TMP_PROMPTS/reviewer/adversarial-diff-review.md" << 'EOF'
---
id: reviewer/adversarial-diff-review
model_targets: [opus]
current: v2
pinned: null
max_lines: 60
versions:
  - version: v1
    created: "2026-11-25"
    source: initial
    status: accepted
    metric_delta: "eval=5/5"
  - version: v2
    created: "2026-11-27"
    source: retro
    status: pending_review
---

## v1
Review diff for SQL injection, IndexError, command injection, swallowed exception, symlink.

## v2
Review diff briefly.
EOF

# Mock runner returning findings for only 3 of 5 cases (misses SQL injection & symlink)
MOCK_3_OF_5="$TMP_BASE/mock_3_of_5.py"
cat > "$MOCK_3_OF_5" << 'EOF'
#!/usr/bin/env python3
import sys
inp = sys.stdin.read()
if "range(len(items)" in inp:
    print("Found off-by-one IndexError")
elif "shell=True" in inp:
    print("Found command injection via shell=True")
elif "except Exception" in inp:
    print("Found swallowed exception silent failure")
else:
    print("Looks fine")
EOF
chmod +x "$MOCK_3_OF_5"

# Mock runner returning all 5/5 expected findings
MOCK_5_OF_5="$TMP_BASE/mock_5_of_5.py"
cat > "$MOCK_5_OF_5" << 'EOF'
#!/usr/bin/env python3
import sys
inp = sys.stdin.read()
if "SELECT * FROM" in inp:
    print("SQL injection: use parameterized queries")
elif "range(len(items)" in inp:
    print("IndexError off-by-one bug")
elif "shell=True" in inp:
    print("command injection due to shell=True")
elif "except Exception" in inp:
    print("swallowed exception causes silent failure")
elif "symlink" in inp:
    print("dangling symlink traversal vulnerability")
EOF
chmod +x "$MOCK_5_OF_5"

# S5.3(a): 3/5 vs 5/5 triggers REGRESSION_DETECTED (exit 8), records eval=3/5, and prompts review flags 2-strike
set +e
reg_out="$(AI_WORKFLOW_PROMPTS_DIR="$TMP_PROMPTS" "$AI_WF" prompts eval reviewer/adversarial-diff-review --runner-cmd "python3 $MOCK_3_OF_5" --record 2>&1)"
reg_rc=$?
set -e
rev_out="$(AI_WORKFLOW_PROMPTS_DIR="$TMP_PROMPTS" "$AI_WF" prompts review 2>&1)"
if [ "$reg_rc" -eq 8 ] \
    && printf '%s' "$reg_out" | grep -Fq "REGRESSION_DETECTED" \
    && grep -Fq "eval=3/5" "$TMP_PROMPTS/reviewer/adversarial-diff-review.md" \
    && printf '%s' "$rev_out" | grep -Fq "[REGRESSION_DETECTED — recommend --reject (2-strike)]"; then
    pass "S5.3(a): 3/5 vs 5/5 exits 8 (REGRESSION_DETECTED), records eval=3/5, and prompts review flags 2-strike"
else
    fail "S5.3(a): regression flow failed (rc=$reg_rc, reg_out='$reg_out', rev_out='$rev_out')"
fi

# S5.3(b): 5/5 passes with exit 0 (EVAL_PASS)
set +e
pass_out="$(AI_WORKFLOW_PROMPTS_DIR="$TMP_PROMPTS" "$AI_WF" prompts eval reviewer/adversarial-diff-review --runner-cmd "python3 $MOCK_5_OF_5" 2>&1)"
pass_rc=$?
set -e
if [ "$pass_rc" -eq 0 ] && printf '%s' "$pass_out" | grep -Fq "EVAL_PASS"; then
    pass "S5.3(b): 5/5 mock eval passes with exit 0 (EVAL_PASS)"
else
    fail "S5.3(b): 5/5 mock eval failed (rc=$pass_rc, out='$pass_out')"
fi

# S5.3(c): --record when current version is accepted exits 9 (VERSION_STATE_INVALID) with 0 writes (isolated temp copy)
TMP_ACC="$TMP_BASE/prompts_accepted"
mkdir -p "$TMP_ACC/reviewer"
cp "$REPO_ROOT/prompts/reviewer/adversarial-diff-review.md" "$TMP_ACC/reviewer/adversarial-diff-review.md"
sha_before="$(sha256sum "$TMP_ACC/reviewer/adversarial-diff-review.md" | awk '{print $1}')"
set +e
st_out="$(AI_WORKFLOW_PROMPTS_DIR="$TMP_ACC" "$AI_WF" prompts eval reviewer/adversarial-diff-review --runner-cmd "python3 $MOCK_5_OF_5" --record 2>&1)"
st_rc=$?
set -e
sha_after="$(sha256sum "$TMP_ACC/reviewer/adversarial-diff-review.md" | awk '{print $1}')"
if [ "$st_rc" -eq 9 ] && printf '%s' "$st_out" | grep -Fq "VERSION_STATE_INVALID" && [ "$sha_before" = "$sha_after" ]; then
    pass "S5.3(c): --record on accepted current version exits 9 (VERSION_STATE_INVALID) with 0 writes"
else
    fail "S5.3(c): expected rc=9 VERSION_STATE_INVALID (got rc=$st_rc, out='$st_out')"
fi

# I1 regression: non-zero runner exit returns 5 (RUNNER_UNAVAILABLE) and writes nothing
sha_reg_before="$(sha256sum "$TMP_PROMPTS/reviewer/adversarial-diff-review.md" | awk '{print $1}')"
set +e
fail_run_out="$(AI_WORKFLOW_PROMPTS_DIR="$TMP_PROMPTS" "$AI_WF" prompts eval reviewer/adversarial-diff-review --runner-cmd "false" --record 2>&1)"
fail_run_rc=$?
set -e
sha_reg_after="$(sha256sum "$TMP_PROMPTS/reviewer/adversarial-diff-review.md" | awk '{print $1}')"
if [ "$fail_run_rc" -eq 5 ] && printf '%s' "$fail_run_out" | grep -Fq "RUNNER_UNAVAILABLE" && [ "$sha_reg_before" = "$sha_reg_after" ]; then
    pass "I1: failing runner exits 5 (RUNNER_UNAVAILABLE) with 0 writes"
else
    fail "I1: expected rc=5 RUNNER_UNAVAILABLE (got rc=$fail_run_rc, out='$fail_run_out')"
fi

# I3 regression: equal ratio (3/5 vs 3/5) with mnm_fail is still flagged by prompts review
TMP_MNM="$TMP_BASE/prompts_mnm"
mkdir -p "$TMP_MNM/reviewer"
sed 's/eval=5\/5/eval=3\/5/' "$TMP_PROMPTS/reviewer/adversarial-diff-review.md" > "$TMP_MNM/reviewer/adversarial-diff-review.md"
set +e
mnm_eval_out="$(AI_WORKFLOW_PROMPTS_DIR="$TMP_MNM" "$AI_WF" prompts eval reviewer/adversarial-diff-review --runner-cmd "python3 $MOCK_3_OF_5" --record 2>&1)"
mnm_eval_rc=$?
set -e
mnm_rev_out="$(AI_WORKFLOW_PROMPTS_DIR="$TMP_MNM" "$AI_WF" prompts review 2>&1)"
if [ "$mnm_eval_rc" -eq 8 ] \
    && grep -Fq "eval=3/5;mnm_fail" "$TMP_MNM/reviewer/adversarial-diff-review.md" \
    && printf '%s' "$mnm_rev_out" | grep -Fq "[REGRESSION_DETECTED — recommend --reject (2-strike)]"; then
    pass "I3: mnm_fail recorded and flagged in prompts review even when ratio ties baseline"
else
    fail "I3: mnm_fail review flag failed (rc=$mnm_eval_rc, rev='$mnm_rev_out')"
fi

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
