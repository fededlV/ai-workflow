# Implementation Tasks: `034-guard-multiline-commands`

- **Spec Reference:** `specs/034-guard-multiline-commands/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Red-Green on branch `feat/034-guard-multiline-commands` in a sibling worktree (one commit per task, `<= 400` authored changed lines). The two protected files change only through the human-applied scratch script in `T3` (spec `A4`).
- **Verify Phase Exit Criterion (outside `tasks.md`):** After `T1`–`T16` are `[x] done` and committed, run `ai-workflow spec phase 034-guard-multiline-commands Verify` and `ai-workflow review audit 034-guard-multiline-commands --reviewer claude --evidence <file>` until `REVIEW_VERDICT: PASS`. Four rounds have failed, so each further round needs `--force-round`, and the human authorizes each one. The file has the output of the `T4` verification command. The human then runs the confirmation of spec `A6` and, after the merge, `bash tests/run_all.sh` in the `main` checkout.

---

## Task Breakdown

### `T1`: Tests (RED)
- **Covers Spec IDs:** `S34.1a`–`S34.1c`, `S34.2a`–`S34.2d`, `S34.3a`–`S34.3c`, `S34.4a`–`S34.4e`, `S34.5a`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: hooks/**)`
- **Skills:** `sdlc-testing-strategy`
- **Target Modules / Files:** `tests/test_hooks.sh`, `tests/test_review_specialists.sh`
- **Acceptance Criteria:**
  - [x] The cases come from a table of `G` commands and forms, so that every form of `S34.1`–`S34.3` runs with every `G` command, in both payloads. The reason code is checked too.
  - [x] The cases share one Python process that imports the guard and calls its `main` with each payload; at least one case per criterion runs the hook as a process, as the agents do.
  - [x] Each group of `S34.1`–`S34.3` and `S34.5a` fails on the baseline because of the wrong decision or report. `S34.4a` and `S34.4b` already pass, except the `if grep` case, which is denied today and is an exception of `S34.4d`. Some places of `S34.1a` also pass already, such as the last word of `G3`.
  - [x] The error of `S34.4c` is produced by replacing a function of the imported guard with one that raises. The test fails on the baseline, because no decision is printed.
  - [x] `G5` and `G6` are written out only in the test files and in `evidence/`, with the file tool, never in a shell command that the agent runs.
- **Verification Command:** `bash tests/test_hooks.sh; bash tests/test_review_specialists.sh` (RED until `T3`)
- **Status:** `[x] done`

### `T2`: Scratch edit script
- **Covers Spec IDs:** `S34.1a`–`S34.1c`, `S34.2a`–`S34.2d`, `S34.3a`–`S34.3c`, `S34.4a`–`S34.4e`, `S34.5a`
- **Dependencies:** `T1`
- **Route:** `worker` *(protected paths: a scratch script outside the repository; never edits the two files in a checkout)*
- **Risk Tier:** `high (High-Risk Surface: hooks/**)`
- **Skills:** `sdlc-software-design`
- **Target Modules / Files:** scratch script; `specs/034-guard-multiline-commands/handoff.md`; `specs/034-guard-multiline-commands/evidence/` (list and comparison script)
- **Acceptance Criteria:**
  - [x] The script takes the checkout root, checks that each text it replaces occurs exactly once, and changes nothing if any check fails. A second run refuses.
  - [x] The reading of lines, comments, heredocs and quotes is one function that `split_shell_segments_checked` calls. The rules that decide do not change.
  - [x] In a scratch `git clone` of the branch, the script applies, and the verification command of `T3` passes. The clone has a `.git`, which `S15.2` needs.
  - [x] `handoff.md` records the time of each kind of `S34.4e`. Without repeated tool names, each one ends before the time limit on the development machine.
  - [x] The comparison of `S34.4d` runs against `git show 26a2132:hooks/pre-tool-guard.py`, with the list and the script in `evidence/`. The script takes the cases of this spec from the table of `T1`. If the commit would pass 400 lines, the list gets its own commit. `handoff.md` records the number of commands and every weaker decision.
  - [x] `handoff.md` records the absolute path and the SHA-256 of the script, and the results.
- **Verification Command:** the command of `T3`, in the scratch copy
- **Status:** `[x] done`

### `T3`: Apply the scratch script
- **Covers Spec IDs:** `S34.1a`–`S34.1c`, `S34.2a`–`S34.2d`, `S34.3a`–`S34.3c`, `S34.4a`–`S34.4e`, `S34.5a`
- **Dependencies:** `T2`
- **Route:** `human-only` (`hooks/pre-tool-guard.py` self-protection)
- **Risk Tier:** `high (High-Risk Surface: hooks/**, bin/lib/review_runner.py)`
- **Target Modules / Files:** `hooks/pre-tool-guard.py`, `bin/lib/review_runner.py`
- **Acceptance Criteria:**
  - [x] The human checks the script with `sha256sum` against `handoff.md`, runs it in the worktree, reads `git diff`, runs the verification command, and commits `fix(hooks): read multi-line commands as the shell does`.
  - [x] If the verification fails, the human runs `git restore hooks/pre-tool-guard.py bin/lib/review_runner.py`, and the work goes back to `T2`.
- **Verification Command:** `(export HOME="$(mktemp -d)" AI_WORKFLOW_ENGRAM=off AI_WORKFLOW_TELEMETRY=off; ./bin/ai-workflow sync-links >/dev/null && for t in infra_pack smart_bootstrap e2e_fixtures review_runner review_specialists review_gate hooks devops_cloud_guardrails; do bash tests/test_$t.sh || exit 1; done)`
- **Status:** `[x] done`

### `T4`: Documentation and offline regression
- **Covers Spec IDs:** `S34.4a`, `S34.4d`, `S34.6a`
- **Dependencies:** `T3`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:** `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/enforcement-matrix.md`, `CHANGELOG.md`
- **Acceptance Criteria:**
  - [x] The verification command exits `0`: every suite except `test_t0_rdd_env.sh`, each in its own throwaway `HOME`, four at a time. `test_hooks.sh` and `test_devops_cloud_guardrails.sh` measure latency, so they run last and alone. It runs after the commit, and the output is saved outside the repository for the audit.
  - [x] The comparison of `S34.4d` runs again on the committed guard, and its output is added to the audit evidence.
  - [x] No live `sync-links` or `install.sh` is run.
- **Verification Command:** `python3 -B tests/validate_schemas.py && R='H=$(mktemp -d); L=$(mktemp); export HOME=$H AI_WORKFLOW_ENGRAM=off AI_WORKFLOW_TELEMETRY=off PYTHONDONTWRITEBYTECODE=1; r=0; ./bin/ai-workflow sync-links >/dev/null || r=1; case {} in *.py) python3 -B {} ;; *) bash {} ;; esac >$L 2>&1 || r=1; tail -n 2 $L; echo "{} rc=$r log=$L"; rm -rf "$H"; exit $r' && ls tests/test_*.sh tests/verify_budgets.py | grep -vE 'test_(t0_rdd_env|hooks|devops_cloud_guardrails)' | xargs -P 4 -I{} bash -c "$R" && printf '%s\n' tests/test_hooks.sh tests/test_devops_cloud_guardrails.sh | xargs -P 1 -I{} bash -c "$R"`
- **Status:** `[x] done`

### `T5`: Fix the findings of `audit-r1` (tests and script)
- **Covers Spec IDs:** `S34.1c`, `S34.2b`, `S34.3c`, `S34.4c`, `S34.4d`, `S34.4e`
- **Dependencies:** `T4`
- **Route:** `worker` *(protected path: tests and a script outside the repository)*
- **Risk Tier:** `high (High-Risk Surface: hooks/**)`
- **Target Modules / Files:** `tests/guard_multiline.py`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `specs/034-guard-multiline-commands/evidence/fuzz_guards.py`, script
- **Acceptance Criteria:**
  - [x] Every finding of `audit-r1` has a case that fails on `5416f08`.
  - [x] In a clone, the script applies once, and the verification command of `T6` passes.
  - [x] Random commands are compared with the baseline guard, and every weaker decision is explained in `handoff.md`.
- **Verification Command:** the command of `T6`, in the clone
- **Status:** `[x] done`

### `T6`: Apply the script of `T5`
- **Covers Spec IDs:** `S34.1c`, `S34.2b`, `S34.3c`, `S34.4c`, `S34.4d`, `S34.4e`
- **Dependencies:** `T5`
- **Route:** `human-only` (`hooks/pre-tool-guard.py` self-protection)
- **Risk Tier:** `high (High-Risk Surface: hooks/**)`
- **Target Modules / Files:** `hooks/pre-tool-guard.py`
- **Acceptance Criteria:**
  - [x] The human checks the script with `sha256sum` against `handoff.md`, runs it in the worktree, reads `git diff`, runs the verification command, and commits `fix(hooks): keep heredoc bodies in order and never drop nested text`.
- **Verification Command:** `(export HOME="$(mktemp -d)" AI_WORKFLOW_ENGRAM=off AI_WORKFLOW_TELEMETRY=off; ./bin/ai-workflow sync-links >/dev/null && for t in infra_pack smart_bootstrap e2e_fixtures hooks devops_cloud_guardrails; do bash tests/test_$t.sh || exit 1; done)`
- **Status:** `[x] done`

### `T7`: Repeat the offline regression
- **Covers Spec IDs:** `S34.4a`, `S34.4d`
- **Dependencies:** `T6`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:** `specs/034-guard-multiline-commands/handoff.md`
- **Acceptance Criteria:**
  - [x] The verification command of `T4` and the comparison of `S34.4d` exit `0` on the committed guard, and the output is saved for `audit-r2`.
- **Verification Command:** the command of `T4`
- **Status:** `[x] done`

### `T8`: Fix the findings of `audit-r2` (tests and script)
- **Covers Spec IDs:** `S34.1c`, `S34.4d`
- **Dependencies:** `T7`
- **Route:** `worker` *(protected path: tests and a script outside the repository)*
- **Risk Tier:** `high (High-Risk Surface: hooks/**)`
- **Target Modules / Files:** `tests/guard_multiline.py`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `specs/034-guard-multiline-commands/evidence/`, script
- **Acceptance Criteria:**
  - [x] Every regression that `audit-r2` reports has a case that fails on `9b07af6`. The form that is not a regression is in the open forms of the ADR.
  - [x] In a clone, the script applies once, and the verification command of `T9` passes.
  - [x] Random commands run in bash with stubs, and none that reaches a gated command goes from stopped to `allow`.
- **Verification Command:** the command of `T9`, in the clone
- **Status:** `[x] done`

### `T9`: Apply the script of `T8`
- **Covers Spec IDs:** `S34.1c`, `S34.4d`
- **Dependencies:** `T8`
- **Route:** `human-only` (`hooks/pre-tool-guard.py` self-protection)
- **Risk Tier:** `high (High-Risk Surface: hooks/**)`
- **Target Modules / Files:** `hooks/pre-tool-guard.py`
- **Acceptance Criteria:**
  - [x] The human checks the script with `sha256sum` against `handoff.md`, runs it in the worktree, reads `git diff`, runs the verification command, and commits `fix(hooks): check paths against every directory of a command`.
- **Verification Command:** `(export HOME="$(mktemp -d)" AI_WORKFLOW_ENGRAM=off AI_WORKFLOW_TELEMETRY=off; ./bin/ai-workflow sync-links >/dev/null && for t in infra_pack smart_bootstrap e2e_fixtures hooks devops_cloud_guardrails; do bash tests/test_$t.sh || exit 1; done)`
- **Status:** `[x] done`

### `T10`: Repeat the offline regression
- **Covers Spec IDs:** `S34.4a`, `S34.4d`
- **Dependencies:** `T9`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:** `specs/034-guard-multiline-commands/handoff.md`
- **Acceptance Criteria:**
  - [x] The verification command of `T4` and the comparison of `S34.4d` exit `0` on the committed guard, and the output is saved for `audit-r3`.
- **Verification Command:** the command of `T4`
- **Status:** `[x] done`

### `T11`: Fix the findings of `audit-r3` (tests and script)
- **Covers Spec IDs:** `S34.1c`, `S34.2b`, `S34.3b`, `S34.4d`
- **Dependencies:** `T10`
- **Route:** `worker` *(protected path: tests and a script outside the repository)*
- **Risk Tier:** `high (High-Risk Surface: hooks/**)`
- **Target Modules / Files:** `tests/guard_multiline.py`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `specs/034-guard-multiline-commands/evidence/`, script
- **Acceptance Criteria:**
  - [x] Every finding of `audit-r3` has a case that fails on `4927375`.
  - [x] In a clone, the script applies once, and the verification command of `T12` passes.
  - [x] `evidence/combine_guards.py` finds no weaker decision in every combination of up to three wrappers and up to four `cd` commands, and it does find those of `4927375`.
- **Verification Command:** the command of `T12`, in the clone
- **Status:** `[x] done`

### `T12`: Apply the script of `T11`
- **Covers Spec IDs:** `S34.1c`, `S34.2b`, `S34.3b`, `S34.4d`
- **Dependencies:** `T11`
- **Route:** `human-only` (`hooks/pre-tool-guard.py` self-protection)
- **Risk Tier:** `high (High-Risk Surface: hooks/**)`
- **Target Modules / Files:** `hooks/pre-tool-guard.py`
- **Acceptance Criteria:**
  - [x] The human checks the script with `sha256sum` against `handoff.md`, runs it in the worktree, reads `git diff`, runs the verification command, and commits `fix(hooks): track protected paths without a directory limit`.
- **Verification Command:** the command of `T9`
- **Status:** `[x] done`

### `T13`: Repeat the offline regression
- **Covers Spec IDs:** `S34.4a`, `S34.4d`
- **Dependencies:** `T12`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:** `specs/034-guard-multiline-commands/handoff.md`
- **Acceptance Criteria:**
  - [x] The verification command of `T4`, the comparison of `S34.4d` and `evidence/combine_guards.py` exit `0` on the committed guard, and the output is saved for `audit-r4`.
- **Verification Command:** the command of `T4`
- **Status:** `[x] done`

> `T1`–`T13` built and patched the first design. `T14`–`T16` change the branch to the second design of `spec.md` section 1, after the new approval.

### `T14`: Two readers (tests and script)
- **Covers Spec IDs:** `S34.1c`, `S34.4b`–`S34.4e`
- **Dependencies:** `T13`
- **Route:** `worker` *(protected path: tests and a script outside the repository)*
- **Risk Tier:** `high (High-Risk Surface: hooks/**)`
- **Skills:** `sdlc-software-design`, `sdlc-testing-strategy`
- **Target Modules / Files:** `tests/guard_multiline.py`, `specs/034-guard-multiline-commands/evidence/`, script
- **Acceptance Criteria:**
  - [ ] The table has the inputs of `audit-r4`, the command of `S34.4b` that leaves `hooks/`, and the `if grep` block with its present decision, and these fail on `d789770`. It also has the other new case of `S34.4b` (`find`), which already passes. The cases with several `cd` commands that section 6 leaves open are removed from it. No other expected decision changes, except the `if grep` block.
  - [ ] A test replaces the new reader with one that raises, one that never returns and one that finds nothing. The decisions of the Baseline Commit remain in the last case. In the others `S34.4c` and `S34.4e` hold, and `G4`, `G5` and `G6` still give `deny` with their reason code for each agent.
  - [ ] `evidence/check_floor.py` implements part 1 of `S34.4d`. It exits `1` on `d789770` and on scratch copies with one of these changes: a constant, a check, a call from the first reader to a function of the second one, and a second assignment to a compared name.
  - [ ] The comparison scripts follow part 2 of `S34.4d` and have no list of accepted weaker decisions. `evidence/audit-inputs.jsonl` has the exact inputs of the four audits.
  - [ ] The script restores the reader and the checks of the Baseline Commit, adds the new reader next to them with its one check of redirections on `cd`, and removes the directory counters of `T12`. No check exists twice. In the new reader, the state of the quotes has its own variable, separate from "an earlier part could not be read". In a clone it applies once, refuses the second time, and the verification command of `T15` passes. `handoff.md` records its path, its SHA-256 and the times of `S34.4e`.
- **Verification Command:** the command of `T15`, in the clone
- **Status:** `[ ] blocked` (waits for the approval)

### `T15`: Apply the script of `T14`
- **Covers Spec IDs:** `S34.1a`–`S34.1c`, `S34.2a`–`S34.2d`, `S34.3a`–`S34.3c`, `S34.4a`–`S34.4e`
- **Dependencies:** `T14`
- **Route:** `human-only` (`hooks/pre-tool-guard.py` self-protection)
- **Risk Tier:** `high (High-Risk Surface: hooks/**)`
- **Target Modules / Files:** `hooks/pre-tool-guard.py`
- **Acceptance Criteria:**
  - [ ] The human checks the script with `sha256sum` against `handoff.md`, runs it in the worktree, reads `git diff`, runs the verification command, and commits `fix(hooks): keep the first reader and take the stricter decision`. The review suites are part of the verification, because the review runner calls the guard.
  - [ ] If the verification fails, the human runs `git restore hooks/pre-tool-guard.py`, and the work goes back to `T14`.
- **Verification Command:** the command of `T3`
- **Status:** `[ ] blocked` (waits for `T14`)

### `T16`: Documentation and offline regression
- **Covers Spec IDs:** `S34.4a`, `S34.4d`, `S34.6a`
- **Dependencies:** `T15`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:** `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/enforcement-matrix.md`, `CHANGELOG.md`, `specs/034-guard-multiline-commands/handoff.md`
- **Acceptance Criteria:**
  - [ ] The ADR amendment, the matrix and the changelog describe the second design (`S34.6a`).
  - [ ] The verification command of `T4` and every script of `S34.4d` exit `0` on the committed guard, and the output is saved for the next audit. A run that fails is recorded with its cause before it is repeated.
- **Verification Command:** the command of `T4`
- **Status:** `[ ] blocked` (waits for `T15`)
