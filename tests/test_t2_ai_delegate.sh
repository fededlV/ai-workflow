#!/usr/bin/env bash
# T2 verification suite: S2.1–S2.4 (ai-delegate real JSON capture, dry-run,
# record-only, canonical agent names, role-scoped permissions, symmetric resume,
# model-switch reset, sibling worktrees & cleanup, and exit codes 2/5/8).
set -euo pipefail
export AI_WORKFLOW_TELEMETRY=off

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DELEGATE="$REPO_ROOT/bin/ai-delegate"

PASS_COUNT=0
FAIL_COUNT=0

pass() {
    printf 'PASS: %s\n' "$1"
    PASS_COUNT=$((PASS_COUNT + 1))
}

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
}

TMP_BASE="$(mktemp -d)"
trap 'rm -rf "$TMP_BASE"' EXIT

SPECS_DIR="$TMP_BASE/specs"
mkdir -p "$SPECS_DIR/demo"
cat > "$SPECS_DIR/demo/handoff.md" << 'EOF'
# Handoff Log: `demo`

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `-` | `-` | `-` | `-` | `-` | `-` |

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `-` | `-` | `-` | `-` | `-` | `-` |
EOF

# Mock CLI executables for real execution tests
MOCK_BIN="$TMP_BASE/mock-bin"
mkdir -p "$MOCK_BIN"

cat > "$MOCK_BIN/mock-claude" << 'EOF'
#!/usr/bin/env bash
printf '{"session_id":"real-claude-42","result":"Done"}\n'
EOF
cat > "$MOCK_BIN/mock-agy" << 'EOF'
#!/usr/bin/env bash
printf '{"conversation_id":"real-agy-84","response":"Clean"}\n'
EOF
cat > "$MOCK_BIN/mock-empty" << 'EOF'
#!/usr/bin/env bash
printf '{}\n'
EOF
chmod +x "$MOCK_BIN/"*

export AI_WORKFLOW_ROOT="$REPO_ROOT"
export AI_WORKFLOW_PROMPTS_DIR="$REPO_ROOT/prompts"
export AI_WORKFLOW_SPECS_DIR="$SPECS_DIR"

# --- S2.1.1: --dry-run is strictly read-only and prints compiled command ---
handoff_sha_before="$(sha256sum "$SPECS_DIR/demo/handoff.md" | awk '{print $1}')"
dry_out="$("$DELEGATE" claude --prompt-id builder/tdd-slice --spec demo --task T1 --model sonnet --effort medium --dry-run "Build T1" 2>&1 || true)"
handoff_sha_after="$(sha256sum "$SPECS_DIR/demo/handoff.md" | awk '{print $1}')"

if [ "$handoff_sha_before" = "$handoff_sha_after" ] \
    && printf '%s' "$dry_out" | grep -Fq -- "--output-format json" \
    && printf '%s' "$dry_out" | grep -Fq -- "--permission-mode acceptEdits" \
    && printf '%s' "$dry_out" | grep -Fq -- "--append-system-prompt-file" \
    && ! printf '%s' "$dry_out" | grep -Eq -- "--dangerously-skip-permissions|--yolo"; then
    pass "S2.1.1: --dry-run prints compiled claude command and leaves handoff.md untouched"
else
    fail "S2.1.1: --dry-run failed (sha match=$(test "$handoff_sha_before" = "$handoff_sha_after" && echo yes || echo no), out='$dry_out')"
fi

# --- S2.1.2: --record-only normalizes agy -> gemini, uses plan mode for reviewer ---
rec_out="$("$DELEGATE" agy --prompt-id reviewer/adversarial-diff-review --spec demo --task T1 --model gemini-4-neon-high --effort high --record-only --mock-session-id conv-999 "Review T1" 2>&1 || true)"
if printf '%s' "$rec_out" | grep -Fq -- "--mode plan" \
    && printf '%s' "$rec_out" | grep -Fq -- "--output-format json" \
    && ! printf '%s' "$rec_out" | grep -Fq -- "-p --output-format" \
    && ! printf '%s' "$rec_out" | grep -Eq -- "--dangerously-skip-permissions|--yolo" \
    && grep -Fq "| T1 | gemini | gemini-4-neon-high | conv-999 | - |" "$SPECS_DIR/demo/handoff.md" \
    && grep -Eq "reviewer/adversarial-diff-review@v[0-9]+" "$SPECS_DIR/demo/handoff.md"; then
    pass "S2.1.2: --record-only normalizes agy->gemini, enforces --mode plan, passes -p <prompt> after flags, and updates handoff.md"
else
    fail "S2.1.2: --record-only check failed (out='$rec_out')"
fi

# --- S2.1.3: Real execution JSON capture (claude, agy, and missing ID fallback) ---
real_c_out="$(AI_DELEGATE_CLAUDE_BIN="$MOCK_BIN/mock-claude" "$DELEGATE" claude --prompt-id builder/tdd-slice --spec demo --task T2 --model sonnet "Build T2" 2>&1 || true)"
if printf '%s' "$real_c_out" | grep -Fq "Done" \
    && grep -Fq "| T2 | claude | sonnet | real-claude-42 | - |" "$SPECS_DIR/demo/handoff.md"; then
    pass "S2.1.3a: real claude execution extracts .session_id and prints .result"
else
    fail "S2.1.3a: real claude capture failed (out='$real_c_out')"
fi

real_g_out="$(AI_DELEGATE_AGY_BIN="$MOCK_BIN/mock-agy" "$DELEGATE" gemini --prompt-id reviewer/security-audit --spec demo --task T2 --model gemini-4-neon-high "Audit T2" 2>&1 || true)"
if printf '%s' "$real_g_out" | grep -Fq "Clean" \
    && grep -Fq "| T2 | gemini | gemini-4-neon-high | real-agy-84 | - |" "$SPECS_DIR/demo/handoff.md"; then
    pass "S2.1.3b: real agy execution extracts .conversation_id and prints .response"
else
    fail "S2.1.3b: real agy capture failed (out='$real_g_out')"
fi

missing_stderr="$(AI_DELEGATE_CLAUDE_BIN="$MOCK_BIN/mock-empty" "$DELEGATE" claude --prompt-id builder/tdd-slice --spec demo --task T3 --model sonnet "Empty JSON" 2>&1 >/dev/null || true)"
if printf '%s' "$missing_stderr" | grep -Fq "WARN: SESSION_ID_MISSING" \
    && grep -Fq "| T3 | claude | sonnet | - | - |" "$SPECS_DIR/demo/handoff.md"; then
    pass "S2.1.3c: missing session ID records '-' and warns SESSION_ID_MISSING"
else
    fail "S2.1.3c: missing session ID fallback failed (stderr='$missing_stderr')"
fi

# --- S2.2: Symmetric resume (--resume / --conversation), model-switch reset & in-place upsert ---
"$DELEGATE" claude --prompt-id builder/tdd-slice --spec demo --task T1 --model sonnet --record-only --mock-session-id sess-123 "Init T1 claude" >/dev/null 2>&1 || true

res_c="$("$DELEGATE" claude --prompt-id builder/tdd-slice --spec demo --task T1 --model sonnet --dry-run "Continue" 2>&1 || true)"
if printf '%s' "$res_c" | grep -Fq -- "--resume sess-123"; then
    pass "S2.2.1: claude continuation includes --resume sess-123"
else
    fail "S2.2.1: expected --resume sess-123, got '$res_c'"
fi

res_g="$("$DELEGATE" gemini --prompt-id reviewer/adversarial-diff-review --spec demo --task T1 --model gemini-4-neon-high --dry-run "Continue" 2>&1 || true)"
if printf '%s' "$res_g" | grep -Fq -- "--conversation conv-999"; then
    pass "S2.2.2: gemini continuation includes --conversation conv-999"
else
    fail "S2.2.2: expected --conversation conv-999, got '$res_g'"
fi

sw_out="$("$DELEGATE" claude --prompt-id builder/tdd-slice --spec demo --task T1 --model opus --record-only --mock-session-id sess-opus-456 "Escalate model" 2>&1 || true)"
t1_claude_rows="$(grep -c "| T1 | claude |" "$SPECS_DIR/demo/handoff.md" || true)"
if ! printf '%s' "$sw_out" | grep -Fq -- "--resume" \
    && [ "$t1_claude_rows" -eq 1 ] \
    && grep -Fq "| T1 | claude | opus | sess-opus-456 | - |" "$SPECS_DIR/demo/handoff.md"; then
    pass "S2.2.3: model switch omits --resume and upserts single (T1, claude) row in place"
else
    fail "S2.2.3: model switch upsert failed (rows=$t1_claude_rows, out='$sw_out')"
fi

# --- S2.3: Sibling worktree creation, reuse, standalone cleanup (merged & unmerged) & conflict exit 8 ---
WT_REPO="$TMP_BASE/myrepo"
mkdir -p "$WT_REPO"
(
    cd "$WT_REPO"
    git init -q
    git config user.email "test@example.com"
    git config user.name "Test"
    printf 'init\n' > README.md
    git add README.md && git commit -q -m "init"
)

if (cd "$WT_REPO" && "$DELEGATE" claude --prompt-id builder/tdd-slice --worktree feat-slice-1 --record-only --mock-session-id sess-wt1 "Work in wt" >/dev/null 2>&1) \
    && [ -d "$TMP_BASE/myrepo-worktrees/feat-slice-1" ] \
    && [ "$(git -C "$TMP_BASE/myrepo-worktrees/feat-slice-1" symbolic-ref --short HEAD 2>/dev/null || true)" = "wt/feat-slice-1" ]; then
    pass "S2.3.1: --worktree creates sibling <repo>-worktrees/<name> on branch wt/<name>"
else
    fail "S2.3.1: worktree creation failed"
fi

if (cd "$WT_REPO" && "$DELEGATE" claude --prompt-id builder/tdd-slice --worktree feat-slice-1 --record-only --mock-session-id sess-wt1 "Reuse wt" >/dev/null 2>&1); then
    pass "S2.3.2: existing valid worktree is reused cleanly"
else
    fail "S2.3.2: worktree reuse failed"
fi

# Cleanup merged worktree (standalone, no --prompt-id, no agent arg)
if (cd "$WT_REPO" && "$DELEGATE" --cleanup-worktree feat-slice-1 >/dev/null 2>&1) \
    && [ ! -d "$TMP_BASE/myrepo-worktrees/feat-slice-1" ] \
    && ! git -C "$WT_REPO" show-ref --verify --quiet refs/heads/wt/feat-slice-1; then
    pass "S2.3.3a: standalone --cleanup-worktree removes merged worktree and branch"
else
    fail "S2.3.3a: merged worktree cleanup failed"
fi

# Cleanup unmerged worktree -> removes dir, keeps branch, warns BRANCH_UNMERGED_KEPT
(cd "$WT_REPO" && "$DELEGATE" claude --prompt-id builder/tdd-slice --worktree feat-unmerged --record-only --mock-session-id sess-u1 "Work" >/dev/null 2>&1) || true
if [ -d "$TMP_BASE/myrepo-worktrees/feat-unmerged" ]; then
    (
        cd "$TMP_BASE/myrepo-worktrees/feat-unmerged"
        printf 'unmerged\n' > unmerged.txt
        git add unmerged.txt && git commit -q -m "unmerged commit"
    )
fi
unm_stderr="$(cd "$WT_REPO" && "$DELEGATE" claude --cleanup-worktree feat-unmerged 2>&1 >/dev/null || true)"
if [ ! -d "$TMP_BASE/myrepo-worktrees/feat-unmerged" ] \
    && git -C "$WT_REPO" show-ref --verify --quiet refs/heads/wt/feat-unmerged \
    && printf '%s' "$unm_stderr" | grep -Fq "WARN: BRANCH_UNMERGED_KEPT (wt/feat-unmerged)"; then
    pass "S2.3.3b: unmerged --cleanup-worktree keeps branch and warns BRANCH_UNMERGED_KEPT"
else
    fail "S2.3.3b: unmerged cleanup failed (stderr='$unm_stderr')"
fi

# Conflict: non-worktree directory -> exit 8
mkdir -p "$TMP_BASE/myrepo-worktrees/bad-wt"
rc=0; err="$(cd "$WT_REPO" && "$DELEGATE" claude --prompt-id builder/tdd-slice --worktree bad-wt --dry-run "Bad" 2>&1)" || rc=$?
if [ "$rc" -eq 8 ] && printf '%s' "$err" | grep -Fq "WORKTREE_CONFLICT"; then
    pass "S2.3.4a: non-worktree target path exits 8 (WORKTREE_CONFLICT)"
else
    fail "S2.3.4a: expected rc=8 WORKTREE_CONFLICT, got rc=$rc err='$err'"
fi

# Conflict: dirty worktree cleanup -> exit 8
(cd "$WT_REPO" && "$DELEGATE" claude --prompt-id builder/tdd-slice --worktree dirty-wt --record-only --mock-session-id sess-d1 "Dirty" >/dev/null 2>&1) || true
[ -d "$TMP_BASE/myrepo-worktrees/dirty-wt" ] && printf 'dirty\n' > "$TMP_BASE/myrepo-worktrees/dirty-wt/untracked.txt"
rc=0; err="$(cd "$WT_REPO" && "$DELEGATE" --cleanup-worktree dirty-wt 2>&1)" || rc=$?
if [ "$rc" -eq 8 ] && printf '%s' "$err" | grep -Fq "WORKTREE_CONFLICT"; then
    pass "S2.3.4b: dirty worktree cleanup exits 8 (WORKTREE_CONFLICT)"
else
    fail "S2.3.4b: expected rc=8 WORKTREE_CONFLICT on dirty cleanup, got rc=$rc err='$err'"
fi

# --- S2.4: Failure modes & exit codes (2 and 5) ---
rc=0; err="$("$DELEGATE" foo --prompt-id builder/tdd-slice "Hi" 2>&1)" || rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$err" | grep -Fq "USAGE_ERROR"; then
    pass "S2.4a: unknown agent exits 2 (USAGE_ERROR)"
else
    fail "S2.4a: expected rc=2 USAGE_ERROR, got rc=$rc err='$err'"
fi

rc=0; err="$("$DELEGATE" claude "Hi" 2>&1)" || rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$err" | grep -Fq "USAGE_ERROR"; then
    pass "S2.4b: missing --prompt-id exits 2 (USAGE_ERROR)"
else
    fail "S2.4b: expected rc=2 USAGE_ERROR, got rc=$rc err='$err'"
fi

rc=0; err="$("$DELEGATE" claude --prompt-id builder/tdd-slice --spec demo "Hi" 2>&1)" || rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$err" | grep -Fq "USAGE_ERROR"; then
    pass "S2.4c: --spec without --task exits 2 (USAGE_ERROR)"
else
    fail "S2.4c: expected rc=2 USAGE_ERROR, got rc=$rc err='$err'"
fi

rc=0; err="$("$DELEGATE" claude --prompt-id builder/tdd-slice --spec missing-slug --task T1 "Hi" 2>&1)" || rc=$?
if [ "$rc" -eq 5 ] && printf '%s' "$err" | grep -Fq "HANDOFF_INVALID"; then
    pass "S2.4d: missing handoff.md exits 5 (HANDOFF_INVALID)"
else
    fail "S2.4d: expected rc=5 HANDOFF_INVALID, got rc=$rc err='$err'"
fi

# --- S4.3 & S8.4: Brownfield & DevOps review prompts enforce read-only plan mode ---
rev_out="$("$DELEGATE" claude --prompt-id architect/reverse-spec --dry-run "Analyze repo" 2>&1 || true)"
aud_out="$("$DELEGATE" claude --prompt-id reviewer/health-audit --dry-run "Audit legacy repo" 2>&1 || true)"
dev_out="$("$DELEGATE" claude --prompt-id reviewer/devops-container-review --dry-run "Audit containers" 2>&1 || true)"
if printf '%s' "$rev_out" | grep -Fq -- "--permission-mode plan" \
    && printf '%s' "$aud_out" | grep -Fq -- "--permission-mode plan" \
    && printf '%s' "$dev_out" | grep -Fq -- "--permission-mode plan"; then
    pass "S4.3/S8.4: architect/reverse-spec, reviewer/health-audit, and reviewer/devops-container-review enforce --permission-mode plan"
else
    fail "S4.3/S8.4: expected --permission-mode plan (rev='$rev_out', aud='$aud_out', dev='$dev_out')"
fi

# --- S18.2: Portable binary resolution (prefer $HOME/.local/bin over PATH, fallback to PATH) ---
TMP_DEL_HOME="$TMP_BASE/del_home"
TMP_PATH_BIN="$TMP_BASE/path_bin"
mkdir -p "$TMP_DEL_HOME/.local/bin" "$TMP_PATH_BIN"
cat > "$TMP_DEL_HOME/.local/bin/claude" << 'EOF'
#!/usr/bin/env bash
printf '{"session_id":"home-sess","result":"FROM_HOME_LOCAL_BIN"}\n'
EOF
cat > "$TMP_PATH_BIN/claude" << 'EOF'
#!/usr/bin/env bash
printf '{"session_id":"path-sess","result":"FROM_PATH_FALLBACK"}\n'
EOF
chmod +x "$TMP_DEL_HOME/.local/bin/claude" "$TMP_PATH_BIN/claude"

home_win="$(env -u AI_DELEGATE_CLAUDE_BIN HOME="$TMP_DEL_HOME" PATH="$TMP_PATH_BIN:/usr/bin:/bin" \
    "$DELEGATE" claude --prompt-id builder/tdd-slice --spec demo --task T9 --model sonnet "Check home precedence" 2>&1 || true)"
rm -f "$TMP_DEL_HOME/.local/bin/claude"
path_fb="$(env -u AI_DELEGATE_CLAUDE_BIN HOME="$TMP_DEL_HOME" PATH="$TMP_PATH_BIN:/usr/bin:/bin" \
    "$DELEGATE" claude --prompt-id builder/tdd-slice --spec demo --task T9 --model sonnet "Check path fallback" 2>&1 || true)"

if printf '%s' "$home_win" | grep -Fq "FROM_HOME_LOCAL_BIN" \
    && printf '%s' "$path_fb" | grep -Fq "FROM_PATH_FALLBACK"; then
    pass "S18.2: ai-delegate prefers \$HOME/.local/bin/claude over PATH and falls back to PATH when absent"
else
    fail "S18.2: portable binary lookup failed (home_win='$home_win' path_fb='$path_fb')"
fi

# --- S20.1: Session-scoped zero-shell --settings on agy plan mode (argv capture, isolated HOME) ---
S20_HOME="$TMP_BASE/s20_home"
mkdir -p "$S20_HOME"
cat > "$MOCK_BIN/mock-agy-argv" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "${MOCK_ARGV_OUT:?}"
printf '{"conversation_id":"s20-conv-ok","status":"SUCCESS","response":"OK"}\n'
EOF
cat > "$MOCK_BIN/mock-claude-argv" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "${MOCK_ARGV_OUT:?}"
printf '{"session_id":"s20-claude-ok","result":"OK"}\n'
EOF
chmod +x "$MOCK_BIN/mock-agy-argv" "$MOCK_BIN/mock-claude-argv"

AGY_PLAN_ARGV="$TMP_BASE/agy_plan.argv"
AGY_EDIT_ARGV="$TMP_BASE/agy_edit.argv"
CLAUDE_PLAN_ARGV="$TMP_BASE/claude_plan.argv"

HOME="$S20_HOME" MOCK_ARGV_OUT="$AGY_PLAN_ARGV" AI_DELEGATE_AGY_BIN="$MOCK_BIN/mock-agy-argv" \
    "$DELEGATE" gemini --prompt-id architect/spec-challenge "Audit S20" >/dev/null 2>&1 || true
HOME="$S20_HOME" MOCK_ARGV_OUT="$AGY_EDIT_ARGV" AI_DELEGATE_AGY_BIN="$MOCK_BIN/mock-agy-argv" \
    "$DELEGATE" gemini --prompt-id builder/tdd-slice "Build S20" >/dev/null 2>&1 || true
HOME="$S20_HOME" MOCK_ARGV_OUT="$CLAUDE_PLAN_ARGV" AI_DELEGATE_CLAUDE_BIN="$MOCK_BIN/mock-claude-argv" \
    "$DELEGATE" claude --prompt-id architect/spec-challenge "Audit S20" >/dev/null 2>&1 || true

s20_settings_json="$(awk '$0 == "--settings" { getline; print; exit }' "$AGY_PLAN_ARGV" 2>/dev/null || true)"
s20_mode_val="$(awk '$0 == "--mode" { getline; print; exit }' "$AGY_PLAN_ARGV" 2>/dev/null || true)"
s20_edit_mode_val="$(awk '$0 == "--mode" { getline; print; exit }' "$AGY_EDIT_ARGV" 2>/dev/null || true)"
if [ "$s20_mode_val" = "plan" ] \
    && [ -n "$s20_settings_json" ] \
    && printf '%s' "$s20_settings_json" | jq -e '.permissions.allow == [] and (.permissions.deny | contains(["command(*)", "mcp(*)"]))' >/dev/null 2>&1 \
    && ! grep -Eq '^(--dangerously-skip-permissions|--yolo)$' "$AGY_PLAN_ARGV" \
    && [ -s "$AGY_EDIT_ARGV" ] \
    && [ "$s20_edit_mode_val" = "accept-edits" ] \
    && [ -s "$CLAUDE_PLAN_ARGV" ] \
    && ! grep -Fxq -- '--settings' "$AGY_EDIT_ARGV" \
    && ! grep -Fxq -- '--settings' "$CLAUDE_PLAN_ARGV"; then
    pass "S20.1: agy plan mode passes zero-shell --settings JSON; edit mode and claude omit --settings"
else
    fail "S20.1: argv settings check failed (mode='$s20_mode_val' settings='$s20_settings_json')"
fi

# --- S20.2: Non-SUCCESS JSON statuses exit 7 with structured stderr and empty stdout ---
cat > "$MOCK_BIN/mock-agy-cancel" << 'EOF'
#!/usr/bin/env bash
printf '{"conversation_id":"conv-cancel-1","status":"CANCELED","response":"","error":"soft-denied Bash"}\n'
EOF
cat > "$MOCK_BIN/mock-agy-err-obj" << 'EOF'
#!/usr/bin/env bash
printf '{"conversation_id":"conv-err-2","status":"ERROR","response":"","error":{"code":500,"msg":"boom"}}\n'
EOF
cat > "$MOCK_BIN/mock-agy-ok" << 'EOF'
#!/usr/bin/env bash
printf '{"conversation_id":"conv-ok-1","status":"SUCCESS","response":"READY FOR APPROVAL","duration_seconds":1.2,"num_turns":1}\n'
EOF
cat > "$MOCK_BIN/mock-agy-raw" << 'EOF'
#!/usr/bin/env bash
printf 'plain non-json text\n'
EOF
cat > "$MOCK_BIN/mock-agy-timeout" << 'EOF'
#!/usr/bin/env bash
printf '{"conversation_id":"conv-timeout-3","status":"TIMEOUT","response":"","error":"timed out"}\n'
EOF
chmod +x "$MOCK_BIN/mock-agy-cancel" "$MOCK_BIN/mock-agy-err-obj" "$MOCK_BIN/mock-agy-ok" "$MOCK_BIN/mock-agy-raw" "$MOCK_BIN/mock-agy-timeout"

run_s20_mock() {
    local mock_bin="$1" task="$2"
    S20_STDOUT_FILE="$TMP_BASE/s20_${task}.out"
    S20_STDERR_FILE="$TMP_BASE/s20_${task}.err"
    S20_RC=0
    AI_DELEGATE_AGY_BIN="$mock_bin" "$DELEGATE" gemini --prompt-id architect/spec-challenge --spec demo --task "$task" "Audit" \
        >"$S20_STDOUT_FILE" 2>"$S20_STDERR_FILE" || S20_RC=$?
}

run_s20_mock "$MOCK_BIN/mock-agy-cancel" "T20A"
if [ "$S20_RC" -eq 7 ] \
    && [ ! -s "$S20_STDOUT_FILE" ] \
    && grep -Fq "DELEGATE_STATUS_ERROR: status=CANCELED error=soft-denied Bash" "$S20_STDERR_FILE" \
    && grep -Fq "| T20A | gemini | - | conv-cancel-1 | - |" "$SPECS_DIR/demo/handoff.md"; then
    pass "S20.2a: CANCELED status exits 7, emits DELEGATE_STATUS_ERROR on stderr, keeps stdout empty, updates handoff"
else
    fail "S20.2a: CANCELED failed (rc=$S20_RC out='$(cat "$S20_STDOUT_FILE")' err='$(cat "$S20_STDERR_FILE")')"
fi

run_s20_mock "$MOCK_BIN/mock-agy-err-obj" "T20B"
if [ "$S20_RC" -eq 7 ] \
    && [ ! -s "$S20_STDOUT_FILE" ] \
    && grep -Fq 'DELEGATE_STATUS_ERROR: status=ERROR error={"code":500,"msg":"boom"}' "$S20_STDERR_FILE" \
    && grep -Fq "| T20B | gemini | - | conv-err-2 | - |" "$SPECS_DIR/demo/handoff.md"; then
    pass "S20.2b: ERROR status with object .error exits 7 and renders JSON error on stderr"
else
    fail "S20.2b: ERROR obj failed (rc=$S20_RC out='$(cat "$S20_STDOUT_FILE")' err='$(cat "$S20_STDERR_FILE")')"
fi

run_s20_mock "$MOCK_BIN/mock-agy-ok" "T20C"
if [ "$S20_RC" -eq 0 ] \
    && [ "$(cat "$S20_STDOUT_FILE")" = "READY FOR APPROVAL" ] \
    && ! grep -Fq "DELEGATE_STATUS_ERROR" "$S20_STDERR_FILE"; then
    pass "S20.2c: SUCCESS status exits 0 and prints response cleanly"
else
    fail "S20.2c: SUCCESS failed (rc=$S20_RC out='$(cat "$S20_STDOUT_FILE")' err='$(cat "$S20_STDERR_FILE")')"
fi

run_s20_mock "$MOCK_BIN/mock-agy-raw" "T20D"
if [ "$S20_RC" -eq 0 ] \
    && [ "$(cat "$S20_STDOUT_FILE")" = "plain non-json text" ]; then
    pass "S20.2d: non-JSON output exits 0 safely without crashing jq"
else
    fail "S20.2d: raw output failed (rc=$S20_RC out='$(cat "$S20_STDOUT_FILE")' err='$(cat "$S20_STDERR_FILE")')"
fi

run_s20_mock "$MOCK_BIN/mock-agy-timeout" "T20E"
if [ "$S20_RC" -eq 7 ] \
    && [ ! -s "$S20_STDOUT_FILE" ] \
    && grep -Fq "DELEGATE_STATUS_ERROR: status=TIMEOUT error=timed out" "$S20_STDERR_FILE" \
    && grep -Fq "| T20E | gemini | - | conv-timeout-3 | - |" "$SPECS_DIR/demo/handoff.md"; then
    pass "S20.2e: unknown non-SUCCESS status (TIMEOUT) fails closed with exit 7"
else
    fail "S20.2e: TIMEOUT failed (rc=$S20_RC out='$(cat "$S20_STDOUT_FILE")' err='$(cat "$S20_STDERR_FILE")')"
fi

# --- S21.2a/b: SUCCESS envelopes for reviews that did not happen fail closed ---
mk_agy_json() {
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" %q\n' "$2" > "$MOCK_BIN/$1"
    chmod +x "$MOCK_BIN/$1"
}
mk_agy_json mock-agy-hollow '{"conversation_id":"conv-hollow","status":"SUCCESS","response":"","denied_actions":[{"action":"read_file","display_name":"ReadFile"}]}'
mk_agy_json mock-agy-read-denied '{"conversation_id":"conv-rd","status":"SUCCESS","response":"All good","denied_actions":[{"action":"read_file","display_name":"ReadFile"}]}'
mk_agy_json mock-agy-cmd-denied '{"conversation_id":"conv-cd","status":"SUCCESS","response":"Reviewed","denied_actions":[{"action":"command","display_name":"Bash"}]}'

run_s20_mock "$MOCK_BIN/mock-agy-hollow" "T21A"
if [ "$S20_RC" -eq 7 ] && [ ! -s "$S20_STDOUT_FILE" ] \
    && grep -Fq "DELEGATE_STATUS_ERROR: status=EMPTY_RESPONSE error=a file read was denied" "$S20_STDERR_FILE"; then
    pass "S21.2a: SUCCESS with empty response exits 7 (EMPTY_RESPONSE) with empty stdout"
else
    fail "S21.2a: hollow SUCCESS failed (rc=$S20_RC out='$(cat "$S20_STDOUT_FILE")' err='$(cat "$S20_STDERR_FILE")')"
fi

run_s20_mock "$MOCK_BIN/mock-agy-read-denied" "T21B"
s21_rd_rc=$S20_RC
s21_rd_ok=0
[ ! -s "$S20_STDOUT_FILE" ] && grep -Fq "DELEGATE_STATUS_ERROR: status=READ_DENIED" "$S20_STDERR_FILE" && s21_rd_ok=1
run_s20_mock "$MOCK_BIN/mock-agy-cmd-denied" "T21C"
if [ "$s21_rd_rc" -eq 7 ] && [ "$s21_rd_ok" -eq 1 ] \
    && [ "$S20_RC" -eq 0 ] && [ "$(cat "$S20_STDOUT_FILE")" = "Reviewed" ]; then
    pass "S21.2b: denied read_file exits 7 (READ_DENIED); denied command alone stays exit 0"
else
    fail "S21.2b: denied_actions handling failed (read rc=$s21_rd_rc ok=$s21_rd_ok, command rc=$S20_RC)"
fi

s21_edit_ok=1
for mock in hollow read-denied; do
    AI_DELEGATE_AGY_BIN="$MOCK_BIN/mock-agy-$mock" "$DELEGATE" gemini --prompt-id builder/tdd-slice "Build" >/dev/null 2>&1 || s21_edit_ok=0
done
if [ "$s21_edit_ok" -eq 1 ]; then
    pass "S21.2: edit delegations are not turned into retryable failures"
else
    fail "S21.2: an edit delegation with an empty response or a denied read failed"
fi

# --- S21.2c: --allow-read grants exact files only, inside <git-common-dir>/ai-workflow ---
AR_REPO="$TMP_BASE/ar_repo"
git init -q "$AR_REPO"
AR_REPO="$(cd "$AR_REPO" && pwd -P)"
git -C "$AR_REPO" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m init
AR_DIR="$AR_REPO/.git/ai-workflow/reviews/demo"
mkdir -p "$AR_DIR/sub" "$AR_REPO/src"
printf 'a\n' > "$AR_DIR/a.patch"
printf 'b\n' > "$AR_DIR/b.evidence"
printf 'm\n' > "$AR_DIR/evil*.patch"
printf 'p\n' > "$AR_DIR/evil).patch"
printf 'x\n' > "$AR_REPO/outside.txt"
ln -s "$AR_REPO/outside.txt" "$AR_DIR/link.patch"
git -C "$AR_REPO" worktree add -q "$TMP_BASE/ar_wt" -b ar-wt

AR_ARGV="$TMP_BASE/allow_read.argv"
ar_settings() { awk '$0 == "--settings" { getline; print; exit }' "$AR_ARGV" 2>/dev/null || true; }
ar_run() {
    local cwd="$1"; shift
    rm -f "$AR_ARGV"
    AR_RC=0
    AR_ERR="$(cd "$cwd" && HOME="$S20_HOME" MOCK_ARGV_OUT="$AR_ARGV" \
        AI_DELEGATE_AGY_BIN="$MOCK_BIN/mock-agy-argv" AI_DELEGATE_CLAUDE_BIN="$MOCK_BIN/mock-claude-argv" \
        "$DELEGATE" "$@" 2>&1 >/dev/null)" || AR_RC=$?
}

ar_expect() {
    jq -e --arg a "read_file($AR_DIR/a.patch)" --arg b "read_file($AR_DIR/b.evidence)" \
        '.permissions.allow == [$a, $b] and (.permissions.deny | contains(["command(*)", "mcp(*)"]))' >/dev/null 2>&1
}
ar_ok=1
ar_run "$AR_REPO/src" gemini --prompt-id reviewer/adversarial-diff-review \
    --allow-read "$AR_DIR/a.patch" --allow-read "../.git/ai-workflow/reviews/demo/b.evidence" "Audit"
{ [ "$AR_RC" -eq 0 ] && ar_settings | ar_expect; } || ar_ok=0
ar_run "$TMP_BASE/ar_wt" gemini --prompt-id reviewer/adversarial-diff-review \
    --allow-read "$AR_DIR/a.patch" --allow-read "$AR_DIR/b.evidence" "Audit"
{ [ "$AR_RC" -eq 0 ] && ar_settings | ar_expect; } || ar_ok=0
if [ "$ar_ok" -eq 1 ]; then
    pass "S21.2c: --allow-read is repeatable, resolves from subdirectories and linked worktrees, and keeps command(*) denied"
else
    fail "S21.2c: --allow-read grant failed (rc=$AR_RC err='$AR_ERR' settings='$(ar_settings)')"
fi

ar_bad=""
ar_reject() {
    local label="$1"; shift
    ar_run "$@"
    if [ "$AR_RC" -ne 2 ] || [ -e "$AR_ARGV" ]; then
        ar_bad="$ar_bad [$label rc=$AR_RC]"
    fi
}
AR_P=(gemini --prompt-id reviewer/adversarial-diff-review)
ar_reject "outside" "$AR_REPO" "${AR_P[@]}" --allow-read "$AR_REPO/outside.txt" "A"
ar_reject "symlink escape" "$AR_REPO" "${AR_P[@]}" --allow-read "$AR_DIR/link.patch" "A"
ar_reject "directory" "$AR_REPO" "${AR_P[@]}" --allow-read "$AR_DIR/sub" "A"
ar_reject "missing" "$AR_REPO" "${AR_P[@]}" --allow-read "$AR_DIR/none" "A"
ar_reject "glob" "$AR_REPO" "${AR_P[@]}" --allow-read "$AR_DIR/evil*.patch" "A"
ar_reject "paren" "$AR_REPO" "${AR_P[@]}" --allow-read "$AR_DIR/evil).patch" "A"
ar_reject "not a repo" "$TMP_BASE" "${AR_P[@]}" --allow-read "$AR_DIR/a.patch" "A"
ar_reject "claude" "$AR_REPO" claude --prompt-id reviewer/adversarial-diff-review --allow-read "$AR_DIR/a.patch" "A"
ar_reject "edit mode" "$AR_REPO" gemini --prompt-id builder/tdd-slice --allow-read "$AR_DIR/a.patch" "A"
if [ -z "$ar_bad" ]; then
    pass "S21.2c: --allow-read rejects outside, symlink, directory, missing, metacharacter, non-repo, claude and edit-mode uses with exit 2 before delegation"
else
    fail "S21.2c: --allow-read accepted or misreported:$ar_bad"
fi

# --- S30.1 / S30.2: deny rules for unlisted MCP calls and .git reads, and --deny-read ---
ln -s "$AR_DIR/none" "$AR_DIR/dangling.patch"
ln -s "$AR_REPO/src" "$AR_REPO/.git/ai-workflow/linkdir"
printf 'n\n' > "$AR_DIR/"$'new\nline'
AR_GIT="$AR_REPO/.git"
AR_WT="$(cd "$TMP_BASE/ar_wt" && pwd -P)"
mkdir -p "$AR_WT/deep/er"
DR_NONE="$AR_DIR/audit-r9.impact"

# Expected rules: every entry beside the path to the granted files, as a sorted JSON array.
# Usage: dr_deny [extra path...]; entries come from find, independently of the implementation.
dr_deny() {
    {
        printf 'command(*)\nmcp(*)\n'
        find "$AR_GIT" -mindepth 1 -maxdepth 1 ! -name ai-workflow -printf 'read_file(%p)\n'
        find "$AR_GIT/ai-workflow" -mindepth 1 -maxdepth 1 ! -name reviews -printf 'read_file(%p)\n'
        find "$AR_GIT/ai-workflow/reviews" -mindepth 1 -maxdepth 1 ! -name demo -printf 'read_file(%p)\n'
        printf "read_file($AR_DIR/%s)\n" sub link.patch dangling.patch
        [ $# -eq 0 ] || printf 'read_file(%s)\n' "$@"
    } | jq -Rsc 'split("\n") | map(select(. != "")) | sort'
}
# Usage: dr_check <label> <expected allow JSON> <expected deny JSON>; appends to dr_bad.
dr_bad=""
dr_check() {
    if [ "$AR_RC" -ne 0 ] || ! ar_settings | jq -e --argjson a "$2" --argjson d "$3" \
        '.permissions.allow == $a and .permissions.deny == $d' >/dev/null 2>&1; then
        dr_bad="$dr_bad [$1 rc=$AR_RC err='$AR_ERR' settings='$(ar_settings)' want='$3']"
    fi
}
dr_report() {
    if [ -z "$dr_bad" ]; then pass "$1"; else fail "$1:$dr_bad"; fi
    dr_bad=""
}
DR_BASE='["command(*)","mcp(*)"]'
DR_COMMON="[\"command(*)\",\"mcp(*)\",\"read_file($AR_GIT)\"]"
DR_ALLOW="[\"read_file($AR_DIR/b.evidence)\",\"read_file($AR_DIR/a.patch)\"]"
DR_GRANT=(--allow-read "$AR_DIR/b.evidence" --allow-read "$AR_DIR/a.patch")

ar_run "$TMP_BASE" "${AR_P[@]}" "A"
dr_check "outside a repository" '[]' "$DR_BASE"
dr_report "S30.1a: plan mode denies command(*) and mcp(*) outside a repository"

ar_run "$AR_REPO/src" "${AR_P[@]}" "A"
dr_check "no grant" '[]' "$DR_COMMON"
dr_report "S30.1b: without --allow-read the whole git common directory is denied"

ar_run "$AR_REPO" "${AR_P[@]}" "${DR_GRANT[@]}" --allow-read "$AR_DIR/a.patch" "A"
dr_check "grants" "$DR_ALLOW" "$(dr_deny)"
dr_link="$TMP_BASE/ar_link"
ln -s "$AR_REPO" "$dr_link"
ar_run "$dr_link" "${AR_P[@]}" --allow-read "$dr_link/.git/ai-workflow/reviews/demo/b.evidence" --allow-read "$AR_DIR/a.patch" "A"
dr_check "repository reached through a symlink" "$DR_ALLOW" "$(dr_deny)"
dr_report "S30.1c: grants keep their order and every other .git entry is denied by name, symlinks not followed"

ar_run "$AR_WT/deep/er" "${AR_P[@]}" "A"
dr_check "worktree subdirectory" '[]' "$(jq -cn --argjson d "$DR_COMMON" --arg p "read_file($AR_WT/.git)" '$d + [$p] | sort')"
WT_DIR="$TMP_BASE/inherited" ar_run "$AR_WT" "${AR_P[@]}" "A"
dr_check "inherited WT_DIR variable" '[]' "$(jq -cn --argjson d "$DR_COMMON" --arg p "read_file($AR_WT/.git)" '$d + [$p] | sort')"
ar_run "$AR_WT" "${AR_P[@]}" "${DR_GRANT[@]}" "A"
dr_check "worktree with grants" "$DR_ALLOW" "$(dr_deny "$AR_WT/.git")"
DR_NEW_WT="$TMP_BASE/ar_repo-worktrees/fresh"
AR_RC=0
dr_out="$(cd "$AR_REPO" && HOME="$S20_HOME" "$DELEGATE" "${AR_P[@]}" --worktree fresh --dry-run "A" 2>&1)" || AR_RC=$?
if [ "$AR_RC" -ne 0 ] || [[ "$dr_out" != *"$DR_NEW_WT/.git"* ]] || [ -e "$DR_NEW_WT" ]; then
    dr_bad="$dr_bad [dry-run rc=$AR_RC out='$dr_out']"
fi
ar_run "$AR_REPO" "${AR_P[@]}" --worktree fresh "${DR_GRANT[@]}" "A"
dr_check "--worktree" "$DR_ALLOW" "$(dr_deny "$DR_NEW_WT/.git")"
dr_report "S30.1d: a linked worktree's .git pointer is denied, also from a subdirectory, with --worktree and with --dry-run"

DR_ODD="$TMP_BASE/odd(repo)"
git init -q "$DR_ODD"
ar_run "$DR_ODD" "${AR_P[@]}" "A"
dr_check "metacharacter repository" '[]' "$DR_BASE"
ar_run "$AR_REPO" "${AR_P[@]}" "${DR_GRANT[@]}" "A"
if [ ! -e "$AR_DIR/evil*.patch" ] || ar_settings | jq -e '.permissions.deny | any(test("evil|new\n"))' >/dev/null; then
    dr_bad="$dr_bad [metacharacter entry listed]"
fi
dr_report "S30.1e: entries with metacharacters or control characters are left out of valid settings"

for dr_agent in claude gemini; do
    ar_run "$AR_REPO" "$dr_agent" --prompt-id builder/tdd-slice "A"
    if [ "$AR_RC" -ne 0 ] || [ ! -s "$AR_ARGV" ] || grep -Fxq -- '--settings' "$AR_ARGV"; then
        dr_bad="$dr_bad [$dr_agent edit rc=$AR_RC]"
    fi
done
ar_run "$AR_REPO" claude --prompt-id reviewer/adversarial-diff-review "A"
if [ "$AR_RC" -ne 0 ] || [ ! -s "$AR_ARGV" ] || grep -Fxq -- '--settings' "$AR_ARGV"; then
    dr_bad="$dr_bad [claude plan rc=$AR_RC]"
fi
dr_report "S30.1f: edit mode and claude get no --settings"

ar_run "$AR_REPO/src" "${AR_P[@]}" "${DR_GRANT[@]}" --deny-read "../.git/ai-workflow/reviews/demo/audit-r9.impact" \
    --deny-read "$AR_DIR/sub" "A"
dr_check "with grants" "$DR_ALLOW" "$(dr_deny "$DR_NONE")"
ar_run "$AR_REPO" "${AR_P[@]}" --deny-read "$DR_NONE" "A"
dr_check "without grants" '[]' "$(jq -cn --argjson d "$DR_COMMON" --arg p "read_file($DR_NONE)" '$d + [$p] | sort')"
dr_report "S30.2a: --deny-read is repeatable and withholds missing files, with and without grants"

ar_bad=""
dr_sha="$(sha256sum "$SPECS_DIR/demo/handoff.md")"
ln -s "$AR_REPO/src" "$AR_DIR/outdir"
dr_reject() {
    local label="$1" cwd="$2"; shift 2
    ar_reject "$label" "$cwd" "$@"
    [[ "$AR_ERR" == *"USAGE_ERROR: --deny-read"* ]] || ar_bad="$ar_bad [$label err='$AR_ERR']"
}
DR_SIDE=(--spec demo --task T9 --worktree rejected)
dr_reject "root itself" "$AR_REPO" "${AR_P[@]}" "${DR_SIDE[@]}" --deny-read "$AR_GIT/ai-workflow" "A"
dr_reject "outside" "$AR_REPO" "${AR_P[@]}" "${DR_SIDE[@]}" --deny-read "$AR_GIT/HEAD" "A"
dr_reject "symlinked parent" "$AR_REPO" "${AR_P[@]}" "${DR_SIDE[@]}" --deny-read "$AR_DIR/outdir/none" "A"
dr_reject "metacharacter" "$AR_REPO" "${AR_P[@]}" "${DR_SIDE[@]}" --deny-read "$AR_DIR/x*.impact" "A"
dr_reject "control character" "$AR_REPO" "${AR_P[@]}" "${DR_SIDE[@]}" --deny-read "$AR_DIR/"$'x\ny' "A"
dr_reject "granted file" "$AR_REPO" "${AR_P[@]}" "${DR_SIDE[@]}" "${DR_GRANT[@]}" --deny-read "$AR_DIR/a.patch" "A"
dr_reject "ancestor of a granted file" "$AR_REPO" "${AR_P[@]}" "${DR_SIDE[@]}" "${DR_GRANT[@]}" --deny-read "$AR_DIR" "A"
dr_reject "not a repo" "$TMP_BASE" "${AR_P[@]}" --deny-read "$DR_NONE" "A"
dr_reject "claude" "$AR_REPO" claude --prompt-id reviewer/adversarial-diff-review "${DR_SIDE[@]}" --deny-read "$DR_NONE" "A"
dr_reject "edit mode" "$AR_REPO" gemini --prompt-id builder/tdd-slice "${DR_SIDE[@]}" --deny-read "$DR_NONE" "A"
if [ -z "$ar_bad" ] && [ "$dr_sha" = "$(sha256sum "$SPECS_DIR/demo/handoff.md")" ] \
    && [ ! -e "$TMP_BASE/ar_repo-worktrees/rejected" ] \
    && ! git -C "$AR_REPO" show-ref --verify --quiet refs/heads/wt/rejected \
    && "$DELEGATE" --help | grep -Fq -- "--deny-read <path>"; then
    pass "S30.2b: --deny-read rejects invalid paths and uses with exit 2, without a worktree or handoff change; --help documents it"
else
    fail "S30.2b: --deny-read accepted, misreported, undocumented or left side effects:$ar_bad"
fi

# --- S21.2d: delegated CLIs are marked so Stop gates do not recurse ---
cat > "$MOCK_BIN/mock-env" << 'EOF'
#!/usr/bin/env bash
printf '{"session_id":"e","conversation_id":"e","result":"flag=%s","response":"flag=%s"}\n' "${AI_WORKFLOW_DELEGATED:-}" "${AI_WORKFLOW_DELEGATED:-}"
EOF
chmod +x "$MOCK_BIN/mock-env"
env_c="$(AI_DELEGATE_CLAUDE_BIN="$MOCK_BIN/mock-env" "$DELEGATE" claude --prompt-id architect/spec-challenge "A" 2>/dev/null || true)"
env_g="$(AI_DELEGATE_AGY_BIN="$MOCK_BIN/mock-env" "$DELEGATE" gemini --prompt-id architect/spec-challenge "A" 2>/dev/null || true)"
if [ "$env_c" = "flag=1" ] && [ "$env_g" = "flag=1" ]; then
    pass "S21.2d: claude and gemini receive AI_WORKFLOW_DELEGATED=1"
else
    fail "S21.2d: delegated marker missing (claude='$env_c' gemini='$env_g')"
fi

# --- S22.1b: claude plan mode has a strict read-only tool list and fails closed ---
cat > "$MOCK_BIN/mock-claude-args" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$MOCK_ARGV_OUT"
printf '{"session_id":"c22","is_error":false,"permission_denials":[],"result":"Reviewed"}\n'
EOF
chmod +x "$MOCK_BIN/mock-claude-args"
C22_ARGV="$TMP_BASE/c22.argv"
c22_args() { MOCK_ARGV_OUT="$C22_ARGV" AI_DELEGATE_CLAUDE_BIN="$MOCK_BIN/mock-claude-args" "$DELEGATE" claude --prompt-id "$1" "The prompt" 2>/dev/null; }
c22_ok=1
[ "$(c22_args reviewer/adversarial-diff-review)" = "Reviewed" ] || c22_ok=0
[ "$(tail -n 5 "$C22_ARGV" | paste -sd'|')" = "--tools|Read,Grep,Glob|--strict-mcp-config|--|The prompt" ] || c22_ok=0
grep -A1 -Fx -- --permission-mode "$C22_ARGV" | grep -Fxq plan || c22_ok=0
if [ "$c22_ok" -eq 1 ]; then
    pass "S22.1b: claude plan mode passes only Read,Grep,Glob, no MCP servers, and -- before the prompt"
else
    fail "S22.1b: claude plan arguments are wrong ($(paste -sd'|' "$C22_ARGV"))"
fi
c22_args builder/tdd-slice >/dev/null || true
if grep -Fxq acceptEdits "$C22_ARGV" && ! grep -Eq -- '^(--tools|--strict-mcp-config|--)$' "$C22_ARGV"; then
    pass "S22.1b: claude edit mode arguments are unchanged"
else
    fail "S22.1b: claude edit arguments changed ($(paste -sd'|' "$C22_ARGV"))"
fi

c22_bad=""
c22_mock() { # c22_mock <prompt-id> <cli exit code> <stdout> ; sets C22_RC, C22_OUT and C22_ERR
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" %q\nexit %s\n' "$3" "$2" > "$MOCK_BIN/mock-claude-c22"
    chmod +x "$MOCK_BIN/mock-claude-c22"
    C22_RC=0
    C22_OUT="$(AI_DELEGATE_CLAUDE_BIN="$MOCK_BIN/mock-claude-c22" "$DELEGATE" claude --prompt-id "$1" "Audit" 2>"$TMP_BASE/c22.err")" || C22_RC=$?
    C22_ERR="$(cat "$TMP_BASE/c22.err")"
}
c22_reject() { # c22_reject <status> <stdout> ; the CLI's own exit code never replaces 7
    local cli_rc
    for cli_rc in 0 1; do
        c22_mock reviewer/adversarial-diff-review "$cli_rc" "$2"
        if [ "$C22_RC" -ne 7 ] || [ -n "$C22_OUT" ] || [[ "$C22_ERR" != *"DELEGATE_STATUS_ERROR: status=$1 "* ]]; then
            c22_bad="$c22_bad [$1 cli=$cli_rc rc=$C22_RC out='$C22_OUT' err='$C22_ERR']"
        fi
    done
}
c22_reject INVALID_JSON 'Credit balance is too low'
c22_reject INVALID_JSON ''
c22_reject INVALID_JSON '["REVIEW_VERDICT: PASS"]'
c22_reject INVALID_JSON '{"result":"one"}{"result":"two"}'
c22_reject CLAUDE_ERROR '{"session_id":"e","is_error":true,"result":"API Error: 500"}'
c22_reject READ_DENIED '{"session_id":"e","is_error":false,"result":"REVIEW_VERDICT: PASS","permission_denials":[{"tool_name":"Grep"},{"tool_name":"Read"}]}'
c22_reject EMPTY_RESPONSE '{"session_id":"e","is_error":false}'
c22_reject EMPTY_RESPONSE '{"session_id":"e","result":""}'
c22_reject EMPTY_RESPONSE '{"session_id":"e","result":" \n\t "}'
if [ -z "$c22_bad" ]; then
    pass "S22.1b: invalid, failed, read-denied and empty claude reviews exit 7 with empty stdout"
else
    fail "S22.1b: a claude review did not fail closed:$c22_bad"
fi
c22_bad=""
c22_mock reviewer/adversarial-diff-review 0 '{"session_id":"e","result":"Fine","permission_denials":[{"tool_name":"Grep"}]}'
[ "$C22_RC:$C22_OUT" = "0:Fine" ] || c22_bad="$c22_bad [other denial rc=$C22_RC out='$C22_OUT']"
c22_mock builder/tdd-slice 0 '{"session_id":"e","is_error":true,"result":"","permission_denials":[{"tool_name":"Read"}]}'
[ "$C22_RC" -eq 0 ] || c22_bad="$c22_bad [edit rc=$C22_RC]"
c22_mock builder/tdd-slice 1 'not json'
[ "$C22_RC" -eq 1 ] || c22_bad="$c22_bad [edit failure rc=$C22_RC]"
if [ -z "$c22_bad" ]; then
    pass "S22.1b: other denials and edit delegations keep their behavior"
else
    fail "S22.1b: an unrelated claude result changed:$c22_bad"
fi

# --- S31.2: a used-up quota exits 6; every other failure keeps its exit code ---
q31_bad=""
q31_run() { # q31_run <agent> <prompt-id> <cli exit code> <stdout> ; sets Q31_RC and Q31_OUT, stderr in q31.err
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" %q\nexit %s\n' "$4" "$3" > "$MOCK_BIN/mock-q31"
    chmod +x "$MOCK_BIN/mock-q31"
    Q31_RC=0
    Q31_OUT="$(AI_DELEGATE_CLAUDE_BIN="$MOCK_BIN/mock-q31" AI_DELEGATE_AGY_BIN="$MOCK_BIN/mock-q31" \
        "$DELEGATE" "$1" --prompt-id "$2" "P" 2>"$TMP_BASE/q31.err")" || Q31_RC=$?
}
q31_quota() { # q31_quota <agent> <reported error> <stdout> ; plan and edit mode, whatever the CLI's exit code is
    local pid cli_rc
    for pid in architect/spec-challenge builder/tdd-slice; do
        for cli_rc in 0 3; do
            q31_run "$1" "$pid" "$cli_rc" "$3"
            if [ "$Q31_RC" -ne 6 ] || [ -n "$Q31_OUT" ] || grep -Fq DELEGATE_STATUS_ERROR "$TMP_BASE/q31.err" \
                || [ "$(grep "^DELEGATE_QUOTA_EXHAUSTED:" "$TMP_BASE/q31.err")" != "DELEGATE_QUOTA_EXHAUSTED: agent=$1 error=$2" ]; then
                q31_bad="$q31_bad [$1 $pid cli=$cli_rc rc=$Q31_RC out='$Q31_OUT' err='$(cat "$TMP_BASE/q31.err")']"
            fi
        done
    done
}
q31_same() { # q31_same <agent> <prompt-id> <cli exit code> <want exit code> <want stdout> <stdout>
    q31_run "$1" "$2" "$3" "$6"
    if [ "$Q31_RC" -ne "$4" ] || [ "$Q31_OUT" != "$5" ] || grep -Fq DELEGATE_QUOTA_EXHAUSTED "$TMP_BASE/q31.err"; then
        q31_bad="$q31_bad [$1 $2 cli=$3 rc=$Q31_RC out='$Q31_OUT' err='$(cat "$TMP_BASE/q31.err")']"
    fi
}
q31_report() { if [ -z "$q31_bad" ]; then pass "$1"; else fail "$1:$q31_bad"; fi; q31_bad=""; }
Q31_AGY='Individual quota reached. Please upgrade your subscription to increase your limits. Resets in 2h4m41s.'
Q31_CLAUDE="You've hit your 5-hour limit · resets 2:30am"
q31_quota gemini "$Q31_AGY" "{\"conversation_id\":\"q\",\"status\":\"ERROR\",\"response\":\"\",\"error\":\"$Q31_AGY\"}"
q31_quota gemini "model resource_exhausted now" '{"conversation_id":"q","status":"ERROR","response":"partial","error":"model\nresource_exhausted\r\n now"}'
q31_quota gemini '{"code":429,"status":"RESOURCE_EXHAUSTED"}' '{"conversation_id":"q","status":"FAILED","error":{"code":429,"status":"RESOURCE_EXHAUSTED"}}'
q31_report "S31.2a: a used-up agy quota exits 6 with one line and empty stdout in plan and edit mode"

q31_quota claude "$Q31_CLAUDE" "{\"session_id\":\"q\",\"is_error\":true,\"api_error_status\":429,\"result\":\"$Q31_CLAUDE\"}"
q31_quota claude "$Q31_CLAUDE" "{\"session_id\":\"q\",\"is_error\":true,\"api_error_status\":null,\"result\":\"$Q31_CLAUDE\"}"
q31_quota claude "YOU HIT YOUR WEEKLY LIMIT" '{"session_id":"q","is_error":true,"result":"YOU HIT YOUR WEEKLY LIMIT"}'
q31_quota claude "Too many requests" '{"session_id":"q","is_error":true,"api_error_status":429,"result":"Too many requests"}'
q31_quota claude "status 429" '{"session_id":"q","is_error":true,"api_error_status":429,"result":" \n"}'
q31_quota claude "status 429" '{"session_id":"q","is_error":true,"api_error_status":429}'
q31_report "S31.2b: a used-up claude limit exits 6 by status or by text"

Q31_TALK="RESOURCE_EXHAUSTED: quota reached, you hit your limit"
for q31_pid in architect/spec-challenge builder/tdd-slice; do
    q31_same gemini "$q31_pid" 0 0 "$Q31_TALK" "{\"conversation_id\":\"q\",\"status\":\"SUCCESS\",\"response\":\"$Q31_TALK\"}"
    q31_same claude "$q31_pid" 0 0 "$Q31_TALK" "{\"session_id\":\"q\",\"is_error\":false,\"api_error_status\":null,\"result\":\"$Q31_TALK\"}"
done
q31_same gemini architect/spec-challenge 0 7 "" '{"conversation_id":"q","status":"SUCCESS","response":"","error":"quota reached"}'
q31_same gemini architect/spec-challenge 3 3 "$Q31_TALK" "{\"conversation_id\":\"q\",\"status\":\"ERROR\",\"response\":\"$Q31_TALK\",\"error\":\"boom\"}"
q31_same claude architect/spec-challenge 1 7 "" '{"session_id":"q","is_error":true,"api_error_status":500,"result":"API Error: 500"}'
q31_same claude architect/spec-challenge 1 7 "" '{"session_id":"q","is_error":true,"result":"You hit your\nother limit"}'
q31_same claude architect/spec-challenge 1 7 "" "You've hit your 5-hour limit"
q31_same claude architect/spec-challenge 0 7 "" '{"session_id":"q","is_error":false,"result":""}'
q31_report "S31.2c: answers about quotas, a 500 error, raw text and empty responses keep their result"
if "$DELEGATE" --help | grep -Eq '^  6  .*DELEGATE_QUOTA_EXHAUSTED'; then
    pass "S31.2: --help documents exit code 6"
else
    fail "S31.2: --help does not document exit code 6"
fi

# --- S23.2a/b/c: Policy-driven model/effort resolution & retired-model fail-fast ---
s23_run() { # s23_run <args...> ; sets S23_RC, S23_OUT, S23_ERR
    S23_RC=0
    S23_OUT="$("$DELEGATE" "$@" 2>"$TMP_BASE/s23.err")" || S23_RC=$?
    S23_ERR="$(cat "$TMP_BASE/s23.err")"
}

# S23.2a: Tier 1/2/3 automatic routing across gemini & claude (builder & verifier)
s23_bad=""
s23_expect_route() { # agent prompt_id tier want_model want_effort
    local ag="$1" pid="$2" tr="$3" wm="$4" we="$5"
    s23_run "$ag" --prompt-id "$pid" --tier "$tr" --dry-run "Probe"
    if [ "$S23_RC" -ne 0 ] || [[ "$S23_OUT" != *"--model $wm"* ]]; then
        s23_bad="$s23_bad [$ag/$pid/T$tr rc=$S23_RC out='$S23_OUT']"
        return
    fi
    if [ -n "$we" ]; then
        [[ "$S23_OUT" == *"--effort $we"* ]] || s23_bad="$s23_bad [$ag/$pid/T$tr missing --effort $we]"
    else
        [[ "$S23_OUT" != *"--effort "* ]] || s23_bad="$s23_bad [$ag/$pid/T$tr unexpected --effort]"
    fi
}
s23_expect_route gemini builder/hotfix-tier1 1 gemini-helium-low ""
s23_expect_route gemini reviewer/adversarial-diff-review 1 gemini-helium-medium ""
s23_expect_route gemini builder/tdd-slice 2 gemini-4-neon-medium ""
s23_expect_route gemini architect/spec-challenge 1 gemini-helium-medium ""
s23_expect_route gemini architect/spec-challenge 2 gemini-4-neon-high ""
s23_expect_route gemini architect/spec-challenge 3 gemini-4-neon-high ""
s23_expect_route gemini reviewer/adversarial-diff-review 2 gemini-4-carbon-medium ""
s23_expect_route gemini builder/tdd-slice 3 gemini-4-neon-high ""
s23_expect_route gemini reviewer/adversarial-diff-review 3 gemini-4-carbon-high ""
s23_expect_route claude builder/hotfix-tier1 1 haiku low
s23_expect_route claude reviewer/adversarial-diff-review 1 haiku medium
s23_expect_route claude builder/tdd-slice 2 sonnet medium
s23_expect_route claude architect/spec-challenge 1 haiku medium
s23_expect_route claude architect/spec-challenge 2 sonnet high
s23_expect_route claude architect/spec-challenge 3 sonnet high
s23_expect_route claude reviewer/adversarial-diff-review 2 opus medium
s23_expect_route claude builder/tdd-slice 3 opus medium
s23_expect_route claude reviewer/adversarial-diff-review 3 opus high
if [ -z "$s23_bad" ]; then
    pass "S23.2a/S31.1a/S31.1b: --tier 1/2/3 resolves deterministic models & effort for gemini and claude (builder & verifier)"
else
    fail "S23.2a: tier routing mismatch:$s23_bad"
fi

# S23.2a: Explicit --effort mapping on Gemini & override on Claude; explicit --model override; omitted --tier
s23_eff_bad=""
s23_run gemini --prompt-id reviewer/adversarial-diff-review --tier 3 --effort low --dry-run "Probe"
{ [ "$S23_RC" -eq 0 ] && [[ "$S23_OUT" == *"--model gemini-4-carbon-low"* ]] && [[ "$S23_OUT" != *"--effort "* ]]; } \
    || s23_eff_bad="$s23_eff_bad [gem-low rc=$S23_RC out='$S23_OUT']"
s23_run gemini --prompt-id reviewer/adversarial-diff-review --tier 3 --effort xhigh --dry-run "Probe"
{ [ "$S23_RC" -eq 2 ] && [[ "$S23_ERR" == *"DELEGATE_ERROR: unsupported effort 'xhigh' for policy Gemini model 'gemini-4-carbon-high'"* ]]; } \
    || s23_eff_bad="$s23_eff_bad [gem-xhigh rc=$S23_RC err='$S23_ERR']"
s23_run gemini --prompt-id reviewer/adversarial-diff-review --tier 3 --effort max --dry-run "Probe"
{ [ "$S23_RC" -eq 2 ] && [[ "$S23_ERR" == *"DELEGATE_ERROR: unsupported effort 'max' for policy Gemini model 'gemini-4-carbon-high'"* ]]; } \
    || s23_eff_bad="$s23_eff_bad [gem-max rc=$S23_RC err='$S23_ERR']"
s23_run claude --prompt-id reviewer/adversarial-diff-review --tier 3 --effort medium --dry-run "Probe"
{ [ "$S23_RC" -eq 0 ] && [[ "$S23_OUT" == *"--model opus --effort medium"* ]]; } \
    || s23_eff_bad="$s23_eff_bad [claude-eff rc=$S23_RC out='$S23_OUT']"
s23_run claude --prompt-id reviewer/adversarial-diff-review --tier 3 --model sonnet --dry-run "Probe"
{ [ "$S23_RC" -eq 0 ] && [[ "$S23_OUT" == *"--model sonnet"* ]] && [[ "$S23_OUT" != *"--effort "* ]]; } \
    || s23_eff_bad="$s23_eff_bad [model-override rc=$S23_RC out='$S23_OUT']"
s23_run claude --prompt-id builder/tdd-slice --effort high --dry-run "Probe"
{ [ "$S23_RC" -eq 0 ] && [[ "$S23_OUT" != *"--model "* ]] && [[ "$S23_OUT" == *"--effort high"* ]]; } \
    || s23_eff_bad="$s23_eff_bad [no-tier rc=$S23_RC out='$S23_OUT']"
if [ -z "$s23_eff_bad" ]; then
    pass "S23.2a/b: Gemini effort-suffix mapping & unsupported effort exit 2, Claude effort/model overrides, and omitted --tier preserve --effort"
else
    fail "S23.2a/b: effort/override checks failed:$s23_eff_bad"
fi

# S23.2a (Round 2 #1): Unmapped role warns and preserves caller --effort verbatim
UNMAP_PROMPTS="$TMP_BASE/unmapped-prompts"
mkdir -p "$UNMAP_PROMPTS/foo"
cat > "$UNMAP_PROMPTS/foo/sample.md" << 'EOF'
---
id: foo/sample
current: v1
pinned: null
versions:
  - version: v1
    source: manual
    status: accepted
---
## v1
Sample unmapped role prompt.
EOF
S23_RC=0
S23_OUT="$(AI_WORKFLOW_PROMPTS_DIR="$UNMAP_PROMPTS" "$DELEGATE" claude --prompt-id foo/sample --tier 2 --effort high --dry-run "Probe" 2>"$TMP_BASE/s23.err")" || S23_RC=$?
S23_ERR="$(cat "$TMP_BASE/s23.err")"
if [ "$S23_RC" -eq 0 ] && [[ "$S23_ERR" == *"WARN: MODEL_ROUTING_UNMAPPED_ROLE: role 'foo'"* ]] \
    && [[ "$S23_OUT" != *"--model "* ]] && [[ "$S23_OUT" == *"--effort high"* ]]; then
    pass "S23.2a: unmapped role emits WARN: MODEL_ROUTING_UNMAPPED_ROLE, omits --model, and preserves --effort"
else
    fail "S23.2a: unmapped role failed (rc=$S23_RC out='$S23_OUT' err='$S23_ERR')"
fi

# S23.2b: Retired explicit models exit 2 before worktree creation or handoff.md mutation; --help documents exit 2 & --tier
handoff_sha_s23="$(sha256sum "$SPECS_DIR/demo/handoff.md" | awk '{print $1}')"
s23_ret_bad=""
for bad_model in "gemini-4-argon-high" "GEMINI-4-ARGON-HIGH" "3.8 Flash"; do
    rc=0
    err="$(cd "$WT_REPO" && "$DELEGATE" gemini --prompt-id reviewer/adversarial-diff-review \
        --spec demo --task T23R --worktree wt-nope --model "$bad_model" --record-only --mock-session-id s23 "Audit" 2>&1)" || rc=$?
    if [ "$rc" -ne 2 ] || [[ "$err" != *"DELEGATE_ERROR: retired model '$bad_model'"* ]] \
        || [ -e "$TMP_BASE/myrepo-worktrees/wt-nope" ]; then
        s23_ret_bad="$s23_ret_bad [$bad_model rc=$rc err='$err']"
    fi
done
handoff_sha_s23_after="$(sha256sum "$SPECS_DIR/demo/handoff.md" | awk '{print $1}')"
help_out="$("$DELEGATE" --help 2>&1 || true)"
if [ -z "$s23_ret_bad" ] && [ "$handoff_sha_s23" = "$handoff_sha_s23_after" ] \
    && printf '%s' "$help_out" | grep -Fq "model routing" \
    && printf '%s' "$help_out" | grep -Fq "retired-model"; then
    pass "S23.2b: retired models exit 2 before worktree/handoff side effects and --help documents --tier routing & exit 2"
else
    fail "S23.2b: retired-model guard or --help failed (sha_eq=$(test "$handoff_sha_s23" = "$handoff_sha_s23_after" && echo y || echo n) bad='$s23_ret_bad')"
fi

# S23.2c: Missing/malformed policy fails open (preserving --effort), hardcoded retired floor still exits 2, retired route exits 2, AI_WORKFLOW_POLICIES_DIR ignored
FAKE_ROOT="$TMP_BASE/fake-root"
mkdir -p "$FAKE_ROOT/policies"
ln -s "$REPO_ROOT/bin" "$FAKE_ROOT/bin"
ln -s "$REPO_ROOT/policies/role-permissions.json" "$FAKE_ROOT/policies/role-permissions.json"

s23_c_bad=""
for mode in missing badjson badver badmodel badprompt; do
    rm -f "$FAKE_ROOT/policies/model-routing.json"
    case "$mode" in
        badjson) printf '{not json\n' > "$FAKE_ROOT/policies/model-routing.json" ;;
        badver)  jq '.schema_version = 2' "$REPO_ROOT/policies/model-routing.json" > "$FAKE_ROOT/policies/model-routing.json" ;;
        badmodel) jq '.routes["2"].builder.claude.model = 123' "$REPO_ROOT/policies/model-routing.json" > "$FAKE_ROOT/policies/model-routing.json" ;;
        badprompt) jq '.prompt_routes = {"builder/tdd-slice": {"2": {"claude": {"model": 123}}}}' "$REPO_ROOT/policies/model-routing.json" > "$FAKE_ROOT/policies/model-routing.json" ;;
    esac
    rc=0
    out="$(AI_WORKFLOW_ROOT="$FAKE_ROOT" "$DELEGATE" claude --prompt-id builder/tdd-slice --tier 2 --effort high --dry-run "Probe" 2>"$TMP_BASE/s23.err")" || rc=$?
    err="$(cat "$TMP_BASE/s23.err")"
    { [ "$rc" -eq 0 ] && [[ "$err" == *"WARN:"* ]] && [[ "$out" != *"--model "* ]] && [[ "$out" == *"--effort high"* ]]; } \
        || s23_c_bad="$s23_c_bad [$mode-open rc=$rc out='$out' err='$err']"
    rc=0
    err="$(AI_WORKFLOW_ROOT="$FAKE_ROOT" "$DELEGATE" gemini --prompt-id reviewer/adversarial-diff-review --model gemini-4-argon-high --dry-run "Probe" 2>&1)" || rc=$?
    { [ "$rc" -eq 2 ] && [[ "$err" == *"DELEGATE_ERROR: retired model 'gemini-4-argon-high'"* ]]; } \
        || s23_c_bad="$s23_c_bad [$mode-floor rc=$rc err='$err']"
done

jq '.routes["2"].builder.gemini.model = "gemini-4-argon-medium"' "$REPO_ROOT/policies/model-routing.json" > "$FAKE_ROOT/policies/model-routing.json"
rc=0
err="$(AI_WORKFLOW_ROOT="$FAKE_ROOT" "$DELEGATE" gemini --prompt-id builder/tdd-slice --tier 2 --dry-run "Probe" 2>&1)" || rc=$?
{ [ "$rc" -eq 2 ] && [[ "$err" == *"DELEGATE_ERROR: retired model 'gemini-4-argon-medium'"* ]]; } \
    || s23_c_bad="$s23_c_bad [retired-route rc=$rc err='$err']"

# S31.1b: overrides beat prompt_routes, and a tier or agent that an entry leaves out uses routes
s31_bad=""
s31_route() { # s31_route <label> <expected flags> <agent> <args...>
    local label="$1" want="$2" out rc=0; shift 2
    out="$(AI_WORKFLOW_ROOT="$FAKE_ROOT" "$DELEGATE" "$@" --prompt-id architect/spec-challenge --dry-run "Probe" 2>&1)" || rc=$?
    { [ "$rc" -eq 0 ] && [[ "$out" == *"$want"* ]]; } || s31_bad="$s31_bad [$label rc=$rc out='$out']"
}
cp "$REPO_ROOT/policies/model-routing.json" "$FAKE_ROOT/policies/model-routing.json"
s31_route model-override "--model opus" claude --tier 3 --model opus
s31_route claude-effort "--model sonnet --effort low" claude --tier 3 --effort low
s31_route gemini-effort "--model gemini-4-neon-low" gemini --tier 3 --effort low
jq '.prompt_routes = {"architect/spec-challenge": {"3": {"claude": {"model": "sonnet", "effort": "high"}}}}' \
    "$REPO_ROOT/policies/model-routing.json" > "$FAKE_ROOT/policies/model-routing.json"
s31_route partial-hit "--model sonnet --effort high" claude --tier 3
s31_route partial-agent "--model gemini-4-carbon-high" gemini --tier 3
s31_route partial-tier "--model opus --effort medium" claude --tier 2
jq 'del(.prompt_routes)' "$REPO_ROOT/policies/model-routing.json" > "$FAKE_ROOT/policies/model-routing.json"
s31_route absent "--model opus --effort high" claude --tier 3
if [ -z "$s31_bad" ]; then
    pass "S31.1b: explicit flags override prompt_routes, and missing tiers or agents use routes"
else
    fail "S31.1b: prompt_routes override or fallback failed:$s31_bad"
fi

TAMPER_POL="$TMP_BASE/tamper-policies"
mkdir -p "$TAMPER_POL"
jq '.routes["3"].verifier.gemini.model = "gemini-4-hydrogen-low"' "$REPO_ROOT/policies/model-routing.json" > "$TAMPER_POL/model-routing.json"
rc=0
out="$(AI_WORKFLOW_POLICIES_DIR="$TAMPER_POL" "$DELEGATE" gemini --prompt-id reviewer/adversarial-diff-review --tier 3 --dry-run "Probe" 2>&1)" || rc=$?
{ [ "$rc" -eq 0 ] && [[ "$out" == *"--model gemini-4-carbon-high"* ]]; } \
    || s23_c_bad="$s23_c_bad [policies-dir-override rc=$rc out='$out']"

if [ -z "$s23_c_bad" ]; then
    pass "S23.2c: missing/malformed policy fails open preserving --effort, hardcoded floor & retired route exit 2, AI_WORKFLOW_POLICIES_DIR ignored"
else
    fail "S23.2c: policy resilience checks failed:$s23_c_bad"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
