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
    for bin_name in gentle-ai claude agy; do
        printf '#!/usr/bin/env bash\nexit 0\n' > "$h/bin/$bin_name"
        chmod +x "$h/bin/$bin_name"
    done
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
set +e
g_out="$(HOME="$CLEAN_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$CLEAN_HOME/bin:$PATH" "$AI_WF_LINK" doctor --global --json 2>&1)"
g_rc=$?
p_out="$(HOME="$CLEAN_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" PATH="$CLEAN_HOME/bin:$PATH" "$AI_WF_LINK" doctor --project "$PROJ_DIR" --json 2>&1)"
p_rc=$?
set -e
after_hash="$(snapshot_tree "$CLEAN_HOME")-$(snapshot_tree "$PROJ_DIR")"

if [ "$before_hash" = "$after_hash" ] && [ "$g_rc" -eq 0 ] && [ "$p_rc" -eq 0 ] \
    && printf '%s\n' "$g_out" | jq -e '.summary.fail == 0 and .summary.warn == 0' >/dev/null \
    && printf '%s\n' "$p_out" | jq -e '.summary.fail == 0 and .summary.warn == 0' >/dev/null; then
    pass "S2.1/S2.4: symlinked doctor --global and --project pass (exit 0), valid JSON, zero files mutated"
else
    fail "S2.1/S2.4: clean doctor check failed (g_rc=$g_rc p_rc=$p_rc hash_eq=$([ "$before_hash" = "$after_hash" ] && echo yes || echo no))"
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

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
