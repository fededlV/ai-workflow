# Implementation Tasks: `029-model-ladder-realignment`

- **Spec Reference:** `specs/029-model-ladder-realignment/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Bottom-up TDD (`Red -> Green -> Refactor`), reviewable vertical slices (`<= 400` authored changed lines per commit).

---

## Task Breakdown

### `T1`: Realign `policies/model-routing.json` and routing verification tests
- **Covers Spec IDs:** `S29.1a`, `S29.2a`, `S29.2b`, `S29.2c`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: policies/model-routing.json)`
- **Target Modules / Files:**
  - `policies/model-routing.json`
  - `tests/test_t2_ai_delegate.sh`
  - `tests/test_review_runner.sh`
- **Acceptance Criteria:**
  - [x] RED: Update `tests/test_t2_ai_delegate.sh` (12 tier routes, `gemini-4-carbon-high` effort low/xhigh/max checks, tamper-isolation check) and `tests/test_review_runner.sh` (`gemini-4-carbon-high` reviewer assertions) and observe failing tests before policy update.
  - [x] GREEN: Update `policies/model-routing.json` (`known_models` for Helium, Haiku 5.5, Sonnet/Opus 5.6; realigned Tier 1/2/3 routes including Tier 3 Claude builder `opus` `medium`) so all tests pass.
  - [x] Verification command passes cleanly.
- **Verification Command:** `python3 tests/validate_schemas.py --policies && bash tests/test_t2_ai_delegate.sh && bash tests/test_review_runner.sh`
- **Status:** `[x] done`

### `T2`: Sync `GLOBAL_RULES.md`, `GLOSSARY.md`, `sdlc-model-router/SKILL.md`, and prompt `model_targets`
- **Covers Spec IDs:** `S29.3a`, `S29.3b`, `S29.4a`
- **Dependencies:** `T1`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: GLOBAL_RULES.md)`
- **Target Modules / Files:**
  - `GLOBAL_RULES.md`
  - `GLOSSARY.md`
  - `plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md`
  - `prompts/architect/adr-draft.md`
  - `prompts/architect/reverse-spec.md`
  - `prompts/architect/spec-challenge.md`
  - `prompts/architect/threat-model-stride.md`
  - `prompts/builder/hotfix-tier1.md`
  - `prompts/builder/tdd-slice.md`
  - `prompts/product/brief.md`
  - `prompts/qa/browser-e2e.md`
  - `prompts/reviewer/adversarial-diff-review.md`
  - `prompts/reviewer/cloud-iac-audit.md`
  - `prompts/reviewer/compat-probe.md`
  - `prompts/reviewer/data-migration-review.md`
  - `prompts/reviewer/devops-container-review.md`
  - `prompts/reviewer/devsecops-audit.md`
  - `prompts/reviewer/health-audit.md`
  - `prompts/reviewer/perf-sre-review.md`
  - `prompts/reviewer/security-audit.md`
  - `prompts/ux/a11y-audit.md`
  - `tests/test_model_routing.sh`
- **Acceptance Criteria:**
  - [ ] RED: Update `tests/test_model_routing.sh` (`spec-challenge.md` replacement target `gemini-4-carbon-high`) and observe failure before prompt update.
  - [ ] GREEN: Update `GLOBAL_RULES.md`, `GLOSSARY.md`, `plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md` (`<= 35` lines), and `model_targets` across all 18 prompt files.
  - [ ] Full verification suite (`tests/run_all.sh`, `validate_schemas.py`, `verify_budgets.py`) exits `0`.
- **Verification Command:** `python3 tests/validate_schemas.py && python3 tests/verify_budgets.py && bash tests/test_model_routing.sh && bash tests/run_all.sh`
- **Status:** `[ ] pending`
