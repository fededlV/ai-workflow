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

# S31.1c: optional prompt_routes (each fixture replaces the whole object)
PR_LABEL="FAIL: model-routing.json: prompt_routes"
pr_fail() { # pr_fail <name> <python value of prompt_routes> <expected text after the label>
    make_policy_fixture "pr_$1" "model-routing.json" "data['prompt_routes'] = $2"
    assert_policy_fail "S31.1c: prompt_routes rejects $1" "$TMP_DIR/pr_$1" "$PR_LABEL$3"
}
pr_pass() { # pr_pass <name> <python statement>
    make_policy_fixture "pr_$1" "model-routing.json" "$2"
    if AI_WORKFLOW_POLICIES_DIR="$TMP_DIR/pr_$1" python3 -B "$VALIDATOR" --policies >"$TMP_DIR/out.txt" 2>&1; then
        pass "S31.1c: $1 stays valid"
    else
        fail "S31.1c: $1 rejected: $(cat "$TMP_DIR/out.txt")"
    fi
}
PR_ID="architect/spec-challenge"
PR_AT="['$PR_ID']['2']"
pr_fail missing_prompt "{'architect/nope': {'2': {'claude': {'model': 'sonnet', 'effort': 'high'}}}}" "['architect/nope'] has no prompts/architect/nope.md"
pr_fail escaping_prompt "{'../GLOSSARY': {'2': {'claude': {'model': 'sonnet', 'effort': 'high'}}}}" "['../GLOSSARY'] has no prompts/../GLOSSARY.md"
pr_fail unknown_tier "{'$PR_ID': {'4': {'claude': {'model': 'sonnet', 'effort': 'high'}}}}" "['$PR_ID'] unknown tiers ['4']"
pr_fail unknown_agent "{'$PR_ID': {'2': {'gpt': {'model': 'sonnet', 'effort': 'high'}}}}" "$PR_AT unknown agents ['gpt']"
pr_fail empty_object "{}" " must be a non-empty JSON object"
pr_fail not_an_object "[]" " must be a non-empty JSON object"
pr_fail empty_prompt "{'$PR_ID': {}}" "['$PR_ID'] must be a non-empty JSON object"
pr_fail empty_tier "{'$PR_ID': {'2': {}}}" "$PR_AT must be a non-empty JSON object"
pr_fail empty_agent "{'$PR_ID': {'2': {'claude': {}}}}" "$PR_AT['claude'].model must be a non-empty string"
pr_fail retired_model "{'$PR_ID': {'2': {'gemini': {'model': 'gemini-4-argon-high', 'effort': None}}}}" "$PR_AT['gemini'].model 'gemini-4-argon-high' is in retired_models"
pr_fail unknown_model "{'$PR_ID': {'2': {'claude': {'model': 'claude-unknown-9', 'effort': 'high'}}}}" "$PR_AT['claude'].model 'claude-unknown-9' not in agents.claude.known_models"
pr_fail claude_effort "{'$PR_ID': {'2': {'claude': {'model': 'sonnet', 'effort': 'turbo'}}}}" "$PR_AT['claude'].effort invalid: 'turbo'"
pr_fail gemini_effort "{'$PR_ID': {'2': {'gemini': {'model': 'gemini-4-neon-high', 'effort': 'high'}}}}" "$PR_AT['gemini'].effort must be null (got 'high')"
pr_pass absent_prompt_routes "data.pop('prompt_routes', None)"
pr_pass partial_prompt_routes "data['prompt_routes'] = {'$PR_ID': {'3': {'claude': {'model': 'sonnet', 'effort': 'high'}}}}"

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

# --- Section 3: S23.5b verify_budgets.py Skill Caps, Active MCPs, Soft/Strict Footprint & Fallback Defaults ---

VERIFIER="$REPO_ROOT/tests/verify_budgets.py"

make_synced_home() {
    local h="$TMP_DIR/$1"
    mkdir -p "$h"
    HOME="$h" "$REPO_ROOT/bin/ai-workflow" sync-links >/dev/null
    printf '%s' "$h"
}

run_vb() {
    local home_dir="$1" plug_dir="$2" pol_dir="$3"; shift 3
    local out_f="$TMP_DIR/vb_out.txt" err_f="$TMP_DIR/vb_err.txt"
    set +e
    HOME="$home_dir" AI_WORKFLOW_PLUGIN_DIR="$plug_dir" AI_WORKFLOW_POLICIES_DIR="$pol_dir" \
        python3 -B "$VERIFIER" "$@" >"$out_f" 2>"$err_f"
    VB_RC=$?
    set -e
    VB_OUT="$(cat "$out_f")"
    VB_ERR="$(cat "$err_f")"
}

# Clean synced HOME passes --strict-footprint with sdlc_skills and active_mcps summary
H_CLEAN="$(make_synced_home vb_clean)"
run_vb "$H_CLEAN" "" "" --strict-footprint
if [ "$VB_RC" -eq 0 ] && [[ "$VB_OUT" == *"PASS: verify_budgets.py"* ]] \
    && [[ "$VB_OUT" == *"sdlc_skills="* ]] && [[ "$VB_OUT" == *"active_mcps=0"* ]] && [ -z "$VB_ERR" ]; then
    pass "S23.5b(clean): synced throwaway HOME passes verify_budgets.py --strict-footprint"
else
    fail "S23.5b(clean): failed (rc=$VB_RC out='$VB_OUT' err='$VB_ERR')"
fi

# Repo sdlc-studio skill hard caps: >60 lines, >4000 bytes, combined >24000 bytes
PLUG_LINES="$TMP_DIR/plug_lines"; cp -r "$REPO_ROOT/plugins/sdlc-studio" "$PLUG_LINES"
PLUG_BYTES="$TMP_DIR/plug_bytes"; cp -r "$REPO_ROOT/plugins/sdlc-studio" "$PLUG_BYTES"
PLUG_TOTAL="$TMP_DIR/plug_total"; cp -r "$REPO_ROOT/plugins/sdlc-studio" "$PLUG_TOTAL"
python3 -I -B - "$PLUG_LINES" "$PLUG_BYTES" "$PLUG_TOTAL" << 'PYEOF'
import sys
from pathlib import Path
p_lines, p_bytes, p_total = (Path(a) for a in sys.argv[1:4])
f1 = p_lines / "skills/sdlc-tdd-builder/SKILL.md"
f1.write_text("\n".join(f"line {i}" for i in range(61)) + "\n", encoding="utf-8")
f2 = p_bytes / "skills/sdlc-tdd-builder/SKILL.md"
f2.write_text("# big\n" + ("x" * 4050) + "\n", encoding="utf-8")
for i in range(4):
    d = p_total / f"skills/extra-skill-{i}"
    d.mkdir(parents=True, exist_ok=True)
    (d / "SKILL.md").write_text(f"# extra {i}\n" + ("y" * 3500) + "\n", encoding="utf-8")
PYEOF

H_SK1="$(make_synced_home vb_sk_lines)"; run_vb "$H_SK1" "$PLUG_LINES" ""
rc_l=$VB_RC; err_l=$VB_ERR
H_SK2="$(make_synced_home vb_sk_bytes)"; run_vb "$H_SK2" "$PLUG_BYTES" ""
rc_b=$VB_RC; err_b=$VB_ERR
H_SK3="$(make_synced_home vb_sk_total)"; run_vb "$H_SK3" "$PLUG_TOTAL" ""
rc_t=$VB_RC; err_t=$VB_ERR
if [ "$rc_l" -eq 1 ] && [[ "$err_l" == *"max_skill_lines=60 (61 lines)"* ]] \
    && [ "$rc_b" -eq 1 ] && [[ "$err_b" == *"max_skill_bytes=4000"* ]] \
    && [ "$rc_t" -eq 1 ] && [[ "$err_t" == *"max_sdlc_skills_total_bytes=24000"* ]]; then
    pass "S23.5b(skills): repo sdlc-studio >60 lines, >4000 B, and >24000 B total all exit 1"
else
    fail "S23.5b(skills): cap mismatch (rc=$rc_l/$rc_b/$rc_t errs='$err_l' | '$err_b' | '$err_t')"
fi

# Active unique MCP 8/9 boundary (excluding per-project MCPs and deduplicating plugin .mcp.json/mcp_config.json)
H_MCP8="$(make_synced_home vb_mcp8)"
H_MCP9="$(make_synced_home vb_mcp9)"
H_CL9="$(make_synced_home vb_cl9)"
python3 -I -B - "$H_MCP8" "$H_MCP9" "$H_CL9" << 'PYEOF'
import json, sys
from pathlib import Path
h8, h9, hc9 = (Path(a) for a in sys.argv[1:4])
s8 = {f"srv{i}": {} for i in range(1, 9)}
(h8 / ".gemini/config/mcp_config.json").write_text(json.dumps({"mcpServers": s8}), encoding="utf-8")
(h8 / ".claude.json").write_text(json.dumps({"mcpServers": {}, "projects": {"/p": {"mcpServers": {f"p{i}": {} for i in range(10)}}}}), encoding="utf-8")
(h9 / ".gemini/config/mcp_config.json").write_text(json.dumps({"mcpServers": s8}), encoding="utf-8")
ep = h9 / ".gemini/config/plugins/extra-mcp"; ep.mkdir(parents=True, exist_ok=True)
(ep / "mcp_config.json").write_text(json.dumps({"mcpServers": {"srv9": {}}}), encoding="utf-8")
(ep / ".mcp.json").write_text(json.dumps({"srv9": {}}), encoding="utf-8")
(hc9 / ".claude.json").write_text(json.dumps({"mcpServers": {f"c{i}": {} for i in range(1, 6)}}), encoding="utf-8")
(hc9 / ".claude/settings.json").write_text(json.dumps({"mcpServers": {f"c{i}": {} for i in range(6, 10)}}), encoding="utf-8")
PYEOF

run_vb "$H_MCP8" "" ""; rc8_def=$VB_RC; out8_def=$VB_OUT; err8_def=$VB_ERR
run_vb "$H_MCP8" "" "" --strict-footprint; rc8_str=$VB_RC; err8_str=$VB_ERR
run_vb "$H_MCP9" "" ""; rc9_ag=$VB_RC; err9_ag=$VB_ERR
run_vb "$H_CL9" "" ""; rc9_cl=$VB_RC; err9_cl=$VB_ERR
if [ "$rc8_def" -eq 0 ] && [[ "$err8_def" == *"WARN:"* ]] && [[ "$out8_def" == *"active_mcps=8"* ]] \
    && [ "$rc8_str" -eq 1 ] && [[ "$err8_str" == *"FAIL:"* ]] \
    && [ "$rc9_ag" -eq 1 ] && [[ "$err9_ag" == *"max_global_mcps_fail=8 (9)"* ]] \
    && [ "$rc9_cl" -eq 1 ] && [[ "$err9_cl" == *"Claude Code active unique MCPs exceed max_global_mcps_fail=8 (9)"* ]]; then
    pass "S23.5b(mcps): 8 active MCPs warns (exit 0 default / exit 1 strict); 9 per agent hard-fails (exit 1)"
else
    fail "S23.5b(mcps): boundary failed (rc=$rc8_def/$rc8_str/$rc9_ag/$rc9_cl errs='$err8_def' | '$err9_ag' | '$err9_cl')"
fi

# Soft breach: duplicate active MCPs (AG + Claude) -> WARN + exit 0 default, FAIL + exit 1 strict
H_DUP="$(make_synced_home vb_dup_mcp)"
mkdir -p "$H_DUP/.gemini/config/plugins/c7"
printf '{"mcpServers":{"context7":{}}}\n' > "$H_DUP/.gemini/config/mcp_config.json"
printf '{"mcpServers":{"context7":{}}}\n' > "$H_DUP/.gemini/config/plugins/c7/mcp_config.json"
printf '{"mcpServers":{"engram":{}}}\n' > "$H_DUP/.claude.json"
printf '{"mcpServers":{"engram":{}}}\n' > "$H_DUP/.claude/settings.json"
run_vb "$H_DUP" "" ""; rcd_def=$VB_RC; outd_def=$VB_OUT; errd_def=$VB_ERR
run_vb "$H_DUP" "" "" --strict-footprint; rcd_str=$VB_RC; errd_str=$VB_ERR
if [ "$rcd_def" -eq 0 ] && [[ "$errd_def" == *"WARN: Duplicate active MCP"* ]] \
    && [[ "$errd_def" == *"antigravity:context7"* ]] && [[ "$errd_def" == *"claude:engram"* ]] \
    && [[ "$outd_def" == *"active_mcps=2"* ]] \
    && [ "$rcd_str" -eq 1 ] && [[ "$errd_str" == *"FAIL: Duplicate active MCP"* ]]; then
    pass "S23.5b(dup-mcp): duplicate active MCPs warn (exit 0 default) and fail with --strict-footprint (exit 1)"
else
    fail "S23.5b(dup-mcp): failed (rc=$rcd_def/$rcd_str err='$errd_def' strict='$errd_str')"
fi

# Parity check with P-06: 40 enabled + 30 marketplace decoys + 20 disabled AG -> counts 40; 10 enabled + 40 disabled -> passes strict
H_P40="$(make_synced_home vb_p06_40)"
H_P10="$(make_synced_home vb_p06_10)"
rm -f "$H_P40/.gemini/config/plugins/sdlc-studio" "$H_P10/.gemini/config/plugins/sdlc-studio"
python3 -I -B - "$H_P40" "$H_P10" << 'PYEOF'
import json, sys
from pathlib import Path
h40, h10 = Path(sys.argv[1]), Path(sys.argv[2])
def mk(base: Path, n: int, prefix: str) -> None:
    for i in range(1, n + 1):
        d = base / f"{prefix}-{i}"; d.mkdir(parents=True, exist_ok=True)
        (d / "SKILL.md").write_text(f"# {prefix}-{i}\n", encoding="utf-8")
mk(h40 / ".gemini/config/plugins/ag-pack/skills", 20, "ag")
mk(h40 / ".claude/plugins/cache/mkt/cl-pack/skills", 20, "cl")
mk(h40 / ".claude/plugins/marketplaces/uninstalled/skills", 30, "decoy")
mk(h40 / ".gemini/config/plugins/dis-pack/skills", 20, "dis")
(h40 / ".claude/settings.json").write_text(json.dumps({"enabledPlugins": {"cl-pack@mkt": True}}), encoding="utf-8")
(h40 / ".gemini/config/config.json").write_text(json.dumps({"plugins": {"dis-pack": {"enabled": False}}}), encoding="utf-8")
mk(h10 / ".gemini/config/skills", 10, "en")
mk(h10 / ".gemini/config/plugins/dis-pack/skills", 40, "dis")
(h10 / ".gemini/config/config.json").write_text(json.dumps({"plugins": {"dis-pack": {"enabled": False}}}), encoding="utf-8")
PYEOF

run_vb "$H_P40" "" ""; rc40_def=$VB_RC; err40_def=$VB_ERR
run_vb "$H_P40" "" "" --strict-footprint; rc40_str=$VB_RC; err40_str=$VB_ERR
run_vb "$H_P10" "" "" --strict-footprint; rc10_str=$VB_RC; out10_str=$VB_OUT; err10_str=$VB_ERR
if [ "$rc40_def" -eq 0 ] && [[ "$err40_def" == *"WARN:"* ]] && [[ "$err40_def" == *"count=40"* ]] && [[ "$err40_def" != *"count=90"* ]] \
    && [ "$rc40_str" -eq 1 ] && [[ "$err40_str" == *"FAIL:"* ]] && [[ "$err40_str" == *"count=40"* ]] \
    && [ "$rc10_str" -eq 0 ] && [[ "$out10_str" == *"PASS: verify_budgets.py"* ]] && [ -z "$err10_str" ]; then
    pass "S23.5b(p06-parity): 40 enabled (+30 decoys +20 disabled) counts 40 (WARN/strict FAIL); 10 enabled +40 disabled passes strict"
else
    fail "S23.5b(p06-parity): failed (rc=$rc40_def/$rc40_str/$rc10_str errs='$err40_def' | '$err40_str' | '$err10_str')"
fi

# Missing & invalid context-budgets.json fall back cleanly to defaults (60/4000/24000/8)
POL_MISS="$TMP_DIR/pol_missing"; mkdir -p "$POL_MISS"
POL_INV="$TMP_DIR/pol_invalid"; mkdir -p "$POL_INV"
printf '{"max_skill_lines":true,"max_skill_bytes":0,"max_sdlc_skills_total_bytes":"bad","max_global_mcps_fail":-3}\n' > "$POL_INV/context-budgets.json"
H_FB8="$(make_synced_home vb_fb8)"; cp "$H_MCP8/.gemini/config/mcp_config.json" "$H_FB8/.gemini/config/mcp_config.json"
H_FB9="$(make_synced_home vb_fb9)"; cp "$H_MCP9/.gemini/config/mcp_config.json" "$H_FB9/.gemini/config/mcp_config.json"
cp -r "$H_MCP9/.gemini/config/plugins/extra-mcp" "$H_FB9/.gemini/config/plugins/extra-mcp"
H_FBSK="$(make_synced_home vb_fb_sk)"
run_vb "$H_FB8" "" "$POL_MISS"; rcf_m8=$VB_RC; errf_m8=$VB_ERR
run_vb "$H_FB9" "" "$POL_MISS"; rcf_m9=$VB_RC; errf_m9=$VB_ERR
run_vb "$H_FB8" "" "$POL_INV"; rcf_i8=$VB_RC; errf_i8=$VB_ERR
run_vb "$H_FB9" "" "$POL_INV"; rcf_i9=$VB_RC; errf_i9=$VB_ERR
run_vb "$H_FBSK" "$PLUG_LINES" "$POL_INV"; rcf_il=$VB_RC; errf_il=$VB_ERR
run_vb "$H_FBSK" "$PLUG_BYTES" "$POL_INV"; rcf_ib=$VB_RC; errf_ib=$VB_ERR
run_vb "$H_FBSK" "$PLUG_TOTAL" "$POL_INV"; rcf_it=$VB_RC; errf_it=$VB_ERR
if [ "$rcf_m8" -eq 0 ] && [[ "$errf_m8" == *"WARN:"* ]] && [ "$rcf_m9" -eq 1 ] && [[ "$errf_m9" == *"max_global_mcps_fail=8 (9)"* ]] \
    && [ "$rcf_i8" -eq 0 ] && [[ "$errf_i8" == *"WARN:"* ]] && [ "$rcf_i9" -eq 1 ] && [[ "$errf_i9" == *"max_global_mcps_fail=8 (9)"* ]] \
    && [ "$rcf_il" -eq 1 ] && [[ "$errf_il" == *"max_skill_lines=60 (61 lines)"* ]] \
    && [ "$rcf_ib" -eq 1 ] && [[ "$errf_ib" == *"max_skill_bytes=4000"* ]] \
    && [ "$rcf_it" -eq 1 ] && [[ "$errf_it" == *"max_sdlc_skills_total_bytes=24000"* ]]; then
    pass "S23.5b(fallback): missing/invalid context-budgets.json falls back cleanly to 60/4000/24000/8 defaults"
else
    fail "S23.5b(fallback): failed (rc=$rcf_m8/$rcf_m9/$rcf_i8/$rcf_i9/$rcf_il errs='$errf_m9' | '$errf_i9' | '$errf_il')"
fi

# --- Section 4: S29.1a Exact Catalog & 18-Route Ladder Assertions ---

s29_pol_err="$TMP_DIR/s29_pol_err.txt"
set +e
python3 -I -B - "$REPO_ROOT/policies/model-routing.json" 2>"$s29_pol_err" << 'PYEOF'
import json, sys
from pathlib import Path

data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
req_gemini = {
    "gemini-helium-low", "gemini-helium-medium", "gemini-helium-high", "gemini-helium-xhigh",
    "gemini-4-hydrogen-low", "gemini-4-hydrogen-medium", "gemini-4-hydrogen-high", "gemini-4-hydrogen-xhigh",
    "gemini-4-neon-low", "gemini-4-neon-medium", "gemini-4-neon-high", "gemini-4-neon-xhigh",
    "gemini-4-carbon-low", "gemini-4-carbon-medium", "gemini-4-carbon-high",
    "gemini-pro-orchestrator", "gemini-pro-orchestrator-neon",
}
req_claude = {
    "haiku", "sonnet", "opus", "fable",
    "claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5",
    "claude-sonnet-5-6", "claude-opus-5-6", "claude-fable-5-2",
}
missing_g = sorted(req_gemini - set(data["agents"]["gemini"]["known_models"]))
missing_c = sorted(req_claude - set(data["agents"]["claude"]["known_models"]))
if missing_g or missing_c:
    raise AssertionError(f"missing known_models: gemini={missing_g} claude={missing_c}")

expected_routes = {
    "1": {
        "builder":      {"gemini": {"model": "gemini-helium-low",            "effort": None}, "claude": {"model": "haiku",  "effort": "low"}},
        "verifier":     {"gemini": {"model": "gemini-helium-medium",         "effort": None}, "claude": {"model": "haiku",  "effort": "medium"}},
        "orchestrator": {"gemini": {"model": "gemini-helium-low",            "effort": None}, "claude": {"model": "haiku",  "effort": "low"}},
    },
    "2": {
        "builder":      {"gemini": {"model": "gemini-4-neon-medium",         "effort": None}, "claude": {"model": "sonnet", "effort": "medium"}},
        "verifier":     {"gemini": {"model": "gemini-4-carbon-medium",       "effort": None}, "claude": {"model": "opus",   "effort": "medium"}},
        "orchestrator": {"gemini": {"model": "gemini-pro-orchestrator-neon", "effort": None}, "claude": {"model": "sonnet", "effort": "medium"}},
    },
    "3": {
        "builder":      {"gemini": {"model": "gemini-4-neon-high",           "effort": None}, "claude": {"model": "opus",   "effort": "medium"}},
        "verifier":     {"gemini": {"model": "gemini-4-carbon-high",         "effort": None}, "claude": {"model": "opus",   "effort": "high"}},
        "orchestrator": {"gemini": {"model": "gemini-pro-orchestrator",      "effort": None}, "claude": {"model": "opus",   "effort": "medium"}},
    },
}
if data["routes"] != expected_routes:
    raise AssertionError(f"routes mismatch:\ngot={json.dumps(data['routes'], sort_keys=True)}\nwant={json.dumps(expected_routes, sort_keys=True)}")

challenge = {"gemini": {"model": "gemini-4-neon-high", "effort": None}, "claude": {"model": "sonnet", "effort": "high"}}
medium = {"gemini": {"model": "gemini-4-carbon-medium", "effort": None}, "claude": {"model": "opus", "effort": "medium"}}
specialists = ("cloud-iac-audit", "data-migration-review", "devops-container-review", "perf-sre-review", "security-audit")
expected_prompt_routes = {"architect/spec-challenge": {"2": challenge, "3": challenge}}
expected_prompt_routes |= {f"reviewer/{name}": {"3": medium} for name in specialists}  # Tier 2 is medium in routes.
if data.get("prompt_routes") != expected_prompt_routes:
    raise AssertionError(f"prompt_routes mismatch: got={data.get('prompt_routes')!r} want={expected_prompt_routes!r}")
PYEOF
s29_pol_rc=$?
set -e
if [ "$s29_pol_rc" -eq 0 ]; then
    pass "S29.1a/S31.1: policies/model-routing.json has exact catalog, all 18 routes and the challenge and specialist prompt_routes"
else
    fail "S29.1a: policy catalog/route mismatch (rc=$s29_pol_rc, err='$(cat "$s29_pol_err")')"
fi

# --- S32.6a: the specialists run at medium effort in both tiers; `--effort high` still selects high ---
s32_bad=""
s32_route() { # s32_route <expected flags> <agent> <args...>
    local want="$1" out; shift
    out="$(AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-delegate" "$@" --dry-run Probe 2>&1)" || s32_bad="$s32_bad [$* failed]"
    [[ "$out" == *"$want "* ]] || s32_bad="$s32_bad [$*: $out]"
}
while read -r id; do
    for tier in 2 3; do
        s32_route "--model gemini-4-carbon-medium" gemini --prompt-id "$id" --tier "$tier"
        s32_route "--model opus --effort medium" claude --prompt-id "$id" --tier "$tier"
    done
done < <(jq -r '.specialists[].prompt' "$REPO_ROOT/policies/review-specialists.json")
for id in reviewer/finding-adjudication reviewer/adversarial-diff-review; do
    s32_route "--model gemini-4-carbon-high" gemini --prompt-id "$id" --tier 2 --effort high
    s32_route "--model opus --effort high" claude --prompt-id "$id" --tier 2 --effort high
done
if [ -z "$s32_bad" ]; then pass "S32.6a: specialists use medium effort in Tier 2 and Tier 3"; else fail "S32.6a:$s32_bad"; fi

# --- Section 5: S29.3a/S29.3b Prompt model_targets & Docs/Skill Sync ---

s29_sync_err="$TMP_DIR/s29_sync_err.txt"
set +e
python3 -I -B - "$REPO_ROOT" 2>"$s29_sync_err" << 'PYEOF'
import sys
from pathlib import Path
import yaml

root = Path(sys.argv[1])
verifier_targets = ["opus", "gemini-4-carbon-high"]
specialist_targets = ["opus", "gemini-4-carbon-medium"]
expected_prompts = {
    "architect/adr-draft.md": verifier_targets,
    "architect/reverse-spec.md": verifier_targets,
    "architect/spec-challenge.md": ["sonnet", "gemini-4-neon-high"],
    "architect/threat-model-stride.md": verifier_targets,
    "builder/hotfix-tier1.md": ["haiku", "gemini-helium-low"],
    "builder/tdd-slice.md": ["sonnet", "opus", "gemini-4-neon-medium", "gemini-4-neon-high"],
    "product/brief.md": verifier_targets,
    "qa/browser-e2e.md": ["haiku", "sonnet", "gemini-helium-low", "gemini-4-neon-medium"],
    "reviewer/adversarial-diff-review.md": verifier_targets,
    "reviewer/cloud-iac-audit.md": specialist_targets,
    "reviewer/compat-probe.md": verifier_targets,
    "reviewer/data-migration-review.md": specialist_targets,
    "reviewer/devops-container-review.md": specialist_targets,
    "reviewer/devsecops-audit.md": verifier_targets,
    "reviewer/finding-adjudication.md": verifier_targets,
    "reviewer/health-audit.md": verifier_targets,
    "reviewer/perf-sre-review.md": specialist_targets,
    "reviewer/security-audit.md": specialist_targets,
    "ux/a11y-audit.md": verifier_targets,
}
prompts_dir = root / "prompts"
actual_files = sorted(p.relative_to(prompts_dir).as_posix() for p in prompts_dir.rglob("*.md") if p.name != "README.md")
if actual_files != sorted(expected_prompts.keys()):
    raise AssertionError(f"prompt file list mismatch: got={actual_files} want={sorted(expected_prompts.keys())}")
for rel, want in expected_prompts.items():
    lines = (prompts_dir / rel).read_text(encoding="utf-8").splitlines()
    end = lines.index("---", 1)
    fm = yaml.safe_load("\n".join(lines[1:end]))
    got = fm.get("model_targets")
    if got != want:
        raise AssertionError(f"prompts/{rel}: model_targets got={got!r} want={want!r}")

gr = (root / "GLOBAL_RULES.md").read_text(encoding="utf-8")
if "Claude 5.6 / Haiku 5.5" not in gr:
    raise AssertionError("GLOBAL_RULES.md missing 'Claude 5.6 / Haiku 5.5'")

gl = (root / "GLOSSARY.md").read_text(encoding="utf-8")
for tok in ("Gemini 4 Carbon", "Claude Opus 5.6", "Claude Sonnet 5.6", "Helium"):
    if tok not in gl:
        raise AssertionError(f"GLOSSARY.md missing {tok!r}")

sk = (root / "plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md").read_text(encoding="utf-8")
for tok in ("Gemini Helium", "Haiku 5.5", "Gemini 4 Neon", "Gemini 4 Carbon", "Sonnet 5.6", "Opus 5.6", "no `xhigh`"):
    if tok not in sk:
        raise AssertionError(f"sdlc-model-router/SKILL.md missing {tok!r}")
PYEOF
s29_sync_rc=$?
set -e
if [ "$s29_sync_rc" -eq 0 ]; then
    pass "S29.3a/S29.3b: all 19 prompts, GLOBAL_RULES.md, GLOSSARY.md, and sdlc-model-router/SKILL.md match realigned ladder"
else
    fail "S29.3a/S29.3b: prompt/docs/skill sync mismatch (rc=$s29_sync_rc, err='$(cat "$s29_sync_err")')"
fi

# --- S31.8: no rule calls a review by the other vendor mandatory ---
set +e
s31_out="$(python3 -B - "$REPO_ROOT" 2>&1 << 'PYEOF'
import re, sys
from pathlib import Path

root = Path(sys.argv[1])
skills = [f"plugins/sdlc-studio/skills/sdlc-{name}/SKILL.md"
          for name in ("model-router", "orchestrator", "intake-and-spec", "tdd-builder")]
files = ["GLOBAL_RULES.md", "rules/GEMINI.md", "rules/claude-workflow-block.md", "GLOSSARY.md",
         "templates/GLOSSARY.md", "templates/GEMINI.md", *skills]
text = {name: re.sub(r"\s+", " ", (root / name).read_text(encoding="utf-8")) for name in files}
mandatory = re.compile(r"(cross|opposite|other)[- ]vendor|cross(ing)? vendors?|(from|by) the other vendor|<other vendor>", re.I)
errors = [f"{name}: {match.group(0)!r}" for name in files if (match := mandatory.search(text[name]))]
errors += [f"{name}: fixed reviewer" for name in skills if re.search(r"--reviewer (?!auto\b)", text[name])]
for name in ("GLOBAL_RULES.md", skills[0]):
    for token in ("vendor that is not the author", "no quota", "same-vendor Tier 3 audit", "human"):
        if token not in text[name]:
            errors.append(f"{name}: missing {token!r}")
for token in ("(`Gemini 4 Carbon` `medium` / `Opus 5.6` `medium`)", "(`Gemini 4 Carbon` `high` / `Opus 5.6` `high`)",
              "`Gemini 4 Neon` `high` / `Sonnet 5.6` `high`"):
    if token not in text[skills[0]]:
        errors.append(f"{skills[0]}: missing {token!r}")
for token in ("review-specialists.json", "reviewer/finding-adjudication", "Specialists run on `Gemini 4 Carbon` `medium` / `Opus 5.6` `medium`"):  # S32.7a
    if token not in text[skills[0]]:
        errors.append(f"{skills[0]}: missing {token!r}")
adr = root / "docs/adr/0013-flexible-reviewer.md"
adr_text = adr.read_text(encoding="utf-8") if adr.is_file() else ""
for token in ("ADR 0008", "## Decision", "## Alternatives Considered", "independence"):
    if token not in adr_text:
        errors.append(f"{adr.name}: missing {token!r}")
print("\n".join(errors))
sys.exit(bool(errors))
PYEOF
)"
s31_rc=$?
set -e
if [ "$s31_rc" -eq 0 ]; then
    pass "S31.8a/S31.8b: the rules prefer the other vendor without requiring it, and ADR 0013 records why"
else
    fail "S31.8a/S31.8b: rules or ADR out of date: $s31_out"
fi

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
