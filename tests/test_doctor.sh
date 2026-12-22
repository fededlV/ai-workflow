#!/usr/bin/env bash
# Spec 002 verification suite: ai-workflow doctor (--global / --project / --json / read-only / symlink).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AI_WF_LINK="$HOME/.local/bin/ai-workflow"

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP_BASE="$(mktemp -d)"
trap 'rm -rf "$TMP_BASE"' EXIT

# Build clean isolated HOME fixture + stubbed external binaries
make_clean_home() {
    local h="$1"
    mkdir -p "$h/.gemini/config/skills" "$h/.claude/skills" "$h/.gentle-ai" "$h/.config/git" "$h/bin"
    cp "$REPO_ROOT/rules/GEMINI.md" "$h/.gemini/GEMINI.md"
    cat "$REPO_ROOT/rules/claude-workflow-block.md" > "$h/.claude/CLAUDE.md"
    printf '{"mcpServers": {"context7": {}}}\n' > "$h/.gemini/config/mcp_config.json"
    printf '{}\n' > "$h/.gemini/config/hooks.json"
    printf '{"enabledPlugins": {"engram@engram": true}}\n' > "$h/.claude/settings.json"
    printf '{"mcpServers": {"engram": {}}}\n' > "$h/.claude.json"
    printf '{"installed_agents": []}\n' > "$h/.gentle-ai/state.json"
    printf '*.tmp\n' > "$h/.config/git/ignore"
    HOME="$h" git config --global init.defaultBranch main
    HOME="$h" git config --global core.excludesfile "$h/.config/git/ignore"
    # Stubbed external binaries so they never mutate fixture HOME
    stub_tools "$h/bin"
}
# Stubs for the five third-party tools with the versions of the policy, so that no test depends on the host's tools
stub_tools() {
    local name version
    while read -r name version; do
        printf '#!/usr/bin/env bash\necho "%s %s"\n' "$name" "$version" > "$1/$name"
        chmod +x "$1/$name"
    done < <(jq -r '.tools | to_entries[] | "\(.key) \(.value.tested)"' "$REPO_ROOT/policies/tool-contracts.json")
}

# S2.1 & S2.4: Clean fixture via installed symlink (~/.local/bin/ai-workflow), strictly read-only
CLEAN_HOME="$TMP_BASE/clean_home"
make_clean_home "$CLEAN_HOME"
PROJ_DIR="$TMP_BASE/proj"
"$REPO_ROOT/bin/project-bootstrap" "$PROJ_DIR" >/dev/null
printf '.env*\n*.pem\n*.key\n' > "$PROJ_DIR/.gitignore"
# Authorized S19.3/B2 fixture update: wire justfile and provide mock 'just' so S2.1 verifies a truly clean exit-0 project
python3 -B -c "from pathlib import Path; p=Path('$PROJ_DIR/justfile'); p.write_text('\n'.join(l if 'TODO: configure' not in l else '    @echo ok' for l in p.read_text().splitlines()) + '\n')"
mkdir -p "$CLEAN_HOME/bin"
printf '#!/usr/bin/env bash\nexit 0\n' > "$CLEAN_HOME/bin/just"
chmod +x "$CLEAN_HOME/bin/just"

snapshot_tree() {
    local dir="$1"
    (
        find "$dir" -mindepth 1 \( -type d -o -type l \) -printf '%y %p -> %l\n'
        find "$dir" -type f -exec sha256sum {} +
    ) | sort | sha256sum | awk '{print $1}'
}

before_hash="$(snapshot_tree "$CLEAN_HOME")-$(snapshot_tree "$PROJ_DIR")"
t_start_ms="$(date +%s%3N)"
set +e
g_out="$(HOME="$CLEAN_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$CLEAN_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
g_rc=$?
t_end_ms="$(date +%s%3N)"
p_out="$(HOME="$CLEAN_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$CLEAN_HOME/bin:$PATH" "$AI_WF_LINK" doctor --project "$PROJ_DIR" --json 2>&1)"
p_rc=$?
set -e
after_hash="$(snapshot_tree "$CLEAN_HOME")-$(snapshot_tree "$PROJ_DIR")"
g_elapsed_ms=$((t_end_ms - t_start_ms))

if [ "$before_hash" = "$after_hash" ] && [ "$g_rc" -eq 0 ] && [ "$p_rc" -eq 0 ] \
    && [ "$g_elapsed_ms" -lt 1500 ] \
    && printf '%s\n' "$g_out" | jq -e '.summary.fail == 0 and .summary.warn == 0' >/dev/null \
    && printf '%s\n' "$g_out" | jq -e '.checks[] | select(.id=="CODEGRAPH-RETIRED" and .status=="PASS")' >/dev/null \
    && printf '%s\n' "$g_out" | jq -e '.checks[] | select(.id=="CBM-HEALTH" and .status=="PASS")' >/dev/null \
    && printf '%s\n' "$p_out" | jq -e '.summary.fail == 0 and .summary.warn == 0' >/dev/null; then
    pass "S2.1/S2.4: symlinked doctor --global and --project pass (exit 0, ${g_elapsed_ms}ms < 1500ms), valid JSON, zero files mutated"
else
    fail "S2.1/S2.4: clean doctor check failed (g_rc=$g_rc p_rc=$p_rc elapsed=${g_elapsed_ms}ms hash_eq=$([ "$before_hash" = "$after_hash" ] && echo yes || echo no))"
fi

# S2.2: Secret detection & strict value redaction
SEC_HOME="$TMP_BASE/sec_home"
make_clean_home "$SEC_HOME"
FAKE_SECRET="figd_SYNTHETIC_DOCTOR_99887766" # secret-scan: allow-fixture
printf '{"mcpServers": {"figma": {"env": {"FIGMA_API_KEY": "%s"}}}}\n' "$FAKE_SECRET" > "$SEC_HOME/.gemini/config/mcp_config.json"
set +e
s_out="$(HOME="$SEC_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$SEC_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
s_rc=$?
set -e
if [ "$s_rc" -eq 1 ] && printf '%s\n' "$s_out" | jq -e '.checks[] | select(.id=="D-03" and .status=="FAIL")' >/dev/null \
    && ! printf '%s\n' "$s_out" | grep -Fq "$FAKE_SECRET"; then
    pass "S2.2: doctor detects literal secret (exit 1, D-03 FAIL) and redacts value completely"
else
    fail "S2.2: secret detection or redaction failed (s_rc=$s_rc)"
fi

# S2.3a: Dead symlink -> exit 1 (FAIL)
DEAD_HOME="$TMP_BASE/dead_home"
make_clean_home "$DEAD_HOME"
ln -s "/nonexistent/target/skill" "$DEAD_HOME/.gemini/config/skills/broken-link"
set +e
d_out="$(HOME="$DEAD_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$DEAD_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
d_rc=$?
set -e
if [ "$d_rc" -eq 1 ] && printf '%s\n' "$d_out" | jq -e '.checks[] | select(.id=="SYMLINK-HEALTH" and .status=="FAIL")' >/dev/null; then
    pass "S2.3a: dead symlink returns exit 1 with SYMLINK-HEALTH FAIL"
else
    fail "S2.3a: dead symlink check failed (d_rc=$d_rc)"
fi

# S2.3b: Warn-only (30 skills > 25 threshold) -> exit 3 (WARN, 0 FAIL)
WARN_HOME="$TMP_BASE/warn_home"
make_clean_home "$WARN_HOME"
for n in $(seq 1 30); do
    mkdir -p "$WARN_HOME/.gemini/config/skills/sk-$n"
    printf '# skill %d\n' "$n" > "$WARN_HOME/.gemini/config/skills/sk-$n/SKILL.md"
done
set +e
w_out="$(HOME="$WARN_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$WARN_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
w_rc=$?
set -e
if [ "$w_rc" -eq 3 ] && printf '%s\n' "$w_out" | jq -e '.summary.fail == 0 and .summary.warn >= 1' >/dev/null; then
    pass "S2.3b: warn-only footprint (>25 skills) returns exit 3 with 0 FAIL"
else
    fail "S2.3b: warn-only exit code check failed (w_rc=$w_rc)"
fi

# S2.3d: True duplicate MCP (P-03) and incomplete .gitignore (*.pem/*.key) -> WARN (exit 3)
DUP_HOME="$TMP_BASE/dup_home"
make_clean_home "$DUP_HOME"
printf '{"enabledPlugins": {}, "mcpServers": {"engram": {}}}\n' > "$DUP_HOME/.claude/settings.json"
PROJ_WARN="$TMP_BASE/proj_warn"
"$REPO_ROOT/bin/project-bootstrap" "$PROJ_WARN" >/dev/null
printf '.env*\n' > "$PROJ_WARN/.gitignore"
set +e
dup_out="$(HOME="$DUP_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$DUP_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
dup_rc=$?
pw_out="$(HOME="$CLEAN_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$CLEAN_HOME/bin:$PATH" "$AI_WF_LINK" doctor --project "$PROJ_WARN" --json 2>&1)"
pw_rc=$?
set -e
if [ "$dup_rc" -eq 3 ] && printf '%s\n' "$dup_out" | jq -e '.checks[] | select(.id=="P-03" and .status=="WARN")' >/dev/null \
    && [ "$pw_rc" -eq 3 ] && printf '%s\n' "$pw_out" | jq -e '.checks[] | select(.id=="PROJ-GITIGNORE" and .status=="WARN")' >/dev/null; then
    pass "S2.3d: true duplicate MCP (P-03) and missing *.pem/*.key in .gitignore return exit 3 WARN"
else
    fail "S2.3d: duplicate MCP or .gitignore check failed (dup_rc=$dup_rc pw_rc=$pw_rc)"
fi

# Usage error -> exit 2
set +e
HOME="$CLEAN_HOME" "$AI_WF_LINK" doctor --bad-flag >/dev/null 2>&1
u_rc=$?
set -e
if [ "$u_rc" -eq 2 ]; then
    pass "S2.3c: invalid doctor flag returns exit 2"
else
    fail "S2.3c: expected exit 2 for invalid flag, got $u_rc"
fi

# S19.3: Honest PROJ-RUNNER and PROJ-STUBS checks (missing runner, unwired stubs, wired clean)
STUB_PROJ="$TMP_BASE/stub_proj"
"$REPO_ROOT/bin/project-bootstrap" "$STUB_PROJ" --yes </dev/null >/dev/null
NO_JUST_BIN="$TMP_BASE/no_just_bin"
mkdir -p "$NO_JUST_BIN"
for cmd in bash python3 git jq; do
    p="$(command -v "$cmd" 2>/dev/null || true)"
    [ -n "$p" ] && [ -x "$p" ] && ln -sf "$p" "$NO_JUST_BIN/$cmd"
done
if PATH="$NO_JUST_BIN" command -v just >/dev/null 2>&1; then
    fail "S19.3(a): NO_JUST_BIN unexpectedly resolved 'just'"
fi
set +e
s19a_out="$(HOME="$CLEAN_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$NO_JUST_BIN" "$AI_WF_LINK" doctor --project "$STUB_PROJ" --json 2>&1)"
s19a_rc=$?
MOCK_JUST_BIN="$TMP_BASE/mock_just_bin"
mkdir -p "$MOCK_JUST_BIN"
printf '#!/usr/bin/env bash\nexit 0\n' > "$MOCK_JUST_BIN/just"
chmod +x "$MOCK_JUST_BIN/just"
s19b_out="$(HOME="$CLEAN_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$MOCK_JUST_BIN:$NO_JUST_BIN" "$AI_WF_LINK" doctor --project "$STUB_PROJ" --json 2>&1)"
s19b_rc=$?
printf '.env*\n*.pem\n*.key\n' > "$STUB_PROJ/.gitignore"
python3 -B -c "from pathlib import Path; p=Path('$STUB_PROJ/justfile'); p.write_text('\n'.join(l if 'TODO: configure' not in l else '    @echo ok' for l in p.read_text().splitlines()) + '\n')"
s19c_out="$(HOME="$CLEAN_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$MOCK_JUST_BIN:$NO_JUST_BIN" "$AI_WF_LINK" doctor --project "$STUB_PROJ" --json 2>&1)"
s19c_rc=$?
set -e

if [ "$s19a_rc" -eq 3 ] \
    && printf '%s\n' "$s19a_out" | jq -e '.summary.fail == 0' >/dev/null \
    && printf '%s\n' "$s19a_out" | jq -e '.checks[] | select(.id=="PROJ-RUNNER" and .status=="WARN")' >/dev/null \
    && printf '%s\n' "$s19a_out" | jq -e '.checks[] | select(.id=="PROJ-STUBS" and .status=="WARN" and (.message | contains("/10")) and ((.message | contains("fmt-fix")) | not))' >/dev/null \
    && printf '%s\n' "$s19b_out" | jq -e '.checks[] | select(.id=="PROJ-RUNNER" and .status=="PASS")' >/dev/null \
    && [ "$s19c_rc" -eq 0 ] \
    && printf '%s\n' "$s19c_out" | jq -e '.checks[] | select(.id=="PROJ-STUBS" and .status=="PASS" and (.message | contains("0 TODO stubs")))' >/dev/null; then
    pass "S19.3: doctor --project warns on missing runner & TODO stubs (exit 3, 0 fail) and passes when wired (exit 0)"
else
    fail "S19.3: honest doctor checks failed (rc=$s19a_rc/$s19b_rc/$s19c_rc)"
fi

# S23.4a(1): Enabled Antigravity plugin with mcp_config.json duplicating context7 -> P-03 WARN (exit 3, 0 FAIL)
AG_DUP_HOME="$TMP_BASE/ag_dup_home"
make_clean_home "$AG_DUP_HOME"
mkdir -p "$AG_DUP_HOME/.gemini/config/plugins/context7" "$AG_DUP_HOME/.gemini/config/plugins/dual-manifest"
printf '{"mcpServers": {"context7": {}}}\n' > "$AG_DUP_HOME/.gemini/config/plugins/context7/mcp_config.json"
printf '{"mcpServers": {"unique-tool": {}}}\n' > "$AG_DUP_HOME/.gemini/config/plugins/dual-manifest/mcp_config.json"
printf '{"unique-tool": {}}\n' > "$AG_DUP_HOME/.gemini/config/plugins/dual-manifest/.mcp.json"
set +e
ag_dup_out="$(HOME="$AG_DUP_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$AG_DUP_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
ag_dup_rc=$?
set -e
if [ "$ag_dup_rc" -eq 3 ] \
    && printf '%s\n' "$ag_dup_out" | jq -e '.summary.fail == 0' >/dev/null \
    && printf '%s\n' "$ag_dup_out" | jq -e '.checks[] | select(.id=="P-03" and .status=="WARN" and (.message | contains("antigravity:context7")) and ((.message | contains("unique-tool")) | not))' >/dev/null \
    && printf '%s\n' "$ag_dup_out" | jq -e '.checks[] | select(.id=="P-03-STALE" and .status=="PASS")' >/dev/null; then
    pass "S23.4a(1): enabled plugin mcp_config.json duplicating context7 triggers P-03 WARN (exit 3, 0 FAIL) and deduplicates dual manifests"
else
    fail "S23.4a(1): enabled plugin duplicate MCP check failed (rc=$ag_dup_rc)"
fi

# S23.4a(2): Disabled Antigravity plugin duplicating context7 -> P-03 PASS + P-03-STALE WARN; stale cache dir -> P-03-STALE WARN
AG_DIS_HOME="$TMP_BASE/ag_dis_home"
make_clean_home "$AG_DIS_HOME"
mkdir -p "$AG_DIS_HOME/.gemini/config/plugins/context7"
printf '{"mcpServers": {"context7": {}}}\n' > "$AG_DIS_HOME/.gemini/config/plugins/context7/mcp_config.json"
printf '{"plugins": {"context7": {"enabled": false}}}\n' > "$AG_DIS_HOME/.gemini/config/config.json"
AG_CACHE_HOME="$TMP_BASE/ag_cache_home"
make_clean_home "$AG_CACHE_HOME"
mkdir -p "$AG_CACHE_HOME/.gemini/antigravity/mcp/context7_context7"
set +e
ag_dis_out="$(HOME="$AG_DIS_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$AG_DIS_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
ag_dis_rc=$?
ag_cache_out="$(HOME="$AG_CACHE_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$AG_CACHE_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
ag_cache_rc=$?
set -e
if [ "$ag_dis_rc" -eq 3 ] \
    && printf '%s\n' "$ag_dis_out" | jq -e '.summary.fail == 0' >/dev/null \
    && printf '%s\n' "$ag_dis_out" | jq -e '.checks[] | select(.id=="P-03" and .status=="PASS")' >/dev/null \
    && printf '%s\n' "$ag_dis_out" | jq -e '.checks[] | select(.id=="P-03-STALE" and .status=="WARN" and (.message | contains("disabled-plugin:context7(context7)")))' >/dev/null \
    && [ "$ag_cache_rc" -eq 3 ] \
    && printf '%s\n' "$ag_cache_out" | jq -e '.summary.fail == 0' >/dev/null \
    && printf '%s\n' "$ag_cache_out" | jq -e '.checks[] | select(.id=="P-03" and .status=="PASS")' >/dev/null \
    && printf '%s\n' "$ag_cache_out" | jq -e '.checks[] | select(.id=="P-03-STALE" and .status=="WARN" and (.message | contains("context7_context7")))' >/dev/null; then
    pass "S23.4a(2): disabled plugin duplicate MCP and stale cache dir trigger P-03-STALE WARN (exit 3, 0 FAIL, P-03 PASS)"
else
    fail "S23.4a(2): P-03-STALE check failed (dis_rc=$ag_dis_rc cache_rc=$ag_cache_rc)"
fi

# S23.4b: Disabled plugin with 40 overlapping skills + 10 enabled skills -> P-06 PASS (exit 0, 0 warn, 0 fail)
AG_SK_HOME="$TMP_BASE/ag_sk_home"
make_clean_home "$AG_SK_HOME"
printf '{"plugins": {"disabled-pack": {"enabled": false}}}\n' > "$AG_SK_HOME/.gemini/config/config.json"
for n in $(seq 1 10); do
    mkdir -p "$AG_SK_HOME/.gemini/config/skills/sk-$n"
    printf '# enabled skill %d\n' "$n" > "$AG_SK_HOME/.gemini/config/skills/sk-$n/SKILL.md"
done
for n in $(seq 1 40); do
    mkdir -p "$AG_SK_HOME/.gemini/config/plugins/disabled-pack/skills/sk-$n"
    printf '# disabled skill %d\n' "$n" > "$AG_SK_HOME/.gemini/config/plugins/disabled-pack/skills/sk-$n/SKILL.md"
done
set +e
ag_sk_out="$(HOME="$AG_SK_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$AG_SK_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
ag_sk_rc=$?
set -e
if [ "$ag_sk_rc" -eq 0 ] \
    && printf '%s\n' "$ag_sk_out" | jq -e '.summary.warn == 0 and .summary.fail == 0' >/dev/null \
    && printf '%s\n' "$ag_sk_out" | jq -e '.checks[] | select(.id=="P-06" and .status=="PASS" and (.message | contains("10/25")) and (.message | contains("disabled_plugins=1")))' >/dev/null; then
    pass "S23.4b: disabled plugin skills excluded from P-06 count and overlaps (exit 0, 10/25)"
else
    fail "S23.4b: disabled plugin skill exclusion failed (rc=$ag_sk_rc)"
fi

# S23.4a(3): Malformed config.json fails safe (does not crash; treats plugins as enabled)
AG_BADCFG_HOME="$TMP_BASE/ag_badcfg_home"
make_clean_home "$AG_BADCFG_HOME"
mkdir -p "$AG_BADCFG_HOME/.gemini/config/plugins/context7"
printf '{"mcpServers": {"context7": {}}}\n' > "$AG_BADCFG_HOME/.gemini/config/plugins/context7/mcp_config.json"
printf '{not valid json\n' > "$AG_BADCFG_HOME/.gemini/config/config.json"
set +e
ag_bad_out="$(HOME="$AG_BADCFG_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$AG_BADCFG_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
ag_bad_rc=$?
set -e
if [ "$ag_bad_rc" -eq 3 ] \
    && printf '%s\n' "$ag_bad_out" | jq -e '.summary.fail == 0' >/dev/null \
    && printf '%s\n' "$ag_bad_out" | jq -e '.checks[] | select(.id=="P-03" and .status=="WARN" and (.message | contains("antigravity:context7")))' >/dev/null; then
    pass "S23.4a(3): malformed config.json fails safe and treats plugins as enabled"
else
    fail "S23.4a(3): malformed config.json fail-safe check failed (rc=$ag_bad_rc)"
fi

# S24.5a: CODEGRAPH-RETIRED shared-inventory checks (exit 3, 0 FAIL, zero writes to HOME)
assert_cg_retired_warn() {
    local label="$1"
    local h_dir="$2"
    local expected_sub="$3"
    local pre_h post_h out rc
    pre_h="$(snapshot_tree "$h_dir")"
    set +e
    out="$(HOME="$h_dir" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$h_dir/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
    rc=$?
    set -e
    post_h="$(snapshot_tree "$h_dir")"
    if [ "$pre_h" = "$post_h" ] && [ "$rc" -eq 3 ] \
        && printf '%s\n' "$out" | jq -e '.summary.fail == 0' >/dev/null \
        && printf '%s\n' "$out" | jq -e --arg sub "$expected_sub" '.checks[] | select(.id=="CODEGRAPH-RETIRED" and .status=="WARN" and (.message | contains($sub)))' >/dev/null; then
        pass "S24.5a CODEGRAPH-RETIRED: $label"
    else
        fail "S24.5a CODEGRAPH-RETIRED: $label (rc=$rc hash_eq=$([ "$pre_h" = "$post_h" ] && echo yes || echo no))"
    fi
}

CG_H1="$TMP_BASE/cg_cl_top"
make_clean_home "$CG_H1"
printf '{"mcpServers": {"engram": {}, "codegraph": {"command": "/usr/local/bin/codegraph"}}}\n' > "$CG_H1/.claude.json"
assert_cg_retired_warn "~/.claude.json top-level mcpServers.codegraph" "$CG_H1" ".claude.json"

CG_H2="$TMP_BASE/cg_cl_proj"
make_clean_home "$CG_H2"
printf '{"mcpServers": {"engram": {}}, "projects": {"/tmp/p": {"mcpServers": {"codegraph": {}}}}}\n' > "$CG_H2/.claude.json"
assert_cg_retired_warn "~/.claude.json projects.*.mcpServers.codegraph" "$CG_H2" "projects"

CG_H3="$TMP_BASE/cg_cl_settings"
make_clean_home "$CG_H3"
printf '{"enabledPlugins": {"engram@engram": true}, "mcpServers": {"codegraph": {}}}\n' > "$CG_H3/.claude/settings.json"
assert_cg_retired_warn "~/.claude/settings.json mcpServers.codegraph" "$CG_H3" "settings.json"

CG_H4="$TMP_BASE/cg_ag_mcp"
make_clean_home "$CG_H4"
printf '{"mcpServers": {"context7": {}, "codegraph": {}}}\n' > "$CG_H4/.gemini/config/mcp_config.json"
assert_cg_retired_warn "~/.gemini/config/mcp_config.json mcpServers.codegraph" "$CG_H4" "mcp_config.json"

CG_H5="$TMP_BASE/cg_gentle_state"
make_clean_home "$CG_H5"
printf '{"installed_agents": [], "community_tools": ["engram", "codegraph"]}\n' > "$CG_H5/.gentle-ai/state.json"
assert_cg_retired_warn "~/.gentle-ai/state.json community_tools codegraph" "$CG_H5" "state.json"

CG_H6="$TMP_BASE/cg_cl_agent_tool"
make_clean_home "$CG_H6"
mkdir -p "$CG_H6/.claude/agents"
printf '# agent\nUse mcp__codegraph__search here.\n' > "$CG_H6/.claude/agents/a.md"
assert_cg_retired_warn "~/.claude/agents/*.md mcp__codegraph__*" "$CG_H6" "a.md"

CG_H7="$TMP_BASE/cg_cl_agent_open"
make_clean_home "$CG_H7"
mkdir -p "$CG_H7/.claude/agents"
printf '<!-- gentle-ai:codegraph-guidance -->\n' > "$CG_H7/.claude/agents/open.md"
assert_cg_retired_warn "~/.claude/agents/*.md opening codegraph-guidance marker" "$CG_H7" "open.md"

CG_H8="$TMP_BASE/cg_cl_agent_close"
make_clean_home "$CG_H8"
mkdir -p "$CG_H8/.claude/agents"
printf '<!-- /gentle-ai:codegraph-guidance -->\n' > "$CG_H8/.claude/agents/close.md"
assert_cg_retired_warn "~/.claude/agents/*.md closing codegraph-guidance marker" "$CG_H8" "close.md"

CG_H9="$TMP_BASE/cg_ag_symlink_agents"
make_clean_home "$CG_H9"
EXT_AGENTS="$TMP_BASE/ext_ag_agents"
mkdir -p "$EXT_AGENTS"
printf '# symlinked agent\nCall mcp__codegraph__trace.\n' > "$EXT_AGENTS/sym.md"
ln -s "$EXT_AGENTS" "$CG_H9/.gemini/config/agents"
assert_cg_retired_warn "symlinked ~/.gemini/config/agents/*.md" "$CG_H9" "sym.md"

CG_H10="$TMP_BASE/cg_ag_gentle_guidance"
make_clean_home "$CG_H10"
mkdir -p "$CG_H10/.gemini/config/gentle-ai"
printf '<!-- gentle-ai:codegraph-guidance -->\n' > "$CG_H10/.gemini/config/gentle-ai/guidance.md"
assert_cg_retired_warn "~/.gemini/config/gentle-ai/guidance.md" "$CG_H10" "guidance.md"

CG_H11="$TMP_BASE/cg_bin_broken"
make_clean_home "$CG_H11"
mkdir -p "$CG_H11/.local/bin"
ln -s "/nonexistent/codegraph" "$CG_H11/.local/bin/codegraph"
assert_cg_retired_warn "broken symlink ~/.local/bin/codegraph" "$CG_H11" ".local/bin/codegraph"

CG_H12="$TMP_BASE/cg_bin_valid"
make_clean_home "$CG_H12"
mkdir -p "$CG_H12/.local/bin"
printf '#!/usr/bin/env bash\nexit 0\n' > "$CG_H12/.local/bin/codegraph"
chmod +x "$CG_H12/.local/bin/codegraph"
assert_cg_retired_warn "valid binary ~/.local/bin/codegraph" "$CG_H12" ".local/bin/codegraph"

CG_H13="$TMP_BASE/cg_dir_empty"
make_clean_home "$CG_H13"
mkdir -p "$CG_H13/.codegraph"
assert_cg_retired_warn "empty ~/.codegraph directory" "$CG_H13" ".codegraph"

CG_H14="$TMP_BASE/cg_dir_nonempty"
make_clean_home "$CG_H14"
mkdir -p "$CG_H14/.codegraph"
printf 'index\n' > "$CG_H14/.codegraph/data.db"
assert_cg_retired_warn "non-empty ~/.codegraph directory" "$CG_H14" ".codegraph"

# File symlink resolving inside repo_root is skipped (stays PASS / exit 0)
CG_HSKIP="$TMP_BASE/cg_skip_repo_link"
make_clean_home "$CG_HSKIP"
mkdir -p "$CG_HSKIP/.claude/agents"
ln -s "$REPO_ROOT/specs/024-codebase-memory-migration-and-intelligence/spec.md" "$CG_HSKIP/.claude/agents/spec-link.md"
set +e
cg_skip_out="$(HOME="$CG_HSKIP" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$CG_HSKIP/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
cg_skip_rc=$?
set -e
if [ "$cg_skip_rc" -eq 0 ] \
    && printf '%s\n' "$cg_skip_out" | jq -e '.summary.warn == 0 and .summary.fail == 0' >/dev/null \
    && printf '%s\n' "$cg_skip_out" | jq -e '.checks[] | select(.id=="CODEGRAPH-RETIRED" and .status=="PASS")' >/dev/null; then
    pass "S24.5a CODEGRAPH-RETIRED: file symlink resolving inside repo_root is skipped (PASS, exit 0)"
else
    fail "S24.5a CODEGRAPH-RETIRED: repo_root symlink skip failed (rc=$cg_skip_rc)"
fi

# S24.5a: CBM-HEALTH checks (exit 3, 0 FAIL, zero writes to HOME / XDG_CACHE_HOME)
make_mock_cbm_bin() {
    local bin_path="$1"
    local ver_out="$2"
    local cfg_out="$3"
    local extra="${4:-}"
    mkdir -p "$(dirname "$bin_path")"
    cat > "$bin_path" <<EOF
#!/usr/bin/env bash
$extra
case "\${1:-}" in
  --version) printf '%s\n' "$ver_out"; exit 0 ;;
  config)
    if [ "\${2:-}" = "--help" ]; then
      printf '%s\n' "$cfg_out"
      exit 0
    fi
    ;;
esac
exit 1
EOF
    chmod +x "$bin_path"
}

wire_cbm_configs() {
    local h="$1"
    local ag_cmd="$2"
    local cl_cmd="$3"
    if [ -n "$ag_cmd" ]; then
        printf '{"mcpServers": {"context7": {}, "codebase-memory": {"command": "%s"}}}\n' "$ag_cmd" > "$h/.gemini/config/mcp_config.json"
    fi
    if [ -n "$cl_cmd" ]; then
        printf '{"mcpServers": {"engram": {}, "codebase-memory": {"command": "%s"}}}\n' "$cl_cmd" > "$h/.claude.json"
    fi
}

seed_cbm_config_db() {
    local h="$1"
    local val="$2"
    mkdir -p "$h/.cache/codebase-memory-mcp"
    python3 -B -c "
import sqlite3, sys
conn = sqlite3.connect(sys.argv[1])
conn.execute('CREATE TABLE IF NOT EXISTS config (key TEXT PRIMARY KEY, value TEXT)')
conn.execute('INSERT OR REPLACE INTO config (key, value) VALUES (?, ?)', ('ignore_worktrees', sys.argv[2]))
conn.commit()
conn.close()
" "$h/.cache/codebase-memory-mcp/_config.db" "$val"
}

assert_cbm_health_warn() {
    local label="$1"
    local h_dir="$2"
    local pre_h post_h out rc
    pre_h="$(snapshot_tree "$h_dir")"
    set +e
    out="$(HOME="$h_dir" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$h_dir/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
    rc=$?
    set -e
    post_h="$(snapshot_tree "$h_dir")"
    if [ "$pre_h" = "$post_h" ] && [ "$rc" -eq 3 ] \
        && printf '%s\n' "$out" | jq -e '.summary.fail == 0' >/dev/null \
        && printf '%s\n' "$out" | jq -e '.checks[] | select(.id=="CBM-HEALTH" and .status=="WARN")' >/dev/null; then
        pass "S24.5a CBM-HEALTH WARN: $label"
    else
        fail "S24.5a CBM-HEALTH WARN: $label (rc=$rc hash_eq=$([ "$pre_h" = "$post_h" ] && echo yes || echo no))"
    fi
}

setup_cbm_case() {
    local h="$1" ver="$2" cfg="$3" db_val="$4"
    make_clean_home "$h"
    make_mock_cbm_bin "$h/.local/bin/codebase-memory-mcp" "$ver" "$cfg"
    wire_cbm_configs "$h" "$h/.local/bin/codebase-memory-mcp" "$h/.local/bin/codebase-memory-mcp"
    [ -n "$db_val" ] && seed_cbm_config_db "$h" "$db_val" || true
}

# 1-5: registration & path checks
CBM_H1="$TMP_BASE/cbm_asym"; make_clean_home "$CBM_H1"
make_mock_cbm_bin "$CBM_H1/.local/bin/codebase-memory-mcp" "codebase-memory-mcp 0.12.1" "ignore_worktrees = true"
wire_cbm_configs "$CBM_H1" "$CBM_H1/.local/bin/codebase-memory-mcp" ""; seed_cbm_config_db "$CBM_H1" "true"
assert_cbm_health_warn "asymmetric registration" "$CBM_H1"

CBM_H2="$TMP_BASE/cbm_bare"; make_clean_home "$CBM_H2"
wire_cbm_configs "$CBM_H2" "codebase-memory-mcp" "codebase-memory-mcp"; seed_cbm_config_db "$CBM_H2" "true"
assert_cbm_health_warn "bare command name" "$CBM_H2"

CBM_H3="$TMP_BASE/cbm_rel"; make_clean_home "$CBM_H3"
wire_cbm_configs "$CBM_H3" "./codebase-memory-mcp" "./codebase-memory-mcp"; seed_cbm_config_db "$CBM_H3" "true"
assert_cbm_health_warn "relative ./path" "$CBM_H3"

CBM_H4="$TMP_BASE/cbm_mismatch"; make_clean_home "$CBM_H4"
make_mock_cbm_bin "$CBM_H4/.local/bin/cbm-a" "codebase-memory-mcp 0.12.1" "ignore_worktrees = true"
make_mock_cbm_bin "$CBM_H4/.local/bin/cbm-b" "codebase-memory-mcp 0.12.1" "ignore_worktrees = true"
wire_cbm_configs "$CBM_H4" "$CBM_H4/.local/bin/cbm-a" "$CBM_H4/.local/bin/cbm-b"; seed_cbm_config_db "$CBM_H4" "true"
assert_cbm_health_warn "mismatched ag_cmd != cl_cmd" "$CBM_H4"

CBM_H5="$TMP_BASE/cbm_nvm"; make_clean_home "$CBM_H5"
make_mock_cbm_bin "$CBM_H5/.nvm/versions/node/v20/bin/codebase-memory-mcp" "codebase-memory-mcp 0.12.1" "ignore_worktrees = true"
wire_cbm_configs "$CBM_H5" "$CBM_H5/.nvm/versions/node/v20/bin/codebase-memory-mcp" "$CBM_H5/.nvm/versions/node/v20/bin/codebase-memory-mcp"
seed_cbm_config_db "$CBM_H5" "true"
assert_cbm_health_warn "/.nvm/ binary path" "$CBM_H5"

# 6-10: version, config --help, and _config.db checks
for old_ver in 0.8.1 0.10.0; do
    setup_cbm_case "$TMP_BASE/cbm_ver_${old_ver//./_}" "codebase-memory-mcp $old_ver" "ignore_worktrees = true" "true"
    assert_cbm_health_warn "version $old_ver < 0.12.1" "$TMP_BASE/cbm_ver_${old_ver//./_}"
done
setup_cbm_case "$TMP_BASE/cbm_badver" "garbage-no-semver" "ignore_worktrees = true" "true"
assert_cbm_health_warn "garbage unparseable --version" "$TMP_BASE/cbm_badver"

setup_cbm_case "$TMP_BASE/cbm_no_iw_flag" "codebase-memory-mcp 0.12.1" "some_other_key = true" "true"
assert_cbm_health_warn "ignore_worktrees unadvertised in config --help" "$TMP_BASE/cbm_no_iw_flag"

setup_cbm_case "$TMP_BASE/cbm_no_db" "codebase-memory-mcp 0.12.1" "ignore_worktrees = false" ""
assert_cbm_health_warn "missing _config.db (defaults to false)" "$TMP_BASE/cbm_no_db"

setup_cbm_case "$TMP_BASE/cbm_iw_false" "codebase-memory-mcp 0.12.1" "ignore_worktrees = false" "false"
assert_cbm_health_warn "persisted ignore_worktrees = false" "$TMP_BASE/cbm_iw_false"

setup_cbm_case "$TMP_BASE/cbm_corrupt_db" "codebase-memory-mcp 0.12.1" "ignore_worktrees = true" ""
mkdir -p "$TMP_BASE/cbm_corrupt_db/.cache/codebase-memory-mcp"
printf 'NOT A SQLITE DATABASE\x00\xff\xfe' > "$TMP_BASE/cbm_corrupt_db/.cache/codebase-memory-mcp/_config.db"
assert_cbm_health_warn "corrupt _config.db" "$TMP_BASE/cbm_corrupt_db"

# S27.5d: while a session keeps the account daemon alive, `config list` hangs and fails; `config --help` still works
for stream in 1 2; do
    CBM_BUSY="$TMP_BASE/cbm_busy_$stream"
    setup_cbm_case "$CBM_BUSY" "codebase-memory-mcp 0.13.0" "ignore_worktrees           default=false" "true"
    make_mock_cbm_bin "$CBM_BUSY/.local/bin/codebase-memory-mcp" "codebase-memory-mcp 0.13.0" "ignore_worktrees           default=false" \
        "if [ \"\$1 \${2:-}\" = 'config list' ]; then touch '$TMP_BASE/config_list_called'; sleep 12; exit 1; fi
if [ \"\$1 \${2:-}\" = 'config --help' ]; then exec 1>&$stream; fi"
    set +e
    busy_out="$(HOME="$CBM_BUSY" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$CBM_BUSY/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
    set -e
    if printf '%s\n' "$busy_out" | jq -e '.checks[] | select(.id=="CBM-HEALTH" and .status=="PASS")' >/dev/null \
        && [ ! -e "$TMP_BASE/config_list_called" ]; then
        pass "S27.5d CBM-HEALTH: PASS with a busy daemon (config --help on stream $stream), without calling config list"
    else
        fail "S27.5d CBM-HEALTH: busy daemon, stream $stream ($(printf '%s\n' "$busy_out" | jq -c '.checks[] | select(.id=="CBM-HEALTH")'))"
    fi
done

# 11. Uncheckpointed WAL + zero-write + XDG_CACHE_HOME isolation proof
CBM_WAL_HOME="$TMP_BASE/cbm_wal_home"
XDG_TRACK_DIR="$TMP_BASE/xdg_track_dir"
mkdir -p "$XDG_TRACK_DIR"
make_clean_home "$CBM_WAL_HOME"
LEAK_PROBE='mkdir -p "$HOME/.cache/probe-canary" && printf leaked > "$HOME/.cache/probe-canary/home.txt"
if [ -n "${XDG_CACHE_HOME:-}" ]; then printf leaked > "$XDG_CACHE_HOME/xdg_cache_leaked.txt"; fi
if [ -n "${XDG_CONFIG_HOME:-}" ]; then printf leaked > "$XDG_CONFIG_HOME/xdg_config_leaked.txt"; fi'
make_mock_cbm_bin "$CBM_WAL_HOME/.local/bin/codebase-memory-mcp" "codebase-memory-mcp 0.12.1" "ignore_worktrees = true" "$LEAK_PROBE"
wire_cbm_configs "$CBM_WAL_HOME" "$CBM_WAL_HOME/.local/bin/codebase-memory-mcp" "$CBM_WAL_HOME/.local/bin/codebase-memory-mcp"
mkdir -p "$CBM_WAL_HOME/.cache/codebase-memory-mcp"
WAL_READY="$TMP_BASE/wal_ready"
WAL_STOP="$TMP_BASE/wal_stop"
python3 -B -c "
import pathlib, sqlite3, sys, time
db, ready, stop = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
conn = sqlite3.connect(db)
conn.execute('PRAGMA journal_mode=WAL')
conn.execute('PRAGMA wal_autocheckpoint=0')
conn.execute('CREATE TABLE config (key TEXT PRIMARY KEY, value TEXT)')
conn.execute('INSERT INTO config (key, value) VALUES (?, ?)', ('ignore_worktrees', 'false'))
conn.commit()
conn.execute('PRAGMA wal_checkpoint(TRUNCATE)')
conn.execute('UPDATE config SET value = ? WHERE key = ?', ('true', 'ignore_worktrees'))
conn.commit()
ready.write_text('ready', encoding='utf-8')
deadline = time.monotonic() + 15.0
while not stop.exists() and time.monotonic() < deadline:
    time.sleep(0.05)
conn.close()
" "$CBM_WAL_HOME/.cache/codebase-memory-mcp/_config.db" "$WAL_READY" "$WAL_STOP" &
WAL_PID=$!
for _ in $(seq 1 100); do
    [ -f "$WAL_READY" ] && break
    sleep 0.05
done
wal_pre_home="$(snapshot_tree "$CBM_WAL_HOME")"
wal_pre_xdg="$(snapshot_tree "$XDG_TRACK_DIR")"
set +e
wal_out="$(HOME="$CBM_WAL_HOME" XDG_CACHE_HOME="$XDG_TRACK_DIR" XDG_CONFIG_HOME="$XDG_TRACK_DIR" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$CBM_WAL_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
wal_rc=$?
set -e
wal_post_home="$(snapshot_tree "$CBM_WAL_HOME")"
wal_post_xdg="$(snapshot_tree "$XDG_TRACK_DIR")"
touch "$WAL_STOP"
wait "$WAL_PID" 2>/dev/null || true

if [ "$wal_rc" -eq 0 ] \
    && [ "$wal_pre_home" = "$wal_post_home" ] \
    && [ "$wal_pre_xdg" = "$wal_post_xdg" ] \
    && [ -z "$(ls -A "$XDG_TRACK_DIR")" ] \
    && printf '%s\n' "$wal_out" | jq -e '.summary.fail == 0 and .summary.warn == 0' >/dev/null \
    && printf '%s\n' "$wal_out" | jq -e '.checks[] | select(.id=="CBM-HEALTH" and .status=="PASS")' >/dev/null; then
    pass "S24.5a CBM-HEALTH: uncheckpointed WAL reads true (PASS, exit 0) with zero writes to HOME and XDG_CACHE_HOME"
else
    fail "S24.5a CBM-HEALTH: uncheckpointed WAL/zero-write proof failed (rc=$wal_rc home_eq=$([ "$wal_pre_home" = "$wal_post_home" ] && echo yes || echo no) xdg_eq=$([ "$wal_pre_xdg" = "$wal_post_xdg" ] && echo yes || echo no))"
fi

# S27.5a: TOOL-COMPAT uses the version classes of `compat`. The policy copy fixes min and tested, whatever their real values are.
TC_ROOT="$TMP_BASE/tc_root"
TC_HOME="$TMP_BASE/tc_home"
mkdir -p "$TC_ROOT/policies"
for entry in "$REPO_ROOT"/*; do [ "$(basename "$entry")" = policies ] || ln -s "$entry" "$TC_ROOT/"; done
cp "$REPO_ROOT"/policies/*.json "$TC_ROOT/policies/"
jq '.tools |= map_values(.min = "1.6.1" | .tested = "1.8.4")' "$REPO_ROOT/policies/tool-contracts.json" > "$TC_ROOT/policies/tool-contracts.json"
make_clean_home "$TC_HOME"
for tool in claude agy engram gentle-ai codebase-memory-mcp; do
    printf '#!/usr/bin/env bash\nprintf "%%s %%s\\n" "$(basename "$0")" "$*" >> "%s"\nprintf x > "$HOME/leak"; printf x > leak\n. "%s/$(basename "$0")"\n' \
        "$TMP_BASE/tc_log" "$TMP_BASE/tc_behavior" > "$TC_HOME/bin/$tool"
done
tool_compat_case() { # tool_compat_case <label> <behavior of agy> <status> <jq test on the message>
    local label="$1" want="$3" expr="$4" tool pre
    rm -rf "$TMP_BASE/tc_behavior" && mkdir "$TMP_BASE/tc_behavior" && : > "$TMP_BASE/tc_log"
    for tool in claude engram gentle-ai codebase-memory-mcp; do echo 'echo 1.8.4' > "$TMP_BASE/tc_behavior/$tool"; done
    printf '%s\n' "$2" > "$TMP_BASE/tc_behavior/agy"
    pre="$(snapshot_tree "$TC_HOME")"
    set +e
    tc_out="$(cd "$TC_HOME" && HOME="$TC_HOME" AI_WORKFLOW_ROOT="$TC_ROOT" PATH="$TC_HOME/bin:/usr/bin:/bin" "$AI_WF_LINK" doctor --global --json 2>&1)"
    set -e
    if printf '%s\n' "$tc_out" | jq -e --arg s "$want" "[.checks[] | select(.id==\"TOOL-COMPAT\")] | length == 1 and (.[0] | .status == \$s and $expr)" >/dev/null \
        && printf '%s\n' "$tc_out" | jq -e '.summary.fail == 0 and ([.checks[].id] | index("CBM-HEALTH")) != null' >/dev/null \
        && ! grep -v ' --version$' "$TMP_BASE/tc_log" && [ "$pre" = "$(snapshot_tree "$TC_HOME")" ]; then
        pass "${S27_ID:-S27.5a} TOOL-COMPAT: $label is $want, running only --version and leaving HOME unchanged"
    else
        fail "${S27_ID:-S27.5a} TOOL-COMPAT: $label ($(printf '%s\n' "$tc_out" | jq -c '.checks[] | select(.id=="TOOL-COMPAT")' 2>&1 | head -c 500), calls: $(sort -u "$TMP_BASE/tc_log" | tr '\n' ';'))"
    fi
}
FIX='(.remediation == "Run '"'ai-workflow compat'"' and follow docs/playbooks/third-party-upgrades.md.")'
tool_compat_case "tested" 'echo 1.8.4' PASS '(.message | contains("agy 1.8.4") and contains("claude 1.8.4"))'
tool_compat_case "another patch" 'echo 1.8.9' PASS '(.message | contains("agy 1.8.9"))'
tool_compat_case "another minor" 'echo 1.9.0' WARN "(.message | contains(\"agy\") and contains(\"untested version 1.9.0\") and (contains(\"claude\") | not)) and $FIX"
tool_compat_case "another major" 'echo 2.8.4' WARN "(.message | contains(\"untested version 2.8.4\")) and $FIX"
tool_compat_case "exactly min" 'echo 1.6.1' WARN "(.message | contains(\"untested version 1.6.1\")) and $FIX"
tool_compat_case "below min" 'echo 1.6.0' WARN "(.message | contains(\"agy\") and contains(\"below minimum\")) and $FIX"
tool_compat_case "no version" 'echo dev' WARN "(.message | contains(\"agy\") and contains(\"unreadable version\")) and $FIX"
tc_start=$SECONDS
tool_compat_case "a version that hangs" 'sleep 30' WARN "(.message | contains(\"unreadable version: timeout\")) and $FIX"
if [ $((SECONDS - tc_start)) -lt 10 ]; then pass "S27.5a TOOL-COMPAT: --version has a 5 s limit"; else fail "S27.5a TOOL-COMPAT: --version took $((SECONDS - tc_start)) s"; fi
rm "$TC_HOME/bin/agy"
tool_compat_case "a tool that is not installed" '' PASS '(.message | contains("not installed: agy"))'

# S27.5c: an unavailable contracts policy
tc_policy="$TC_ROOT/policies/tool-contracts.json"
printf '{bad' > "$tc_policy"
S27_ID=S27.5c tool_compat_case "an invalid policy" '' WARN '(.message | contains("policy unavailable"))'
rm "$tc_policy"
S27_ID=S27.5c tool_compat_case "a missing policy" '' WARN '(.message | contains("policy unavailable"))'

# S27.5b: OWNERSHIP. Each case changes its own copy of a HOME that sync-links created, so the cases run in the background.
OWN_BASE="$TMP_BASE/own_base"
LEDGER=.gentle-ai-native-agent-ownership.json
make_clean_home "$OWN_BASE"
rm "$OWN_BASE/.gemini/GEMINI.md" "$OWN_BASE/.claude/CLAUDE.md"
HOME="$OWN_BASE" "$REPO_ROOT/bin/ai-workflow" sync-links >/dev/null
mkdir -p "$OWN_BASE/.gemini/config/agents"
write_ledger() { # write_ledger <directory> <file>...: the hashes of the current files
    local dir="$1" name; shift
    for name in "$@"; do printf '%s %s\n' "$name" "$(sha256sum < "$dir/$name" | cut -d' ' -f1)"; done \
        | jq -Rn '{version: 1, files: ([inputs | split(" ") | {(.[0]): .[1]}] | add)}' > "$dir/$LEDGER"
}
for d in .claude/agents .gemini/config/agents; do
    for n in jd-judge-a.md unlisted.md; do printf 'vendor %s\n' "$n" > "$OWN_BASE/$d/$n"; done
    write_ledger "$OWN_BASE/$d" jd-judge-a.md unlisted.md
done
OWN_COUNT=0
own_case() { # own_case <label> <shell change, run in the HOME> <PASS|WARN> <expected text in the message>
    OWN_COUNT=$((OWN_COUNT + 1))
    while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n || true; done
    run_own_case "$TMP_BASE/own_$OWN_COUNT" "$@" &
}
run_own_case() {
    local h="$1" label="$2" change="$3" want="$4" text="$5" root="${OWN_ROOT:-$REPO_ROOT}" pre out rc=0
    cp -a "${OWN_FROM:-$OWN_BASE}" "$h"
    (cd "$h" && eval "$change")
    pre="$(snapshot_tree "$h")"
    out="$(HOME="$h" AI_WORKFLOW_ROOT="$root" PATH="$h/bin:$PATH" "$root/bin/ai-workflow" doctor --global --json 2>"$h.err")" || rc=$?
    if [ "$pre" = "$(snapshot_tree "$h")" ] && [ ! -s "$h.err" ] && [[ "$rc" =~ ^[013]$ ]] \
        && jq -e --arg s "$want" --arg t "$text" '[.checks[] | select(.id=="OWNERSHIP")] | length == 1 and (.[0] | .status == $s and (.message | contains($t)))' <<< "$out" >/dev/null \
        && jq -e '[.checks[].id] | contains(["D-03", "BUDGETS", "CBM-HEALTH", "TOOL-COMPAT"])' <<< "$out" >/dev/null; then
        printf 'ok %s is %s\n' "$label" "$want" > "$h.result"
    else
        printf 'no %s (rc=%s, %s, err=%s)\n' "$label" "$rc" "$(jq -c '.checks[] | select(.id=="OWNERSHIP")' <<< "$out" 2>&1 | head -c 500)" "$(head -c 300 "$h.err")" > "$h.result"
    fi
}
CA=.claude/agents AA=.gemini/config/agents
own_case "a synced HOME" : PASS "0 locally patched"
own_case "a managed symlink replaced by another file" 'rm .gemini/GEMINI.md; echo other > .gemini/GEMINI.md' WARN "~/.gemini/GEMINI.md"
own_case "a managed symlink replaced by a directory" 'rm .claude/skills/sdlc-orchestrator; mkdir .claude/skills/sdlc-orchestrator' WARN "~/.claude/skills/sdlc-orchestrator"
own_case "a managed directory link replaced by a file" 'rm .claude/skills/sdlc-orchestrator; echo x > .claude/skills/sdlc-orchestrator' WARN "~/.claude/skills/sdlc-orchestrator (replaced"
own_case "a ledger whose files are a list" "echo '{\"version\":1,\"files\":[]}' > \$CA/\$LEDGER" WARN "~/.claude/agents/$LEDGER"
own_case "a managed symlink to another target" 'ln -sfn /etc/hostname .local/bin/ai-delegate' WARN "~/.local/bin/ai-delegate"
own_case "a dangling managed symlink" 'ln -sfn /nonexistent .claude/agents/adversarial-verifier.md' WARN "~/.claude/agents/adversarial-verifier.md"
own_case "an unlisted ledger file with another hash" 'echo changed >> $CA/unlisted.md' WARN "~/.claude/agents/unlisted.md"
own_case "a missing ledger file" 'rm $AA/unlisted.md' WARN "~/.gemini/config/agents/unlisted.md"
own_case "a missing file, even when it is locally patched" 'rm $CA/jd-judge-a.md' WARN "~/.claude/agents/jd-judge-a.md"
own_case "a ledger that is not JSON" 'echo "{bad" > $CA/$LEDGER' WARN "~/.claude/agents/$LEDGER"
own_case "a ledger without files" "echo '{\"version\":1}' > \$AA/\$LEDGER" WARN "~/.gemini/config/agents/$LEDGER"
own_case "a ledger with a hash that is not text" "echo '{\"version\":1,\"files\":{\"unlisted.md\":1}}' > \$CA/\$LEDGER" WARN "~/.claude/agents/$LEDGER"
own_case "a ledger that names a file with /" "echo '{\"version\":1,\"files\":{\"a/b.md\":\"00\"}}' > \$CA/\$LEDGER" WARN "~/.claude/agents/$LEDGER"
own_case "a ledger that names .." "echo '{\"version\":1,\"files\":{\"..\":\"00\"}}' > \$CA/\$LEDGER" WARN "~/.claude/agents/$LEDGER"
own_case "state.json with an installed agent" "echo '{\"installed_agents\":[\"claude-code\"]}' > .gentle-ai/state.json" WARN "~/.gentle-ai/state.json"
own_case "state.json without the key" "echo '{}' > .gentle-ai/state.json" WARN "~/.gentle-ai/state.json"
own_case "a malformed state.json" "echo '[' > .gentle-ai/state.json" WARN "~/.gentle-ai/state.json"
own_case "two changes at once" 'rm .gemini/GEMINI.md; echo x > .gemini/GEMINI.md; rm $AA/unlisted.md' WARN "~/.gemini/config/agents/unlisted.md"
own_case "a HOME where nothing is installed" 'rm -rf .local .claude/agents .claude/skills .gemini/GEMINI.md .gemini/config/rules .gemini/config/plugins .gemini/config/agents .gentle-ai' PASS "0 locally patched"
own_case "a regular file identical to its source" 'rm .gemini/GEMINI.md; cp "$REPO_ROOT/rules/GEMINI.md" .gemini/GEMINI.md' PASS "0 locally patched"
own_case "a changed file listed in locally_patched" 'echo changed >> $CA/jd-judge-a.md; echo changed >> $AA/jd-judge-a.md' PASS "2 locally patched"

# Doctor from a worktree accepts links to the main checkout; doctor from the main checkout rejects links to a worktree
OWN_MAIN="$TMP_BASE/own_main"
mkdir "$OWN_MAIN"
for entry in bin hooks rules plugins policies tests GLOBAL_RULES.md VERSION; do cp -a "$REPO_ROOT/$entry" "$OWN_MAIN/"; done
git -C "$OWN_MAIN" init -q -b main
git -C "$OWN_MAIN" add -A
git -C "$OWN_MAIN" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm base
git -C "$OWN_MAIN" worktree add -q "$TMP_BASE/own_wt" -b wt
mkdir "$TMP_BASE/own_from_main" "$TMP_BASE/own_from_wt"
HOME="$TMP_BASE/own_from_main" "$OWN_MAIN/bin/ai-workflow" sync-links >/dev/null
HOME="$TMP_BASE/own_from_wt" "$TMP_BASE/own_wt/bin/ai-workflow" sync-links >/dev/null
for h in own_from_main own_from_wt; do cp -a "$OWN_BASE/bin" "$TMP_BASE/$h/"; done
OWN_ROOT="$TMP_BASE/own_wt" OWN_FROM="$TMP_BASE/own_from_main" own_case "a link to the main checkout, seen from its worktree" : PASS "0 locally patched"
OWN_ROOT="$OWN_MAIN" OWN_FROM="$TMP_BASE/own_from_wt" own_case "a link to a worktree, seen from the main checkout" : WARN "~/.local/bin/ai-workflow"

# S27.5c: an unavailable ownership policy
for kind in missing invalid; do
    root="$TMP_BASE/own_root_$kind"
    mkdir "$root"
    for entry in "$REPO_ROOT"/*; do [ "$(basename "$entry")" = policies ] || ln -s "$entry" "$root/"; done
    cp -r "$REPO_ROOT/policies" "$root/policies"
    if [ "$kind" = missing ]; then rm "$root/policies/ownership.json"; else echo '{"schema_version": 2}' > "$root/policies/ownership.json"; fi
    OWN_ROOT="$root" own_case "S27.5c: the $kind policy" : WARN "policy unavailable"
done
wait
for i in $(seq 1 "$OWN_COUNT"); do
    result="$(cat "$TMP_BASE/own_$i.result" 2>&1 || true)"
    if [ "${result%% *}" = ok ]; then pass "S27.5b OWNERSHIP: ${result#ok }"; else fail "S27.5b OWNERSHIP: $result"; fi
done

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
