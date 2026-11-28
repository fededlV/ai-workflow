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

# S13.1: Local-only metadata telemetry, flag validation, opt-out, 180-day rotation, non-fatal write, zero network
STATE_TMP="$TMP_ROOT/state"
set +e
AI_WORKFLOW_TELEMETRY=on AI_WORKFLOW_STATE_DIR="$STATE_TMP" AI_WORKFLOW_ROOT="$REPO_ROOT" \
    "$REPO_ROOT/bin/ai-delegate" claude --prompt-id reviewer/adversarial-diff-review --tier 9 --record-only "secret-prompt-text" >/dev/null 2>&1
rc_bad_tier=$?
AI_WORKFLOW_TELEMETRY=on AI_WORKFLOW_STATE_DIR="$STATE_TMP" AI_WORKFLOW_ROOT="$REPO_ROOT" \
    "$REPO_ROOT/bin/ai-delegate" claude --prompt-id reviewer/adversarial-diff-review --findings abc --record-only "secret-prompt-text" >/dev/null 2>&1
rc_bad_find=$?
set -e
if [ "$rc_bad_tier" -eq 2 ] && [ "$rc_bad_find" -eq 2 ] && [ ! -f "$STATE_TMP/telemetry.jsonl" ]; then
    pass "S13.1a: invalid --tier/--findings exit 2 without writing telemetry"
else
    fail "S13.1a: invalid flag handling failed (tier=$rc_bad_tier find=$rc_bad_find)"
fi

# Opt-out writes nothing
AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_STATE_DIR="$STATE_TMP" AI_WORKFLOW_ROOT="$REPO_ROOT" \
    "$REPO_ROOT/bin/ai-delegate" claude --prompt-id reviewer/adversarial-diff-review --tier 2 --findings 1 --record-only "secret-prompt-text" >/dev/null
if [ ! -f "$STATE_TMP/telemetry.jsonl" ]; then
    pass "S13.1b: AI_WORKFLOW_TELEMETRY=off writes nothing"
else
    fail "S13.1b: telemetry.jsonl was created despite AI_WORKFLOW_TELEMETRY=off"
fi

# Seed 200-day-old + 5-day-old records to verify locked 180-day rotation
mkdir -p "$STATE_TMP"
python3 -B - "$STATE_TMP/telemetry.jsonl" << 'PYEOF'
import json, sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
now = datetime.now(timezone.utc)
old_ts = (now - timedelta(days=200)).strftime("%Y-%m-%dT%H:%M:%SZ")
new_ts = (now - timedelta(days=5)).strftime("%Y-%m-%dT%H:%M:%SZ")
base = {"project_hash":"0123456789abcdef","spec":"s","task":"T1","tier":"Tier 1","agent":"claude","model":"default","prompt_id":"builder/tdd-slice","iterations":1,"verifier_findings":0,"escaped_defect":False,"exit_code":0}
Path(sys.argv[1]).write_text(
    json.dumps({**base, "timestamp": old_ts, "task": "OLD"}) + "\n" +
    json.dumps({**base, "timestamp": new_ts, "task": "RECENT"}) + "\n",
    encoding="utf-8",
)
PYEOF

AI_WORKFLOW_TELEMETRY=on AI_WORKFLOW_STATE_DIR="$STATE_TMP" AI_WORKFLOW_ROOT="$REPO_ROOT" \
    "$REPO_ROOT/bin/ai-delegate" claude --prompt-id reviewer/adversarial-diff-review --tier 2 --findings 1 --record-only "TOP_SECRET_PROMPT_BODY" >/dev/null

python3 -B - "$STATE_TMP/telemetry.jsonl" "$REPO_ROOT/bin/lib/telemetry.py" << 'PYEOF'
import json, re, sys
from pathlib import Path

log_text = Path(sys.argv[1]).read_text(encoding="utf-8")
assert "TOP_SECRET_PROMPT_BODY" not in log_text, "Prompt body leaked into telemetry!"
lines = [json.loads(l) for l in log_text.splitlines() if l.strip()]
assert len(lines) == 2, f"Expected 2 records after 180d rotation (RECENT + new), got {len(lines)}"
assert all(r["task"] != "OLD" for r in lines), "200-day-old record was not pruned"
latest = lines[-1]
expected_keys = {
    "timestamp","project_hash","spec","task","tier","agent","model",
    "prompt_id","iterations","verifier_findings","escaped_defect","exit_code",
}
assert set(latest.keys()) == expected_keys, f"Unexpected keys: {set(latest.keys())}"
assert re.match(r"^[0-9a-f]{16}$", latest["project_hash"]), f"Invalid project_hash: {latest['project_hash']}"
assert latest["tier"] == "Tier 2" and latest["verifier_findings"] == 1

# Static zero-network check on telemetry.py
src = Path(sys.argv[2]).read_text(encoding="utf-8")
for banned in ("urllib", "http.client", "socket", "requests", "curl", "wget", "/dev/tcp"):
    assert banned not in src, f"Forbidden network reference in telemetry.py: {banned}"
PYEOF
pass "S13.1c: closed 12-key allowlist, zero prompt leak, 180-day locked rotation, and zero-network check verified"

# Unwritable state dir must NOT alter ai-delegate exit code
UNWRITABLE="$TMP_ROOT/not_a_dir"
printf 'blocker\n' > "$UNWRITABLE"
if AI_WORKFLOW_TELEMETRY=on AI_WORKFLOW_STATE_DIR="$UNWRITABLE" AI_WORKFLOW_ROOT="$REPO_ROOT" \
    "$REPO_ROOT/bin/ai-delegate" claude --prompt-id reviewer/adversarial-diff-review --record-only "ok" >/dev/null 2>&1; then
    pass "S13.1d: unwritable AI_WORKFLOW_STATE_DIR is non-fatal and preserves ai-delegate exit 0"
else
    fail "S13.1d: unwritable AI_WORKFLOW_STATE_DIR broke ai-delegate exit code"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
