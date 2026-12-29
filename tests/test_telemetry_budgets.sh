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
cp "$REPO_ROOT/policies/model-routing.json" "$BAD_POL/"
cp "$REPO_ROOT/policies/tool-contracts.json" "$REPO_ROOT/policies/ownership.json" "$BAD_POL/"
printf '{"schema_version":1,"max_global_rule_bytes":"ten-k","max_global_skills_warn":25,"max_global_mcps_warn":5,"max_skill_lines":60,"max_skill_bytes":4000,"max_sdlc_skills_total_bytes":24000,"max_global_mcps_fail":8}\n' > "$BAD_POL/context-budgets.json"
set +e
bad_pol_out="$(AI_WORKFLOW_POLICIES_DIR="$BAD_POL" python3 -B "$REPO_ROOT/tests/validate_schemas.py" --policies 2>&1)"
bad_pol_rc=$?
set -e
if [ "$bad_pol_rc" -ne 0 ] && printf '%s' "$bad_pol_out" | grep -Fq "FAIL: context-budgets.json: 'max_global_rule_bytes' must be a positive integer"; then
    pass "S13.3a(neg): validate_schemas.py --policies rejects non-integer context-budgets.json"
else
    fail "S13.3a: validate_schemas.py --policies should reject non-integer context-budgets.json (rc=$bad_pol_rc, out=$bad_pol_out)"
fi

# S13.3b: Dual-agent skill footprint (40 skills across AG + enabled Claude plugins, 30 decoy marketplace skills,
#         2 cross-agent same-named skills -> doctor exits 3 WARN with count=40, 0 overlaps, plugins=; verify_budgets exits 0)
FIX_HOME="$TMP_ROOT/home_40"
mkdir -p "$FIX_HOME/.gemini/config/rules" "$FIX_HOME/.gemini/config/plugins/ag-pack/skills" \
         "$FIX_HOME/.claude/plugins/cache/mkt/cl-pack/skills" \
         "$FIX_HOME/.claude/plugins/marketplaces/uninstalled/skills" \
         "$FIX_HOME/.local/bin" "$FIX_HOME/.gentle-ai" "$FIX_HOME/bin"
while read -r name version; do
    printf '#!/usr/bin/env bash\necho "%s %s"\n' "$name" "$version" > "$FIX_HOME/bin/$name"
    chmod +x "$FIX_HOME/bin/$name"
done < <(jq -r '.tools | to_entries[] | "\(.key) \(.value.tested)"' "$REPO_ROOT/policies/tool-contracts.json")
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
doc_json="$(HOME="$FIX_HOME" PATH="$FIX_HOME/bin:$PATH" AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" doctor --global --json)"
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
    "effort","input_tokens","output_tokens","cache_read_tokens","cache_write_tokens","thinking_tokens",
}
assert set(latest.keys()) == expected_keys, f"Unexpected keys: {set(latest.keys())}"
assert re.match(r"^[0-9a-f]{16}$", latest["project_hash"]), f"Invalid project_hash: {latest['project_hash']}"
assert latest["tier"] == "Tier 2" and latest["verifier_findings"] == 1
assert latest["effort"] == "medium" and all(latest[k] is None for k in expected_keys if k.endswith("_tokens")), latest

# Static zero-network check on telemetry.py
src = Path(sys.argv[2]).read_text(encoding="utf-8")
for banned in ("urllib", "http.client", "socket", "requests", "curl", "wget", "/dev/tcp"):
    assert banned not in src, f"Forbidden network reference in telemetry.py: {banned}"
PYEOF
pass "S13.1c: closed 18-key allowlist, zero prompt leak, 180-day locked rotation, and zero-network check verified"

# Unwritable state dir must NOT alter ai-delegate exit code
UNWRITABLE="$TMP_ROOT/not_a_dir"
printf 'blocker\n' > "$UNWRITABLE"
if AI_WORKFLOW_TELEMETRY=on AI_WORKFLOW_STATE_DIR="$UNWRITABLE" AI_WORKFLOW_ROOT="$REPO_ROOT" \
    "$REPO_ROOT/bin/ai-delegate" claude --prompt-id reviewer/adversarial-diff-review --record-only "ok" >/dev/null 2>&1; then
    pass "S13.1d: unwritable AI_WORKFLOW_STATE_DIR is non-fatal and preserves ai-delegate exit 0"
else
    fail "S13.1d: unwritable AI_WORKFLOW_STATE_DIR broke ai-delegate exit code"
fi

# S13.2: ai-workflow metrics exact fixture assertions (10 tasks + 1 malformed, 2 v* tags, 2 incidents) + error contracts
MET_STATE="$TMP_ROOT/metrics_state"
MET_REPO="$TMP_ROOT/metrics_repo"
NON_GIT="$TMP_ROOT/non_git_dir"
EMPTY_STATE="$TMP_ROOT/empty_state"
mkdir -p "$MET_STATE" "$MET_REPO/docs/sre/incidents" "$NON_GIT" "$EMPTY_STATE"

git -C "$MET_REPO" init -q -b main
git -C "$MET_REPO" config user.email "dev@example.com"
git -C "$MET_REPO" config user.name "Dev"
printf 'v1\n' > "$MET_REPO/app.txt"
git -C "$MET_REPO" add app.txt
git -C "$MET_REPO" commit -q -m "feat: initial"
git -C "$MET_REPO" tag -a v1.0.0 -m "release v1.0.0"
printf 'v2\n' >> "$MET_REPO/app.txt"
git -C "$MET_REPO" add app.txt
git -C "$MET_REPO" commit -q -m "feat: second"
git -C "$MET_REPO" tag -a v1.1.0 -m "release v1.1.0"

python3 -B - "$MET_STATE/telemetry.jsonl" "$MET_REPO" << 'PYEOF'
import hashlib, json, sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

log_path = Path(sys.argv[1])
repo = Path(sys.argv[2]).resolve()
phash = hashlib.sha256(str(repo).encode("utf-8")).hexdigest()[:16]
now = datetime.now(timezone.utc)
ts = (now - timedelta(days=2)).strftime("%Y-%m-%dT%H:%M:%SZ")

rows = []
for i in range(4):
    rows.append({"timestamp":ts,"project_hash":phash,"spec":"s1","task":f"T{i}","tier":"Tier 1","agent":"claude","model":"m","prompt_id":"builder/tdd-slice","iterations":1,"verifier_findings":0,"escaped_defect":False,"exit_code":0})
for i in range(4):
    rows.append({"timestamp":ts,"project_hash":phash,"spec":"s2","task":f"T{i}","tier":"Tier 2","agent":"claude","model":"m","prompt_id":"builder/tdd-slice","iterations":2,"verifier_findings":1,"escaped_defect":False,"exit_code":0})
for i in range(2):
    rows.append({"timestamp":ts,"project_hash":phash,"spec":"s3","task":f"T{i}","tier":"Tier 3","agent":"claude","model":"m","prompt_id":"reviewer/adversarial-diff-review","iterations":1,"verifier_findings":2,"escaped_defect":False,"exit_code":0})

content = "\n".join(json.dumps(r) for r in rows) + "\n{broken_json_line\n"
log_path.write_text(content, encoding="utf-8")

inc1_det = (now - timedelta(days=3, hours=2)).strftime("%Y-%m-%dT%H:%M:%SZ")
inc1_res = (now - timedelta(days=3)).strftime("%Y-%m-%dT%H:%M:%SZ")
inc2_det = (now - timedelta(days=1, hours=4)).strftime("%Y-%m-%dT%H:%M:%SZ")
inc2_res = (now - timedelta(days=1)).strftime("%Y-%m-%dT%H:%M:%SZ")

(repo / "docs/sre/incidents/inc-001.md").write_text(
    f"---\ndetected_at: {inc1_det}\nresolved_at: {inc1_res}\ncaused_by_release: true\n---\n# Inc 1\n",
    encoding="utf-8",
)
(repo / "docs/sre/incidents/inc-002.md").write_text(
    f"---\ndetected_at: {inc2_det}\nresolved_at: {inc2_res}\ncaused_by_release: false\n---\n# Inc 2\n",
    encoding="utf-8",
)
PYEOF

met_json="$(AI_WORKFLOW_STATE_DIR="$MET_STATE" "$REPO_ROOT/bin/ai-workflow" metrics --project "$MET_REPO" --since 30d --json 2>/dev/null)"
empty_json="$(AI_WORKFLOW_STATE_DIR="$EMPTY_STATE" "$REPO_ROOT/bin/ai-workflow" metrics --project "$NON_GIT" --since 30d --json)"
set +e
AI_WORKFLOW_STATE_DIR="$MET_STATE" "$REPO_ROOT/bin/ai-workflow" metrics --since bogus --json >/dev/null 2>&1
rc_bad_since=$?
set -e

if printf '%s' "$met_json" | jq -e '
    .window_days == 30
    and .total_tasks == 10
    and .malformed_lines == 1
    and .per_tier["Tier 1"].count == 4
    and .per_tier["Tier 2"].count == 4
    and .per_tier["Tier 3"].count == 2
    and .dora.releases_counted == 2
    and .dora.incidents_counted == 2
    and .dora.change_failure_rate == 0.5
    and .dora.mttr_hours_median == 3
' >/dev/null \
    && printf '%s' "$empty_json" | jq -e '.total_tasks == 0 and .dora.releases_counted == 0' >/dev/null \
    && [ "$rc_bad_since" -eq 2 ]; then
    pass "S13.2: ai-workflow metrics exact DORA/per_tier fixture values, empty/non-git graceful zeroing, and invalid --since exit 2 verified"
else
    fail "S13.2: metrics assertion failed (bad_since=$rc_bad_since met=$met_json empty=$empty_json)"
fi

# B1/B2 adversarial regression: ai-delegate run from a subdirectory maps to canonical repo root hash, and ai-workflow help lists metrics
E2E_STATE="$TMP_ROOT/e2e_state"
mkdir -p "$MET_REPO/src/nested"
(cd "$MET_REPO/src/nested" && AI_WORKFLOW_TELEMETRY=on AI_WORKFLOW_STATE_DIR="$E2E_STATE" AI_WORKFLOW_ROOT="$REPO_ROOT" \
    "$REPO_ROOT/bin/ai-delegate" claude --prompt-id reviewer/adversarial-diff-review --tier 3 --findings 0 --record-only "sub-dir check" >/dev/null)
e2e_json="$(AI_WORKFLOW_STATE_DIR="$E2E_STATE" "$REPO_ROOT/bin/ai-workflow" metrics --project "$MET_REPO" --since 30d --json)"
help_txt="$("$REPO_ROOT/bin/ai-workflow" help)"
if printf '%s' "$e2e_json" | jq -e '.total_tasks == 1 and .per_tier["Tier 3"].count == 1' >/dev/null \
    && printf '%s' "$help_txt" | grep -Fq "metrics [--project <path>]"; then
    pass "B1/B2: subdirectory ai-delegate telemetry matches repo-root metrics hash and ai-workflow help documents metrics"
else
    fail "B1/B2: regression failed (e2e=$e2e_json)"
fi

# S31.7a: effort and token use of each run, as the CLI reports them
USE_STATE="$TMP_ROOT/usage_state"
USE_LOG="$USE_STATE/telemetry.jsonl"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$MOCK_OUT"\nexit "${MOCK_RC:-0}"\n' > "$TMP_ROOT/mock-cli"
chmod +x "$TMP_ROOT/mock-cli"
use_bad=""
use_run() { # use_run <label> <want rc> <want effort,in,out,cache read,cache write,thinking> <envelope> <delegate args...>
    local label="$1" want_rc="$2" want="$3" rc=0 got; export MOCK_OUT="$4"; shift 4
    AI_WORKFLOW_TELEMETRY=on AI_WORKFLOW_STATE_DIR="$USE_STATE" AI_WORKFLOW_ROOT="$REPO_ROOT" \
        AI_DELEGATE_CLAUDE_BIN="$TMP_ROOT/mock-cli" AI_DELEGATE_AGY_BIN="$TMP_ROOT/mock-cli" \
        "$REPO_ROOT/bin/ai-delegate" "$@" "PROMPT_BODY" >/dev/null 2>&1 || rc=$?
    got="$(tail -n 1 "$USE_LOG" | jq -c '[.effort,.input_tokens,.output_tokens,.cache_read_tokens,.cache_write_tokens,.thinking_tokens]')"
    { [ "$rc" -eq "$want_rc" ] && [ "$got" = "[$want]" ]; } || use_bad="$use_bad [$label rc=$rc got=$got want=[$want]]"
}
AUDIT=(--prompt-id reviewer/adversarial-diff-review --tier 3)
CL_USE='"input_tokens":2,"cache_creation_input_tokens":9570,"cache_read_input_tokens":658,"output_tokens":209,"output_tokens_details":{"thinking_tokens":205}'
AG_USE='"input_tokens":11,"output_tokens":12,"thinking_tokens":13,"cache_read_tokens":14,"total_tokens":50'
use_run claude 0 '"high",2,209,658,9570,205' "{\"session_id\":\"s\",\"result\":\"RESPONSE_BODY\",\"usage\":{$CL_USE}}" claude "${AUDIT[@]}"
use_run gemini 0 'null,11,12,14,null,13' "{\"conversation_id\":\"s\",\"status\":\"SUCCESS\",\"response\":\"RESPONSE_BODY\",\"usage\":{$AG_USE}}" gemini "${AUDIT[@]}"
use_run gemini-effort 0 '"low",null,null,null,null,null' '{"conversation_id":"s","status":"SUCCESS","response":"x"}' gemini "${AUDIT[@]}" --model gemini-4-neon-high --effort low
use_run invalid-values 0 'null,null,null,null,null,null' '{"session_id":"s","result":"x","usage":{"input_tokens":true,"output_tokens":-1,"cache_read_input_tokens":1.5,"cache_creation_input_tokens":"7","output_tokens_details":[3]}}' claude "${AUDIT[@]}" --model opus --effort SECRET
use_run partial 0 '"high",null,0,null,null,null' '{"session_id":"s","result":"x","usage":{"output_tokens":0,"output_tokens_details":null}}' claude "${AUDIT[@]}"
use_run usage-not-an-object 0 '"high",null,null,null,null,null' '{"session_id":"s","result":"x","usage":"SECRET"}' claude "${AUDIT[@]}"
use_run not-json 7 '"high",null,null,null,null,null' 'raw SECRET text' claude "${AUDIT[@]}"
use_run quota 6 'null,0,0,0,null,0' '{"conversation_id":"s","status":"ERROR","error":"quota reached ERROR_BODY","usage":{"input_tokens":0,"output_tokens":0,"thinking_tokens":0,"cache_read_tokens":0}}' gemini "${AUDIT[@]}"
use_run record-only 0 '"high",null,null,null,null,null' '' claude "${AUDIT[@]}" --record-only
[ "$(jq -c 'keys | length' "$USE_LOG" | sort -u)" = 18 ] || use_bad="$use_bad [keys]"
! grep -Eq 'SECRET|_BODY' "$USE_LOG" || use_bad="$use_bad [text leaked]"
if [ -z "$use_bad" ]; then
    pass "S31.7a: telemetry records effort and token use of both CLIs, null for missing or invalid values, and no text"
else
    fail "S31.7a: token use is wrong:$use_bad"
fi

# S31.7b: usage totals over old and new records
SUM_STATE="$TMP_ROOT/usage_sum"
mkdir -p "$SUM_STATE"
python3 -I -B - "$SUM_STATE/telemetry.jsonl" << 'PYEOF'
import json, sys
from datetime import datetime, timezone
from pathlib import Path
base = {"timestamp": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "project_hash": "0", "tier": "Tier 3",
        "agent": "claude", "model": "opus", "prompt_id": "p/a", "exit_code": 0}
tokens = ("input_tokens", "output_tokens", "cache_read_tokens", "cache_write_tokens", "thinking_tokens")
new = lambda effort, *vals, **kw: {**base, "effort": effort, **dict(zip(tokens, vals)), **kw}
rows = [
    base,
    new(None, None, None, None, None, None, exit_code=7),
    new("high", 1, 2, 3, 4, 5),
    new("high", 10, None, 30, None, 50, exit_code=1),
    new("high", 0, 0, 0, None, 0, exit_code=6),
    new("high", True, -5, "9", 1.5, None),
    new(None, 7, 7, 7, None, 7, agent="gemini", model="gemini-4-carbon-high"),
]
Path(sys.argv[1]).write_text("\n".join(map(json.dumps, rows)) + "\n", encoding="utf-8")
PYEOF
sum_want="$(jq -cnS '
    def e($a; $m; $ef; $n; $f; $q; $w; $t): {agent:$a, model:$m, effort:$ef, prompt_id:"p/a", runs:$n, failed_runs:$f,
        quota_failures:$q, runs_with_usage:$w, input_tokens:$t[0], output_tokens:$t[1], cache_read_tokens:$t[2],
        cache_write_tokens:$t[3], thinking_tokens:$t[4]};
    [e("claude"; "opus"; null; 2; 1; 0; 0; [0,0,0,0,0]), e("claude"; "opus"; "high"; 4; 2; 1; 3; [11,2,33,4,55]),
     e("gemini"; "gemini-4-carbon-high"; null; 1; 0; 0; 1; [7,7,7,0,7])]')"
sum_got="$(AI_WORKFLOW_STATE_DIR="$SUM_STATE" "$REPO_ROOT/bin/ai-workflow" metrics --json | jq -cS .usage)"
sum_text="$(AI_WORKFLOW_STATE_DIR="$SUM_STATE" "$REPO_ROOT/bin/ai-workflow" metrics)"
if [ "$sum_got" = "$sum_want" ] && [ "$(grep -c '^  usage ' <<< "$sum_text")" -eq 3 ] \
    && [ "$(jq -c '[keys_unsorted[] | select(. != "usage")]' <<< "$met_json")" = '["window_days","total_tasks","malformed_lines","per_tier","dora"]' ] \
    && [ "$(jq -c .usage <<< "$empty_json")" = '[]' ]; then
    pass "S31.7b: metrics totals token use per agent, model, effort and prompt, over old and new records"
else
    fail "S31.7b: usage totals are wrong (got=$sum_got want=$sum_want text='$sum_text')"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
