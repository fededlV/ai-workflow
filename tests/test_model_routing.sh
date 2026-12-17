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

# --- Section 2: S23.3a & S23.3b Retired-Model Gate & sdlc-model-router Line Cap ---

full_out="$TMP_DIR/full_out.txt"
full_err="$TMP_DIR/full_err.txt"
set +e
env -u AI_WORKFLOW_POLICIES_DIR -u AI_WORKFLOW_PLUGIN_DIR -u AI_WORKFLOW_PROMPTS_DIR \
    python3 -B "$VALIDATOR" >"$full_out" 2>"$full_err"
full_rc=$?
set -e
if [ "$full_rc" -eq 0 ] && grep -Fq "PASS: zero retired model references" "$full_out"; then
    pass "S23.3a/S23.3b: full validate_schemas.py passes with zero retired-model hits"
else
    fail "S23.3a/S23.3b: full validate_schemas.py failed (rc=$full_rc, stdout='$(cat "$full_out")', stderr='$(cat "$full_err")')"
fi

# Direct isolated tests of validate_no_retired_models() on temp copies of SKILL.md, prompt, GLOSSARY.md, GLOBAL_RULES.md
rm_py_err="$TMP_DIR/rm_py_err.txt"
set +e
python3 -B - "$REPO_ROOT" "$TMP_DIR/retired_unit" 2>"$rm_py_err" << 'PYEOF'
import importlib.util
import shutil
import sys
from pathlib import Path

repo_root = Path(sys.argv[1])
work_dir = Path(sys.argv[2])
work_dir.mkdir(parents=True, exist_ok=True)

spec = importlib.util.spec_from_file_location("validate_schemas", repo_root / "tests" / "validate_schemas.py")
mod = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(mod)

cases = [
    ("SKILL.md", repo_root / "plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md", "\nUse 3.8 Flash for quick tasks.\n", "3.8 Flash"),
    ("spec-challenge.md", repo_root / "prompts/architect/spec-challenge.md", None, "gemini-4-argon"),
    ("GLOSSARY.md", repo_root / "GLOSSARY.md", "\n- Retired: Gemini 4 Argon.\n", "Argon"),
    ("GLOBAL_RULES.md", repo_root / "GLOBAL_RULES.md", "\n- Never use gemini-3.8-flash here.\n", "gemini-3.8-flash"),
]

for fname, src, append_line, expected_tok in cases:
    dst = work_dir / fname
    shutil.copy2(src, dst)
    clean_errs = mod.validate_no_retired_models([dst])
    if clean_errs:
        raise AssertionError(f"clean copy of {fname} unexpectedly failed: {clean_errs}")
    text = dst.read_text(encoding="utf-8")
    if fname == "spec-challenge.md":
        text = text.replace("gemini-4-neon-high", "gemini-4-argon-high", 1)
    else:
        text = text + append_line
    dst.write_text(text, encoding="utf-8")
    errs = mod.validate_no_retired_models([dst])
    joined = "\n".join(errs)
    if not errs or fname not in joined or expected_tok.lower() not in joined.lower():
        raise AssertionError(f"mutated {fname} failed check: expected file+token '{expected_tok}', got: {errs!r}")
PYEOF
rm_py_rc=$?
set -e
if [ "$rm_py_rc" -eq 0 ]; then
    pass "S23.3b: validate_no_retired_models() passes clean copies and rejects SKILL.md, prompt, GLOSSARY.md, GLOBAL_RULES.md with file+token"
else
    fail "S23.3b: validate_no_retired_models() unit check failed (rc=$rm_py_rc, stderr='$(cat "$rm_py_err")')"
fi

# CLI --skills negative test: retired model in sdlc-model-router/SKILL.md
TMP_PLUG_RET="$TMP_DIR/plugin_retired"
cp -r "$REPO_ROOT/plugins/sdlc-studio" "$TMP_PLUG_RET"
printf '\n- Legacy fallback: Argon\n' >> "$TMP_PLUG_RET/skills/sdlc-model-router/SKILL.md"
ret_sk_err="$TMP_DIR/ret_sk_err.txt"
set +e
AI_WORKFLOW_PLUGIN_DIR="$TMP_PLUG_RET" python3 -B "$VALIDATOR" --skills >/dev/null 2>"$ret_sk_err"
ret_sk_rc=$?
set -e
if [ "$ret_sk_rc" -eq 1 ] && grep -Fq "SKILL.md" "$ret_sk_err" && grep -Fq "Argon" "$ret_sk_err"; then
    pass "S23.3b: validate_schemas.py --skills rejects retired model token in SKILL.md"
else
    fail "S23.3b: --skills retired model negative test failed (rc=$ret_sk_rc, stderr='$(cat "$ret_sk_err")')"
fi

# CLI --prompts negative test: retired model in prompt frontmatter
TMP_PROMPTS_RET="$TMP_DIR/prompts_retired"
cp -r "$REPO_ROOT/prompts" "$TMP_PROMPTS_RET"
python3 -I -B - "$TMP_PROMPTS_RET/architect/spec-challenge.md" << 'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1])
p.write_text(p.read_text(encoding="utf-8").replace("gemini-4-neon-high", "gemini-4-argon-high", 1), encoding="utf-8")
PYEOF
ret_pr_err="$TMP_DIR/ret_pr_err.txt"
set +e
AI_WORKFLOW_PROMPTS_DIR="$TMP_PROMPTS_RET" python3 -B "$VALIDATOR" --prompts >/dev/null 2>"$ret_pr_err"
ret_pr_rc=$?
set -e
if [ "$ret_pr_rc" -eq 1 ] && grep -Fq "spec-challenge.md" "$ret_pr_err" && grep -Fq "gemini-4-argon" "$ret_pr_err"; then
    pass "S23.3b: validate_schemas.py --prompts rejects retired model token in prompt file"
else
    fail "S23.3b: --prompts retired model negative test failed (rc=$ret_pr_rc, stderr='$(cat "$ret_pr_err")')"
fi

# CLI --skills negative test: > 35-line sdlc-model-router/SKILL.md (36 lines)
TMP_PLUG_LEN="$TMP_DIR/plugin_long_router"
cp -r "$REPO_ROOT/plugins/sdlc-studio" "$TMP_PLUG_LEN"
ROUTER_SKILL="$TMP_PLUG_LEN/skills/sdlc-model-router/SKILL.md"
python3 -I -B - "$ROUTER_SKILL" << 'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1])
lines = p.read_text(encoding="utf-8").splitlines()
while len(lines) < 36:
    lines.append(f"- Padding line {len(lines) + 1}")
p.write_text("\n".join(lines) + "\n", encoding="utf-8")
PYEOF
len_sk_err="$TMP_DIR/len_sk_err.txt"
set +e
AI_WORKFLOW_PLUGIN_DIR="$TMP_PLUG_LEN" python3 -B "$VALIDATOR" --skills >/dev/null 2>"$len_sk_err"
len_sk_rc=$?
set -e
if [ "$len_sk_rc" -eq 1 ] && grep -Fq "FAIL: sdlc-model-router/SKILL.md exceeds max_lines=35 (36 lines)" "$len_sk_err"; then
    pass "S23.3a: validate_schemas.py --skills rejects 36-line sdlc-model-router/SKILL.md (> max_lines=35)"
else
    fail "S23.3a: >35-line sdlc-model-router negative test failed (rc=$len_sk_rc, stderr='$(cat "$len_sk_err")')"
fi

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
