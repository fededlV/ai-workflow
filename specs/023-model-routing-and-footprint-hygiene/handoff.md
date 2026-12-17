# Handoff Log: `023-model-routing-and-footprint-hygiene`

- **Spec:** `specs/023-model-routing-and-footprint-hygiene/spec.md`
- **Tasks:** `specs/023-model-routing-and-footprint-hygiene/tasks.md`
- **Current Phase:** `Complete`
- **Author Agent:** `antigravity`
- **Created:** `2026-12-17`

---

## 1. Handoff Status

- **Spec Status:** `Approved`
- **Completed Tasks:** `T1a`, `T1b`, `T2`, `T3`, `T4`, `T5`, `T6`, `T7`
- **Pending Tasks:** `None`

---

## 2. Parent Evidence (2026-12-17)

- **`agy models` verified CLI IDs:** `gemini-4-neon-{low,medium,high,xhigh}`, `gemini-4-carbon-{low,medium,high}`, `gemini-4-hydrogen-{low,medium,high,xhigh}`, `gemini-pro-orchestrator`, `gemini-pro-orchestrator-neon` (standalone `Argon` retired).
- **`claude --help` verified flags:** `--model <alias|name>` (`sonnet`, `opus`, `fable`, or full names `claude-sonnet-5-5`, `claude-opus-5-5`, `claude-fable-5-2`) and `--effort <low|medium|high|xhigh|max>`.
- **Current `sdlc-studio` skill sizes:** 8 skills totaling `213` lines / `16,166` bytes (max `49` lines / `2,614` bytes).
- **Live `ai-workflow doctor --global --json` findings:**
  - `P-03` reported false-negative `PASS (total MCPs=5)` because `doctor.py` only globs `*/.mcp.json` and misses `*/mcp_config.json` (used by `plugins/context7/mcp_config.json`, `plugins/gentle-ai-engram/mcp_config.json`, etc.) and stale `~/.gemini/antigravity/mcp/context7_context7/`.
  - `P-06` reported false-positive `WARN (count=238)` because `doctor.py` ignores `enabled: false` in `~/.gemini/config/config.json`, counting `194` skills from 10 disabled Antigravity plugins.
- **Current `tests/verify_budgets.py`:** `PASS` (`Antigravity global=4604 B`, `Claude CLAUDE.md=4776 B`).
- **Pre-install `T6` regression (`2026-12-17`, worktree `spec-023`):** exit `0` (full log saved in `/tmp/spec-023-t6-evidence.oqycAI.txt`): `bash -n` PASS; `validate_schemas.py` PASS (0 retired hits, 0 prose dupes); all offline `tests/test_*.sh` PASS (`test_model_routing.sh` 26/26, `test_t2_ai_delegate.sh` 41/41, `test_review_runner.sh` 35/35, `test_t1_prompts.sh` 20/20, `test_telemetry_budgets.sh` 9/9, `test_agent_security.sh` 7/7, etc.); throwaway-`HOME` `verify_budgets.py` + `--strict-footprint` PASS (`sdlc_skills=8/16558 B`), `test_t4_skills.sh` 8/8 PASS, `test_doctor.sh` 11/11 PASS; live `--dry-run` proof confirmed `gemini-4-neon-high` (no `--effort`) and `opus --effort high`.
- **Note on `docs/roadmap/ROADMAP.md` in diff (`0b2920a`):** Between `Baseline Commit` (`b529a42`) and branch creation, the human requested a 3-line clarification in `docs/roadmap/ROADMAP.md` noting Spec 026 is former Phase 3 (Spec 024) Mechanical Anti-Hallucination.

## 3. Spec-Challenge & Review Notes

- **Round 1 (Claude, `challenge-r1`): `NOT_READY` (1 Blocking, 7 Important, 6 Minor).** All 14 findings accepted and resolved before Round 2:
  - `B1`: Moved `S23.3b` retired-model gate + tests from `T1` to `T3` so the gate lands atomically with the active-file scrub; split `T1` into `T1a` and `T1b` (`M6`).
  - `I1`: Defined non-contradictory Gemini effort-suffix mapping (`--tier 3 --effort low` -> `gemini-4-neon-low` without `--effort`; unsupported effort exits `2`).
  - `I2`: Defined unmapped role behavior with `--tier` (`WARN: MODEL_ROUTING_UNMAPPED_ROLE`, unset model/effort, continue).
  - `I3`: Defined malformed policy (including schema-invalid content) and added hardcoded retired-model fallback floor inside `bin/ai-delegate`.
  - `I4`: Required model resolution and retired-model rejection before worktree creation and `handoff.md` session lookup.
  - `I5`: Added `tests/test_telemetry_budgets.sh` and `tests/test_agent_security.sh` to `T1a` with valid sibling policies and exact `FAIL:` assertions.
  - `I6`: Added all 16 `prompts/**/*.md` `model_targets` headers to `S23.3a`, `S23.3b`, and `T3`.
  - `I7`: Defined exact active MCP sources per agent and boundary tests (`8` pass vs `9` fail) in `S23.5b`/`T5`.
  - `M1`–`M5`: Marked `orchestrator` routes advisory, updated `ai-delegate --help`, factored `validate_no_retired_models(targets)` for isolated tests, documented `doctor.py` stderr behavior, and narrowed §4 security claim regarding `AI_WORKFLOW_ROOT`.
- **Round 2 (Claude, `challenge-r2`): `READY FOR APPROVAL` (0 Blocking, 4 Important wording notes, 5 Minor notes).**
  - Accepted non-blocking implementation notes to apply cleanly during `T1a`–`T5` without changing spec intent:
    1. Preserve caller-supplied `--effort` verbatim on fail-open paths (`T2`: unmapped role, malformed policy, omitted `--tier`).
    2. Apply the retired-model guard (union of `retired_models` + hardcoded floor) to the final resolved model as well (`T2`).
    3. Match `P-06`'s exact enabled-skill sources in `verify_budgets.py` with a parity check against `test_telemetry_budgets.sh`'s 40-skill fixture, document explicit fallback defaults (`60`/`4000`/`24000`/`8`) on invalid budget policy, and isolate `HOME` per `verify_budgets.py` test (`T5`).
    4. Restrict policy `effort` to `low|medium|high|xhigh|max|null` (requiring `null` for Gemini routes) in `validate_schemas.py` (`T1a`) and add `"sdlc-model-router": 35` to `SKILL_MAX_LINES` (`T3`).
    5. Note for `T7`: counting enabled `gentle-ai-engram` brings live total active MCPs to `6` (`> 5`), so `P-06` may still emit `WARN` (`doctor` exit `3`) until Spec 024/025 cleans up duplicate Engram; `P-03`, `P-03-STALE`, and `BUDGETS` will all be `PASS`.
- **Adversarial Audit Round 1 (Claude `opus --effort high`, `audit-r1`): `REVIEW_VERDICT: PASS` (0 Blocking, 6 Non-Blocking Observations).**
  - Every implemented criterion (`S23.1a`–`S23.6a`) verified `PASS`; `S23.4c` and `S23.6c` deferred to `Route: human-only` `T7`.
  - Non-blocking follow-ups noted for future hygiene: catch `UnicodeDecodeError` alongside `(OSError, JSONDecodeError)` in `doctor.py` / `verify_budgets.py`, expand `GLOSSARY.md` entry for `verify_budgets.py`.
- **Live `$HOME` Install (`T7`, `2026-12-17`, merge `057dfd9`):** Merged `feat/023-model-routing-and-footprint-hygiene` into `main`, synced links, removed unused disabled `context7` Antigravity plugin and stale `context7_context7` cache. Live `ai-workflow doctor --global --json` verified `P-03: PASS`, `P-03-STALE: PASS`, `BUDGETS: PASS` (`summary: 13 pass, 1 warn, 0 fail`; `P-06` dropped from `238` to `43` enabled skills with `disabled_plugins=11`).

---

## 4. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | claude | - | 7974e144-a4cf-40ff-baa7-e2e11ec7b96a | - | 2026-12-17 |
| challenge-r2 | claude | - | e11fb926-f058-4c19-b31d-36164f0e2215 | - | 2026-12-17 |
| audit-r1 | claude | opus | 7a187785-26c7-4b8f-b3f1-5581cc633b00 | - | 2026-12-17 |

---

## 5. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | architect/spec-challenge@v3 | - | - | - | NOT_READY |
| challenge-r2 | architect/spec-challenge@v3 | - | - | - | READY |
| audit-r1 | reviewer/adversarial-diff-review@v3 | - | opus | - | PASS |

---

## 6. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-17` | `human + antigravity` | Put model routing in `bin/ai-delegate` rather than `bin/lib/review_runner.py` | `review_runner.py` already passes `--tier <2\|3>` and is in `PROTECTED_PATHS`; resolving in `ai-delegate` covers both reviews and worker delegations with zero edits to protected gate modules. | `S23.2` |
| `2026-12-17` | `human + antigravity` | Keep soft footprint breaches as `WARN` (exit `0`) in default `verify_budgets.py` and escalate via `--strict-footprint` | Preserves `doctor.py` `exit 3` (`WARN`, `0 FAIL`) contract tested by `test_doctor.sh` (`S2.3b`/`S2.3d`) while enabling strict hard gating on demand. | `S23.5` |
