# Tasks: `005-testing-threat-modeling-and-evals`

- **Spec:** `specs/005-testing-threat-modeling-and-evals/spec.md` (`Status: Draft`)
- **Tier:** `Tier 2` | **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`prompts/architect/threat-model-stride.md` + `templates/docs/threat-model-stride.md` + `templates/docs/architecture-c4.md`) — *depends on `specs/001`*
  - **Commit:** `feat(architect): add STRIDE threat-modeling prompt and C4-as-code templates`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_t3_templates.sh`
  - **Risk:** `Risk: none`

- **T2** (`plugins/sdlc-studio/skills/sdlc-testing-strategy/SKILL.md` + flaky quarantine & diff-mutation guidelines) — *depends on `specs/001`*
  - **Commit:** `feat(skills): add sdlc-testing-strategy skill for diff mutation, property, and contract testing`
  - **Verify:** `bash tests/test_t4_skills.sh && python3 tests/validate_schemas.py`
  - **Risk:** `Risk: none`

- **T3** (Golden-set fixtures under `evals/prompts/` + `ai-workflow prompts eval` + `tests/test_prompt_evals.sh`) — *depends on T1*
  - **Commit:** `feat(evals): add golden-set prompt eval fixtures and ai-workflow prompts eval CLI`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: untested-paths (eval harness must run deterministically in --dry-run without live API keys)`
