#!/usr/bin/env bash
# Spec 024 verification suite: S24.1 mcp-allowlist, AGENTS.md governance,
# and retired-codegraph schema gate.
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

# --- Section 1: S24.1a policies/mcp-allowlist.json & AGENTS.md Governance ---

s24_1a_err="$TMP_DIR/s24_1a_err.txt"
set +e
python3 -I -B - "$REPO_ROOT/policies/mcp-allowlist.json" "$REPO_ROOT/AGENTS.md" 2>"$s24_1a_err" << 'PYEOF'
import json, re, sys
from pathlib import Path

mcp_path = Path(sys.argv[1])
agents_path = Path(sys.argv[2])

raw_mcp = mcp_path.read_text(encoding="utf-8")
assert "codegraph" not in raw_mcp.lower(), "codegraph still present in mcp-allowlist.json"
mdata = json.loads(raw_mcp)
expected_agents = ["codebase-memory", "context7", "engram"]
expected_clis = ["codebase-memory-mcp", "engram"]
assert mdata.get("schema_version") == 1, f"schema_version={mdata.get('schema_version')!r}"
assert mdata.get("agents", {}).get("antigravity") == expected_agents, f"antigravity={mdata.get('agents', {}).get('antigravity')!r}"
assert mdata.get("agents", {}).get("claude") == expected_agents, f"claude={mdata.get('agents', {}).get('claude')!r}"
assert mdata.get("known_local_clis") == expected_clis, f"known_local_clis={mdata.get('known_local_clis')!r}"

agents_txt = agents_path.read_text(encoding="utf-8")
hrs_match = re.search(r"## High-Risk Surfaces\n(.*?)(?:\n## |\Z)", agents_txt, re.S)
assert hrs_match, "AGENTS.md missing ## High-Risk Surfaces section"
hrs_body = hrs_match.group(1)
assert "rules/codebase-memory-compact.md" in hrs_body, "AGENTS.md High-Risk Surfaces missing rules/codebase-memory-compact.md"
assert "bin/lib/codebase_memory_migrate.py" in hrs_body, "AGENTS.md High-Risk Surfaces missing bin/lib/codebase_memory_migrate.py"
assert "9 SDLC skills" in agents_txt and "8 SDLC skills" not in agents_txt, "AGENTS.md must reference '9 SDLC skills'"
never_match = re.search(r"- \*\*Never:\*\*\n(.*?)(?:\n## |\Z)", agents_txt, re.S)
assert never_match, "AGENTS.md missing Boundaries -> Never section"
never_body = never_match.group(1)
assert "migrate-codebase-memory --apply" in never_body, "AGENTS.md Never section missing migrate-codebase-memory --apply rule"
PYEOF
s24_1a_rc=$?
set -e
if [ "$s24_1a_rc" -eq 0 ]; then
    pass "S24.1a: mcp-allowlist.json symmetric schema and AGENTS.md governance rules"
else
    fail "S24.1a: mcp-allowlist.json / AGENTS.md check failed ($(cat "$s24_1a_err"))"
fi

# --- Section 2: S24.1b mcp-allowlist.json Policy Validation ---

valid_out="$TMP_DIR/valid_out.txt"
valid_err="$TMP_DIR/valid_err.txt"
set +e
env -u AI_WORKFLOW_POLICIES_DIR python3 -B "$VALIDATOR" --policies >"$valid_out" 2>"$valid_err"
valid_rc=$?
set -e
if [ "$valid_rc" -eq 0 ] && grep -Fq "mcp-allowlist.json" "$valid_out"; then
    pass "S24.1b: valid repo policies/ passes validate_schemas.py --policies"
else
    fail "S24.1b: valid repo policies/ failed (rc=$valid_rc, stdout='$(cat "$valid_out")', stderr='$(cat "$valid_err")')"
fi

make_policy_fixture "mcp_cg_claude" "mcp-allowlist.json" 'data["agents"]["claude"].append("codegraph")'
assert_policy_fail \
    "S24.1b: codegraph in agents.claude rejected" \
    "$TMP_DIR/mcp_cg_claude" \
    "FAIL: mcp-allowlist.json:"

make_policy_fixture "mcp_cg_cli" "mcp-allowlist.json" 'data["known_local_clis"].append("codegraph")'
assert_policy_fail \
    "S24.1b: codegraph in known_local_clis rejected" \
    "$TMP_DIR/mcp_cg_cli" \
    "FAIL: mcp-allowlist.json:"

make_policy_fixture "mcp_no_cbm_ag" "mcp-allowlist.json" 'data["agents"]["antigravity"] = ["context7", "engram"]'
assert_policy_fail \
    "S24.1b: missing codebase-memory in agents.antigravity rejected" \
    "$TMP_DIR/mcp_no_cbm_ag" \
    "FAIL: mcp-allowlist.json:"

make_policy_fixture "mcp_no_cbm_cl" "mcp-allowlist.json" 'data["agents"]["claude"] = ["context7", "engram"]'
assert_policy_fail \
    "S24.1b: missing codebase-memory in agents.claude rejected" \
    "$TMP_DIR/mcp_no_cbm_cl" \
    "FAIL: mcp-allowlist.json:"

make_policy_fixture "mcp_no_cli" "mcp-allowlist.json" 'data["known_local_clis"] = ["engram"]'
assert_policy_fail \
    "S24.1b: missing codebase-memory-mcp in known_local_clis rejected" \
    "$TMP_DIR/mcp_no_cli" \
    "FAIL: mcp-allowlist.json:"

make_policy_fixture "mcp_empty_str" "mcp-allowlist.json" 'data["agents"]["claude"].append("")'
assert_policy_fail \
    "S24.1b: empty string in agents.claude rejected" \
    "$TMP_DIR/mcp_empty_str" \
    "FAIL: mcp-allowlist.json:"

make_policy_fixture "mcp_non_str" "mcp-allowlist.json" 'data["known_local_clis"].append(42)'
assert_policy_fail \
    "S24.1b: non-string in known_local_clis rejected" \
    "$TMP_DIR/mcp_non_str" \
    "FAIL: mcp-allowlist.json:"

make_policy_fixture "mcp_dup" "mcp-allowlist.json" 'data["agents"]["antigravity"].append("engram")'
assert_policy_fail \
    "S24.1b: duplicate entry in agents.antigravity rejected" \
    "$TMP_DIR/mcp_dup" \
    "FAIL: mcp-allowlist.json:"

# --- Section 3: S24.1b validate_no_retired_codegraph Gate ---

cg_unit_err="$TMP_DIR/cg_unit_err.txt"
set +e
python3 -I -B - "$VALIDATOR" "$REPO_ROOT" "$TMP_DIR/cg_unit" 2>"$cg_unit_err" << 'PYEOF'
import importlib.util, shutil, sys
from pathlib import Path

validator_path = Path(sys.argv[1])
repo_root = Path(sys.argv[2])
work_dir = Path(sys.argv[3])
work_dir.mkdir(parents=True, exist_ok=True)

spec = importlib.util.spec_from_file_location("validate_schemas", validator_path)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

assert hasattr(mod, "validate_no_retired_codegraph"), "validate_no_retired_codegraph missing"

cases = [
    ("policy.json", repo_root / "policies/role-permissions.json", "\n// codegraph\n", "codegraph"),
    ("SKILL.md", repo_root / "plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md", "\nUse codegraph_explore here.\n", "codegraph"),
    ("adversarial-verifier.md", repo_root / "plugins/sdlc-studio/agents/adversarial-verifier.md", "\nCall mcp__codegraph__foo.\n", "codegraph"),
    ("spec-challenge.md", repo_root / "prompts/architect/spec-challenge.md", "\nLegacy CODEGRAPH check.\n", "CODEGRAPH"),
    ("GEMINI.md", repo_root / "rules/GEMINI.md", "\nRun codegraph_explore.\n", "codegraph"),
    ("GLOSSARY.md", repo_root / "GLOSSARY.md", "\n- mcp__codegraph__search\n", "codegraph"),
]

for fname, src, append_line, expected_tok in cases:
    dst = work_dir / fname
    shutil.copy2(src, dst)
    clean_errs = mod.validate_no_retired_codegraph([dst])
    if clean_errs:
        raise AssertionError(f"clean copy of {fname} unexpectedly failed: {clean_errs}")
    dst.write_text(dst.read_text(encoding="utf-8") + append_line, encoding="utf-8")
    errs = mod.validate_no_retired_codegraph([dst])
    joined = "\n".join(errs)
    if not errs or f"{fname}:" not in joined or f"retired codegraph token '{expected_tok}'" not in joined:
        raise AssertionError(f"mutated {fname} failed: expected file:line + token '{expected_tok}', got {errs!r}")
PYEOF
cg_unit_rc=$?
set -e
if [ "$cg_unit_rc" -eq 0 ]; then
    pass "S24.1b: validate_no_retired_codegraph catches codegraph, codegraph_explore, and mcp__codegraph__foo across active surfaces"
else
    fail "S24.1b: validate_no_retired_codegraph unit test failed ($(cat "$cg_unit_err"))"
fi

# CLI --skills negative test
TMP_PLUG_CG="$TMP_DIR/plugin_cg"
cp -r "$REPO_ROOT/plugins/sdlc-studio" "$TMP_PLUG_CG"
printf '\n- Legacy: mcp__codegraph__search\n' >> "$TMP_PLUG_CG/agents/adversarial-verifier.md"
cg_sk_err="$TMP_DIR/cg_sk_err.txt"
set +e
AI_WORKFLOW_PLUGIN_DIR="$TMP_PLUG_CG" python3 -B "$VALIDATOR" --skills >/dev/null 2>"$cg_sk_err"
cg_sk_rc=$?
set -e
if [ "$cg_sk_rc" -eq 1 ] && grep -Fq "adversarial-verifier.md:" "$cg_sk_err" && grep -Fq "retired codegraph token" "$cg_sk_err"; then
    pass "S24.1b: validate_schemas.py --skills rejects retired codegraph token in agents/*.md"
else
    fail "S24.1b: --skills retired codegraph negative test failed (rc=$cg_sk_rc, stderr='$(cat "$cg_sk_err")')"
fi

# CLI --prompts negative test
TMP_PROMPTS_CG="$TMP_DIR/prompts_cg"
cp -r "$REPO_ROOT/prompts" "$TMP_PROMPTS_CG"
printf '\nUse codegraph_explore.\n' >> "$TMP_PROMPTS_CG/architect/spec-challenge.md"
cg_pr_err="$TMP_DIR/cg_pr_err.txt"
set +e
AI_WORKFLOW_PROMPTS_DIR="$TMP_PROMPTS_CG" python3 -B "$VALIDATOR" --prompts >/dev/null 2>"$cg_pr_err"
cg_pr_rc=$?
set -e
if [ "$cg_pr_rc" -eq 1 ] && grep -Fq "spec-challenge.md:" "$cg_pr_err" && grep -Fq "retired codegraph token" "$cg_pr_err"; then
    pass "S24.1b: validate_schemas.py --prompts rejects retired codegraph token in prompts/**/*.md"
else
    fail "S24.1b: --prompts retired codegraph negative test failed (rc=$cg_pr_rc, stderr='$(cat "$cg_pr_err")')"
fi

# Default mode passes despite historical codegraph references in specs/, docs/adr/, tests/test_t1_prompts.sh
def_out="$TMP_DIR/def_out.txt"
def_err="$TMP_DIR/def_err.txt"
set +e
python3 -B "$VALIDATOR" >"$def_out" 2>"$def_err"
def_rc=$?
set -e
if [ "$def_rc" -eq 0 ]; then
    pass "S24.1b: validate_schemas.py default mode passes while excluding historical docs/adr/, specs/, tests/test_t1_prompts.sh"
else
    fail "S24.1b: validate_schemas.py default mode failed (rc=$def_rc, stderr='$(cat "$def_err")')"
fi

echo ""
echo "test_codebase_memory.sh summary: $PASS_COUNT passed, $FAIL_COUNT failed"
[ "$FAIL_COUNT" -eq 0 ]
