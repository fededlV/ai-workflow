#!/usr/bin/env bash
# Master test runner for AI-Workflow v2.5 (T0–T5).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

echo "=== Syntax Checks ==="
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

echo "=== T3: Templates ==="
bash tests/test_t3_templates.sh

echo "=== T4: sdlc-studio Plugin & Skills ==="
bash tests/test_t4_skills.sh

echo "=== Schema & Anti-Duplication ==="
python3 tests/validate_schemas.py

echo "=== T5: Budgets, Secret Hygiene, Doctor, Hooks & DevSecOps ==="
python3 tests/verify_budgets.py
bash tests/test_t5_secret_hygiene.sh
bash tests/test_doctor.sh
bash tests/test_hooks.sh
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

echo ""
echo "ALL SUITES PASSED (T0–T5)"
