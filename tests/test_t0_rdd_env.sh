#!/usr/bin/env bash
# T0 verification suite: S0.1 (RDD mode + non-interactive PATH + GEMINI.md budget)
# and S0.2 (repo-tracked bin/ symlinks + backup verification + gentle-ai review status).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKUP_DIR="${T0_BACKUP_DIR:-/home/fede/.ai-setup-backup/t0-v2-bootstrap}"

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

# --- S0.1: Human-Owned RDD Mode, Clean Non-Interactive Shell & GEMINI.md Budget ---

if gentle-ai review mode status 2>&1 | grep -qi 'receipt-driven development: on'; then
    pass "S0.1.1: gentle-ai review mode status reports receipt-driven development: on"
else
    fail "S0.1.1: gentle-ai review mode status does not report receipt-driven development: on"
fi

if env -i HOME="$HOME" PATH="/usr/bin:/bin:$HOME/.local/bin" \
    bash -c 'command -v claude >/dev/null && command -v agy >/dev/null && claude --version >/dev/null && agy --help >/dev/null 2>&1'; then
    pass "S0.1.2: clean non-interactive shell resolves claude and agy"
else
    fail "S0.1.2: clean non-interactive shell failed to resolve claude/agy"
fi

if [ -f "$HOME/.gemini/GEMINI.md" ]; then
    gemini_bytes="$(wc -c < "$HOME/.gemini/GEMINI.md")"
    if [ "$gemini_bytes" -le 24000 ]; then
        pass "S0.1.3: ~/.gemini/GEMINI.md is <= 24000 bytes (${gemini_bytes} bytes)"
    else
        fail "S0.1.3: ~/.gemini/GEMINI.md exceeds 24000 bytes (${gemini_bytes} bytes)"
    fi
else
    fail "S0.1.3: ~/.gemini/GEMINI.md not found"
fi

# --- S0.2: Repo-Tracked Binaries Symlinks, Backup Verification & Gentle-AI Asset Sync ---

if [ -L "$HOME/.local/bin/ai-workflow" ] && [ "$(readlink -f "$HOME/.local/bin/ai-workflow")" = "$REPO_ROOT/bin/ai-workflow" ]; then
    pass "S0.2.1a: ~/.local/bin/ai-workflow is a symlink to $REPO_ROOT/bin/ai-workflow"
else
    fail "S0.2.1a: ~/.local/bin/ai-workflow is not symlinked to $REPO_ROOT/bin/ai-workflow"
fi

if [ -L "$HOME/.local/bin/project-bootstrap" ] && [ "$(readlink -f "$HOME/.local/bin/project-bootstrap")" = "$REPO_ROOT/bin/project-bootstrap" ]; then
    pass "S0.2.1b: ~/.local/bin/project-bootstrap is a symlink to $REPO_ROOT/bin/project-bootstrap"
else
    fail "S0.2.1b: ~/.local/bin/project-bootstrap is not symlinked to $REPO_ROOT/bin/project-bootstrap"
fi

if [ -x "$REPO_ROOT/scripts/restore-backup.sh" ] && bash "$REPO_ROOT/scripts/restore-backup.sh" --verify "$BACKUP_DIR" >/dev/null 2>&1; then
    pass "S0.2.2: scripts/restore-backup.sh --verify $BACKUP_DIR exits 0"
else
    fail "S0.2.2: scripts/restore-backup.sh --verify $BACKUP_DIR failed"
fi

TMP_REPO="$(mktemp -d)"
trap 'rm -rf "$TMP_REPO"' EXIT

(
    cd "$TMP_REPO"
    git init -q
    git config user.email "test@example.com"
    git config user.name "Test User"
    printf 'hello\n' > tracked.txt
    git add tracked.txt
    git commit -q -m "init"
    printf 'hello world\n' > tracked.txt
)

STATUS_RC=0
STATUS_OUT="$(gentle-ai review status --cwd "$TMP_REPO" --contract gentle-ai.review-integration/v2 --agent claude-code --next-transition 2>/dev/null)" || STATUS_RC=$?
ACTION="$(printf '%s' "$STATUS_OUT" | jq -r '.action // empty' 2>/dev/null || true)"
NEXT_KIND="$(printf '%s' "$STATUS_OUT" | jq -r '.next_transition.kind // empty' 2>/dev/null || true)"
REASON_CODE="$(printf '%s' "$STATUS_OUT" | jq -r '.next_transition.reason_code // empty' 2>/dev/null || true)"
EXEC_OP="$(printf '%s' "$STATUS_OUT" | jq -r '.next_transition.execute.operation // empty' 2>/dev/null || true)"
if [ "$STATUS_RC" -eq 0 ] && [ "$ACTION" = "start" ] && [ "$NEXT_KIND" = "execute" ] && [ "$REASON_CODE" = "fresh_target_ready" ] && [ "$EXEC_OP" = "review.start" ]; then
    pass "S0.2.3: gentle-ai review status --agent claude-code exits 0 and reports action=start, next_transition.kind=execute (fresh_target_ready / review.start)"
else
    fail "S0.2.3: unexpected review status: rc=${STATUS_RC} action='${ACTION}' kind='${NEXT_KIND}' reason='${REASON_CODE}' op='${EXEC_OP}'"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
