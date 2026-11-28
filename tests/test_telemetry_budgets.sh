#!/usr/bin/env bash
# Spec 013 verification suite: context-budgets policy, dual-agent P-06 guard, local telemetry, and DORA metrics.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT"' EXIT

# S13.3a: validate_schemas.py --policies accepts repo context-budgets.json and rejects invalid types/missing keys
if python3 -B "$REPO_ROOT/tests/validate_schemas.py" --policies >/dev/null; then
    pass "S13.3a: policies/context-budgets.json passes validate_schemas.py --policies"
else
    fail "S13.3a: validate_schemas.py --policies failed"
fi

BAD_POL="$TMP_ROOT/bad_policies"
mkdir -p "$BAD_POL"
cp "$REPO_ROOT/policies/role-permissions.json" "$BAD_POL/"
cp "$REPO_ROOT/policies/mcp-allowlist.json" "$BAD_POL/"
printf '{"schema_version":1,"max_global_rule_bytes":"ten-k","max_global_skills_warn":25,"max_global_mcps_warn":5}\n' > "$BAD_POL/context-budgets.json"
if AI_WORKFLOW_POLICIES_DIR="$BAD_POL" python3 -B "$REPO_ROOT/tests/validate_schemas.py" --policies >/dev/null 2>&1; then
    fail "S13.3a: validate_schemas.py --policies should reject non-integer context-budgets.json"
else
    pass "S13.3a(neg): validate_schemas.py --policies rejects non-integer context-budgets.json"
fi

# S13.3b: Dual-agent skill footprint (40 skills across AG + enabled Claude plugins, 30 decoy marketplace skills,
#         2 cross-agent same-named skills -> doctor exits 3 WARN with count=40, 0 overlaps, plugins=; verify_budgets exits 0)
FIX_HOME="$TMP_ROOT/home_40"
mkdir -p "$FIX_HOME/.gemini/config/rules" "$FIX_HOME/.gemini/config/plugins/ag-pack/skills" \
         "$FIX_HOME/.claude/plugins/cache/mkt/cl-pack/skills" \
         "$FIX_HOME/.claude/plugins/marketplaces/uninstalled/skills" \
         "$FIX_HOME/.local/bin" "$FIX_HOME/.gentle-ai"
ln -s "$REPO_ROOT/rules/GEMINI.md" "$FIX_HOME/.gemini/GEMINI.md"
ln -s "$REPO_ROOT/rules/persona-compact.md" "$FIX_HOME/.gemini/config/rules/persona-compact.md"
ln -s "$REPO_ROOT/rules/engram-compact.md" "$FIX_HOME/.gemini/config/rules/engram-compact.md"
cp "$REPO_ROOT/rules/claude-workflow-block.md" "$FIX_HOME/.claude/CLAUDE.md"
ln -s "$REPO_ROOT/bin/ai-workflow" "$FIX_HOME/.local/bin/ai-workflow"
ln -s "$REPO_ROOT/bin/ai-delegate" "$FIX_HOME/.local/bin/ai-delegate"
ln -s "$REPO_ROOT/bin/project-bootstrap" "$FIX_HOME/.local/bin/project-bootstrap"
printf '{"installed_agents":[]}\n' > "$FIX_HOME/.gentle-ai/state.json"
printf '{"enabledPlugins":{"cl-pack@mkt":true}}\n' > "$FIX_HOME/.claude/settings.json"
printf '{"mcpServers":{}}\n' > "$FIX_HOME/.gemini/config/mcp_config.json"
printf '{"mcpServers":{}}\n' > "$FIX_HOME/.claude.json"
git config --file "$FIX_HOME/.gitconfig" init.defaultBranch main

# 20 Antigravity skills (including shared-1, shared-2)
for i in $(seq 1 18); do
    mkdir -p "$FIX_HOME/.gemini/config/plugins/ag-pack/skills/ag-skill-$i"
    printf -- '---\nname: ag-skill-%s\n---\n' "$i" > "$FIX_HOME/.gemini/config/plugins/ag-pack/skills/ag-skill-$i/SKILL.md"
done
for s in shared-1 shared-2; do
    mkdir -p "$FIX_HOME/.gemini/config/plugins/ag-pack/skills/$s"
    printf -- '---\nname: %s\n---\n' "$s" > "$FIX_HOME/.gemini/config/plugins/ag-pack/skills/$s/SKILL.md"
done

# 20 enabled Claude skills (including shared-1, shared-2 -> cross-agent parity must NOT trigger overlap)
for i in $(seq 1 18); do
    mkdir -p "$FIX_HOME/.claude/plugins/cache/mkt/cl-pack/skills/cl-skill-$i"
    printf -- '---\nname: cl-skill-%s\n---\n' "$i" > "$FIX_HOME/.claude/plugins/cache/mkt/cl-pack/skills/cl-skill-$i/SKILL.md"
done
for s in shared-1 shared-2; do
    mkdir -p "$FIX_HOME/.claude/plugins/cache/mkt/cl-pack/skills/$s"
    printf -- '---\nname: %s\n---\n' "$s" > "$FIX_HOME/.claude/plugins/cache/mkt/cl-pack/skills/$s/SKILL.md"
done

# 30 uninstalled marketplace decoy skills (must be EXCLUDED)
for i in $(seq 1 30); do
    mkdir -p "$FIX_HOME/.claude/plugins/marketplaces/uninstalled/skills/decoy-$i"
    printf -- '---\nname: decoy-%s\n---\n' "$i" > "$FIX_HOME/.claude/plugins/marketplaces/uninstalled/skills/decoy-$i/SKILL.md"
done

set +e
doc_json="$(HOME="$FIX_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" doctor --global --json)"
doc_rc=$?
HOME="$FIX_HOME" python3 -B "$REPO_ROOT/tests/verify_budgets.py" >/dev/null
vb_rc=$?
set -e

p06_msg="$(printf '%s' "$doc_json" | jq -r '.checks[] | select(.id == "P-06") | .message')"
p06_st="$(printf '%s' "$doc_json" | jq -r '.checks[] | select(.id == "P-06") | .status')"

if [ "$doc_rc" -eq 3 ] && [ "$p06_st" = "WARN" ] \
    && [[ "$p06_msg" == *"count=40 (>25)"* ]] \
    && [[ "$p06_msg" != *"overlaps="* ]] \
    && [[ "$p06_msg" == *"plugins=ag:ag-pack:20,claude:cl-pack:20"* ]] \
    && [ "$vb_rc" -eq 0 ]; then
    pass "S13.3b: doctor P-06 exits 3 WARN with 40 skills (excluding 30 marketplace decoys, 0 cross-agent overlaps), plugins breakdown, and verify_budgets exits 0"
else
    fail "S13.3b: mismatch (doc_rc=$doc_rc vb_rc=$vb_rc p06_st=$p06_st p06_msg=$p06_msg)"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
