# Tasks: `013-workflow-telemetry-and-context-guard`

- **Spec:** `specs/013-workflow-telemetry-and-context-guard/spec.md` (`Status: Draft`)
- **Tier:** `Tier 2` | **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`policies/context-budgets.json` + skill/MCP footprint guard in `doctor` and `verify_budgets.py`) — *depends on `specs/002`*
  - **Commit:** `feat(budgets): add skill and MCP context-footprint thresholds to doctor and verify_budgets`
  - **Verify:** `python3 tests/verify_budgets.py && bash tests/test_telemetry_budgets.sh`
  - **Risk:** `Risk: none`

- **T2** (Local-only JSONL telemetry writer + `ai-workflow metrics` DORA/routing summary + `tests/test_telemetry_budgets.sh`) — *depends on T1*
  - **Commit:** `feat(telemetry): add local-only task telemetry, DORA metrics CLI, and regression tests`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: security (strict allowlist schema; zero prompt text or network egress)`
