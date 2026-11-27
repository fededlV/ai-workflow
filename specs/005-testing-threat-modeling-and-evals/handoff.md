# Handoff Log: `005-testing-threat-modeling-and-evals`

- **Spec:** `specs/005-testing-threat-modeling-and-evals/spec.md`
- **Tasks:** `specs/005-testing-threat-modeling-and-evals/tasks.md`
- **Current Phase:** `Build`
- **Created:** `2026-11-27`

---

## 1. Handoff Status

- **Spec Status:** `Approved` (by `fede`, `2026-11-27`)
- **Completed Tasks:** `T1`, `T2`, `T3a`, `T3b`, `T3c`, `Adversarial Diff Review (0 Blocking, I1–I4 hardened)`
- **Pending Tasks:** `None (Release v2.7 Complete)`

---

## 2. Spec-Challenge & Review Notes

- **Round 1 (`2026-11-27`, Claude Code `architect/spec-challenge`):** Verdict `NOT READY FOR APPROVAL` on initial draft.
  - Addressed all Blocking (`B1`, `B2`, `B3`, `B4`, `B5`), Important (`I2`, `I3`, `I4`, `I5`, `I6`, `I7`, `I10`), and Minor findings:
    - Elevated to `Tier 3` and added `**Surfaces:**` glob list.
    - Created `handoff.md`.
    - Added `plugins/sdlc-studio/plugin.json` registration + version bump (`2.5.0` → `2.7.0`) and `REQUIRED_SKILLS` + `<= 40`-line budget check (with negative test) in `validate_schemas.py`.
    - Moved STRIDE/C4 templates to `templates-optional/architect/` and specified exact 6 STRIDE full names + `Mitigation Status` + negative test in `test_t3_templates.sh`.
    - Fixed `test:diff` → `test-diff`, baked in resolved OQ-8 thresholds (`>= 70%` advisory mutation, `>= 80%` diff coverage), and fixed prompt count (`8`).
    - Defined eval storage in `versions[].metric_delta` (`eval=<p>/<t>`), strict prompt-ID regex (`../` guard), stubbed-`PATH` zero-API test, exact exit codes (`0|2|3|4|5|8`), and split `T3` into `T3a`/`T3b`.
- **Round 2 (`2026-11-27`, Claude Code `architect/spec-challenge`):** Verdict `NOT READY FOR APPROVAL` (1 blocker `B-R2-2`, 1 important `I-R2-2`, minor notes).
  - Addressed all Round 2 findings: specified `--runner-cmd` stdin/stdout & substring pass/fail contract and `--record` strict `current`/`pending_review` write rule (`exit 9` `VERSION_STATE_INVALID`) (`B-R2-2`); added `AI_WORKFLOW_PLUGIN_DIR`/`--plugin-dir` override in `validate_schemas.py` (`I-R2-2`); added `prompts/README.md` to `T1` and split `T3b` into `T3b`/`T3c`.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Spec-Challenge R1` | `claude` | `claude-opus` | `-` | `main (read-only)` | `2026-11-27` |
| `Spec-Challenge R2` | `claude` | `claude-opus` | `-` | `main (read-only)` | `2026-11-27` |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Spec-Challenge R1` | `architect/spec-challenge@v1` | `-` | `claude` | `-` | `7B / 11I / 6M (combined 004+005)` |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-11-27` | `antigravity` | Store eval scores in `prompts/<id>.md` `versions[].metric_delta` (`eval=X/Y`) | Keeps 100% of Prompt Retro writes inside `prompts/**`, preserving `prompts check-boundary` and `AGENTS.md` | `I6` |
| `2026-11-27` | `antigravity` | Place STRIDE/C4 templates in `templates-optional/architect/` | Prevents greenfield repos from receiving Tier 3 architecture docs during default bootstrap | `I2` |
