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
assert "10 SDLC skills" in agents_txt and "9 SDLC skills" not in agents_txt, "AGENTS.md must reference '10 SDLC skills'"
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

# --- Section 4: S24.2a rules/codebase-memory-compact.md & rules/*.md Anti-Duplication ---

CBM_RULE="$REPO_ROOT/rules/codebase-memory-compact.md"
s24_2a_err="$TMP_DIR/s24_2a_err.txt"
set +e
python3 -I -B - "$CBM_RULE" 2>"$s24_2a_err" << 'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1])
assert p.is_file(), f"missing {p}"
txt = p.read_text(encoding="utf-8")
lc = len(txt.splitlines())
bc = len(txt.encode("utf-8"))
assert lc <= 25, f"exceeds 25 lines ({lc})"
assert bc <= 1500, f"exceeds 1500 bytes ({bc})"
assert "codegraph" not in txt.lower(), "retired codegraph token present"
for tok in (
    "list_projects",
    "index_status",
    "get_architecture",
    "search_graph",
    "get_code_snippet",
    "trace_path",
    "query_graph",
    "detect_changes",
    "ignore_worktrees",
    "index_repository",
    "manage_adr",
    "docs/adr/",
    "Engram",
):
    assert tok in txt, f"missing required token: {tok}"
PYEOF
s24_2a_rc=$?
set -e
if [ "$s24_2a_rc" -eq 0 ]; then
    pass "S24.2a: rules/codebase-memory-compact.md exists within <=25 lines / <=1500 B and covers required protocol"
else
    fail "S24.2a: rules/codebase-memory-compact.md content/cap check failed ($(cat "$s24_2a_err"))"
fi

# Negative anti-duplication test: inject >=50-char GLOBAL_RULES.md prose line into temp AI_WORKFLOW_RULES_DIR
TMP_RULES_DUP="$TMP_DIR/rules_dup"
mkdir -p "$TMP_RULES_DUP"
cp "$REPO_ROOT"/rules/*.md "$TMP_RULES_DUP/" 2>/dev/null || true
DUP_LINE="$(python3 -I -B - "$REPO_ROOT/GLOBAL_RULES.md" << 'PYEOF'
import re, sys
from pathlib import Path

for line in Path(sys.argv[1]).read_text(encoding="utf-8").splitlines():
    s = line.strip()
    if not s or s.startswith("#") or s.startswith("|") or s.startswith("---") or s.startswith("```"):
        continue
    norm = re.sub(r"\s+", " ", s)
    if len(norm) >= 50:
        print(s)
        break
PYEOF
)"
printf '\n%s\n' "$DUP_LINE" >> "$TMP_RULES_DUP/codebase-memory-compact.md"
dup_err="$TMP_DIR/dup_err.txt"
set +e
AI_WORKFLOW_RULES_DIR="$TMP_RULES_DUP" python3 -B "$VALIDATOR" --no-duplication >/dev/null 2>"$dup_err"
dup_rc=$?
set -e
if [ "$dup_rc" -eq 1 ] && grep -Fq "codebase-memory-compact.md" "$dup_err" && grep -Fq "Duplicate prose" "$dup_err"; then
    pass "S24.2a: validate_schemas.py --no-duplication rejects >=50-char GLOBAL_RULES.md prose in rules/*.md"
else
    fail "S24.2a: rules/*.md anti-duplication negative test failed (rc=$dup_rc, stderr='$(cat "$dup_err")')"
fi

# --- Section 5: S24.2b sync-links for codebase-memory-compact.md ---

TMP_H_SYNC="$TMP_DIR/home_sync"
mkdir -p "$TMP_H_SYNC"
if HOME="$TMP_H_SYNC" "$REPO_ROOT/bin/ai-workflow" sync-links >/dev/null 2>&1; then
    link_dst="$TMP_H_SYNC/.gemini/config/rules/ai-workflow-03-codebase-memory.md"
    claude_dst="$TMP_H_SYNC/.claude/CLAUDE.md"
    mtime_1="$(stat -c %Y "$claude_dst")"
    idem_out="$(HOME="$TMP_H_SYNC" "$REPO_ROOT/bin/ai-workflow" sync-links 2>&1 || true)"
    mtime_2="$(stat -c %Y "$claude_dst")"
    if [ -L "$link_dst" ] \
        && [ "$(readlink -f "$link_dst")" = "$(readlink -f "$CBM_RULE")" ] \
        && grep -Fq "<!-- ai-workflow:codebase-memory:start -->" "$claude_dst" \
        && grep -Fq "<!-- ai-workflow:codebase-memory:end -->" "$claude_dst" \
        && printf '%s\n' "$idem_out" | grep -Fq "STATUS: OK (0 changes)" \
        && [ "$mtime_1" = "$mtime_2" ]; then
        pass "S24.2b: sync-links links ai-workflow-03-codebase-memory.md, embeds block in CLAUDE.md, and is idempotent"
    else
        fail "S24.2b: sync-links assertions failed (link=$(readlink -f "$link_dst" 2>/dev/null || echo none), idem='$idem_out')"
    fi
else
    fail "S24.2b: sync-links failed on throwaway HOME"
fi

# --- Section 6: S24.2b verify_budgets.py Caps, AI_WORKFLOW_RULES_DIR & UnicodeDecodeError ---

BUDGETS="$REPO_ROOT/tests/verify_budgets.py"

assert_budget_fail() {
    local label="$1"
    local rules_dir="$2"
    local expected_err="$3"
    local err_f="$TMP_DIR/budget_err.txt"
    local rc=0
    set +e
    HOME="$TMP_H_SYNC" AI_WORKFLOW_RULES_DIR="$rules_dir" python3 -B "$BUDGETS" >/dev/null 2>"$err_f"
    rc=$?
    set -e
    if [ "$rc" -eq 1 ] && grep -Fq -- "$expected_err" "$err_f" && ! grep -Fq "Traceback" "$err_f"; then
        pass "$label"
    else
        fail "$label (rc=$rc, expected='$expected_err', stderr='$(cat "$err_f")')"
    fi
}

# Missing codebase-memory-compact.md
TMP_R_MISS="$TMP_DIR/rules_miss"
mkdir -p "$TMP_R_MISS"
cp "$REPO_ROOT"/rules/*.md "$TMP_R_MISS/" 2>/dev/null || true
rm -f "$TMP_R_MISS/codebase-memory-compact.md"
assert_budget_fail \
    "S24.2b: verify_budgets.py fails when rules/codebase-memory-compact.md is missing" \
    "$TMP_R_MISS" \
    "Missing rules/codebase-memory-compact.md"

# >25 lines
TMP_R_LINES="$TMP_DIR/rules_lines"
mkdir -p "$TMP_R_LINES"
cp "$REPO_ROOT"/rules/*.md "$TMP_R_LINES/" 2>/dev/null || true
python3 -I -B - "$TMP_R_LINES/codebase-memory-compact.md" << 'PYEOF'
import sys
from pathlib import Path
Path(sys.argv[1]).write_text("\n".join(f"line {i}" for i in range(1, 27)) + "\n", encoding="utf-8")
PYEOF
assert_budget_fail \
    "S24.2b: verify_budgets.py fails when rules/codebase-memory-compact.md exceeds 25 lines" \
    "$TMP_R_LINES" \
    "rules/codebase-memory-compact.md: exceeds 25 lines"

# >1500 UTF-8 bytes
TMP_R_BYTES="$TMP_DIR/rules_bytes"
mkdir -p "$TMP_R_BYTES"
cp "$REPO_ROOT"/rules/*.md "$TMP_R_BYTES/" 2>/dev/null || true
python3 -I -B - "$TMP_R_BYTES/codebase-memory-compact.md" << 'PYEOF'
import sys
from pathlib import Path
Path(sys.argv[1]).write_text(("x" * 160 + "\n") * 10, encoding="utf-8")
PYEOF
assert_budget_fail \
    "S24.2b: verify_budgets.py fails when rules/codebase-memory-compact.md exceeds 1500 bytes" \
    "$TMP_R_BYTES" \
    "rules/codebase-memory-compact.md: exceeds 1500 bytes"

# Invalid UTF-8 bytes (UnicodeDecodeError safety)
TMP_R_BADUTF="$TMP_DIR/rules_badutf"
mkdir -p "$TMP_R_BADUTF"
cp "$REPO_ROOT"/rules/*.md "$TMP_R_BADUTF/" 2>/dev/null || true
python3 -I -B - "$TMP_R_BADUTF/codebase-memory-compact.md" << 'PYEOF'
import sys
from pathlib import Path
Path(sys.argv[1]).write_bytes(b"\xff\xfe\x00invalid-utf8\n")
PYEOF
assert_budget_fail \
    "S24.2b: verify_budgets.py catches UnicodeDecodeError cleanly on invalid UTF-8 rule file" \
    "$TMP_R_BADUTF" \
    "rules/codebase-memory-compact.md:"

# Invalid UTF-8 in JSON config does not crash _load_json_dict
TMP_H_BADJSON="$TMP_DIR/home_badjson"
cp -a "$TMP_H_SYNC" "$TMP_H_BADJSON"
python3 -I -B - "$TMP_H_BADJSON/.gemini/config/mcp_config.json" << 'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1])
p.parent.mkdir(parents=True, exist_ok=True)
p.write_bytes(b"\xff\xfe\x00not-utf8-json")
PYEOF
bj_err="$TMP_DIR/bj_err.txt"
set +e
HOME="$TMP_H_BADJSON" python3 -B "$BUDGETS" >/dev/null 2>"$bj_err"
bj_rc=$?
set -e
if [ "$bj_rc" -eq 0 ] && ! grep -Fq "Traceback" "$bj_err"; then
    pass "S24.2b: verify_budgets.py catches UnicodeDecodeError cleanly in JSON config loader"
else
    fail "S24.2b: verify_budgets.py JSON UnicodeDecodeError check failed (rc=$bj_rc, stderr='$(cat "$bj_err")')"
fi

# --- Section 7: S24.3a & S24.3b sdlc-code-intelligence Skill & Verifier Graph Allowlist ---

s24_3_err="$TMP_DIR/s24_3_err.txt"
set +e
python3 -I -B - "$VALIDATOR" "$REPO_ROOT/plugins/sdlc-studio" 2>"$s24_3_err" << 'PYEOF'
import importlib.util, json, sys
from pathlib import Path

validator_path = Path(sys.argv[1])
plugin_dir = Path(sys.argv[2])

spec = importlib.util.spec_from_file_location("validate_schemas", validator_path)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

expected_ro = (
    "search_graph",
    "get_code_snippet",
    "trace_path",
    "detect_changes",
    "get_architecture",
    "query_graph",
    "search_code",
    "get_graph_schema",
    "list_projects",
    "index_status",
)
expected_mut = ("index_repository", "delete_project", "manage_adr", "ingest_traces")

assert getattr(mod, "CBM_READONLY_TOOLS", None) == expected_ro, f"CBM_READONLY_TOOLS mismatch: {getattr(mod, 'CBM_READONLY_TOOLS', None)!r}"
assert getattr(mod, "CBM_MUTATING_TOOLS", None) == expected_mut, f"CBM_MUTATING_TOOLS mismatch: {getattr(mod, 'CBM_MUTATING_TOOLS', None)!r}"
assert "sdlc-code-intelligence" in mod.REQUIRED_SKILLS, "sdlc-code-intelligence missing from REQUIRED_SKILLS"
assert mod.SKILL_MAX_LINES.get("sdlc-code-intelligence") == 50, f"SKILL_MAX_LINES['sdlc-code-intelligence']={mod.SKILL_MAX_LINES.get('sdlc-code-intelligence')!r}"

pjson = json.loads((plugin_dir / "plugin.json").read_text(encoding="utf-8"))
assert "skills/sdlc-code-intelligence" in pjson.get("skills", []), "plugin.json missing skills/sdlc-code-intelligence"
assert len(pjson.get("skills", [])) == 10, f"expected 10 skills in plugin.json, got {len(pjson.get('skills', []))}"
assert pjson.get("description", "").startswith("Ten focused SDLC skills"), f"unexpected plugin.json description: {pjson.get('description')!r}"

ci_skill = plugin_dir / "skills/sdlc-code-intelligence/SKILL.md"
assert ci_skill.is_file(), f"missing {ci_skill}"
ci_txt = ci_skill.read_text(encoding="utf-8")
assert len(ci_txt.splitlines()) <= 50, f"sdlc-code-intelligence/SKILL.md exceeds 50 lines ({len(ci_txt.splitlines())})"
assert len(ci_txt.encode("utf-8")) <= 3500, f"sdlc-code-intelligence/SKILL.md exceeds 3500 bytes ({len(ci_txt.encode('utf-8'))})"
for tok in (
    "get_architecture",
    "Leiden",
    "search_graph",
    "query",
    "name_pattern",
    "semantic_query",
    "has_more",
    "offset",
    "get_code_snippet",
    "trace_path",
    "calls",
    "data_flow",
    "cross_service",
    "risk_labels",
    "query_graph",
    "LIMIT",
    "complexity",
    "cognitive",
    "loop_depth",
    "transitive_loop_depth",
    "recursive",
    "detect_changes",
    "since",
    "index_repository",
    'mode="fast"',
    "delete_project",
    "manage_adr",
):
    assert tok in ci_txt, f"sdlc-code-intelligence/SKILL.md missing required token: {tok}"

verifier = plugin_dir / "agents/adversarial-verifier.md"
vmeta, vbody = mod.split_frontmatter(verifier.read_text(encoding="utf-8"))
expected_tools = "Read, Grep, Glob, " + ", ".join(f"mcp__codebase-memory__{t}" for t in expected_ro)
expected_disallowed = "Write, Edit, MultiEdit, Bash, " + ", ".join(f"mcp__codebase-memory__{t}" for t in expected_mut)
assert vmeta.get("tools") == expected_tools, f"tools mismatch: {vmeta.get('tools')!r}"
assert vmeta.get("disallowedTools") == expected_disallowed, f"disallowedTools mismatch: {vmeta.get('disallowedTools')!r}"
assert vmeta.get("enabledTools") == ["read_file", "grep_search", "find_by_name"], f"enabledTools mismatch: {vmeta.get('enabledTools')!r}"
assert vmeta.get("disabledTools") == ["write_file", "edit_file", "run_command"], f"disabledTools mismatch: {vmeta.get('disabledTools')!r}"

sec_skill = (plugin_dir / "skills/sdlc-security-and-adversarial-review/SKILL.md").read_text(encoding="utf-8")
for doc_name, doc_txt in (("adversarial-verifier.md", vbody), ("sdlc-security-and-adversarial-review/SKILL.md", sec_skill)):
    for req in ("mcp__codebase-memory__", "EnableWriteTools: false", "audit-r<N>.impact"):
        assert req in doc_txt, f"{doc_name} missing required contract phrase: {req}"
PYEOF
s24_3_rc=$?
set -e
if [ "$s24_3_rc" -eq 0 ]; then
    pass "S24.3a/b: canonical tuples, 9th skill registration/content, and adversarial-verifier contract verified"
else
    fail "S24.3a/b: contract check failed ($(cat "$s24_3_err"))"
fi

assert_verifier_mutation_fails() {
    local label="$1"
    local py_mutate="$2"
    local dir="$TMP_DIR/vmut_$(printf '%s' "$label" | tr -cs 'A-Za-z0-9' '_')"
    rm -rf "$dir"
    cp -a "$REPO_ROOT/plugins/sdlc-studio" "$dir"
    python3 -I -B - "$dir/agents/adversarial-verifier.md" "$py_mutate" << 'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8")
ns = {"txt": txt}
exec(sys.argv[2], ns)
p.write_text(ns["txt"], encoding="utf-8")
PYEOF
    local err_f="$TMP_DIR/vmut_err.txt"
    local rc=0
    set +e
    AI_WORKFLOW_PLUGIN_DIR="$dir" python3 -B "$VALIDATOR" --skills >/dev/null 2>"$err_f"
    rc=$?
    set -e
    if [ "$rc" -eq 1 ] && grep -Fq "adversarial-verifier.md" "$err_f"; then
        pass "$label"
    else
        fail "$label (rc=$rc, stderr='$(cat "$err_f")')"
    fi
}

assert_verifier_mutation_fails \
    "S24.3b: mutating tool in adversarial-verifier.md tools rejected" \
    'txt = txt.replace("mcp__codebase-memory__index_status", "mcp__codebase-memory__index_status, mcp__codebase-memory__index_repository", 1)'

assert_verifier_mutation_fails \
    "S24.3b: omitted read-only tool in adversarial-verifier.md tools rejected" \
    'txt = txt.replace(", mcp__codebase-memory__trace_path", "", 1)'

assert_verifier_mutation_fails \
    "S24.3b: omitted mutating tool in adversarial-verifier.md disallowedTools rejected" \
    'txt = txt.replace(", mcp__codebase-memory__manage_adr", "", 1)'

assert_verifier_mutation_fails \
    "S24.3b: generic call_mcp_tool in adversarial-verifier.md enabledTools rejected" \
    'txt = txt.replace("  - find_by_name\n", "  - find_by_name\n  - call_mcp_tool\n", 1)'

assert_verifier_mutation_fails \
    "S24.3b: mutating tool in adversarial-verifier.md enabledTools rejected" \
    'txt = txt.replace("  - find_by_name\n", "  - find_by_name\n  - mcp__codebase-memory__delete_project\n", 1)'

# --- Section 8: T5a-1 codebase_memory_migrate.py Tuple Parity, WAL Snapshot & Remnants ---

s24_5a_unit_err="$TMP_DIR/s24_5a_unit_err.txt"
set +e
python3 -I -B - "$VALIDATOR" "$REPO_ROOT/bin/lib/codebase_memory_migrate.py" "$TMP_DIR/t5a1_unit" 2>"$s24_5a_unit_err" << 'PYEOF'
import hashlib, importlib.util, os, sqlite3, sys
from pathlib import Path

validator_path = Path(sys.argv[1])
migrate_path = Path(sys.argv[2])
work_dir = Path(sys.argv[3])
work_dir.mkdir(parents=True, exist_ok=True)

assert migrate_path.is_file(), f"missing {migrate_path}"

def load_mod(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod

val_mod = load_mod("validate_schemas", validator_path)
mig_mod = load_mod("codebase_memory_migrate", migrate_path)

assert mig_mod.CBM_READONLY_TOOLS == val_mod.CBM_READONLY_TOOLS, (
    f"CBM_READONLY_TOOLS mismatch: {mig_mod.CBM_READONLY_TOOLS!r} != {val_mod.CBM_READONLY_TOOLS!r}"
)
assert mig_mod.CBM_MUTATING_TOOLS == val_mod.CBM_MUTATING_TOOLS, (
    f"CBM_MUTATING_TOOLS mismatch: {mig_mod.CBM_MUTATING_TOOLS!r} != {val_mod.CBM_MUTATING_TOOLS!r}"
)
assert mig_mod.MIN_CBM_VERSION == (0, 12, 1), f"MIN_CBM_VERSION={mig_mod.MIN_CBM_VERSION!r}"

# Uncheckpointed WAL read_sqlite_snapshot leaves source dir untouched
wal_dir = work_dir / "wal_db"
wal_dir.mkdir(parents=True, exist_ok=True)
db_path = wal_dir / "_config.db"
conn = sqlite3.connect(str(db_path))
try:
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("CREATE TABLE config (key TEXT PRIMARY KEY, value TEXT)")
    conn.execute("INSERT INTO config VALUES ('ignore_worktrees', 'true')")
    conn.commit()
    assert Path(f"{db_path}-wal").exists(), "expected uncheckpointed -wal sidecar"

    def snap(d: Path) -> dict[str, bytes]:
        return {
            str(p.relative_to(d)): hashlib.sha256(p.read_bytes()).digest()
            for p in sorted(d.rglob("*"))
            if p.is_file()
        }

    before = snap(wal_dir)
    rows = mig_mod.read_sqlite_snapshot(db_path, "SELECT value FROM config WHERE key = ?", ("ignore_worktrees",))
    after = snap(wal_dir)
    assert rows == [("true",)], f"unexpected WAL snapshot rows: {rows!r}"
    assert before == after, "read_sqlite_snapshot mutated source DB directory"
finally:
    conn.close()

# Corrupt JSON / non-UTF-8 / non-dict handled gracefully as warning hits (no crash)
bad_home = work_dir / "bad_home"
(bad_home / ".claude").mkdir(parents=True, exist_ok=True)
(bad_home / ".gemini" / "config").mkdir(parents=True, exist_ok=True)
(bad_home / ".gentle-ai").mkdir(parents=True, exist_ok=True)
(bad_home / ".claude.json").write_bytes(b"\xff\xfeinvalid-utf8")
(bad_home / ".claude" / "settings.json").write_text("{corrupt json", encoding="utf-8")
(bad_home / ".gemini" / "config" / "mcp_config.json").write_text("[]\n", encoding="utf-8")
(bad_home / ".gentle-ai" / "state.json").write_text('"not-a-dict"\n', encoding="utf-8")
hits = mig_mod.collect_codegraph_remnants(bad_home)
assert len(hits) >= 4, f"expected >=4 warning hits for corrupt configs, got {hits!r}"
PYEOF
s24_5a_unit_rc=$?
set -e
if [ "$s24_5a_unit_rc" -eq 0 ]; then
    pass "T5a-1: codebase_memory_migrate.py tuple parity, WAL snapshot zero-write, and corrupt-config handling verified"
else
    fail "T5a-1: codebase_memory_migrate.py unit check failed ($(cat "$s24_5a_unit_err"))"
fi

# --- Section 9: T5b migrate-codebase-memory CLI & Unconditional Two-Gate Live-$HOME Guard ---

help_out="$TMP_DIR/help_out.txt"
if "$REPO_ROOT/bin/ai-workflow" --help >"$help_out" 2>&1 && grep -Fq "migrate-codebase-memory" "$help_out"; then
    pass "T5b: ai-workflow --help documents migrate-codebase-memory"
else
    fail "T5b: ai-workflow --help missing migrate-codebase-memory"
fi

assert_migrate_usage_err() {
    local label="$1"
    shift
    local fake_home="$TMP_DIR/usage_home"
    local unused_bak="$TMP_DIR/usage_bak"
    mkdir -p "$fake_home"
    rm -rf "$unused_bak"
    local err_f="$TMP_DIR/usage_err.txt"
    local rc=0
    set +e
    HOME="$fake_home" "$REPO_ROOT/bin/ai-workflow" migrate-codebase-memory "$@" --backup-dir "$unused_bak" >/dev/null 2>"$err_f"
    rc=$?
    set -e
    if [ "$rc" -eq 2 ] && grep -Fq "USAGE_ERROR:" "$err_f" && [ ! -e "$unused_bak" ]; then
        pass "$label"
    else
        fail "$label (rc=$rc, bak_exists=$([ -e "$unused_bak" ] && echo yes || echo no), stderr='$(cat "$err_f")')"
    fi
}

assert_migrate_usage_err "T5b: missing --dry-run/--apply exits 2 with USAGE_ERROR"
assert_migrate_usage_err "T5b: conflicting --dry-run --apply exits 2 with USAGE_ERROR" --dry-run --apply
assert_migrate_usage_err "T5b: unknown flag --purge-codegraph-dir exits 2 with USAGE_ERROR" --dry-run --purge-codegraph-dir
assert_migrate_usage_err "T5b: abbreviated flag --app exits 2 with USAGE_ERROR" --app

t5b_unit_err="$TMP_DIR/t5b_unit_err.txt"
set +e
python3 -I -B - "$REPO_ROOT/bin/lib/codebase_memory_migrate.py" "$TMP_DIR/t5b_unit" 2>"$t5b_unit_err" << 'PYEOF'
import builtins, importlib.util, io, os, pwd, sys
from pathlib import Path
from unittest import mock

migrate_path = Path(sys.argv[1])
work_dir = Path(sys.argv[2])
work_dir.mkdir(parents=True, exist_ok=True)

spec = importlib.util.spec_from_file_location("codebase_memory_migrate", migrate_path)
mig = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mig)

assert hasattr(mig, "check_live_home_guard"), "check_live_home_guard missing"
assert hasattr(mig, "main"), "main missing"

real_h = work_dir / "real_home"
throwaway_h = work_dir / "throwaway_home"
real_h.mkdir(parents=True, exist_ok=True)
throwaway_h.mkdir(parents=True, exist_ok=True)

# Gate 1: each agent env marker fails even with confirm_live_home=True and isatty=True
for key, val in (
    ("ANTIGRAVITY_AGENT", "1"),
    ("ANTIGRAVITY_CONVERSATION_ID", "x"),
    ("CLAUDECODE", "1"),
    ("CLAUDE_CODE_ENTRYPOINT", "cli"),
    ("AI_WORKFLOW_DELEGATED", "1"),
):
    ok, msg = mig.check_live_home_guard(
        real_h, True, real_home=real_h, isatty=True, env={key: val}
    )
    assert not ok, f"Gate 1 failed to block {key}={val}"
    assert msg.startswith("MIGRATE_ERROR:"), f"unexpected Gate 1 message: {msg!r}"
    assert key in msg, f"Gate 1 message must name offending var {key}: {msg!r}"

# Gate 1: non-TTY fails even with confirm_live_home=True and clean env
ok, msg = mig.check_live_home_guard(real_h, True, real_home=real_h, isatty=False, env={})
assert not ok and msg.startswith("MIGRATE_ERROR:"), f"non-TTY not blocked: ok={ok}, msg={msg!r}"

# Gate 2: clean TTY without confirm_live_home fails
ok, msg = mig.check_live_home_guard(real_h, False, real_home=real_h, isatty=True, env={})
assert not ok and "MIGRATE_ERROR:" in msg and "--confirm-live-home" in msg, f"Gate 2 failed: ok={ok}, msg={msg!r}"

# Gate 2: clean TTY with confirm_live_home passes
ok, msg = mig.check_live_home_guard(real_h, True, real_home=real_h, isatty=True, env={})
assert ok and msg == "", f"clean TTY + confirm should pass: ok={ok}, msg={msg!r}"

# Throwaway HOME passes regardless of agent env / non-TTY / confirm
ok, msg = mig.check_live_home_guard(
    throwaway_h, False, real_home=real_h, isatty=False, env={"ANTIGRAVITY_AGENT": "1"}
)
assert ok and msg == "", f"throwaway HOME should pass: ok={ok}, msg={msg!r}"

# In-process "no target read before guard" check
os_real_home = pwd.getpwuid(os.getuid()).pw_dir

def _forbid_read(*_args, **_kwargs):
    raise AssertionError("target file read occurred before live-$HOME guard")

err_buf = io.StringIO()
with (
    mock.patch.dict(os.environ, {"HOME": os_real_home, "ANTIGRAVITY_AGENT": "1"}, clear=True),
    mock.patch.object(builtins, "open", side_effect=_forbid_read),
    mock.patch.object(Path, "read_bytes", side_effect=_forbid_read),
    mock.patch.object(Path, "read_text", side_effect=_forbid_read),
    mock.patch.object(sys, "stderr", err_buf),
):
    rc = mig.main([
        "--apply",
        "--confirm-live-home",
        "--binary",
        str(work_dir / "nonexistent-cbm"),
        "--backup-dir",
        str(work_dir / "unused-bak"),
    ])
assert rc == 1, f"expected rc=1 from live guard, got {rc}"
err_txt = err_buf.getvalue()
assert "MIGRATE_ERROR:" in err_txt and "ANTIGRAVITY_AGENT" in err_txt, f"unexpected stderr: {err_txt!r}"
assert not (work_dir / "unused-bak").exists(), "unused-bak was created despite Gate 1 refusal"
PYEOF
t5b_unit_rc=$?
set -e
if [ "$t5b_unit_rc" -eq 0 ]; then
    pass "T5b: check_live_home_guard unit tests and no-read-before-guard check passed"
else
    fail "T5b: check_live_home_guard unit tests failed ($(cat "$t5b_unit_err"))"
fi

# Subprocess CLI refusal tests against real $HOME (never touching live configs)
REAL_HOME="$(python3 -I -B -c 'import os, pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')"
UNUSED_BAK="$TMP_DIR/unused-bak"
NONEXIST_CBM="$TMP_DIR/nonexistent-cbm"

for env_pair in \
    "ANTIGRAVITY_AGENT=1" \
    "ANTIGRAVITY_CONVERSATION_ID=x" \
    "CLAUDECODE=1" \
    "CLAUDE_CODE_ENTRYPOINT=cli" \
    "AI_WORKFLOW_DELEGATED=1"; do
    env_key="${env_pair%%=*}"
    rm -rf "$UNUSED_BAK"
    sub_err="$TMP_DIR/sub_err_${env_key}.txt"
    rc=0
    set +e
    env -i PATH="$PATH" HOME="$REAL_HOME" "$env_pair" \
        "$REPO_ROOT/bin/ai-workflow" migrate-codebase-memory \
        --apply --confirm-live-home \
        --binary "$NONEXIST_CBM" \
        --backup-dir "$UNUSED_BAK" </dev/null >/dev/null 2>"$sub_err"
    rc=$?
    set -e
    if [ "$rc" -eq 1 ] && grep -Fq "MIGRATE_ERROR:" "$sub_err" && grep -Fq "$env_key" "$sub_err" && [ ! -e "$UNUSED_BAK" ]; then
        pass "T5b: live \$HOME --apply refused under $env_pair (rc=1, var named, no backup dir)"
    else
        fail "T5b: live \$HOME --apply refusal failed for $env_pair (rc=$rc, bak=$([ -e "$UNUSED_BAK" ] && echo yes || echo no), stderr='$(cat "$sub_err")')"
    fi
done

rm -rf "$UNUSED_BAK"
nontty_err="$TMP_DIR/sub_err_nontty.txt"
rc=0
set +e
env -i PATH="$PATH" HOME="$REAL_HOME" \
    "$REPO_ROOT/bin/ai-workflow" migrate-codebase-memory \
    --apply --confirm-live-home \
    --binary "$NONEXIST_CBM" \
    --backup-dir "$UNUSED_BAK" </dev/null >/dev/null 2>"$nontty_err"
rc=$?
set -e
if [ "$rc" -eq 1 ] && grep -Fq "MIGRATE_ERROR:" "$nontty_err" && [ ! -e "$UNUSED_BAK" ]; then
    pass "T5b: live \$HOME --apply refused on non-TTY stdin with clean env (rc=1, no backup dir)"
else
    fail "T5b: live \$HOME --apply non-TTY refusal failed (rc=$rc, bak=$([ -e "$UNUSED_BAK" ] && echo yes || echo no), stderr='$(cat "$nontty_err")')"
fi

# --- Section 10: T5c Two-Phase Preflight Planner, Post-Plan Remnants & Zero-Write --dry-run ---

t5c_err="$TMP_DIR/t5c_err.txt"
set +e
python3 -I -B - "$REPO_ROOT" "$TMP_DIR/t5c" 2>"$t5c_err" << 'PYEOF'
import hashlib, importlib.util, json, os, subprocess, sys
from pathlib import Path

repo_root, work_dir = Path(sys.argv[1]), Path(sys.argv[2])
work_dir.mkdir(parents=True, exist_ok=True)
spec = importlib.util.spec_from_file_location("codebase_memory_migrate", repo_root / "bin/lib/codebase_memory_migrate.py")
mig = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mig)
assert hasattr(mig, "plan_migration") and hasattr(mig, "MigrateError")

def snapshot_tree(root: Path) -> dict[str, tuple]:
    snap: dict[str, tuple] = {}
    for dp_s, dnames, fnames in os.walk(root, followlinks=False):
        dp = Path(dp_s)
        snap[f"D:{dp.relative_to(root)}"] = (os.lstat(dp).st_mode & 0o777,)
        for name in sorted(dnames) + sorted(fnames):
            p, rel = dp / name, str((dp / name).relative_to(root))
            snap[(f"L:{rel}" if os.path.islink(p) else f"F:{rel}")] = (os.readlink(p),) if os.path.islink(p) else ((os.lstat(p).st_mode & 0o777, hashlib.sha256(p.read_bytes()).hexdigest()) if os.path.isfile(p) else ())
    return snap

real_bin = work_dir / "real-cbm-v0.12.1"
real_bin.write_text(
    "#!/usr/bin/env bash\ntouch \"$HOME/.cbm_probe_canary\"\n"
    "case \"${1:-}\" in --version) echo 'codebase-memory-mcp 0.12.1';; config) echo 'ignore_worktrees = false';; cli) echo '{\"projects\": []}';; esac\n",
    encoding="utf-8",
)
os.chmod(real_bin, 0o755)
CG_BLK = "\n<!-- gentle-ai:codegraph-guidance -->\nUse codegraph_explore.\n<!-- /gentle-ai:codegraph-guidance -->\n"

def build_rich_home(home: Path) -> Path:
    ag_real = work_dir / f"{home.name}_ag_agents_real"
    for d in (home / ".claude/agents", ag_real, home / ".gemini/config/gentle-ai", home / ".gentle-ai", home / ".local/bin", home / ".codegraph"):
        d.mkdir(parents=True, exist_ok=True)
    os.symlink(ag_real, home / ".gemini/config/agents")
    (home / ".codegraph/index.db").write_text("legacy", encoding="utf-8")
    (home / ".local/bin/codegraph").write_text("#!/bin/sh\n", encoding="utf-8")
    os.chmod(home / ".local/bin/codegraph", 0o755)
    bin_link = home / ".local/bin/codebase-memory-mcp"
    os.symlink(real_bin, bin_link)
    os.symlink(repo_root / "plugins/sdlc-studio/agents/adversarial-verifier.md", home / ".claude/agents/adversarial-verifier.md")
    (home / ".claude/agents/.gentle-ai-native-agent-ownership.json").write_text('{"owner":"gentle-ai"}\n', encoding="utf-8")
    for n in ("jd-fix-agent.md", "jd-judge-a.md", "jd-judge-b.md"):
        (home / ".claude/agents" / n).write_text(f"---\nname: {n[:-3]}\ntools: Read, Grep, mcp__codegraph__codegraph_explore\n---\nBody.{CG_BLK}", encoding="utf-8")
        (ag_real / n).write_text(f"---\nname: {n[:-3]}\n---\nAG body.{CG_BLK}", encoding="utf-8")
    for n in ("review-readability.md", "review-refuter.md", "review-reliability.md", "review-security.md", "review-tests.md"):
        (home / ".claude/agents" / n).write_text(f"---\nname: {n[:-3]}\ntools: []\n---\nDetached.{CG_BLK}", encoding="utf-8")
    (home / ".gemini/config/gentle-ai/guidance.md").write_text(f"# Guidance\nKeep.{CG_BLK}", encoding="utf-8")
    (home / ".gemini/config/mcp_config.json").write_text(json.dumps({"mcpServers": {"codegraph": {"command": "/old/cg"}, "codebase-memory": {"command": "/old/cbm", "args": ["--old"], "env": {"NODE_ENV": "production"}}}}) + "\n", encoding="utf-8")
    (home / ".claude.json").write_text(json.dumps({"mcpServers": {"codegraph": {"command": "/old/cg"}}, "projects": {"/tmp/demo": {"mcpServers": {"codegraph": {"command": "/old/cg"}}}}}) + "\n", encoding="utf-8")
    (home / ".gentle-ai/state.json").write_text(json.dumps({"community_tools": ["engram", "codegraph"], "version": 1}) + "\n", encoding="utf-8")
    return bin_link

def run_dry(home: Path, binary: Path, bak: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [str(repo_root / "bin/ai-workflow"), "migrate-codebase-memory", "--dry-run", "--binary", str(binary), "--backup-dir", str(bak)],
        capture_output=True, text=True, env={"PATH": os.environ.get("PATH", ""), "HOME": str(home), "PYTHONDONTWRITEBYTECODE": "1"},
    )

# 1. Full rich --dry-run (12 MD, ownership NOOP, env not leaked, unpinned symlink binary, zero writes)
h1 = work_dir / "home_rich"
bin1, bak1 = build_rich_home(h1), work_dir / "bak_rich"
bef1 = snapshot_tree(h1)
r1 = run_dry(h1, bin1, bak1)
assert r1.returncode == 0 and bef1 == snapshot_tree(h1) and not bak1.exists() and not (h1 / ".cbm_probe_canary").exists(), f"rc={r1.returncode} err={r1.stderr}"
assert "production" not in r1.stdout and "production" not in r1.stderr and "MANUAL:" not in r1.stdout
assert str(real_bin.resolve()) not in r1.stdout, "symlinked binary was resolved"
for tok in ("UPDATE:", "REMOVE:", "MOVE_BACKUP:", "CONFIG:", "NOOP:", ".gentle-ai-native-agent-ownership.json", str(bin1.absolute())):
    assert tok in r1.stdout, f"missing {tok!r}"

plan1 = mig.plan_migration(h1, bin1, repo_root=repo_root)
upd = {a.rel_path: a for a in plan1.file_actions if a.kind == "UPDATE"}
assert not plan1.manual_actions and len(upd) == 15, f"upd={len(upd)} manual={plan1.manual_actions}"
mcp_p = json.loads(upd[".gemini/config/mcp_config.json"].new_bytes.decode())
assert mcp_p["mcpServers"]["codebase-memory"] == {"command": str(bin1.absolute()), "args": [], "env": {"NODE_ENV": "production"}} and "codegraph" not in mcp_p["mcpServers"]
cl_p = json.loads(upd[".claude.json"].new_bytes.decode())
assert cl_p["mcpServers"]["codebase-memory"]["command"] == str(bin1.absolute()) and "codegraph" not in cl_p["mcpServers"] and "codegraph" not in cl_p["projects"]["/tmp/demo"]["mcpServers"]
jd_p = upd[".claude/agents/jd-fix-agent.md"].new_bytes.decode()
assert "codegraph" not in jd_p and all(f"mcp__codebase-memory__{t}" in jd_p for t in mig.CBM_READONLY_TOOLS)
rev_p = upd[".claude/agents/review-readability.md"].new_bytes.decode()
assert "tools: []" in rev_p and "codegraph" not in rev_p

# 2. Malformed JSON, non-object JSON root, and invalid UTF-8 -> exit 1 MIGRATE_ERROR, zero writes
for name, rel, raw in (("bad_json", ".claude.json", b"{corrupt"), ("non_dict", ".gemini/config/mcp_config.json", b"[]\n"), ("bad_utf8", ".claude/agents/jd-fix-agent.md", b"\xff\xfe\x00bad")):
    hc = work_dir / f"h_{name}"
    bc = build_rich_home(hc)
    (hc / rel).write_bytes(raw)
    bef = snapshot_tree(hc)
    rc_r = run_dry(hc, bc, work_dir / f"b_{name}")
    assert rc_r.returncode == 1 and "MIGRATE_ERROR:" in rc_r.stderr and bef == snapshot_tree(hc), f"{name}: rc={rc_r.returncode} err={rc_r.stderr!r}"

# 3. MANUAL blockers on --dry-run (exit 0, MANUAL: printed, zero writes)
ext = work_dir / "external.txt"
ext.write_text('{"mcpServers":{}}\n', encoding="utf-8")
manual_cases = (
    ("sym_json", lambda h: ((h / ".claude.json").unlink(), os.symlink(ext, h / ".claude.json")), ".claude.json"),
    ("sym_md", lambda h: os.symlink(ext, h / ".claude/agents/external.md"), "external.md"),
    ("settings", lambda h: (h / ".claude/settings.json").write_text('{"mcpServers":{"codegraph":{"command":"/x"}}}', encoding="utf-8"), "settings.json"),
    ("unterm_md", lambda h: (h / ".claude/agents/jd-judge-a.md").write_text("---\nname: a\n---\n<!-- gentle-ai:codegraph-guidance -->\nunclosed\n", encoding="utf-8"), "jd-judge-a.md"),
    ("dup_md", lambda h: (h / ".claude/agents/jd-judge-b.md").write_text("---\nname: b\n---\n<!-- gentle-ai:codegraph-guidance -->\n<!-- gentle-ai:codegraph-guidance -->\n<!-- /gentle-ai:codegraph-guidance -->\n", encoding="utf-8"), "jd-judge-b.md"),
    ("ag_remnant", lambda h: (h / ".gemini/config/agents/jd-judge-a.md").write_text("---\nname: a\ntools: Read, mcp__codegraph__codegraph_explore\n---\nBody.\n", encoding="utf-8"), "jd-judge-a.md"),
    ("guid_remnant", lambda h: (h / ".gemini/config/gentle-ai/guidance.md").write_text("# Guidance\nCall mcp__codegraph__search.\n", encoding="utf-8"), "guidance.md"),
)
for name, mut, sub in manual_cases:
    hm = work_dir / f"h_m_{name}"
    bm = build_rich_home(hm)
    mut(hm)
    bef = snapshot_tree(hm)
    rm = run_dry(hm, bm, work_dir / f"b_m_{name}")
    assert rm.returncode == 0 and bef == snapshot_tree(hm), f"{name}: rc={rm.returncode} err={rm.stderr!r}"
    assert any(ln.startswith("MANUAL:") and sub in ln for ln in rm.stdout.splitlines()), f"{name}: missing MANUAL for {sub}:\n{rm.stdout}"
PYEOF
t5c_rc=$?
set -e
if [ "$t5c_rc" -eq 0 ]; then
    pass "T5c: two-phase planner, post-plan remnant self-verification, and zero-write --dry-run verified"
else
    fail "T5c: planner/--dry-run tests failed ($(cat "$t5c_err"))"
fi

# --- Section 11: T5d 0o700/0o600 Backups, Mode-Preserving Atomic --apply, Binary Preflight & Idempotency ---

t5d_err="$TMP_DIR/t5d_err.txt"
set +e
(
umask 0022
python3 -I -B - "$REPO_ROOT" "$TMP_DIR/t5d" 2>"$t5d_err" << 'PYEOF'
import hashlib, importlib.util, json, os, sqlite3, subprocess, sys
from pathlib import Path

repo_root, work_dir = Path(sys.argv[1]), Path(sys.argv[2])
work_dir.mkdir(parents=True, exist_ok=True)
spec = importlib.util.spec_from_file_location("codebase_memory_migrate", repo_root / "bin/lib/codebase_memory_migrate.py")
mig = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mig)

def snapshot_tree(root: Path) -> dict[str, tuple]:
    snap: dict[str, tuple] = {}
    for dp_s, dnames, fnames in os.walk(root, followlinks=False):
        dp = Path(dp_s)
        snap[f"D:{dp.relative_to(root)}"] = (os.lstat(dp).st_mode & 0o777,)
        for name in sorted(dnames) + sorted(fnames):
            p, rel = dp / name, str((dp / name).relative_to(root))
            snap[(f"L:{rel}" if os.path.islink(p) else f"F:{rel}")] = (os.readlink(p),) if os.path.islink(p) else ((os.lstat(p).st_mode & 0o777, hashlib.sha256(p.read_bytes()).hexdigest()) if os.path.isfile(p) else ())
    return snap

def make_mock_cbm(path: Path, *, ver: str = "0.12.1", has_iw: bool = True, lp_out: str = '{"projects": []}', lp_rc: int = 0, executable: bool = True) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    cfg_line = "ignore_worktrees = false" if has_iw else "other_flag = true"
    path.write_text(
        f"#!/usr/bin/env python3\nimport os, sqlite3, sys\nfrom pathlib import Path\na = sys.argv[1:]\n"
        f"if a == ['--version']: print('codebase-memory-mcp {ver}')\n"
        f"elif a == ['config', '--help']: print('{cfg_line}')\n"
        f"elif a[:2] == ['cli', 'list_projects']: print({lp_out!r}); sys.exit({lp_rc})\n"
        f"elif a[:4] == ['config', 'set', 'ignore_worktrees', 'true']:\n"
        f"    db = Path(os.environ['HOME']) / '.cache/codebase-memory-mcp/_config.db'\n"
        f"    db.parent.mkdir(parents=True, exist_ok=True)\n"
        f"    c = sqlite3.connect(str(db)); c.execute('PRAGMA journal_mode=WAL')\n"
        f"    c.execute('CREATE TABLE IF NOT EXISTS config (key TEXT PRIMARY KEY, value TEXT)')\n"
        f"    c.execute(\"INSERT OR REPLACE INTO config VALUES ('ignore_worktrees', 'true')\")\n"
        f"    c.commit(); c.close()\nelse: sys.exit(2)\n",
        encoding="utf-8",
    )
    os.chmod(path, 0o755 if executable else 0o644)
    return path

good_real_bin = make_mock_cbm(work_dir / "real-cbm-0.12.1")
CG_BLK = "\n<!-- gentle-ai:codegraph-guidance -->\nUse codegraph_explore.\n<!-- /gentle-ai:codegraph-guidance -->\n"

def build_rich_home(home: Path, target_bin: Path = good_real_bin) -> Path:
    ag_real = work_dir / f"{home.name}_ag_agents_real"
    for d in (home / ".claude/agents", ag_real, home / ".gemini/config/gentle-ai", home / ".gentle-ai", home / ".local/bin", home / ".codegraph"):
        d.mkdir(parents=True, exist_ok=True)
    os.symlink(ag_real, home / ".gemini/config/agents")
    (home / ".codegraph/index.db").write_text("legacy-cg", encoding="utf-8")
    (home / ".local/bin/codegraph").write_text("#!/bin/sh\n", encoding="utf-8")
    os.chmod(home / ".local/bin/codegraph", 0o755)
    bin_link = home / ".local/bin/codebase-memory-mcp"
    os.symlink(target_bin, bin_link)
    os.symlink(repo_root / "plugins/sdlc-studio/agents/adversarial-verifier.md", home / ".claude/agents/adversarial-verifier.md")
    (home / ".claude/agents/.gentle-ai-native-agent-ownership.json").write_text('{"owner":"gentle-ai"}\n', encoding="utf-8")
    for n in ("jd-fix-agent.md", "jd-judge-a.md", "jd-judge-b.md"):
        (home / ".claude/agents" / n).write_text(f"---\nname: {n[:-3]}\ntools: Read, Grep, mcp__codegraph__codegraph_explore\n---\nBody.{CG_BLK}", encoding="utf-8")
        (ag_real / n).write_text(f"---\nname: {n[:-3]}\n---\nAG body.{CG_BLK}", encoding="utf-8")
    for n in ("review-readability.md", "review-refuter.md", "review-reliability.md", "review-security.md", "review-tests.md"):
        (home / ".claude/agents" / n).write_text(f"---\nname: {n[:-3]}\ntools: []\n---\nDetached.{CG_BLK}", encoding="utf-8")
    (home / ".gemini/config/gentle-ai/guidance.md").write_text(f"# Guidance\nKeep.{CG_BLK}", encoding="utf-8")
    mcp_p = home / ".gemini/config/mcp_config.json"
    mcp_p.write_text(json.dumps({"mcpServers": {"codegraph": {"command": "/old/cg"}, "codebase-memory": {"command": "/old/cbm", "args": ["--old"], "env": {"NODE_ENV": "production"}}}}) + "\n", encoding="utf-8")
    os.chmod(mcp_p, 0o640)
    cl_p = home / ".claude.json"
    cl_p.write_text(json.dumps({"mcpServers": {"codegraph": {"command": "/old/cg"}}, "projects": {"/tmp/demo": {"mcpServers": {"codegraph": {"command": "/old/cg"}}}}}) + "\n", encoding="utf-8")
    os.chmod(cl_p, 0o600)
    (home / ".gentle-ai/state.json").write_text(json.dumps({"community_tools": ["engram", "codegraph"], "version": 1}) + "\n", encoding="utf-8")
    return bin_link

def run_apply(home: Path, binary: str | Path, bak: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [str(repo_root / "bin/ai-workflow"), "migrate-codebase-memory", "--apply", "--binary", str(binary), "--backup-dir", str(bak)],
        capture_output=True, text=True, env={"PATH": os.environ.get("PATH", ""), "HOME": str(home), "PYTHONDONTWRITEBYTECODE": "1"},
    )

# 1a. Binary preflight rejections (exit 1, MIGRATE_ERROR:, zero writes)
nvm_bin = make_mock_cbm(work_dir / "fake/.nvm/versions/node/v20/bin/codebase-memory-mcp")
nvm_link = work_dir / "symlink-to-nvm"
os.symlink(nvm_bin, nvm_link)
h_pre = work_dir / "home_preflight"
build_rich_home(h_pre)
bef_pre = snapshot_tree(h_pre)
for label, bpath in (
    ("missing", work_dir / "does-not-exist"), ("relative", Path("./relative-cbm")),
    ("non_exec", make_mock_cbm(work_dir / "non-exec-cbm", executable=False)),
    ("nvm_raw", nvm_bin), ("nvm_symlink", nvm_link),
    ("old_ver", make_mock_cbm(work_dir / "old-cbm-0.10.0", ver="0.10.0")),
    ("no_iw", make_mock_cbm(work_dir / "no-iw-cbm", has_iw=False)),
    ("lp_rc1", make_mock_cbm(work_dir / "lp-fail-cbm", lp_rc=1)),
    ("lp_badjson", make_mock_cbm(work_dir / "lp-badjson-cbm", lp_out="{bad")),
    ("lp_nolist", make_mock_cbm(work_dir / "lp-nolist-cbm", lp_out='{"projects": "nope"}')),
):
    bak_pre = work_dir / f"bak_pre_{label}"
    res = run_apply(h_pre, bpath, bak_pre)
    assert res.returncode == 1 and "MIGRATE_ERROR:" in res.stderr and not bak_pre.exists() and bef_pre == snapshot_tree(h_pre), f"{label}: rc={res.returncode} err={res.stderr!r}"

# 1b. MANUAL blockers on --apply (exit 1, MANUAL: + MIGRATE_MANUAL_REQUIRED:, zero writes)
ext = work_dir / "external.txt"
ext.write_text('{"mcpServers":{}}\n', encoding="utf-8")
for label, mut in (
    ("sym_json", lambda h: ((h / ".claude.json").unlink(), os.symlink(ext, h / ".claude.json"))),
    ("sym_md", lambda h: os.symlink(ext, h / ".claude/agents/external.md")),
    ("settings", lambda h: (h / ".claude/settings.json").write_text('{"mcpServers":{"codegraph":{"command":"/x"}}}', encoding="utf-8")),
    ("unterm_md", lambda h: (h / ".claude/agents/jd-judge-a.md").write_text("---\nname: a\n---\n<!-- gentle-ai:codegraph-guidance -->\nunclosed\n", encoding="utf-8")),
    ("dup_md", lambda h: (h / ".claude/agents/jd-judge-b.md").write_text("---\nname: b\n---\n<!-- gentle-ai:codegraph-guidance -->\n<!-- gentle-ai:codegraph-guidance -->\n<!-- /gentle-ai:codegraph-guidance -->\n", encoding="utf-8")),
    ("ag_remnant", lambda h: (h / ".gemini/config/agents/jd-judge-a.md").write_text("---\nname: a\ntools: mcp__codegraph__search\n---\nBody.\n", encoding="utf-8")),
    ("guid_remnant", lambda h: (h / ".gemini/config/gentle-ai/guidance.md").write_text("# Guidance\nCall mcp__codegraph__search.\n", encoding="utf-8")),
):
    hm = work_dir / f"home_man_{label}"
    bm, bak_m = build_rich_home(hm), work_dir / f"bak_man_{label}"
    mut(hm)
    bef = snapshot_tree(hm)
    res = run_apply(hm, bm, bak_m)
    assert res.returncode == 1 and "MANUAL:" in res.stderr and "MIGRATE_MANUAL_REQUIRED:" in res.stderr and not bak_m.exists() and bef == snapshot_tree(hm), f"{label}: rc={res.returncode} err={res.stderr!r}"

# 2. Happy-path --apply under umask 0022: 0o700/0o600 backups, preserved modes, unpinned binary, doctor PASS
h2 = work_dir / "home_apply"
bin2, bak2 = build_rich_home(h2), work_dir / "bak_apply"
own_before = (h2 / ".claude/agents/.gentle-ai-native-agent-ownership.json").read_bytes()
r2 = run_apply(h2, bin2, bak2)
assert r2.returncode == 0 and "STATUS: OK" in r2.stdout, f"apply failed: rc={r2.returncode}\nout={r2.stdout}\nerr={r2.stderr}"
assert (os.lstat(bak2).st_mode & 0o777) == 0o700 and (os.lstat(bak2 / "manifest.json").st_mode & 0o777) == 0o600
entries_by_rel = {e["rel_path"]: e for e in json.loads((bak2 / "manifest.json").read_text(encoding="utf-8"))["entries"]}
for req_rel in (".gemini/config/mcp_config.json", ".claude.json", ".gentle-ai/state.json", ".local/bin/codegraph", ".codegraph", ".cache/codebase-memory-mcp/_config.db"):
    assert req_rel in entries_by_rel, f"manifest missing {req_rel}"
assert entries_by_rel[".codegraph"]["kind"] == "dir"
for dp_s, _, fnames in os.walk(bak2 / "files", followlinks=False):
    dp = Path(dp_s)
    rel_dp = dp.relative_to(bak2 / "files")
    if rel_dp == Path(".codegraph") or Path(".codegraph") in rel_dp.parents:
        continue
    assert (os.lstat(dp).st_mode & 0o777) == 0o700, f"dir {dp} mode={oct(os.lstat(dp).st_mode & 0o777)}"
    for fn in fnames:
        assert (os.lstat(dp / fn).st_mode & 0o777) == 0o600, f"file {dp / fn} mode={oct(os.lstat(dp / fn).st_mode & 0o777)}"

assert (os.lstat(h2 / ".claude.json").st_mode & 0o777) == 0o600 and (os.lstat(h2 / ".gemini/config/mcp_config.json").st_mode & 0o777) == 0o640
mcp_d = json.loads((h2 / ".gemini/config/mcp_config.json").read_text(encoding="utf-8"))
assert mcp_d["mcpServers"]["codebase-memory"] == {"command": str(bin2.absolute()), "args": [], "env": {"NODE_ENV": "production"}} and "codegraph" not in mcp_d["mcpServers"]
cl_d = json.loads((h2 / ".claude.json").read_text(encoding="utf-8"))
assert cl_d["mcpServers"]["codebase-memory"] == {"command": str(bin2.absolute()), "args": []} and "codegraph" not in cl_d["mcpServers"] and "codegraph" not in cl_d["projects"]["/tmp/demo"]["mcpServers"]
assert json.loads((h2 / ".gentle-ai/state.json").read_text(encoding="utf-8")) == {"community_tools": ["engram"], "version": 1}
assert (h2 / ".claude/agents/.gentle-ai-native-agent-ownership.json").read_bytes() == own_before
for n in ("jd-fix-agent.md", "jd-judge-a.md", "jd-judge-b.md"):
    cl_md, ag_md = (h2 / ".claude/agents" / n).read_text(encoding="utf-8"), (h2 / ".gemini/config/agents" / n).read_text(encoding="utf-8")
    assert "codegraph" not in cl_md and all(f"mcp__codebase-memory__{t}" in cl_md for t in mig.CBM_READONLY_TOOLS)
    assert "codegraph" not in ag_md and "mcp__codebase-memory__" not in ag_md
for n in ("review-readability.md", "review-refuter.md", "review-reliability.md", "review-security.md", "review-tests.md"):
    rev_md = (h2 / ".claude/agents" / n).read_text(encoding="utf-8")
    assert "codegraph" not in rev_md and "tools: []" in rev_md and "mcp__codebase-memory__" not in rev_md
assert "codegraph" not in (h2 / ".gemini/config/gentle-ai/guidance.md").read_text(encoding="utf-8")
assert not os.path.lexists(h2 / ".codegraph") and (bak2 / "files/.codegraph/index.db").read_text(encoding="utf-8") == "legacy-cg"
assert not os.path.lexists(h2 / ".local/bin/codegraph") and mig.read_ignore_worktrees(h2) == "true"

stubs = work_dir / "tool-stubs"  # no doctor test runs a host tool
stubs.mkdir()
for tool, contract in json.loads((repo_root / "policies/tool-contracts.json").read_text(encoding="utf-8"))["tools"].items():
    (stubs / tool).write_text(f"#!/bin/sh\necho {tool} {contract['tested']}\n", encoding="utf-8")
    (stubs / tool).chmod(0o755)
doc_res = subprocess.run([str(repo_root / "bin/ai-workflow"), "doctor", "--global", "--json"], capture_output=True, text=True, env={"PATH": f"{stubs}:{os.environ.get('PATH', '')}", "HOME": str(h2), "PYTHONDONTWRITEBYTECODE": "1"})
doc_checks = {c["id"]: c["status"] for c in json.loads(doc_res.stdout)["checks"]}
assert doc_checks.get("CODEGRAPH-RETIRED") == "PASS" and doc_checks.get("CBM-HEALTH") == "PASS", f"doctor={doc_checks}"

# 3. Immediate second --apply with ignore_worktrees='true' only in uncheckpointed _config.db-wal
cfg_db = h2 / ".cache/codebase-memory-mcp/_config.db"
for p in (cfg_db, Path(f"{cfg_db}-wal"), Path(f"{cfg_db}-shm")):
    if p.exists(): p.unlink()
conn = sqlite3.connect(str(cfg_db))
try:
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("CREATE TABLE config (key TEXT PRIMARY KEY, value TEXT)")
    conn.execute("INSERT INTO config VALUES ('ignore_worktrees', 'false')"); conn.commit()
    conn.execute("PRAGMA wal_checkpoint(TRUNCATE)")
    conn.execute("UPDATE config SET value = 'true' WHERE key = 'ignore_worktrees'"); conn.commit()
    assert Path(f"{cfg_db}-wal").exists(), "expected uncheckpointed _config.db-wal"
    bak_idem = work_dir / "bak_idem"
    r_idem = run_apply(h2, bin2, bak_idem)
    assert r_idem.returncode == 0 and "STATUS: OK (0 changes)" in r_idem.stdout and not bak_idem.exists(), f"idem: rc={r_idem.returncode} out={r_idem.stdout!r} err={r_idem.stderr!r}"
finally:
    conn.close()
PYEOF
)
t5d_rc=$?
set -e
if [ "$t5d_rc" -eq 0 ]; then
    pass "T5d: 0o700/0o600 backups, mode-preserving atomic --apply, binary preflight, and WAL idempotency verified"
else
    fail "T5d: --apply tests failed ($(cat "$t5d_err"))"
fi

# --- Section 12: T5e BaseException-Safe, Per-Target-Isolated, Non-Clobbering Rollback ---

t5e_err="$TMP_DIR/t5e_err.txt"
set +e
(
umask 0022
python3 -I -B - "$REPO_ROOT" "$TMP_DIR/t5e" 2>"$t5e_err" << 'PYEOF'
import hashlib, importlib.util, io, json, os, signal, sqlite3, subprocess, sys
from pathlib import Path
from unittest import mock

repo_root, work_dir = Path(sys.argv[1]), Path(sys.argv[2])
work_dir.mkdir(parents=True, exist_ok=True)
spec = importlib.util.spec_from_file_location("codebase_memory_migrate", repo_root / "bin/lib/codebase_memory_migrate.py")
mig = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mig)

def snapshot_tree(root: Path) -> dict[str, tuple]:
    snap: dict[str, tuple] = {}
    for dp_s, dnames, fnames in os.walk(root, followlinks=False):
        dp = Path(dp_s)
        snap[f"D:{dp.relative_to(root)}"] = (os.lstat(dp).st_mode & 0o777,)
        for name in sorted(dnames) + sorted(fnames):
            p, rel = dp / name, str((dp / name).relative_to(root))
            snap[(f"L:{rel}" if os.path.islink(p) else f"F:{rel}")] = (
                (os.readlink(p),) if os.path.islink(p)
                else ((os.lstat(p).st_mode & 0o777, hashlib.sha256(p.read_bytes()).hexdigest()) if os.path.isfile(p) else ())
            )
    return snap

def make_mock_cbm(path: Path, *, cfg_set_body: str) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        "#!/usr/bin/env python3\nimport os, sqlite3, sys\nfrom pathlib import Path\na = sys.argv[1:]\n"
        "if a == ['--version']: print('codebase-memory-mcp 0.12.1')\n"
        "elif a == ['config', '--help']: print('ignore_worktrees = false')\n"
        "elif a[:2] == ['cli', 'list_projects']: print('{\"projects\": []}')\n"
        "elif a[:4] == ['config', 'set', 'ignore_worktrees', 'true']:\n"
        + cfg_set_body
        + "else: sys.exit(2)\n",
        encoding="utf-8",
    )
    os.chmod(path, 0o755)
    return path

CG_BLK = "\n<!-- gentle-ai:codegraph-guidance -->\nUse codegraph_explore.\n<!-- /gentle-ai:codegraph-guidance -->\n"

def build_home(home: Path, target_bin: Path, *, cg_symlink: bool = False) -> Path:
    ag_real = work_dir / f"{home.name}_ag_agents_real"
    for d in (home / ".claude/agents", ag_real, home / ".gemini/config/gentle-ai", home / ".gentle-ai", home / ".local/bin", home / ".codegraph"):
        d.mkdir(parents=True, exist_ok=True)
    os.symlink(ag_real, home / ".gemini/config/agents")
    (home / ".codegraph/index.db").write_text("legacy-cg", encoding="utf-8")
    if cg_symlink:
        os.symlink("/opt/legacy/codegraph-bin", home / ".local/bin/codegraph")
    else:
        (home / ".local/bin/codegraph").write_text("#!/bin/sh\necho old\n", encoding="utf-8")
        os.chmod(home / ".local/bin/codegraph", 0o755)
    bin_link = home / ".local/bin/codebase-memory-mcp"
    os.symlink(target_bin, bin_link)
    os.symlink(repo_root / "plugins/sdlc-studio/agents/adversarial-verifier.md", home / ".claude/agents/adversarial-verifier.md")
    (home / ".claude/agents/.gentle-ai-native-agent-ownership.json").write_text('{"owner":"gentle-ai"}\n', encoding="utf-8")
    for n in ("jd-fix-agent.md", "jd-judge-a.md", "jd-judge-b.md"):
        (home / ".claude/agents" / n).write_text(f"---\nname: {n[:-3]}\ntools: Read, mcp__codegraph__explore\n---\nBody.{CG_BLK}", encoding="utf-8")
        (ag_real / n).write_text(f"---\nname: {n[:-3]}\n---\nAG body.{CG_BLK}", encoding="utf-8")
    for n in ("review-readability.md", "review-refuter.md", "review-reliability.md", "review-security.md", "review-tests.md"):
        (home / ".claude/agents" / n).write_text(f"---\nname: {n[:-3]}\ntools: []\n---\nDetached.{CG_BLK}", encoding="utf-8")
    (home / ".gemini/config/gentle-ai/guidance.md").write_text(f"# Guidance\nKeep.{CG_BLK}", encoding="utf-8")
    mcp_p = home / ".gemini/config/mcp_config.json"
    mcp_p.write_text(json.dumps({"mcpServers": {"codegraph": {"command": "/old/cg"}, "codebase-memory": {"command": "/old/cbm", "args": ["--old"]}}}) + "\n", encoding="utf-8")
    os.chmod(mcp_p, 0o640)
    cl_p = home / ".claude.json"
    cl_p.write_text(json.dumps({"mcpServers": {"codegraph": {"command": "/old/cg"}}}) + "\n", encoding="utf-8")
    os.chmod(cl_p, 0o600)
    (home / ".gentle-ai/state.json").write_text(json.dumps({"community_tools": ["engram", "codegraph"]}) + "\n", encoding="utf-8")
    return bin_link

def invoke_apply(home: Path, binary: Path, bak: Path) -> tuple[int, str, str]:
    out_b, err_b = io.StringIO(), io.StringIO()
    with mock.patch.object(sys, "stdout", out_b), mock.patch.object(sys, "stderr", err_b):
        rc = mig.apply_migration(home, binary, bak, repo_root=repo_root)
    return rc, out_b.getvalue(), err_b.getvalue()

# 1A. Existing _config.db mutated + _config.db-wal created before config set exits 1
fail_cfg_bin = make_mock_cbm(
    work_dir / "cbm-fail-cfg",
    cfg_set_body=(
        "    db = Path(os.environ['HOME']) / '.cache/codebase-memory-mcp/_config.db'\n"
        "    db.parent.mkdir(parents=True, exist_ok=True)\n"
        "    c = sqlite3.connect(str(db)); c.execute('PRAGMA journal_mode=WAL')\n"
        "    c.execute('CREATE TABLE IF NOT EXISTS config (key TEXT PRIMARY KEY, value TEXT)')\n"
        "    c.execute(\"INSERT OR REPLACE INTO config VALUES ('ignore_worktrees', 'corrupted')\")\n"
        "    c.commit()\n"
        "    Path(f'{db}-wal').write_bytes(b'fake-wal-bytes')\n"
        "    c.close(); sys.exit(1)\n"
    ),
)
h1a = work_dir / "h1a"
b1a, bak1a = build_home(h1a, fail_cfg_bin), work_dir / "bak1a"
db1a = h1a / ".cache/codebase-memory-mcp/_config.db"
db1a.parent.mkdir(parents=True, exist_ok=True)
c1a = sqlite3.connect(str(db1a))
c1a.execute("CREATE TABLE config (key TEXT PRIMARY KEY, value TEXT)")
c1a.execute("INSERT INTO config VALUES ('ignore_worktrees', 'false')")
c1a.commit(); c1a.close()
os.chmod(db1a, 0o640)
bef1a = snapshot_tree(h1a)
rc1a, _, err1a = invoke_apply(h1a, b1a, bak1a)
assert rc1a == 1 and "MIGRATE_ROLLBACK:" in err1a and bak1a.is_dir(), f"1A: rc={rc1a} err={err1a!r}"
assert not Path(f"{db1a}-wal").exists() and not Path(f"{db1a}-shm").exists(), "1A: sidecars not removed"
assert snapshot_tree(h1a) == bef1a, "1A: full home tree not restored byte-identically"

# 1B. Non-existent _config.db created + -wal before config set exits 1 (with symlink codegraph & newly created .claude.json)
h1b = work_dir / "h1b"
b1b, bak1b = build_home(h1b, fail_cfg_bin, cg_symlink=True), work_dir / "bak1b"
(h1b / ".claude.json").unlink()
bef1b = snapshot_tree(h1b)
rc1b, _, err1b = invoke_apply(h1b, b1b, bak1b)
assert rc1b == 1 and "MIGRATE_ROLLBACK:" in err1b and bak1b.is_dir(), f"1B: rc={rc1b} err={err1b!r}"
for suffix in ("", "-wal", "-shm"):
    assert not os.path.lexists(h1b / f".cache/codebase-memory-mcp/_config.db{suffix}"), f"1B: _config.db{suffix} left behind"
assert not os.path.lexists(h1b / ".claude.json"), "1B: newly created .claude.json was not unlinked"
assert os.path.islink(h1b / ".local/bin/codegraph") and os.readlink(h1b / ".local/bin/codegraph") == "/opt/legacy/codegraph-bin"
aft1b = snapshot_tree(h1b)
assert all(aft1b.get(k) == v for k, v in bef1b.items()), "1B: earlier targets not restored byte-identically"
assert not any(k.startswith(("F:", "L:")) and v != () and k not in bef1b for k, v in aft1b.items()), f"1B: unexpected leftover files/symlinks: {[k for k, v in aft1b.items() if k.startswith(('F:', 'L:')) and v != () and k not in bef1b]}"

# 2. Mid-apply write OSError, KeyboardInterrupt, and SIGTERM -> SystemExit(143)
good_bin = make_mock_cbm(
    work_dir / "cbm-good",
    cfg_set_body=(
        "    db = Path(os.environ['HOME']) / '.cache/codebase-memory-mcp/_config.db'\n"
        "    db.parent.mkdir(parents=True, exist_ok=True)\n"
        "    c = sqlite3.connect(str(db)); c.execute('CREATE TABLE IF NOT EXISTS config (key TEXT PRIMARY KEY, value TEXT)')\n"
        "    c.execute(\"INSERT OR REPLACE INTO config VALUES ('ignore_worktrees', 'true')\"); c.commit(); c.close()\n"
    ),
)
orig_replace = os.replace
for label, target_rel, exc_fn in (
    ("oserror", ".claude.json", lambda: (_ for _ in ()).throw(OSError("disk full"))),
    ("kbdint", ".gentle-ai/state.json", lambda: (_ for _ in ()).throw(KeyboardInterrupt())),
    ("sigterm", ".gentle-ai/state.json", lambda: os.kill(os.getpid(), signal.SIGTERM)),
):
    h2, bak2 = work_dir / f"h2_{label}", work_dir / f"bak2_{label}"
    b2 = build_home(h2, good_bin)
    bef2 = snapshot_tree(h2)
    orig_sig = signal.getsignal(signal.SIGTERM)
    def _inject_replace(src, dst, _t=str(h2 / target_rel), _fn=exc_fn):
        if str(dst) == _t and ".tmp." in str(src):
            _fn()
        return orig_replace(src, dst)
    with mock.patch.object(os, "replace", side_effect=_inject_replace):
        rc2, _, err2 = invoke_apply(h2, b2, bak2)
    assert signal.getsignal(signal.SIGTERM) == orig_sig, f"2-{label}: SIGTERM handler not restored"
    assert rc2 == 1 and "MIGRATE_ROLLBACK:" in err2 and bak2.is_dir(), f"2-{label}: rc={rc2} err={err2!r}"
    if label == "sigterm":
        assert "143" in err2, f"2-sigterm: expected 143 in {err2!r}"
    assert snapshot_tree(h2) == bef2, f"2-{label}: home tree not restored byte-identically"

# 3. Per-target rollback isolation: OSError restoring one target emits MIGRATE_ROLLBACK_FAILED and restores all others
h3, bak3 = work_dir / "h3_iso", work_dir / "bak3_iso"
b3 = build_home(h3, fail_cfg_bin)
bef3 = snapshot_tree(h3)
fail_target = str(h3 / ".gentle-ai/state.json")
def _fail_one_restore(src, dst):
    if str(dst) == fail_target and ".tmp." not in str(src):
        raise OSError("simulated locked dir")
    return orig_replace(src, dst)
with mock.patch.object(os, "replace", side_effect=_fail_one_restore):
    rc3, _, err3 = invoke_apply(h3, b3, bak3)
assert rc3 == 1 and "MIGRATE_ROLLBACK:" in err3 and "MIGRATE_ROLLBACK_FAILED: .gentle-ai/state.json" in err3 and bak3.is_dir(), f"3: rc={rc3} err={err3!r}"
aft3 = snapshot_tree(h3)
for k, v in bef3.items():
    if k == "F:.gentle-ai/state.json":
        continue
    assert aft3.get(k) == v, f"3: target {k} not restored ({aft3.get(k)} != {v})"

# 4. Pre-replace TOCTOU on .claude.json: preserves concurrent edit untouched and restores mcp_config.json
h4, bak4 = work_dir / "h4_toctou", work_dir / "bak4_toctou"
b4 = build_home(h4, good_bin)
bef4 = snapshot_tree(h4)
concurrent_claude = '{"concurrent_edit": true}\n'
orig_chmod = os.chmod
def _toctou_chmod(path, mode):
    orig_chmod(path, mode)
    if ".claude.json.tmp." in str(path):
        (h4 / ".claude.json").write_text(concurrent_claude, encoding="utf-8")
with mock.patch.object(os, "chmod", side_effect=_toctou_chmod):
    rc4, _, err4 = invoke_apply(h4, b4, bak4)
assert rc4 == 1 and "MIGRATE_ROLLBACK:" in err4 and "TOCTOU" in err4 and bak4.is_dir(), f"4: rc={rc4} err={err4!r}"
assert (h4 / ".claude.json").read_text(encoding="utf-8") == concurrent_claude, "4: concurrent .claude.json was overwritten"
assert snapshot_tree(h4)["F:.gemini/config/mcp_config.json"] == bef4["F:.gemini/config/mcp_config.json"], "4: mcp_config.json not restored"

# 5. Post-apply concurrent edit on mcp_config.json before config set failure -> MIGRATE_ROLLBACK_CONFLICT
concurrent_mcp = '{"post_apply_concurrent": true}\n'
conflict_bin = make_mock_cbm(
    work_dir / "cbm-conflict",
    cfg_set_body=(
        f"    (Path(os.environ['HOME']) / '.gemini/config/mcp_config.json').write_text({concurrent_mcp!r}, encoding='utf-8')\n"
        "    sys.exit(1)\n"
    ),
)
h5, bak5 = work_dir / "h5_conflict", work_dir / "bak5_conflict"
b5 = build_home(h5, conflict_bin)
bef5 = snapshot_tree(h5)
rc5, _, err5 = invoke_apply(h5, b5, bak5)
assert rc5 == 1 and "MIGRATE_ROLLBACK:" in err5 and "MIGRATE_ROLLBACK_CONFLICT: .gemini/config/mcp_config.json" in err5 and bak5.is_dir(), f"5: rc={rc5} err={err5!r}"
assert (h5 / ".gemini/config/mcp_config.json").read_text(encoding="utf-8") == concurrent_mcp, "5: concurrent post-apply edit clobbered"
aft5 = snapshot_tree(h5)
for k, v in bef5.items():
    if k == "F:.gemini/config/mcp_config.json":
        continue
    assert aft5.get(k) == v, f"5: unconflicted target {k} not restored ({aft5.get(k)} != {v})"
PYEOF
)
t5e_rc=$?
set -e
if [ "$t5e_rc" -eq 0 ]; then
    pass "T5e: BaseException/SIGTERM, per-target-isolated, TOCTOU, and non-clobbering rollback verified"
else
    fail "T5e: rollback tests failed ($(cat "$t5e_err"))"
fi

# --- Section 13: T6 End-to-End Integration Pipeline (sync-links -> pre-doctor -> dry-run -> apply -> post-doctor -> budgets) ---

t6_err="$TMP_DIR/t6_err.txt"
set +e
python3 -I -B - "$REPO_ROOT" "$TMP_DIR/t6" 2>"$t6_err" << 'PYEOF'
import hashlib, json, os, shutil, subprocess, sys
from pathlib import Path

repo_root, work_dir = Path(sys.argv[1]), Path(sys.argv[2])
tmp_h = work_dir / "home_e2e"
tmp_h.mkdir(parents=True, exist_ok=True)
base_env = {
    "PATH": os.environ.get("PATH", ""),
    "HOME": str(tmp_h),
    "PYTHONDONTWRITEBYTECODE": "1",
    "AI_WORKFLOW_TELEMETRY": "off",
    "AI_WORKFLOW_ENGRAM": "off",
}

stubs = work_dir / "tool-stubs"  # no doctor test runs a host tool
stubs.mkdir()
for tool, contract in json.loads((repo_root / "policies/tool-contracts.json").read_text(encoding="utf-8"))["tools"].items():
    (stubs / tool).write_text(f"#!/bin/sh\necho {tool} {contract['tested']}\n", encoding="utf-8")
    (stubs / tool).chmod(0o755)
doctor_env = base_env | {"PATH": f"{stubs}:{base_env['PATH']}"}

def run_cmd(argv: list[str]) -> subprocess.CompletedProcess[str]:
    env = doctor_env if "doctor" in argv else base_env
    return subprocess.run(argv, cwd=str(repo_root), capture_output=True, text=True, env=env)

def snapshot_tree(root: Path) -> dict[str, tuple]:
    snap: dict[str, tuple] = {}
    for dp_s, dnames, fnames in os.walk(root, followlinks=False):
        dp = Path(dp_s)
        snap[f"D:{dp.relative_to(root)}"] = (os.lstat(dp).st_mode & 0o777,)
        for name in sorted(dnames) + sorted(fnames):
            p, rel = dp / name, str((dp / name).relative_to(root))
            snap[(f"L:{rel}" if os.path.islink(p) else f"F:{rel}")] = (
                (os.readlink(p),) if os.path.islink(p)
                else ((os.lstat(p).st_mode & 0o777, hashlib.sha256(p.read_bytes()).hexdigest()) if os.path.isfile(p) else ())
            )
    return snap

# 1. Run sync-links in isolated throwaway HOME
r_sync = run_cmd([str(repo_root / "bin/ai-workflow"), "sync-links"])
assert r_sync.returncode == 0, f"sync-links failed: rc={r_sync.returncode} out={r_sync.stdout} err={r_sync.stderr}"

# Configure git global keys and clean optional JSON configs so doctor --global has 0 unrelated WARNs
assert run_cmd(["git", "config", "--global", "init.defaultBranch", "main"]).returncode == 0
assert run_cmd(["git", "config", "--global", "core.excludesfile", str(tmp_h / ".config/git/ignore")]).returncode == 0
(tmp_h / ".claude/settings.json").write_text('{"enabledPlugins": {}}\n', encoding="utf-8")
(tmp_h / ".gemini/config/hooks.json").write_text('{}\n', encoding="utf-8")

# 2. Populate realistic pre-024 $HOME fixture (active MCPs = 3 AG + 2 Claude = 5 <= max_global_mcps_warn)
ag_real = work_dir / "ag_agents_real"
for d in (tmp_h / ".claude/agents", ag_real, tmp_h / ".gemini/config/gentle-ai", tmp_h / ".gentle-ai", tmp_h / ".local/bin", tmp_h / ".codegraph"):
    d.mkdir(parents=True, exist_ok=True)
ag_link = tmp_h / ".gemini/config/agents"
if ag_link.is_symlink() or ag_link.is_file():
    ag_link.unlink()
elif ag_link.is_dir():
    shutil.rmtree(ag_link)
os.symlink(ag_real, ag_link)

(tmp_h / ".codegraph/index.db").write_text("legacy-cg", encoding="utf-8")
os.symlink("/opt/legacy/codegraph-bin", tmp_h / ".local/bin/codegraph")

cbm_bin = tmp_h / ".local/bin/codebase-memory-mcp"
cbm_bin.write_text(
    "#!/usr/bin/env python3\nimport os, sqlite3, sys\nfrom pathlib import Path\na = sys.argv[1:]\n"
    "if a == ['--version']: print('codebase-memory-mcp 0.12.1')\n"
    "elif a == ['config', '--help']: print('ignore_worktrees = false')\n"
    "elif a[:2] == ['cli', 'list_projects']: print('{\"projects\": []}')\n"
    "elif a[:4] == ['config', 'set', 'ignore_worktrees', 'true']:\n"
    "    db = Path(os.environ['HOME']) / '.cache/codebase-memory-mcp/_config.db'\n"
    "    db.parent.mkdir(parents=True, exist_ok=True)\n"
    "    c = sqlite3.connect(str(db)); c.execute('PRAGMA journal_mode=WAL')\n"
    "    c.execute('CREATE TABLE IF NOT EXISTS config (key TEXT PRIMARY KEY, value TEXT)')\n"
    "    c.execute(\"INSERT OR REPLACE INTO config VALUES ('ignore_worktrees', 'true')\")\n"
    "    c.commit(); c.close()\nelse: sys.exit(2)\n",
    encoding="utf-8",
)
os.chmod(cbm_bin, 0o755)

cg_blk = "\n<!-- gentle-ai:codegraph-guidance -->\nUse codegraph_explore.\n<!-- /gentle-ai:codegraph-guidance -->\n"
cl_own = tmp_h / ".claude/agents/.gentle-ai-native-agent-ownership.json"
ag_own = ag_real / ".gentle-ai-native-agent-ownership.json"

for n in ("jd-fix-agent.md", "jd-judge-a.md", "jd-judge-b.md"):
    (tmp_h / ".claude/agents" / n).write_text(f"---\nname: {n[:-3]}\ntools: Read, Grep, mcp__codegraph__codegraph_explore\n---\nBody.{cg_blk}", encoding="utf-8")
    (ag_real / n).write_text(f"---\nname: {n[:-3]}\n---\nAG body.{cg_blk}", encoding="utf-8")
for n in ("review-readability.md", "review-refuter.md", "review-reliability.md", "review-security.md", "review-tests.md"):
    (tmp_h / ".claude/agents" / n).write_text(f"---\nname: {n[:-3]}\ntools: []\n---\nDetached.{cg_blk}", encoding="utf-8")
# Real ledgers hold the hashes from before the migration; the migration edits these files, as locally_patched records
patched = {s["path"]: s["locally_patched"] for s in json.loads((repo_root / "policies/ownership.json").read_text(encoding="utf-8"))["surfaces"] if s["kind"] == "ledger"}
for own, shown in ((cl_own, "~/.claude/agents"), (ag_own, "~/.gemini/config/agents")):
    files = {n: hashlib.sha256((own.parent / n).read_bytes()).hexdigest() for n in patched[f"{shown}/{own.name}"] if (own.parent / n).is_file()}
    assert len(files) >= 3, files
    own.write_text(json.dumps({"version": 1, "files": files}) + "\n", encoding="utf-8")
own_before = (cl_own.read_bytes(), ag_own.read_bytes())
(tmp_h / ".gemini/config/gentle-ai/guidance.md").write_text(f"# Guidance\nKeep.{cg_blk}", encoding="utf-8")

(tmp_h / ".gemini/config/mcp_config.json").write_text(
    json.dumps({
        "mcpServers": {
            "codebase-memory": {"command": "/home/demo/.nvm/versions/node/v20.19.6/bin/codebase-memory-mcp", "args": [], "env": {"NODE_ENV": "production"}},
            "context7": {"url": "https://mcp.context7.com/mcp"},
            "engram": {"command": "engram", "args": ["mcp"]},
        }
    }) + "\n",
    encoding="utf-8",
)
(tmp_h / ".claude.json").write_text(
    json.dumps({
        "mcpServers": {
            "codegraph": {"command": "/opt/legacy/codegraph-bin"},
            "engram": {"command": "engram", "args": ["mcp"]},
        },
        "projects": {"/tmp/demo": {"mcpServers": {"codegraph": {"command": "/opt/legacy/codegraph-bin"}}}},
    }) + "\n",
    encoding="utf-8",
)
(tmp_h / ".gentle-ai/state.json").write_text(json.dumps({"installed_agents": [], "community_tools": ["codegraph"], "version": 1}) + "\n", encoding="utf-8")

# 3. Pre-migration doctor --global --json exits 3 with CODEGRAPH-RETIRED: WARN, CBM-HEALTH: WARN, 0 FAIL
r_doc_pre = run_cmd([str(repo_root / "bin/ai-workflow"), "doctor", "--global", "--json"])
assert r_doc_pre.returncode == 3, f"pre-doctor rc={r_doc_pre.returncode} out={r_doc_pre.stdout} err={r_doc_pre.stderr}"
pre_data = json.loads(r_doc_pre.stdout)
pre_checks = {c["id"]: c["status"] for c in pre_data["checks"]}
assert pre_data["summary"]["fail"] == 0, f"pre-doctor fails: {pre_data}"
assert pre_checks.get("CODEGRAPH-RETIRED") == "WARN", f"pre CODEGRAPH-RETIRED={pre_checks.get('CODEGRAPH-RETIRED')}"
assert pre_checks.get("CBM-HEALTH") == "WARN", f"pre CBM-HEALTH={pre_checks.get('CBM-HEALTH')}"

# 4. migrate-codebase-memory --dry-run exits 0 with zero writes
bef_dry = snapshot_tree(tmp_h)
r_dry = run_cmd([str(repo_root / "bin/ai-workflow"), "migrate-codebase-memory", "--dry-run"])
assert r_dry.returncode == 0, f"dry-run rc={r_dry.returncode} out={r_dry.stdout} err={r_dry.stderr}"
assert snapshot_tree(tmp_h) == bef_dry, "dry-run modified throwaway HOME"

# 5. migrate-codebase-memory --apply exits 0
r_app = run_cmd([str(repo_root / "bin/ai-workflow"), "migrate-codebase-memory", "--apply"])
assert r_app.returncode == 0, f"apply rc={r_app.returncode} out={r_app.stdout} err={r_app.stderr}"
mcp_post = json.loads((tmp_h / ".gemini/config/mcp_config.json").read_text(encoding="utf-8"))
assert mcp_post["mcpServers"]["codebase-memory"] == {"command": str(cbm_bin), "args": [], "env": {"NODE_ENV": "production"}}
assert (cl_own.read_bytes(), ag_own.read_bytes()) == own_before, "ownership ledgers were modified"

# 6. Post-migration doctor --global --json exits 0 (0 fails, 0 warns) and all 8 target checks PASS
r_doc_post = run_cmd([str(repo_root / "bin/ai-workflow"), "doctor", "--global", "--json"])
assert r_doc_post.returncode == 0, f"post-doctor rc={r_doc_post.returncode} out={r_doc_post.stdout} err={r_doc_post.stderr}"
post_data = json.loads(r_doc_post.stdout)
assert post_data["summary"]["fail"] == 0 and post_data["summary"]["warn"] == 0, f"post-doctor summary: {post_data}"
target_ids = ("CODEGRAPH-RETIRED", "CBM-HEALTH", "D-01", "D-01-PIN", "P-03", "P-03-STALE", "SYMLINK-HEALTH", "BUDGETS")
post_target = {c["id"]: c["status"] for c in post_data["checks"] if c["id"] in target_ids}
assert len(post_target) == 8 and all(v == "PASS" for v in post_target.values()), f"post target checks: {post_target}"

# 7. verify_budgets.py and verify_budgets.py --strict-footprint both exit 0 (PASS)
for extra in ([], ["--strict-footprint"]):
    r_bud = run_cmd([sys.executable, "-B", str(repo_root / "tests/verify_budgets.py"), *extra])
    assert r_bud.returncode == 0 and "PASS:" in r_bud.stdout, f"verify_budgets {extra}: rc={r_bud.returncode} out={r_bud.stdout} err={r_bud.stderr}"
PYEOF
t6_rc=$?
set -e
if [ "$t6_rc" -eq 0 ]; then
    pass "T6: end-to-end throwaway-HOME pipeline (sync-links, pre/post doctor 8/8 PASS, dry-run, apply, strict budgets) verified"
else
    fail "T6: end-to-end integration pipeline failed ($(cat "$t6_err"))"
fi

echo ""
echo "test_codebase_memory.sh summary: $PASS_COUNT passed, $FAIL_COUNT failed"
[ "$FAIL_COUNT" -eq 0 ]
