#!/usr/bin/env bash
# Spec 023 verification suite: model-routing & context-budgets policy schemas
# (extended by T3 retired-model gate and T5 verify_budgets footprint checks).
set -euo pipefail

export PYTHONDONTWRITEBYTECODE=1
export AI_WORKFLOW_TELEMETRY=off
export AI_WORKFLOW_ENGRAM=off

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VALIDATOR="$REPO_ROOT/tests/validate_schemas.py"
PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

make_policy_fixture() {
    local name="$1"
    local target_file="$2"
    local py_mutate="$3"
    local dir="$TMP_DIR/$name"
    mkdir -p "$dir"
    cp "$REPO_ROOT"/policies/*.json "$dir/"
    if [ "$py_mutate" = "__REMOVE__" ]; then
        rm -f "$dir/$target_file"
    else
        python3 -I -B - "$dir/$target_file" "$py_mutate" << 'PYEOF'
import json, sys
from pathlib import Path

p = Path(sys.argv[1])
data = json.loads(p.read_text(encoding="utf-8"))
exec(sys.argv[2], {"data": data})
p.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PYEOF
    fi
}

assert_policy_fail() {
    local label="$1"
    local dir="$2"
    local expected_err="$3"
    local out_f="$TMP_DIR/out.txt"
    local err_f="$TMP_DIR/err.txt"
    local rc=0
    set +e
    AI_WORKFLOW_POLICIES_DIR="$dir" python3 -B "$VALIDATOR" --policies >"$out_f" 2>"$err_f"
    rc=$?
    set -e
    if [ "$rc" -eq 1 ] && grep -Fq -- "$expected_err" "$err_f"; then
        pass "$label"
    else
        fail "$label (rc=$rc, expected='$expected_err', stderr='$(cat "$err_f")')"
    fi
}

# --- Section 1: S23.1b & S23.5a Policy & Context-Budget Schema Validation ---

valid_out="$TMP_DIR/valid_out.txt"
valid_err="$TMP_DIR/valid_err.txt"
set +e
env -u AI_WORKFLOW_POLICIES_DIR python3 -B "$VALIDATOR" --policies >"$valid_out" 2>"$valid_err"
valid_rc=$?
set -e
if [ "$valid_rc" -eq 0 ] \
    && grep -Fq "model-routing.json" "$valid_out" \
    && grep -Fq "context-budgets.json" "$valid_out"; then
    pass "S23.1b/S23.5a: valid repo policies/ passes validate_schemas.py --policies"
else
    fail "S23.1b/S23.5a: valid repo policies/ failed (rc=$valid_rc, stdout='$(cat "$valid_out")', stderr='$(cat "$valid_err")')"
fi

# (a) Missing model-routing.json
make_policy_fixture "missing_mr" "model-routing.json" "__REMOVE__"
assert_policy_fail \
    "S23.1b(a): missing model-routing.json rejected" \
    "$TMP_DIR/missing_mr" \
    "FAIL: model-routing.json: missing required policy file"

# (b) Wrong schema_version (2 and true)
make_policy_fixture "bad_sv_2" "model-routing.json" 'data["schema_version"] = 2'
assert_policy_fail \
    "S23.1b(b1): model-routing.json schema_version=2 rejected" \
    "$TMP_DIR/bad_sv_2" \
    "FAIL: model-routing.json: schema_version must be 1 (got 2)"

make_policy_fixture "bad_sv_bool" "model-routing.json" 'data["schema_version"] = True'
assert_policy_fail \
    "S23.1b(b2): model-routing.json schema_version=true rejected" \
    "$TMP_DIR/bad_sv_bool" \
    "FAIL: model-routing.json: schema_version must be 1 (got True)"

# (c) Missing tier ("3" removed)
make_policy_fixture "missing_tier3" "model-routing.json" 'del data["routes"]["3"]'
assert_policy_fail \
    "S23.1b(c): missing tier '3' rejected" \
    "$TMP_DIR/missing_tier3" \
    "FAIL: model-routing.json: routes missing tiers ['3']"

# (d) role_class_map missing role / extra unknown role
make_policy_fixture "missing_role" "model-routing.json" 'del data["role_class_map"]["reviewer"]'
assert_policy_fail \
    "S23.1b(d1): role_class_map missing role rejected" \
    "$TMP_DIR/missing_role" \
    "FAIL: model-routing.json: role_class_map missing roles ['reviewer']"

make_policy_fixture "extra_role" "model-routing.json" 'data["role_class_map"]["rogue"] = "builder"'
assert_policy_fail \
    "S23.1b(d2): role_class_map unknown role rejected" \
    "$TMP_DIR/extra_role" \
    "FAIL: model-routing.json: role_class_map unknown roles ['rogue']"

# (e) Route model matching retired_models (case-insensitive)
make_policy_fixture "retired_model" "model-routing.json" 'data["routes"]["3"]["verifier"]["gemini"]["model"] = "GEMINI-4-ARGON-HIGH"'
assert_policy_fail \
    "S23.1b(e): retired model in route (case-insensitive) rejected" \
    "$TMP_DIR/retired_model" \
    "FAIL: model-routing.json: routes['3']['verifier']['gemini'].model 'GEMINI-4-ARGON-HIGH' is in retired_models"

# (f) Route model absent from known_models
make_policy_fixture "unknown_model" "model-routing.json" 'data["routes"]["2"]["builder"]["claude"]["model"] = "claude-unknown-9"'
assert_policy_fail \
    "S23.1b(f): unknown model absent from known_models rejected" \
    "$TMP_DIR/unknown_model" \
    "FAIL: model-routing.json: routes['2']['builder']['claude'].model 'claude-unknown-9' not in agents.claude.known_models"

# (g) Invalid effort ("none", "turbo") and non-null effort on gemini route
make_policy_fixture "effort_none" "model-routing.json" 'data["routes"]["2"]["builder"]["claude"]["effort"] = "none"'
assert_policy_fail \
    "S23.1b(g1): invalid claude effort 'none' rejected" \
    "$TMP_DIR/effort_none" \
    "FAIL: model-routing.json: routes['2']['builder']['claude'].effort invalid: 'none'"

make_policy_fixture "effort_turbo" "model-routing.json" 'data["routes"]["2"]["builder"]["claude"]["effort"] = "turbo"'
assert_policy_fail \
    "S23.1b(g2): invalid claude effort 'turbo' rejected" \
    "$TMP_DIR/effort_turbo" \
    "FAIL: model-routing.json: routes['2']['builder']['claude'].effort invalid: 'turbo'"

make_policy_fixture "effort_gemini" "model-routing.json" 'data["routes"]["2"]["builder"]["gemini"]["effort"] = "high"'
assert_policy_fail \
    "S23.1b(g3): non-null gemini effort rejected" \
    "$TMP_DIR/effort_gemini" \
    "FAIL: model-routing.json: routes['2']['builder']['gemini'].effort must be null (got 'high')"

# (h) context-budgets.json: max_global_mcps_fail < max_global_mcps_warn, non-positive max_skill_lines, boolean max_skill_bytes
make_policy_fixture "cb_mcps_order" "context-budgets.json" 'data["max_global_mcps_fail"] = 4'
assert_policy_fail \
    "S23.5a(h1): max_global_mcps_fail < max_global_mcps_warn rejected" \
    "$TMP_DIR/cb_mcps_order" \
    "FAIL: context-budgets.json: 'max_global_mcps_fail' (4) must be >= 'max_global_mcps_warn' (5)"

make_policy_fixture "cb_skill_lines_zero" "context-budgets.json" 'data["max_skill_lines"] = 0'
assert_policy_fail \
    "S23.5a(h2): max_skill_lines=0 rejected" \
    "$TMP_DIR/cb_skill_lines_zero" \
    "FAIL: context-budgets.json: 'max_skill_lines' must be a positive integer (got 0)"

make_policy_fixture "cb_skill_bytes_bool" "context-budgets.json" 'data["max_skill_bytes"] = True'
assert_policy_fail \
    "S23.5a(h3): max_skill_bytes=true rejected" \
    "$TMP_DIR/cb_skill_bytes_bool" \
    "FAIL: context-budgets.json: 'max_skill_bytes' must be a positive integer (got True)"

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
