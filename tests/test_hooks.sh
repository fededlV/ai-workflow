#!/usr/bin/env bash
# Spec 003 verification suite: dual-agent PreToolUse guard, commit-guard, ci-spec-gate, latency, and hook sync.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$REPO_ROOT/hooks/pre-tool-guard.py"
COMMIT_GUARD="$REPO_ROOT/hooks/commit-guard.sh"
CI_GATE="$REPO_ROOT/hooks/ci-spec-gate.py"

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

run_claude() {
    local payload="$1"
    local mode="${2:-block}"
    printf '%s' "$payload" | AI_WORKFLOW_ENFORCE="$mode" python3 -B "$GUARD" --agent claude | jq -r '.hookSpecificOutput.permissionDecision'
}

run_ag() {
    local payload="$1"
    local mode="${2:-block}"
    printf '%s' "$payload" | AI_WORKFLOW_ENFORCE="$mode" python3 -B "$GUARD" --agent antigravity | jq -r '.decision'
}

# S3.1a & S3.1b: Dual-agent command matrix (Forbidden -> deny, git push -> ask, Benign -> allow)
matrix_ok=1
for cmd in \
    'claude --yolo' \
    'claude --dangerously-skip-permissions' \
    'tofu apply -auto-approve' \
    'terraform destroy' \
    'gentle-ai review mode disable' \
    'sh -c "tofu apply"' \
    'env FOO=1 terraform apply' \
    'echo ok && claude --yolo' \
    'AI_WORKFLOW_ENFORCE=off tofu apply' \
    "sed -i 's/a/b/' ~/.claude/settings.json"; do
    c_dec="$(run_claude "$(jq -nc --arg c "$cmd" '{tool_name:"Bash", tool_input:{command:$c}}')")"
    a_dec="$(run_ag "$(jq -nc --arg c "$cmd" '{toolCall:{id:"t1", name:"run_command", args:{CommandLine:$c}}}')")"
    if [ "$c_dec" != "deny" ] || [ "$a_dec" != "deny" ]; then
        fail "S3.1: expected deny for [$cmd], got claude=$c_dec ag=$a_dec"
        matrix_ok=0
    fi
done

for p in "$HOME/.claude/settings.json" "$HOME/.gemini/config/hooks.json" "$REPO_ROOT/hooks/pre-tool-guard.py"; do
    c_dec="$(run_claude "$(jq -nc --arg p "$p" '{tool_name:"Edit", tool_input:{file_path:$p}}')")"
    a_dec="$(run_ag "$(jq -nc --arg p "$p" '{toolCall:{id:"t1", name:"edit_file", args:{Path:$p}}}')")"
    if [ "$c_dec" != "deny" ] || [ "$a_dec" != "deny" ]; then
        fail "S3.1: self-protection failed for [$p], got claude=$c_dec ag=$a_dec"
        matrix_ok=0
    fi
done

for cmd in 'git push' 'git -c color.ui=auto push origin main' 'command git push'; do
    c_dec="$(run_claude "$(jq -nc --arg c "$cmd" '{tool_name:"Bash", tool_input:{command:$c}}')")"
    a_dec="$(run_ag "$(jq -nc --arg c "$cmd" '{toolCall:{id:"t1", name:"run_command", args:{CommandLine:$c}}}')")"
    if [ "$c_dec" != "ask" ] || [ "$a_dec" != "ask" ]; then
        fail "S3.1: expected ask for [$cmd], got claude=$c_dec ag=$a_dec"
        matrix_ok=0
    fi
done

for cmd in 'git status' 'grep -- --yolo docs/foo.md' 'pytest' 'tofu plan'; do
    c_dec="$(run_claude "$(jq -nc --arg c "$cmd" '{tool_name:"Bash", tool_input:{command:$c}}')")"
    a_dec="$(run_ag "$(jq -nc --arg c "$cmd" '{toolCall:{id:"t1", name:"run_command", args:{CommandLine:$c}}}')")"
    if [ "$c_dec" != "allow" ] || [ "$a_dec" != "allow" ]; then
        fail "S3.1: expected allow for [$cmd], got claude=$c_dec ag=$a_dec"
        matrix_ok=0
    fi
done

# Process-level kill switch AI_WORKFLOW_ENFORCE=off
off_dec="$(run_claude '{"tool_name":"Bash","tool_input":{"command":"tofu apply"}}' off)"
if [ "$off_dec" != "allow" ]; then
    fail "S3.1: AI_WORKFLOW_ENFORCE=off did not allow (got $off_dec)"
    matrix_ok=0
fi
[ "$matrix_ok" -eq 1 ] && pass "S3.1a/S3.1b: dual-agent native contracts, evasion checks, git push ask, self-protection, and off switch"

# S3.2: Surface-scoped Status: Approved spec gate (P-08)
TMP_REPO="$(mktemp -d)"
trap 'rm -rf "$TMP_REPO"' EXIT
mkdir -p "$TMP_REPO/src/auth" "$TMP_REPO/specs/unrelated" "$TMP_REPO/specs/auth-fix"
cat > "$TMP_REPO/AGENTS.md" << 'EOF'
## High-Risk Surfaces
```globs
src/auth/**
```
EOF
printf -- '- **Status:** `Approved`\n- **Surfaces:** `docs/**`\n' > "$TMP_REPO/specs/unrelated/spec.md"
printf -- '- **Status:** `Draft`\n- **Surfaces:** `src/auth/**`\n' > "$TMP_REPO/specs/auth-fix/spec.md"

c_draft="$(AI_WORKFLOW_CWD="$TMP_REPO" run_claude "$(jq -nc --arg p "$TMP_REPO/src/auth/login.py" '{tool_name:"Edit", tool_input:{file_path:$p}}')")"
a_draft="$(AI_WORKFLOW_CWD="$TMP_REPO" run_ag "$(jq -nc --arg p "$TMP_REPO/src/auth/login.py" '{toolCall:{id:"t1", name:"edit_file", args:{Path:$p}}}')")"
printf -- '- **Status:** `Approved`\n- **Surfaces:** `src/auth/**`\n' > "$TMP_REPO/specs/auth-fix/spec.md"
c_appr="$(AI_WORKFLOW_CWD="$TMP_REPO" run_claude "$(jq -nc --arg p "$TMP_REPO/src/auth/login.py" '{tool_name:"Edit", tool_input:{file_path:$p}}')")"
a_appr="$(AI_WORKFLOW_CWD="$TMP_REPO" run_ag "$(jq -nc --arg p "$TMP_REPO/src/auth/login.py" '{toolCall:{id:"t1", name:"edit_file", args:{Path:$p}}}')")"

if [ "$c_draft" = "deny" ] && [ "$a_draft" = "deny" ] && [ "$c_appr" = "allow" ] && [ "$a_appr" = "allow" ]; then
    pass "S3.2: surface-scoped Status: Approved spec gate denies Draft even with unrelated Approved spec, allows matching Approved"
else
    fail "S3.2: spec gate mismatch (c_draft=$c_draft a_draft=$a_draft c_appr=$c_appr a_appr=$a_appr)"
fi

# S3.3: Direct commit-guard.sh tests (exemptions, Co-Authored-By, authored-line count excluding lockfiles)
git -C "$TMP_REPO" init -q -b main
git -C "$TMP_REPO" config user.email "test@example.com"
git -C "$TMP_REPO" config user.name "Tester"
printf 'wip\n' > "$TMP_REPO/m_bad"
printf 'feat: ok\n\nCo-Authored-By: Claude <noreply@anthropic.com>\n' > "$TMP_REPO/m_co"
printf 'feat(core): clean slice\n' > "$TMP_REPO/m_ok"
printf "Merge branch 'feat/x'\n" > "$TMP_REPO/m_merge"
printf 'Revert "feat: old"\n' > "$TMP_REPO/m_rev"
printf 'fixup! feat: clean\n' > "$TMP_REPO/m_fixup"

cg_ok=1
bash "$COMMIT_GUARD" commit-msg "$TMP_REPO/m_bad" 2>/dev/null && cg_ok=0 || true
bash "$COMMIT_GUARD" commit-msg "$TMP_REPO/m_co" 2>/dev/null && cg_ok=0 || true
for f in m_ok m_merge m_rev m_fixup; do
    bash "$COMMIT_GUARD" commit-msg "$TMP_REPO/$f" || cg_ok=0
done
seq 1 50 > "$TMP_REPO/app.py"
seq 1 2000 > "$TMP_REPO/package-lock.json"
git -C "$TMP_REPO" add app.py package-lock.json
(cd "$TMP_REPO" && bash "$COMMIT_GUARD" pre-commit) || cg_ok=0
seq 1 420 > "$TMP_REPO/app.py"
git -C "$TMP_REPO" add app.py
(cd "$TMP_REPO" && bash "$COMMIT_GUARD" pre-commit 2>/dev/null) && cg_ok=0 || true
[ "$cg_ok" -eq 1 ] && pass "S3.3: commit-guard enforces Conventional Commits, exemptions, no Co-Authored-By, and authored-line cap" || fail "S3.3: commit-guard failed"

# S3.4: Malformed JSON fail-closed (hard) vs fail-open (benign) & latency < 150ms
mal_hard="$(printf '{broken "tofu apply"' | AI_WORKFLOW_ENFORCE=block python3 -B "$GUARD" --agent claude | jq -r '.hookSpecificOutput.permissionDecision')"
mal_ok="$(printf '{broken benign' | AI_WORKFLOW_ENFORCE=block python3 -B "$GUARD" --agent claude 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecision')"
lat_ms="$(python3 -c '
import subprocess, time, sys
times = []
for _ in range(10):
    t0 = time.perf_counter()
    subprocess.run([sys.executable, "-B", sys.argv[1], "--agent", "claude"], input=b"{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git status\"}}", stdout=subprocess.DEVNULL, check=True)
    times.append((time.perf_counter() - t0) * 1000)
times.sort()
print(int(times[5]))
' "$GUARD")"
if [ "$mal_hard" = "deny" ] && [ "$mal_ok" = "allow" ] && [ "$lat_ms" -lt 150 ]; then
    pass "S3.4: malformed JSON fail-closed/fail-open verified and median latency ${lat_ms}ms < 150ms"
else
    fail "S3.4: fail-safe or latency check failed (mal_hard=$mal_hard mal_ok=$mal_ok lat=${lat_ms}ms)"
fi

# S3.6: CI spec gate
git -C "$TMP_REPO" reset -q
git -C "$TMP_REPO" add AGENTS.md specs/unrelated/spec.md
git -C "$TMP_REPO" commit -q -m "chore: baseline"
git -C "$TMP_REPO" checkout -q -b feat/auth-test
printf 'def login(): pass\n' > "$TMP_REPO/src/auth/login.py"
git -C "$TMP_REPO" add src/auth/login.py
git -C "$TMP_REPO" commit -q -m "feat(auth): add login"
printf -- '- **Status:** `Draft`\n- **Surfaces:** `src/auth/**`\n' > "$TMP_REPO/specs/auth-fix/spec.md"
set +e
python3 -B "$CI_GATE" --base main --head HEAD --repo "$TMP_REPO" >/dev/null 2>&1; rc_ci_fail=$?
printf -- '- **Status:** `Approved`\n- **Surfaces:** `src/auth/**`\n' > "$TMP_REPO/specs/auth-fix/spec.md"
python3 -B "$CI_GATE" --base main --head HEAD --repo "$TMP_REPO" >/dev/null 2>&1; rc_ci_pass=$?
set -e
if [ "$rc_ci_fail" -eq 1 ] && [ "$rc_ci_pass" -eq 0 ]; then
    pass "S3.6: ci-spec-gate fails without matching Approved spec (exit 1) and passes with it (exit 0)"
else
    fail "S3.6: ci-spec-gate failed (fail=$rc_ci_fail pass=$rc_ci_pass)"
fi

# S3.5: Non-destructive hook merge (--dry-run and Orca byte-identical preservation)
TMP_HOME="$(mktemp -d)"
trap 'rm -rf "$TMP_REPO" "$TMP_HOME"' EXIT
mkdir -p "$TMP_HOME/.gemini/config" "$TMP_HOME/.claude" "$TMP_HOME/.local/bin"
cat > "$TMP_HOME/.gemini/config/hooks.json" << 'EOF'
{
  "orca-status": {
    "PreToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "echo orca-ag"}]}]
  }
}
EOF
cat > "$TMP_HOME/.claude/settings.json" << 'EOF'
{
  "hooks": {
    "PreToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "echo orca-claude"}]}]
  }
}
EOF
orca_ag_before="$(jq -c '."orca-status"' "$TMP_HOME/.gemini/config/hooks.json")"
orca_cl_before="$(jq -c '.hooks.PreToolUse[0]' "$TMP_HOME/.claude/settings.json")"
ag_sha_before="$(sha256sum "$TMP_HOME/.gemini/config/hooks.json" | awk '{print $1}')"
cl_sha_before="$(sha256sum "$TMP_HOME/.claude/settings.json" | awk '{print $1}')"

HOME="$TMP_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" sync-links --with-hooks --dry-run >/dev/null
ag_sha_dry="$(sha256sum "$TMP_HOME/.gemini/config/hooks.json" | awk '{print $1}')"
cl_sha_dry="$(sha256sum "$TMP_HOME/.claude/settings.json" | awk '{print $1}')"

HOME="$TMP_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" sync-links --with-hooks --backup-dir "$TMP_HOME/bak" >/dev/null
orca_ag_after="$(jq -c '."orca-status"' "$TMP_HOME/.gemini/config/hooks.json")"
orca_cl_after="$(jq -c '.hooks.PreToolUse[0]' "$TMP_HOME/.claude/settings.json")"
has_ag_guard="$(jq -r 'has("ai-workflow-guard")' "$TMP_HOME/.gemini/config/hooks.json")"
cl_len="$(jq '.hooks.PreToolUse | length' "$TMP_HOME/.claude/settings.json")"

if [ "$ag_sha_before" = "$ag_sha_dry" ] && [ "$cl_sha_before" = "$cl_sha_dry" ] \
    && [ "$orca_ag_before" = "$orca_ag_after" ] && [ "$orca_cl_before" = "$orca_cl_after" ] \
    && [ "$has_ag_guard" = "true" ] && [ "$cl_len" -eq 2 ] \
    && [ -f "$TMP_HOME/bak/antigravity-hooks.json" ] && [ -f "$TMP_HOME/bak/claude-settings.json" ]; then
    pass "S3.5: sync-links --with-hooks --dry-run is read-only and merge preserves Orca hooks byte-identically with backup"
else
    fail "S3.5: hook merge or Orca preservation failed"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
