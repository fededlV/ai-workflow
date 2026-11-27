# Tasks: `005-testing-threat-modeling-and-evals`

- **Spec:** `specs/005-testing-threat-modeling-and-evals/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` | **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`prompts/architect/threat-model-stride.md` + `prompts/README.md` + `templates-optional/architect/threat-model-stride.md` + `templates-optional/architect/architecture-c4.md` + `GLOSSARY.md` + positive/negative STRIDE checks in `tests/test_t3_templates.sh`) — *depends on `specs/001`*
  - **Commit:** `feat(architect): add STRIDE threat-modeling prompt and C4-as-code templates`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_t3_templates.sh`
  - **Risk:** `Risk: none`

- **T2** (`plugins/sdlc-studio/skills/sdlc-testing-strategy/SKILL.md` + `plugins/sdlc-studio/plugin.json` registration & version bump + `REQUIRED_SKILLS`, `<= 40`-line check, and `AI_WORKFLOW_PLUGIN_DIR`/`--plugin-dir` override in `tests/validate_schemas.py` + negative test in `tests/test_t4_skills.sh`) — *depends on `specs/001`*
  - **Commit:** `feat(skills): add sdlc-testing-strategy skill and register in sdlc-studio`
  - **Verify:** `bash tests/test_t4_skills.sh && python3 tests/validate_schemas.py && python3 tests/verify_budgets.py`
  - **Risk:** `Risk: shared-contracts (updates sdlc-studio plugin.json manifest and REQUIRED_SKILLS)`

- **T3a** (Golden-set JSONL fixtures under `evals/prompts/{reviewer/adversarial-diff-review,reviewer/security-audit,architect/spec-challenge}.jsonl` + JSONL schema validation in `tests/validate_schemas.py`) — *depends on T1, T2*
  - **Commit:** `feat(evals): add deterministic golden-set fixtures for core prompts`
  - **Verify:** `python3 tests/validate_schemas.py`
  - **Risk:** `Risk: none`

- **T3b** (`bin/lib/prompt_eval.py` + `ai-workflow prompts eval` wiring) — *depends on T3a*
  - **Commit:** `feat(evals): add ai-workflow prompts eval runner and --record scoring`
  - **Verify:** `bash -n bin/ai-workflow && python3 -B bin/lib/prompt_eval.py reviewer/adversarial-diff-review --dry-run`
  - **Risk:** `Risk: shared-contracts (extends bin/ai-workflow prompts subcommand)`

- **T3c** (`ai-workflow prompts review` regression indicator + `tests/test_prompt_evals.sh` + register in `tests/run_all.sh`) — *depends on T3b*
  - **Commit:** `feat(evals): integrate 2-strike eval regression detection in prompts review`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: shared-contracts (extends prompts review output for regressed metric_delta)`
