#!/usr/bin/env bash
# Master test runner for AI-Workflow v3.x (T0–T5 + S13.4 zero-side-effect snapshot).
set -euo pipefail

export PYTHONDONTWRITEBYTECODE=1
export AI_WORKFLOW_TELEMETRY=off
export AI_WORKFLOW_ENGRAM=off

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

snapshot_state() {
    python3 -B - "$REPO_ROOT" << 'PYEOF'
import hashlib, os, subprocess, sys
from pathlib import Path

repo = Path(sys.argv[1])
home = Path(os.environ.get("HOME", str(Path.home())))
git_st = subprocess.run(["git", "-C", str(repo), "status", "--porcelain"], capture_output=True, text=True).stdout
git_df = subprocess.run(["git", "-C", str(repo), "diff"], capture_output=True, text=True).stdout
targets = [
    home / ".local/state/ai-workflow/telemetry.jsonl",
    home / ".claude/settings.json",
    home / ".claude/CLAUDE.md",
    home / ".gemini/GEMINI.md",
    home / ".gemini/config/hooks.json",
]
parts = [
    f"git:{hashlib.sha256(git_st.encode()).hexdigest()}",
    f"diff:{hashlib.sha256(git_df.encode()).hexdigest()}",
]
for t in targets:
    if t.is_file():
        parts.append(f"{t}:{hashlib.sha256(t.read_bytes()).hexdigest()}")
    else:
        parts.append(f"{t}:ABSENT")
print("\n".join(parts))
PYEOF
}

STATE_BEFORE="$(snapshot_state)"
verify_zero_side_effects() {
    local rc=$?
    if [ "$rc" -ne 0 ]; then
        return "$rc"
    fi
    local state_after
    state_after="$(snapshot_state)"
    if [ "$STATE_BEFORE" != "$state_after" ]; then
        echo "FAIL: S13.4: run_all.sh mutated repo working tree or host state files!" >&2
        diff -u <(printf '%s\n' "$STATE_BEFORE") <(printf '%s\n' "$state_after") >&2 || true
        exit 1
    fi
    echo "PASS: S13.4: zero side effects on repo working tree and fixed host state files"
}
trap verify_zero_side_effects EXIT

echo "=== Syntax Checks ==="
bash -n install.sh
bash -n bin/ai-workflow
bash -n bin/ai-delegate
bash -n bin/project-bootstrap
bash -n scripts/restore-backup.sh
echo "PASS: all bash scripts syntax-checked"

echo "=== T0: RDD & Environment ==="
bash tests/test_t0_rdd_env.sh

echo "=== T1: Prompts & sync-links ==="
bash tests/test_t1_prompts.sh

echo "=== T2: ai-delegate ==="
bash tests/test_t2_ai_delegate.sh
bash tests/test_ai_delegate_schema.sh

echo "=== T3: Templates ==="
bash tests/test_t3_templates.sh

echo "=== T4: sdlc-studio Plugin & Skills ==="
bash tests/test_t4_skills.sh

echo "=== Schema & Anti-Duplication ==="
python3 -B tests/validate_schemas.py

echo "=== T5: Budgets, Secret Hygiene, Doctor, Hooks, DevSecOps, Packs, SRE, Lifecycle & Telemetry ==="
python3 -B tests/verify_budgets.py
bash tests/test_t5_secret_hygiene.sh
bash tests/test_doctor.sh
bash tests/test_hooks.sh
bash tests/test_engram_sync.sh
bash tests/test_memory_save.sh
bash tests/test_spec_lint.sh
bash tests/test_spec_phase.sh
bash tests/test_review_runner.sh
bash tests/test_review_specialists.sh
bash tests/test_review_gate.sh
bash tests/test_devsecops.sh
bash tests/test_entry_modes.sh
bash tests/test_prompt_evals.sh
bash tests/test_packs_upgrade.sh
bash tests/test_devops_templates.sh
bash tests/test_agent_security.sh
bash tests/test_infra_pack.sh
bash tests/test_sre_perf.sh
bash tests/test_lifecycle_templates.sh
bash tests/test_telemetry_budgets.sh
bash tests/test_smart_bootstrap.sh
bash tests/test_devops_cloud_guardrails.sh
bash tests/test_ai_app_mobile_packs.sh
bash tests/test_e2e_fixtures.sh
bash tests/test_model_routing.sh
bash tests/test_codebase_memory.sh
bash tests/test_tool_compat.sh
bash tests/test_quota.sh
bash tests/test_specialists.sh

echo ""
echo "ALL SUITES PASSED (T0–T5)"
