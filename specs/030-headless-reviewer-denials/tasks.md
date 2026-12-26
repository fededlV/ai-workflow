# Implementation Tasks: `030-headless-reviewer-denials`

- **Spec Reference:** `specs/030-headless-reviewer-denials/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Red-Green on branch `feat/030-headless-reviewer-denials` (one commit per task, `<= 400` authored changed lines). `bin/lib/review_runner.py` changes only through the human-applied scratch script in `T3` (spec `A3`).
- **Verify Phase Exit Criterion (outside `tasks.md`):** After `T1`–`T6` are `[x] done` and committed, run `ai-workflow spec phase 030-headless-reviewer-denials Verify` and `ai-workflow review audit 030-headless-reviewer-denials --reviewer gemini` with `--run-verify` or `--evidence` until `REVIEW_VERDICT: PASS`.

---

## Task Breakdown

### `T1`: Deny rules and `--deny-read` in `ai-delegate`
- **Covers Spec IDs:** `S30.1a`–`S30.1f`, `S30.2a`, `S30.2b`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-delegate)`
- **Target Modules / Files:** `bin/ai-delegate`, `tests/test_t2_ai_delegate.sh`
- **Acceptance Criteria:**
  - [x] RED first: one case per criterion, using the existing mock agents. The `S20.1` and `S21.2c` assertions that expect only `command(*)` are updated to the new rules.
  - [x] The settings are built once, for the directory where the agent runs; `--allow-read` and `--deny-read` are still validated before any side effect.
  - [x] `ai-delegate --help` documents `--deny-read`.
- **Verification Command:** `bash -n bin/ai-delegate && bash tests/test_t2_ai_delegate.sh`
- **Status:** `[x] done`

### `T2`: Runner tests (RED) and scratch edit script
- **Covers Spec IDs:** `S30.3a`–`S30.3c`
- **Dependencies:** `T1`
- **Route:** `worker` *(protected path: tests plus a scratch script; never edits `review_runner.py`)*
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_runner.py)`
- **Target Modules / Files:** `tests/test_review_runner.sh` (committed RED); scratch script `apply_runner_impact_note.py` in the session scratchpad (path recorded in `handoff.md`)
- **Acceptance Criteria:**
  - [x] RED cases for `S30.3a`; regression guards for `S30.3b` and `S30.3c`.
  - [x] The script refuses to run unless each of its edits matches exactly once.
  - [x] In a disposable copy of the repository without `.git`, the script applies, `py_compile` passes and `tests/test_review_runner.sh` is GREEN.
- **Verification Command:** `bash tests/test_review_runner.sh` (RED until `T3`)
- **Status:** `[x] done`

### `T3`: Apply the scratch script
- **Covers Spec IDs:** `S30.3a`–`S30.3c`
- **Dependencies:** `T2`
- **Route:** `human-only` (`hooks/pre-tool-guard.py` self-protection)
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_runner.py)`
- **Target Modules / Files:** `bin/lib/review_runner.py`
- **Acceptance Criteria:**
  - [ ] Human runs the script, then the verification command, and commits `fix(review): state when no impact file is supplied`.
- **Verification Command:** `python3 -B -m py_compile bin/lib/review_runner.py && bash tests/test_review_runner.sh`
- **Status:** `[ ] pending`

### `T4`: Prompts and live probe
- **Covers Spec IDs:** `S30.4a`, `S30.4b`, `S30.5a`, `S30.5c`
- **Dependencies:** `T1`
- **Route:** `worker`
- **Risk Tier:** `medium (reviewer prompts and compatibility check)`
- **Target Modules / Files:** `prompts/reviewer/adversarial-diff-review.md`, `prompts/reviewer/compat-probe.md`, `bin/lib/tool_compat.py`, `tests/test_t1_prompts.sh`, `tests/test_tool_compat.sh`
- **Acceptance Criteria:**
  - [ ] RED first: text assertions for both prompts; the `agy` user prompt has the extra requests and the `claude` one does not; one `FAIL` case per condition of `S30.5a`.
  - [ ] `tests/test_t1_prompts.sh` `S26.3e` expects `adversarial-diff-review@v6`.
  - [ ] Both new versions stay within `max_lines: 60`; earlier versions are unchanged.
- **Verification Command:** `bash tests/test_t1_prompts.sh && bash tests/test_prompt_evals.sh && bash tests/test_tool_compat.sh`
- **Status:** `[!] blocked (waiting on T3)`

### `T5`: Docs and offline regression
- **Covers Spec IDs:** `S30.1a`, `S30.3a`, `S30.4a`, `S30.5a` (regression)
- **Dependencies:** `T3`, `T4`
- **Route:** `worker`
- **Risk Tier:** `low (docs) + regression run`
- **Target Modules / Files:** `docs/playbooks/third-party-upgrades.md`, `CHANGELOG.md`
- **Acceptance Criteria:**
  - [ ] The playbook says to run the live check after every `agy` upgrade and what a failed `delegate` line means; `CHANGELOG.md` has an `Unreleased` → `Fixed` entry.
  - [ ] Offline regression passes: every `tests/test_*.sh` except `test_t0_rdd_env.sh`, each in its own throwaway `HOME`, a few at a time.
- **Verification Command:** `python3 -B tests/validate_schemas.py && python3 -B tests/verify_budgets.py && bash tests/run_all.sh`
- **Status:** `[!] blocked (waiting on T3)`

### `T6`: Live check and `tested` version
- **Covers Spec IDs:** `S30.5b`
- **Dependencies:** `T5`
- **Route:** `human-only` (spec `A5`)
- **Risk Tier:** `high (High-Risk Surface: policies/tool-contracts.json)`
- **Target Modules / Files:** `policies/tool-contracts.json`
- **Acceptance Criteria:**
  - [ ] Human runs `ai-workflow compat --live --tool agy` from the change's worktree with its own `bin/ai-workflow`; `delegate` is `PASS` and the output is in `handoff.md`.
  - [ ] Human sets `agy` `tested` to `1.6.2` and commits it before the audit, so that the audited content does not change afterwards.
- **Verification Command:** `python3 -B tests/validate_schemas.py && bash tests/test_tool_compat.sh`
- **Status:** `[ ] pending`
