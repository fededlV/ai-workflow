# Tasks: `013-workflow-telemetry-and-context-guard`

- **Spec:** `specs/013-workflow-telemetry-and-context-guard/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-delegate`, `bin/ai-workflow`, `bin/lib/doctor.py`, `policies/context-budgets.json`)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`policies/context-budgets.json` + `tests/validate_schemas.py --policies` schema check + `bin/lib/doctor.py` `P-06` dual-agent skill/MCP thresholds & plugin breakdown + `tests/verify_budgets.py` reading `max_global_rule_bytes` + initial `tests/test_telemetry_budgets.sh` (`S13.3`) + register in `tests/run_all.sh`) — *depends on `specs/002`*
  - **Commit:** `feat(budgets): add context-budgets policy and dual-agent skill/MCP footprint guard`
  - **Verify:** `python3 tests/validate_schemas.py --policies && python3 tests/verify_budgets.py && bash tests/test_telemetry_budgets.sh`
  - **Risk:** `Risk: none`

- **T2a** (`bin/lib/telemetry.py` closed allowlist JSONL writer + 180-day rotation + zero-network check + `bin/ai-delegate` wiring (`--tier`, `--findings`, `AI_WORKFLOW_TELEMETRY=off`, `AI_WORKFLOW_STATE_DIR`, non-fatal writes) + `S13.1` tests in `tests/test_telemetry_budgets.sh`) — *depends on T1*
  - **Commit:** `feat(telemetry): add local-only metadata telemetry writer with 180-day rotation`
  - **Verify:** `bash tests/test_telemetry_budgets.sh && bash tests/test_t2_ai_delegate.sh`
  - **Risk:** `Risk: security (strict allowlist schema; zero prompt text, secrets, or network egress)`

- **T2b** (`bin/lib/metrics.py` + `ai-workflow metrics` CLI subcommand in `bin/ai-workflow` + `GLOSSARY.md` + `S13.2` tests in `tests/test_telemetry_budgets.sh`) — *depends on T2a*
  - **Commit:** `feat(metrics): add local routing and DORA metrics CLI summary`
  - **Verify:** `bash tests/test_telemetry_budgets.sh`
  - **Risk:** `Risk: none`

- **T3** (`tests/run_all.sh` sandboxing with `PYTHONDONTWRITEBYTECODE=1` and `AI_WORKFLOW_TELEMETRY=off` + `S13.4` cleanliness check in `tests/test_telemetry_budgets.sh`) — *depends on T2b*
  - **Commit:** `chore(tests): sandbox run_all.sh telemetry and bytecode for zero side effects`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: none`
