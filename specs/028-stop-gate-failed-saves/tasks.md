# Implementation Tasks: `028-stop-gate-failed-saves`

- **Spec Reference:** `specs/028-stop-gate-failed-saves/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Red-Green on branch `feat/028-stop-gate-failed-saves` (one commit per task, `<= 400` authored changed lines). The protected `bin/lib/review_gate.py` changes only through the human-applied scratch script in `T2` (spec `A2`).
- **Verify Phase Exit Criterion (outside `tasks.md`):** After `T1`–`T3` are `[x] done` and committed, run `ai-workflow spec phase 028-stop-gate-failed-saves Verify` and `ai-workflow review audit 028-stop-gate-failed-saves --run-verify --reviewer gemini` until `REVIEW_VERDICT: PASS`.

---

## Task Breakdown

### `T1`: RED tests and scratch edit script
- **Covers Spec IDs:** `S28.1a`–`S28.1h`
- **Dependencies:** `None`
- **Route:** `worker` *(protected path: tests plus a scratch script; never edits `review_gate.py`)*
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_gate.py)`
- **Target Modules / Files:**
  - `tests/test_review_gate.sh` (committed RED)
  - Scratch script `apply_gate_failed_saves.py` in the session scratchpad (path recorded in `handoff.md`)
- **Acceptance Criteria:**
  - [x] RED cases: failed save of each of the four kinds after a commit → reminder; save with no `tool_result` → reminder; failed then successful save → silent; each case of `S28.1e`–`S28.1h`. Cases that already pass before `T2` are regression guards.
  - [x] Scratch script changes `unsaved_commit()` to number each commit and save `tool_use` by its first appearance, ignore repeated and invalid ids, record the number when the first matching `tool_result` is not an error, and return whether the last successful commit has a higher number than the last successful save. It updates the docstring and refuses to run unless its edit matches exactly once.
  - [x] Before `T2`, the script runs in a disposable copy of the repository without `.git`; there `py_compile` passes and `tests/test_review_gate.sh` is GREEN.
  - [x] `T3` is marked `[!] blocked (waiting on T2)` until the human commits `T2`, then `[ ] pending`.
- **Verification Command:** `bash tests/test_review_gate.sh` (RED until `T2`)
- **Status:** `[x] done`

### `T2`: Apply the scratch script
- **Covers Spec IDs:** `S28.1a`–`S28.1h`, `S28.2a`
- **Dependencies:** `T1`
- **Route:** `human-only` (`hooks/pre-tool-guard.py` self-protection)
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_gate.py)`
- **Acceptance Criteria:**
  - [ ] Human runs the script, then the verification command, and commits `fix(gate): count only successful Engram saves`.
- **Verification Command:** `python3 -B -m py_compile bin/lib/review_gate.py && bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T3`: Changelog and regression
- **Covers Spec IDs:** `S28.2a`
- **Dependencies:** `T2`
- **Route:** `worker`
- **Risk Tier:** `low (docs) + regression run`
- **Target Modules / Files:** `CHANGELOG.md`
- **Acceptance Criteria:**
  - [ ] `CHANGELOG.md` `Unreleased` → `Fixed` entry.
  - [ ] Offline regression passes in a throwaway `HOME` (all `tests/test_*.sh` except `test_t0_rdd_env.sh`, which checks live symlinks).
- **Verification Command:** `bash -n bin/ai-workflow && python3 -B tests/validate_schemas.py && ( TMP_H="$(mktemp -d)" && trap 'rm -rf "$TMP_H"' EXIT && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" python3 -B tests/verify_budgets.py && for t in tests/test_*.sh; do [ "$t" = tests/test_t0_rdd_env.sh ] || HOME="$TMP_H" AI_WORKFLOW_ENGRAM=off PYTHONDONTWRITEBYTECODE=1 AI_WORKFLOW_TELEMETRY=off bash "$t" || exit 1; done )`
- **Status:** `[!] blocked (waiting on T2)`
