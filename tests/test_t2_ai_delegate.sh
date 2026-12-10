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
rec_out="$("$DELEGATE" agy --prompt-id reviewer/adversarial-diff-review --spec demo --task T1 --model gemini-4-argon-high --effort high --record-only --mock-session-id conv-999 "Review T1" 2>&1 || true)"
if printf '%s' "$rec_out" | grep -Fq -- "--mode plan" \
    && printf '%s' "$rec_out" | grep -Fq -- "--output-format json" \
    && ! printf '%s' "$rec_out" | grep -Fq -- "-p --output-format" \
    && ! printf '%s' "$rec_out" | grep -Eq -- "--dangerously-skip-permissions|--yolo" \
    && grep -Fq "| T1 | gemini | gemini-4-argon-high | conv-999 | - |" "$SPECS_DIR/demo/handoff.md" \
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

real_g_out="$(AI_DELEGATE_AGY_BIN="$MOCK_BIN/mock-agy" "$DELEGATE" gemini --prompt-id reviewer/security-audit --spec demo --task T2 --model gemini-4-argon-high "Audit T2" 2>&1 || true)"
if printf '%s' "$real_g_out" | grep -Fq "Clean" \
    && grep -Fq "| T2 | gemini | gemini-4-argon-high | real-agy-84 | - |" "$SPECS_DIR/demo/handoff.md"; then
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

res_g="$("$DELEGATE" gemini --prompt-id reviewer/adversarial-diff-review --spec demo --task T1 --model gemini-4-argon-high --dry-run "Continue" 2>&1 || true)"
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

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
