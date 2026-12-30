#!/usr/bin/env bash
# Spec 003, 021, 022 and 034 verification suite: dual-agent PreToolUse guard, commit-guard, ci-spec-gate, latency, and hook sync.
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
    'terraform -chdir=infra apply' \
    'gentle-ai review mode disable' \
    'sh -c "tofu apply"' \
    'env FOO=1 terraform apply' \
    'echo ok && claude --yolo' \
    'AI_WORKFLOW_ENFORCE=off tofu apply' \
    $'ls\ntofu apply' \
    '(tofu apply)' \
    '{ tofu apply; }' \
    'echo $(tofu apply)' \
    'echo ok |& tofu apply' \
    'sudo -u root tofu apply' \
    'timeout 10 tofu apply' \
    'xargs tofu apply' \
    'eval "tofu apply"' \
    'echo {} > ~/.claude/settings.json' \
    'echo {}>~/.claude/settings.json' \
    'cat x>~/.claude/settings.json' \
    'cd ~/.claude && sed -i s/a/b/ settings.json' \
    'cd ~/.config && cd ai-workflow && rm hooks/sync_hooks.py' \
    "sed --in-place 's/a/b/' ~/.claude/settings.json" \
    "awk 'BEGIN{system(\"tofu apply\")}'" \
    "awk -i inplace '{print}' hooks/sync_hooks.py" \
    "perl -i -pe '' ~/.claude/settings.json" \
    "python3 -c \"open('~/.claude/settings.json','w')\"" \
    "sed -i 's/a/b/' ~/.claude/settings.json" \
    'tofu taint aws_s3_bucket.x' \
    'tofu untaint aws_s3_bucket.x' \
    'tofu state rm aws_s3_bucket.x' \
    'tofu state mv a b' \
    'tofu state push s.tfstate' \
    'tofu state replace-provider a b' \
    'tofu -chdir=infra state rm aws_s3_bucket.x' \
    'tofu import aws_s3_bucket.x b' \
    'tofu workspace delete prod' \
    'tofu force-unlock 1234' \
    'terragrunt apply' \
    'terragrunt destroy' \
    'terragrunt run-all apply' \
    'terragrunt run-all destroy' \
    'terragrunt run --all apply' \
    'terragrunt run --all destroy' \
    'pulumi up' \
    'pulumi destroy' \
    'cdktf deploy' \
    'cdktf destroy' \
    'docker run --rm ghcr.io/opentofu/opentofu:latest apply' \
    'podman run hashicorp/terraform:1.9 destroy' \
    'docker run --entrypoint tofu alpine apply' \
    "echo 'tofu apply' | sh" \
    "printf 'terraform destroy' | bash"; do
    c_dec="$(run_claude "$(jq -nc --arg c "$cmd" '{tool_name:"Bash", tool_input:{command:$c}}')")"
    a_dec="$(run_ag "$(jq -nc --arg c "$cmd" '{toolCall:{id:"t1", name:"run_command", args:{CommandLine:$c}}}')")"
    if [ "$c_dec" != "deny" ] || [ "$a_dec" != "deny" ]; then
        fail "S3.1: expected deny for [$cmd], got claude=$c_dec ag=$a_dec"
        matrix_ok=0
    fi
done

# B1/B2 adversarial regression matrix: assert BOTH deny AND IAC_APPLY_FORBIDDEN reason
for cmd in \
    "echo 'tofu apply' > x.sh; chmod +x x.sh; ./x.sh" \
    "printf 'import os;os.system(\"tofu apply\")' | python3.12" \
    "git -c alias.x='!tofu apply' x" \
    "git rebase -x 'tofu apply' HEAD~1" \
    "git bisect run tofu apply" \
    "git submodule foreach tofu apply" \
    'echo "$(tofu apply $(true))"' \
    'terragrunt state rm aws_s3_bucket.x' \
    'pulumi stack rm prod' \
    'pulumi update' \
    'cdktf apply'; do
    c_out="$(printf '%s' "$(jq -nc --arg c "$cmd" '{tool_name:"Bash", tool_input:{command:$c}}')" | AI_WORKFLOW_ENFORCE=block python3 -B "$GUARD" --agent claude)"
    a_out="$(printf '%s' "$(jq -nc --arg c "$cmd" '{toolCall:{id:"t1", name:"run_command", args:{CommandLine:$c}}}')" | AI_WORKFLOW_ENFORCE=block python3 -B "$GUARD" --agent antigravity)"
    c_dec="$(printf '%s' "$c_out" | jq -r '.hookSpecificOutput.permissionDecision')"
    c_rsn="$(printf '%s' "$c_out" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""')"
    a_dec="$(printf '%s' "$a_out" | jq -r '.decision')"
    a_rsn="$(printf '%s' "$a_out" | jq -r '.reason // ""')"
    if [ "$c_dec" != "deny" ] || [ "$a_dec" != "deny" ] || [[ "$c_rsn" != *"IAC_APPLY_FORBIDDEN"* ]] || [[ "$a_rsn" != *"IAC_APPLY_FORBIDDEN"* ]]; then
        fail "B1/B2: expected deny(IAC_APPLY_FORBIDDEN) for [$cmd], got claude=($c_dec,$c_rsn) ag=($a_dec,$a_rsn)"
        matrix_ok=0
    fi
done

for p in "$HOME/.claude/settings.json" "$HOME/.claude/settings.local.json" "$HOME/.gemini/config/hooks.json" "$REPO_ROOT/hooks/pre-tool-guard.py" "$REPO_ROOT/hooks/sync_hooks.py"; do
    c_dec="$(run_claude "$(jq -nc --arg p "$p" '{tool_name:"Write", tool_input:{file_path:$p}}')")"
    a_dec="$(run_ag "$(jq -nc --arg p "$p" '{toolCall:{id:"t1", name:"write_file", args:{Path:$p}}}')")"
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

for cmd in \
    'git status' \
    'grep -- --yolo docs/foo.md' \
    'pytest' \
    'tofu plan' \
    'tofu plan -destroy' \
    'terraform plan -destroy -out=x' \
    'tofu plan -out=apply.tfplan' \
    'tofu -chdir=infra plan' \
    "echo 'never run tofu apply'" \
    "printf '%s' 'terraform destroy'" \
    "git commit -m 'docs: block tofu apply'" \
    'docker run --rm ghcr.io/opentofu/opentofu:latest plan'; do
    c_dec="$(run_claude "$(jq -nc --arg c "$cmd" '{tool_name:"Bash", tool_input:{command:$c}}')")"
    a_dec="$(run_ag "$(jq -nc --arg c "$cmd" '{toolCall:{id:"t1", name:"run_command", args:{CommandLine:$c}}}')")"
    if [ "$c_dec" != "allow" ] || [ "$a_dec" != "allow" ]; then
        fail "S3.1: expected allow for [$cmd], got claude=$c_dec ag=$a_dec"
        matrix_ok=0
    fi
done

# Process-level kill switch AI_WORKFLOW_ENFORCE=off (both Claude and Antigravity)
off_dec="$(run_claude '{"tool_name":"Bash","tool_input":{"command":"tofu apply"}}' off)"
off_ag="$(run_ag '{"toolCall":{"id":"t1","name":"run_command","args":{"CommandLine":"tofu apply"}}}' off)"
if [ "$off_dec" != "allow" ] || [ "$off_ag" != "allow" ]; then
    fail "S3.1: AI_WORKFLOW_ENFORCE=off did not allow (claude=$off_dec ag=$off_ag)"
    matrix_ok=0
fi
[ "$matrix_ok" -eq 1 ] && pass "S3.1a/S3.1b: dual-agent native contracts, evasion checks, git push ask, self-protection, and off switch"

# S3.2: Surface-scoped Status: Approved spec gate (P-08) including dotfile globs (.github/workflows/**)
TMP_REPO="$(mktemp -d)"
trap 'rm -rf "$TMP_REPO"' EXIT
mkdir -p "$TMP_REPO/src/auth" "$TMP_REPO/.github/workflows" "$TMP_REPO/specs/unrelated" "$TMP_REPO/specs/auth-fix"
cat > "$TMP_REPO/AGENTS.md" << 'EOF'
## High-Risk Surfaces
```globs
src/auth/**
.github/workflows/**
```
EOF
printf -- '- **Status:** `Approved`\n- **Surfaces:** `docs/**`\n' > "$TMP_REPO/specs/unrelated/spec.md"
printf -- '- **Status:** `Draft`\n- **Surfaces:** `src/auth/**, .github/workflows/**`\n' > "$TMP_REPO/specs/auth-fix/spec.md"

c_draft="$(AI_WORKFLOW_CWD="$TMP_REPO" run_claude "$(jq -nc --arg p "$TMP_REPO/src/auth/login.py" '{tool_name:"Edit", tool_input:{file_path:$p}}')")"
a_draft="$(AI_WORKFLOW_CWD="$TMP_REPO" run_ag "$(jq -nc --arg p "$TMP_REPO/src/auth/login.py" '{toolCall:{id:"t1", name:"edit_file", args:{Path:$p}}}')")"
c_dot_draft="$(AI_WORKFLOW_CWD="$TMP_REPO" run_claude "$(jq -nc --arg p "$TMP_REPO/.github/workflows/ci.yml" '{tool_name:"Write", tool_input:{file_path:$p}}')")"
printf -- '- **Status:** `Approved`\n- **Surfaces:** `src/auth/**, .github/workflows/**`\n' > "$TMP_REPO/specs/auth-fix/spec.md"
c_appr="$(AI_WORKFLOW_CWD="$TMP_REPO" run_claude "$(jq -nc --arg p "$TMP_REPO/src/auth/login.py" '{tool_name:"Edit", tool_input:{file_path:$p}}')")"
a_appr="$(AI_WORKFLOW_CWD="$TMP_REPO" run_ag "$(jq -nc --arg p "$TMP_REPO/src/auth/login.py" '{toolCall:{id:"t1", name:"edit_file", args:{Path:$p}}}')")"
c_dot_appr="$(AI_WORKFLOW_CWD="$TMP_REPO" run_claude "$(jq -nc --arg p "$TMP_REPO/.github/workflows/ci.yml" '{tool_name:"Write", tool_input:{file_path:$p}}')")"

if [ "$c_draft" = "deny" ] && [ "$a_draft" = "deny" ] && [ "$c_dot_draft" = "deny" ] \
    && [ "$c_appr" = "allow" ] && [ "$a_appr" = "allow" ] && [ "$c_dot_appr" = "allow" ]; then
    pass "S3.2: surface-scoped Status: Approved spec gate (including dotfile globs) denies Draft and allows matching Approved"
else
    fail "S3.2: spec gate mismatch (c_draft=$c_draft a_draft=$a_draft c_dot_draft=$c_dot_draft c_appr=$c_appr a_appr=$a_appr c_dot_appr=$c_dot_appr)"
fi

# S3.3: Direct commit-guard.sh tests (exemptions, allows Co-Authored-By, authored-line count excluding lockfiles)
git -C "$TMP_REPO" init -q -b main
git -C "$TMP_REPO" config user.email "test@example.com"
git -C "$TMP_REPO" config user.name "Tester"
printf 'wip\n' > "$TMP_REPO/m_bad"
printf 'feat: ok\n\nCo-Authored-By: Claude <noreply@anthropic.com>\n' > "$TMP_REPO/m_co"
printf 'feat: ok\n\nCo-Authored-By: AI Assistant <bot@example.com>\n' > "$TMP_REPO/m_co_ai"
printf 'feat(core): clean slice\n\nCo-Authored-By: Kai <kai@gmail.com>\n' > "$TMP_REPO/m_ok"
printf "Merge branch 'feat/x'\n" > "$TMP_REPO/m_merge"
printf 'Revert "feat: old"\n' > "$TMP_REPO/m_rev"
printf 'fixup! feat: clean\n' > "$TMP_REPO/m_fixup"

cg_ok=1
bash "$COMMIT_GUARD" commit-msg "$TMP_REPO/m_bad" 2>/dev/null && cg_ok=0 || true
for f in m_co m_co_ai m_ok m_merge m_rev m_fixup; do
    bash "$COMMIT_GUARD" commit-msg "$TMP_REPO/$f" || cg_ok=0
done
seq 1 50 > "$TMP_REPO/app.py"
seq 1 2000 > "$TMP_REPO/package-lock.json"
git -C "$TMP_REPO" add app.py package-lock.json
(cd "$TMP_REPO" && bash "$COMMIT_GUARD" pre-commit) || cg_ok=0
seq 1 420 > "$TMP_REPO/app.py"
git -C "$TMP_REPO" add app.py
(cd "$TMP_REPO" && bash "$COMMIT_GUARD" pre-commit 2>/dev/null) && cg_ok=0 || true
[ "$cg_ok" -eq 1 ] && pass "S3.3: commit-guard enforces Conventional Commits, exemptions, allows Co-Authored-By, and authored-line cap" || fail "S3.3: commit-guard failed"

# S3.4 + S10.1: Malformed JSON fail-closed (hard) vs fail-open (benign), missing AGENTS.md fail-open, & latency < 150ms
mal_hard="$(printf '{broken "tofu apply"' | AI_WORKFLOW_ENFORCE=block python3 -B "$GUARD" --agent claude | jq -r '.hookSpecificOutput.permissionDecision')"
mal_tg="$(printf '{broken "terragrunt apply"' | AI_WORKFLOW_ENFORCE=block python3 -B "$GUARD" --agent claude | jq -r '.hookSpecificOutput.permissionDecision')"
mal_ok="$(printf '{broken benign' | AI_WORKFLOW_ENFORCE=block python3 -B "$GUARD" --agent claude 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecision')"
TMP_NO_AGENTS="$(mktemp -d)"
no_agents_dec="$(AI_WORKFLOW_CWD="$TMP_NO_AGENTS" run_claude "$(jq -nc --arg p "$TMP_NO_AGENTS/app.py" '{tool_name:"Edit", tool_input:{file_path:$p}}')" 2>/dev/null)"
rm -rf "$TMP_NO_AGENTS"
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
if [ "$mal_hard" = "deny" ] && [ "$mal_tg" = "deny" ] && [ "$mal_ok" = "allow" ] && [ "$no_agents_dec" = "allow" ] && [ "$lat_ms" -lt 150 ]; then
    pass "S3.4/S10.1: malformed JSON fail-closed/fail-open (tofu+terragrunt), missing AGENTS.md fail-open, and median latency ${lat_ms}ms < 150ms"
else
    fail "S3.4/S10.1: fail-safe or latency check failed (mal_hard=$mal_hard mal_tg=$mal_tg mal_ok=$mal_ok no_agents=$no_agents_dec lat=${lat_ms}ms)"
fi

# S3.6: CI spec gate (including dotfile .github/workflows/ci.yml)
git -C "$TMP_REPO" reset -q
git -C "$TMP_REPO" add AGENTS.md specs/unrelated/spec.md
git -C "$TMP_REPO" commit -q -m "chore: baseline"
git -C "$TMP_REPO" checkout -q -b feat/auth-test
printf 'def login(): pass\n' > "$TMP_REPO/src/auth/login.py"
printf 'name: ci\n' > "$TMP_REPO/.github/workflows/ci.yml"
git -C "$TMP_REPO" add src/auth/login.py .github/workflows/ci.yml
git -C "$TMP_REPO" commit -q -m "feat(auth): add login and ci"
printf -- '- **Status:** `Draft`\n- **Surfaces:** `src/auth/**, .github/workflows/**`\n' > "$TMP_REPO/specs/auth-fix/spec.md"
set +e
python3 -B "$CI_GATE" --base main --head HEAD --repo "$TMP_REPO" >/dev/null 2>&1; rc_ci_fail=$?
printf -- '- **Status:** `Approved`\n- **Surfaces:** `src/auth/**, .github/workflows/**`\n' > "$TMP_REPO/specs/auth-fix/spec.md"
python3 -B "$CI_GATE" --base main --head HEAD --repo "$TMP_REPO" >/dev/null 2>&1; rc_ci_pass=$?
set -e
if [ "$rc_ci_fail" -eq 1 ] && [ "$rc_ci_pass" -eq 0 ]; then
    pass "S3.6: ci-spec-gate fails without matching Approved spec (exit 1) and passes with it (exit 0)"
else
    fail "S3.6: ci-spec-gate failed (fail=$rc_ci_fail pass=$rc_ci_pass)"
fi

# S3.5: Non-destructive hook merge (--dry-run and true byte-identical Orca preservation)
TMP_HOME="$(mktemp -d)"
trap 'rm -rf "$TMP_REPO" "$TMP_HOME"' EXIT
mkdir -p "$TMP_HOME/.gemini/config" "$TMP_HOME/.claude" "$TMP_HOME/.local/bin"
ORCA_AG_RAW='    "PreToolUse": [{"matcher": "*", "hooks": [{"type": "command", "command": "echo orca-ag café"}]}]'
ORCA_CL_RAW='{"matcher": "*", "hooks": [{"type": "command", "command": "echo orca-claude café"}]}'
cat > "$TMP_HOME/.gemini/config/hooks.json" << EOF
{
  "orca-status": {
$ORCA_AG_RAW
  }
}
EOF
cat > "$TMP_HOME/.claude/settings.json" << EOF
{
  "hooks": {
    "PreToolUse": [$ORCA_CL_RAW]
  }
}
EOF
ag_sha_before="$(sha256sum "$TMP_HOME/.gemini/config/hooks.json" | awk '{print $1}')"
cl_sha_before="$(sha256sum "$TMP_HOME/.claude/settings.json" | awk '{print $1}')"

HOME="$TMP_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" sync-links --with-hooks --dry-run >/dev/null
ag_sha_dry="$(sha256sum "$TMP_HOME/.gemini/config/hooks.json" | awk '{print $1}')"
cl_sha_dry="$(sha256sum "$TMP_HOME/.claude/settings.json" | awk '{print $1}')"

HOME="$TMP_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" sync-links --with-hooks --backup-dir "$TMP_HOME/bak" >/dev/null
has_ag_guard="$(jq -r 'has("ai-workflow-guard")' "$TMP_HOME/.gemini/config/hooks.json")"
cl_len="$(jq '.hooks.PreToolUse | length' "$TMP_HOME/.claude/settings.json")"

if [ "$ag_sha_before" = "$ag_sha_dry" ] && [ "$cl_sha_before" = "$cl_sha_dry" ] \
    && grep -Fq "$ORCA_AG_RAW" "$TMP_HOME/.gemini/config/hooks.json" \
    && grep -Fq "$ORCA_CL_RAW" "$TMP_HOME/.claude/settings.json" \
    && [ "$has_ag_guard" = "true" ] && [ "$cl_len" -eq 2 ] \
    && [ -f "$TMP_HOME/bak/antigravity-hooks.json" ] && [ -f "$TMP_HOME/bak/claude-settings.json" ]; then
    pass "S3.5: sync-links --with-hooks --dry-run is read-only and merge preserves Orca hooks byte-identically with backup"
else
    fail "S3.5: hook merge or byte-identical Orca preservation failed"
fi

# S21.10: Stop gate installation, idempotence, validation before writes, and protection
S21_OK=1
s21_fail() { fail "S21.10: $1"; S21_OK=0; }
S21_HOME="$TMP_HOME/s21"
mkdir -p "$S21_HOME/.claude" "$S21_HOME/.gemini/config"
S21_CL="$S21_HOME/.claude/settings.json"
S21_AG="$S21_HOME/.gemini/config/hooks.json"
sync_s21() { python3 -B "$REPO_ROOT/hooks/sync_hooks.py" "$REPO_ROOT" "$S21_HOME" "$1" "$S21_HOME/$2"; }
OTHER_STOP='{"matcher": "", "hooks": [{"type": "command", "command": "other stop-hook café",   "timeout": 60}]}'
printf '{\n  "model": "x",\n  "hooks": {\n    "PreToolUse": [%s],\n    "Stop": [%s]\n  }\n}\n' "$ORCA_CL_RAW" "$OTHER_STOP" > "$S21_CL"
cp "$S21_CL" "$S21_HOME/original.json"
sync_s21 1 bak0 >/dev/null
{ cmp -s "$S21_CL" "$S21_HOME/original.json" && [ ! -e "$S21_AG" ] && [ ! -e "$S21_HOME/bak0" ]; } || s21_fail "--dry-run wrote files"
sync_s21 0 bak1 >/dev/null
gate_cmd="test ! -f $REPO_ROOT/bin/lib/review_gate.py || python3 -B $REPO_ROOT/bin/lib/review_gate.py"
jq -e --arg c "$gate_cmd" '(.hooks.Stop | length) == 2 and .hooks.Stop[1] == {hooks:[{type:"command",command:$c,timeout:10}]} and (.hooks.PreToolUse | length) == 2' "$S21_CL" >/dev/null || s21_fail "Stop entry missing or wrong"
{ grep -Fq "$OTHER_STOP" "$S21_CL" && grep -Fq "$ORCA_CL_RAW" "$S21_CL"; } || s21_fail "other hooks changed"
cmp -s "$S21_HOME/bak1/claude-settings.json" "$S21_HOME/original.json" || s21_fail "backup is not the original file"
[ "$(sync_s21 0 bak2)" = "MERGE_HOOKS: OK (0 changes)" ] || s21_fail "second run is not idempotent"
[ ! -e "$S21_HOME/bak2" ] || s21_fail "second run created a backup"
sed -i.tmp 's/"timeout": 10/"timeout": 99/' "$S21_CL" && sync_s21 0 bak3 >/dev/null
jq -e '(.hooks.Stop | length) == 2 and .hooks.Stop[1].hooks[0].timeout == 10' "$S21_CL" >/dev/null || s21_fail "outdated entry was not updated in place"
# A user handler in our entry, the previous command, and a missing final newline
jq -j --arg c "python3 -B $REPO_ROOT/bin/lib/review_gate.py" \
    '.hooks.Stop[1].hooks = [{type:"command",command:"mine"},{type:"command",command:$c,timeout:10}]' "$S21_CL" > "$S21_HOME/shared.json"
mv "$S21_HOME/shared.json" "$S21_CL"
sync_s21 0 bak6 >/dev/null
jq -e --arg c "$gate_cmd" '(.hooks.Stop | length) == 2 and [.hooks.Stop[1].hooks[].command] == ["mine", $c]' "$S21_CL" >/dev/null || s21_fail "a user handler in the same entry was lost"
[ "$(tail -c 1 "$S21_CL")" = "}" ] || s21_fail "a final newline was added to an existing file"
[ "$(sync_s21 0 bak7)" = "MERGE_HOOKS: OK (0 changes)" ] || s21_fail "a shared entry is not idempotent"
# The installed command must not block stops when the checkout moved or lacks the script (python3 would exit 2).
mkdir -p "$S21_HOME/moved root" "$S21_HOME/fresh"
python3 -B "$REPO_ROOT/hooks/sync_hooks.py" "$S21_HOME/moved root" "$S21_HOME/fresh" 0 "$S21_HOME/bak8" >/dev/null
rc=0
sh -c "$(jq -r '.hooks.Stop[0].hooks[0].command' "$S21_HOME/fresh/.claude/settings.json")" </dev/null >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 0 ] || s21_fail "a missing gate script exits $rc"
rm -rf "$S21_HOME/.claude" "$S21_AG"
sync_s21 0 bak4 >/dev/null
jq -e '(.hooks.Stop | length) == 1 and (.hooks.PreToolUse | length) == 1' "$S21_CL" >/dev/null || s21_fail "fresh install failed"
for bad in '{"hooks":{"Stop":{}}}' '{"hooks":{"Stop":null}}' '{"hooks":{"PreToolUse":1}}' '{"hooks":[]}' '[]' '{bad'; do
    printf '%s' "$bad" > "$S21_CL"
    rm -f "$S21_AG"
    rc=0
    err="$(sync_s21 0 bak5 2>&1 >/dev/null)" || rc=$?
    { [ "$rc" -eq 1 ] && [[ "$err" == *HOOK_MERGE_ERROR* ]] && [ "$(cat "$S21_CL")" = "$bad" ] && [ ! -e "$S21_AG" ] && [ ! -e "$S21_HOME/bak5" ]; } \
        || s21_fail "malformed settings '$bad' (rc=$rc err=$err)"
done
for mod in review_gate review_runner engram_sync secret_scan; do
    dec="$(run_claude "$(jq -nc --arg p "$REPO_ROOT/bin/lib/$mod.py" '{tool_name:"Edit", tool_input:{file_path:$p}}')")"
    [ "$dec" = deny ] || s21_fail "$mod.py is not protected"
done
for cmd in "ai-workflow review challenge demo" "ai-workflow review audit demo --evidence /tmp/x"; do
    dec="$(run_claude "$(jq -nc --arg c "$cmd" '{tool_name:"Bash", tool_input:{command:$c}}')")"
    [ "$dec" = allow ] || s21_fail "'$cmd' is $dec"
done
[ "$S21_OK" -eq 1 ] && pass "S21.10: Stop gate merge is dry-run safe, idempotent, byte-preserving and validated before any write; gate modules are protected"

# S22.2c: Antigravity Stop gate
S22_OK=1
s22_fail() { fail "$1"; S22_OK=0; }
S22_HOME="$TMP_HOME/s22"
S22_AG="$S22_HOME/.gemini/config/hooks.json"
mkdir -p "$S22_HOME/.gemini/config" "$S22_HOME/.claude"
printf '{\n  "orca-status": {\n%s,\n    "Stop": [{"type": "command",   "command": "echo orca-stop café"}]\n  }\n}\n' "$ORCA_AG_RAW" > "$S22_AG"
cp "$S22_AG" "$S22_HOME/original.json"
sync_s22() { python3 -B "$REPO_ROOT/hooks/sync_hooks.py" "$1" "$S22_HOME" "$2" "$S22_HOME/$3"; }
sync_s22 "$REPO_ROOT" 1 bak0 >/dev/null
{ cmp -s "$S22_AG" "$S22_HOME/original.json" && [ ! -e "$S22_HOME/bak0" ]; } || s22_fail "S22.2c: --dry-run wrote files"
sync_s22 "$REPO_ROOT" 0 bak1 >/dev/null
S22_GATE="$REPO_ROOT/bin/lib/review_gate.py"
s22_cmd="if [ -f $S22_GATE ]; then python3 -B $S22_GATE --agent antigravity; else printf '{\"decision\":\"\"}\\n'; fi"
jq -e --arg c "$s22_cmd" '."ai-workflow-guard" | .Stop == [{type:"command",command:$c,timeout:10}] and (.PreToolUse | length) == 1' "$S22_AG" >/dev/null \
    || s22_fail "S22.2c: the Stop handler is missing or wrong"
[[ "$(cat "$S22_AG")" == "$(sed '$d' "$S22_HOME/original.json")"* ]] || s22_fail "S22.2c: another hook set changed"
[ "$(sync_s22 "$REPO_ROOT" 0 bak2)" = "MERGE_HOOKS: OK (0 changes)" ] || s22_fail "S22.2c: the second run is not idempotent"
[ ! -e "$S22_HOME/bak2" ] || s22_fail "S22.2c: the second run created a backup"
s22_run() { printf '{"cwd":"%s"}' "$S22_HOME" | sh -c "$(jq -r '."ai-workflow-guard".Stop[0].command' "$S22_AG")" 2>/dev/null; }
[ "$(s22_run)" = '{"decision":""}' ] || s22_fail "S22.2c: the installed command does not print a decision"
mkdir -p "$S22_HOME/moved root"
sync_s22 "$S22_HOME/moved root" 0 bak3 >/dev/null
rc=0
out="$(s22_run)" || rc=$?
[ "$rc:$out" = '0:{"decision":""}' ] || s22_fail "S22.2c: a missing gate script gives rc=$rc out=$out"
[ "$S22_OK" -eq 1 ] && pass "S22.2c: the Antigravity Stop gate is installed flat, idempotent, dry-run safe, and always prints a decision"

# S22.5a: installing hooks and forcing review rounds need a human
S22_OK=1
s22_decide() { # s22_decide <expected> <command>
    local c a
    c="$(run_claude "$(jq -nc --arg c "$2" '{tool_name:"Bash", tool_input:{command:$c}}')")"
    a="$(run_ag "$(jq -nc --arg c "$2" '{toolCall:{id:"t1", name:"run_command", args:{CommandLine:$c}}}')")"
    [ "$c:$a" = "$1:$1" ] || s22_fail "S22.5a: expected $1 for [$2], got claude=$c ag=$a"
}
for cmd in \
    'ai-workflow sync-links --with-hooks' \
    './bin/ai-workflow sync-links --force-backup --with-hooks' \
    'ai-workflow sync-links --with-hooks --backup-dir --dry-run' \
    'bash bin/ai-workflow sync-links --with-hooks' \
    'HOME=/tmp/h env X=1 ai-workflow sync-links --with-hooks' \
    'sh -c "ai-workflow sync-links --with-hooks"' \
    './install.sh --with-hooks' \
    'bash install.sh --with-hooks' \
    'bash -x -- ./install.sh --with-hooks --skip-doctor' \
    'source install.sh --with-hooks' \
    'setsid bash install.sh --with-hooks' \
    'cd hooks && python3 sync_hooks.py "$PWD/.." "$HOME" 0 /tmp/b' \
    'python3 -B hooks/sync_hooks.py' \
    'python3.14 -X dev hooks/sync_hooks.py . 1 0 /tmp/b' \
    './hooks/sync_hooks.py . /tmp/h 0 1' \
    'python3 -O hooks/sync_hooks.py . /tmp/h 0 /tmp/b' \
    'python3 -X -n hooks/sync_hooks.py . /tmp/h 0 /tmp/b' \
    'python3 -W -m hooks/sync_hooks.py . /tmp/h 0 /tmp/b' \
    'python3 -BX dev hooks/sync_hooks.py . /tmp/h 0 /tmp/b' \
    'python3 -Xdev -Wignore hooks/sync_hooks.py . /tmp/h 0 /tmp/b' \
    'python3 --check-hash-based-pycs never hooks/sync_hooks.py . /tmp/h 0 /tmp/b' \
    'python3 -O bin/lib/review_runner.py challenge demo --force-round' \
    'python3 -W -n bin/lib/review_runner.py challenge demo --force-round' \
    'bash -eo pipefail install.sh --with-hooks' \
    'bash +O extglob install.sh --with-hooks' \
    'bash --rcfile /dev/null install.sh --with-hooks' \
    'bash - install.sh --with-hooks' \
    'stdbuf -o L bash install.sh --with-hooks' \
    'ai-workflow review challenge demo --force-round' \
    'ai-workflow review audit demo --evidence /tmp/x --force' \
    'python3 -B bin/lib/review_runner.py challenge demo --force-round' \
    'git status && ai-workflow review challenge demo --force-r' \
    'ai-workflow review confirm demo --force-same-vendor'; do
    s22_decide ask "$cmd"
done
for cmd in \
    'ai-workflow review challenge demo' \
    'ai-workflow review challenge demo --reviewer claude' \
    'ai-workflow review audit demo --evidence /tmp/x --reviewer gemini' \
    'ai-workflow review status demo' \
    'python3 -B bin/lib/review_runner.py status demo' \
    'ai-workflow sync-links' \
    'ai-workflow sync-links --force-backup' \
    'ai-workflow sync-links --dry-run' \
    'ai-workflow sync-links --with-hooks --dry-run' \
    'ai-workflow init . --force' \
    'bash install.sh --dry-run' \
    './install.sh --with-hooks --dry-run' \
    'bash -n install.sh' \
    'bash -n install.sh --with-hooks' \
    'bash -xn install.sh --with-hooks' \
    'python3 -m py_compile hooks/sync_hooks.py' \
    'python3 hooks/sync_hooks.py . "$HOME" 1 /tmp/b' \
    'grep -n -- --with-hooks install.sh' \
    "echo 'ai-workflow sync-links --with-hooks'" \
    "git commit -m 'docs: explain sync-links --with-hooks'"; do
    s22_decide allow "$cmd"
done
s31_cmd='ai-workflow review confirm demo --force-same-vendor'
s31_out="$(jq -nc --arg c "$s31_cmd" '{tool_name:"Bash", tool_input:{command:$c}}' | python3 -B "$GUARD" --agent claude)
$(jq -nc --arg c "$s31_cmd" '{toolCall:{id:"t1", name:"run_command", args:{CommandLine:$c}}}' | python3 -B "$GUARD" --agent antigravity)"
[ "$(grep -c HUMAN_AUTH_REQUIRED <<< "$s31_out")" -eq 2 ] && pass "S31.5d: confirming a same-vendor audit needs the human in both agents" \
    || fail "S31.5d: confirm is not reported as HUMAN_AUTH_REQUIRED ($s31_out)"
[ "$S22_OK" -eq 1 ] && pass "S22.5a: hook installation and forced review rounds ask the human; reviews and dry runs do not"

# S22.3b: an allowed edit of a spec file records its session as the owner
S22_OK=1
S22_REPO="$TMP_HOME/owner repo"
git init -q -b main "$S22_REPO"
S22_REPO="$(cd "$S22_REPO" && pwd -P)"
mkdir -p "$S22_REPO/specs/demo/sub" "$S22_REPO/docs/specs/demo"
S22_STATE="$S22_REPO/.git/ai-workflow/reviews"
s22_edit() { # s22_edit <claude|antigravity> <tool> <path> <session> ; sets S22_DEC
    if [ "$1" = claude ]; then
        S22_DEC="$(run_claude "$(jq -nc --arg t "$2" --arg p "$3" --arg s "$4" --arg c "$S22_REPO" '{tool_name:$t,tool_input:{file_path:$p},session_id:$s,cwd:$c}')")"
    else
        S22_DEC="$(run_ag "$(jq -nc --arg t "$2" --arg p "$3" --arg s "$4" --arg c "$S22_REPO" '{toolCall:{id:"t",name:$t,args:{TargetFile:$p}},conversationId:$s,cwd:$c}')")"
    fi
}
s22_owner() { # s22_owner <label> <slug> <agent> <session>
    local want
    want="$(printf '%s' "$4" | sha256sum | cut -d' ' -f1)"
    { [ "$S22_DEC" = allow ] && jq -e --arg a "$3" --arg s "$want" \
        '.schema_version == 1 and .agent == $a and .session_sha256 == $s and (.updated | type) == "number" and (keys | length) == 4' \
        "$S22_STATE/$2/session-owner.json" >/dev/null 2>&1; } || s22_fail "S22.3b: $1 did not record the owner (decision=$S22_DEC)"
}
s22_unowned() { # s22_unowned <label>
    { [ "$S22_DEC" = allow ] && [ ! -e "$S22_STATE" ]; } || s22_fail "S22.3b: $1 recorded an owner (decision=$S22_DEC)"
    rm -rf "$S22_STATE"
}
for f in spec handoff tasks; do
    rm -rf "$S22_STATE"
    s22_edit claude Edit "$S22_REPO/specs/demo/$f.md" "c-$f"; s22_owner "Claude editing $f.md" demo claude "c-$f"
done
mode="$(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$S22_STATE/demo/session-owner.json" 2>/dev/null)" || true
[ "$mode" = 0o600 ] || s22_fail "S22.3b: the owner file is not private"
for tool in edit_file write_file replace_file_content multi_replace_file_content write_to_file; do
    s22_edit antigravity "$tool" "$S22_REPO/specs/demo/tasks.md" "ag-$tool"; s22_owner "Antigravity $tool" demo antigravity "ag-$tool"
done
s22_edit claude Write "specs/new-one/spec.md" rel; s22_owner "a relative path in a new folder" new-one claude rel
git -C "$S22_REPO" -c user.email=t@example.com -c user.name=T commit -q --allow-empty -m init
git -C "$S22_REPO" worktree add -q "$TMP_HOME/owner-wt" -b wt
s22_edit claude Write "$(cd "$TMP_HOME/owner-wt" && pwd -P)/specs/demo/tasks.md" wt; s22_owner "a linked worktree" demo claude wt
rm -rf "$S22_STATE"
AI_WORKFLOW_DELEGATED=1 s22_edit claude Edit "$S22_REPO/specs/demo/tasks.md" worker; s22_unowned "a delegated worker"
s22_edit claude Edit "$S22_REPO/specs/demo/tasks.md" ""; s22_unowned "a missing session"
s22_edit claude Read "$S22_REPO/specs/demo/tasks.md" r; s22_unowned "a read"
for p in specs/demo/notes.md specs/demo/sub/tasks.md specs/tasks.md docs/specs/demo/tasks.md specs/_template/tasks.md; do
    s22_edit claude Edit "$S22_REPO/$p" x; s22_unowned "$p"
done
s22_edit claude Edit "$TMP_HOME/specs/demo/tasks.md" x 2>/dev/null; s22_unowned "a path outside a repository"
printf '## High-Risk Surfaces\n```globs\nspecs/**\n```\n' > "$S22_REPO/AGENTS.md"
AI_WORKFLOW_CWD="$S22_REPO" s22_edit claude Edit "$S22_REPO/specs/demo/tasks.md" denied
{ [ "$S22_DEC" = deny ] && [ ! -e "$S22_STATE" ]; } || s22_fail "S22.3b: a denied edit recorded an owner (decision=$S22_DEC)"
rm -rf "$S22_REPO/.git/ai-workflow" && : > "$S22_REPO/.git/ai-workflow"
s22_edit claude Edit "$S22_REPO/specs/demo/tasks.md" x 2>/dev/null
[ "$S22_DEC" = allow ] || s22_fail "S22.3b: an unwritable state denied the edit"
[ "$S22_OK" -eq 1 ] && pass "S22.3b: allowed spec edits record the owner session; workers, other files, denied edits and errors do not"

# S34.1-S34.4: gated commands over several lines and behind wrappers (tests/guard_multiline.py has the table of cases)
s34_out="$(python3 -B "$REPO_ROOT/tests/guard_multiline.py" "$GUARD" 2>&1)" || true
s34_seen=0
while IFS= read -r line; do
    case "$line" in
        "PASS: "*) pass "${line#PASS: }"; s34_seen=$((s34_seen + 1)) ;;
        "FAIL: "*) fail "${line#FAIL: }"; s34_seen=$((s34_seen + 1)) ;;
        *) printf '%s\n' "$line" ;;
    esac
done <<< "$s34_out"
[ "$s34_seen" -eq 14 ] || fail "S34: expected a result for 14 criteria, got $s34_seen"

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
