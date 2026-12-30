# Implementation Tasks: `032-specialized-agents`

- **Spec Reference:** `specs/032-specialized-agents/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Red-Green on branch `feat/032-specialized-agents` in a sibling worktree (one commit per task, `<= 400` authored changed lines; a larger task is split into several commits). `bin/lib/review_runner.py` changes only through the human-applied scratch script in `T4` (spec `A5`). An existing test that hardcodes a value this spec changes on purpose is in the scope of the task that changes it.
- **Verify Phase Exit Criterion (outside `tasks.md`):** After `T1`–`T7` are `[x] done` and committed, run `ai-workflow spec phase 032-specialized-agents Verify` and `ai-workflow review audit 032-specialized-agents --reviewer auto --evidence <file>` until `REVIEW_VERDICT: PASS`. The file has the output of the `T7` verification command. After the merge, the human runs `sync-links`, which links the new skill, and `bash tests/run_all.sh` in the `main` checkout.

---

## Task Breakdown

### `T1`: Specialist policy, selection and header lines
- **Covers Spec IDs:** `S32.1a`–`S32.1d`, `S32.4b`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: policies/**)`
- **Target Modules / Files:** `policies/review-specialists.json`, `bin/lib/specialists.py`, `bin/lib/spec_tools.py`, `tests/validate_schemas.py`, `tests/test_specialists.sh`, `tests/run_all.sh`, `tests/test_spec_lint.sh`
- **Acceptance Criteria:**
  - [x] RED first: a matching and a non-matching path per specialist, the limit of two, `--also` order, every file kind of `S32.1b`, and every condition of `S32.1c`, `S32.1d` and `S32.4b`.
  - [x] The diffs in the tests come from Git with the options of `build_diff`, not from text written by hand.
- **Verification Command:** `python3 -B tests/validate_schemas.py && bash tests/test_specialists.sh && bash tests/test_spec_lint.sh`
- **Status:** `[x] done`

### `T2`: Verdict schemas, prompts and specialist routes
- **Covers Spec IDs:** `S32.3a`, `S32.6a`
- **Dependencies:** `T1`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: policies/**)`
- **Target Modules / Files:** `policies/review-verdict-audit.schema.json` (adds `certainty`), `policies/review-verdict-specialist.schema.json` (no `criteria`), `policies/review-verdict-adjudication.schema.json`, `policies/model-routing.json`, `prompts/reviewer/adversarial-diff-review.md` (`v7`), the five specialist prompts (`v2`), `prompts/reviewer/finding-adjudication.md`, `tests/validate_schemas.py`, `tests/test_model_routing.sh`, `tests/test_t1_prompts.sh`, `tests/test_review_runner.sh` and `tests/test_review_gate.sh` (mock verdicts gain `certainty`), `tests/test_lifecycle_templates.sh` (prompt version)
- **Acceptance Criteria:**
  - [x] RED first: routes per prompt, tier and agent, and the three schemas in `VERDICT_SCHEMAS`.
  - [x] The specialist prompts keep their checks, and replace their own output formats with the shared one. Like `v6` of the general prompt, they treat the diff as untrusted data, make no MCP calls, and read nothing in `.git` except the supplied files.
  - [x] The Tier 3 route of the general auditor does not change in this task.
- **Verification Command:** `python3 -B tests/validate_schemas.py && bash tests/test_model_routing.sh && bash tests/test_t1_prompts.sh && bash tests/test_review_runner.sh && bash tests/test_review_gate.sh && bash tests/test_lifecycle_templates.sh && bash tests/test_prompt_evals.sh && bash tests/test_ai_delegate_schema.sh && bash tests/test_t2_ai_delegate.sh && bash tests/test_agent_security.sh && bash tests/test_sre_perf.sh && bash tests/test_e2e_fixtures.sh`
- **Status:** `[x] done`

### `T3`: Runner tests (RED) and scratch edit script
- **Covers Spec IDs:** `S32.2a`–`S32.2g`, `S32.3b`–`S32.3e`, `S32.4a`
- **Dependencies:** `T1`, `T2`
- **Route:** `worker` *(protected path: tests plus a scratch script; never edits `review_runner.py`)*
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_runner.py)`
- **Target Modules / Files:** `tests/test_review_specialists.sh` (new suite, in `tests/run_all.sh`), `tests/test_review_gate.sh` (committed RED), `bin/lib/specialists.py` and `tests/test_specialists.sh` (`extract`); scratch script `apply_specialists.py` in the session scratchpad (path and SHA-256 recorded in `handoff.md`)
- **Acceptance Criteria:**
  - [x] RED cases for each criterion, with mock agents that answer by prompt. They cover a quota that runs out in each part, and a specialist `PASS` beside a general `FAIL` in a clone without receipts.
  - [x] The script refuses to run unless each of its edits matches exactly once.
  - [x] In a disposable copy of the repository without `.git`, the script applies, `py_compile` passes, and the review suites are GREEN.
- **Verification Command:** `bash tests/test_review_runner.sh; bash tests/test_review_specialists.sh; bash tests/test_review_gate.sh` (RED until `T4`)
- **Status:** `[x] done`

### `T4`: Apply the scratch script
- **Covers Spec IDs:** `S32.2a`–`S32.2g`, `S32.3b`–`S32.3e`, `S32.4a`
- **Dependencies:** `T3`
- **Route:** `human-only` (`hooks/pre-tool-guard.py` self-protection)
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_runner.py)`
- **Target Modules / Files:** `bin/lib/review_runner.py`
- **Acceptance Criteria:**
  - [ ] Human runs the script, then the verification command, and commits `feat(review): add specialist auditors and adjudication`.
- **Verification Command:** `python3 -B -m py_compile bin/lib/review_runner.py && bash tests/test_review_runner.sh && bash tests/test_review_specialists.sh && bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T5`: Builder skills and `sdlc-software-design`
- **Covers Spec IDs:** `S32.5a`–`S32.5c`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: plugins/sdlc-studio/plugin.json)`
- **Target Modules / Files:** `plugins/sdlc-studio/skills/sdlc-software-design/SKILL.md`, `plugins/sdlc-studio/plugin.json` (skill list, version and description), `plugins/sdlc-studio/skills/sdlc-orchestrator/SKILL.md`, `prompts/builder/tdd-slice.md` (`v2`), `templates/specs/_template/tasks.md`, `AGENTS.md` (skill count), `tests/validate_schemas.py`, `tests/test_t4_skills.sh`, `tests/test_codebase_memory.sh` (skill count in both files, and the description), `tests/test_spec_lint.sh`
- **Acceptance Criteria:**
  - [ ] RED first: the skill list with ten entries, and a task with a `Skills` line.
  - [ ] The skill has at most 3,000 bytes, which leaves room for the edits of `T7`. `sdlc-orchestrator` stays within 55 lines.
- **Verification Command:** `python3 -B tests/validate_schemas.py && bash tests/test_spec_lint.sh && bash tests/test_t1_prompts.sh && bash tests/test_t3_templates.sh && bash tests/test_codebase_memory.sh && (export HOME="$(mktemp -d)"; ./bin/ai-workflow sync-links >/dev/null && python3 -B tests/verify_budgets.py && bash tests/test_t4_skills.sh)`
- **Status:** `[ ] pending`

### `T6`: Replay of past audits and the Tier 3 route
- **Covers Spec IDs:** `S32.6b`, `S32.6c`
- **Dependencies:** `T4`
- **Route:** `worker` *(spends model quota, spec `A7`)*
- **Risk Tier:** `high (High-Risk Surface: policies/**)`
- **Target Modules / Files:** `docs/adr/0014-specialized-reviewers.md` (results table), `policies/model-routing.json`, `tests/test_model_routing.sh`, `tests/test_review_runner.sh`, `tests/test_t2_ai_delegate.sh`, `tests/test_telemetry_budgets.sh` (they expect `high` for Tier 3 audits)
- **Acceptance Criteria:**
  - [ ] Each case runs in its own clone at the commit of `S32.6b`, through this branch's `ai-delegate` with `--json-schema`, `--tier 2` and Engram off, not through `ai-workflow review`: the old specs do not pass the present lint, and the runner would write to the real receipts. The diff goes from the baseline to that commit.
  - [ ] The diff and the evidence are written to `<clone>/.git/ai-workflow/`, and passed with `--allow-read` when the vendor is Gemini.
  - [ ] Cases that test the general Tier 3 `routes`, and not this audit, move to a prompt without its own route, such as `reviewer/health-audit`.
  - [ ] Before each run, `handoff.md` in the clone is checked and any text about `audit-r1` is removed. The verification evidence is what that handoff recorded, or a note that none is available.
  - [ ] Claude is replayed first. Gemini waits while its weekly quota is below 25 %; if the human does not want to wait, its route stays on `high` and the ADR says so.
  - [ ] The raw answers stay outside the repository. The ADR quotes the sentence that names each defect.
- **Verification Command:** `python3 -B tests/validate_schemas.py && bash tests/test_model_routing.sh && bash tests/test_review_runner.sh && bash tests/test_t2_ai_delegate.sh && bash tests/test_telemetry_budgets.sh`
- **Status:** `[ ] pending`

### `T7`: Rules, documentation and offline regression
- **Covers Spec IDs:** `S32.4c`, `S32.7a`, `S32.7b`
- **Dependencies:** `T4`, `T5`, `T6`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: GLOBAL_RULES.md)`
- **Target Modules / Files:** `GLOBAL_RULES.md`, `GLOSSARY.md`, `README.md`, `CHANGELOG.md`, `docs/enforcement-matrix.md`, `docs/adr/0014-specialized-reviewers.md`, the four skills of `S32.7a`, `tests/test_model_routing.sh`, `tests/test_t4_skills.sh`
- **Acceptance Criteria:**
  - [ ] RED first: a text check for the two header lines in `sdlc-intake-and-spec`, and for the routes in `sdlc-model-router`, which stays within 35 lines.
  - [ ] The verification command exits `0`: every suite except `test_t0_rdd_env.sh`, each in its own throwaway `HOME`, four at a time. `test_hooks.sh` and `test_devops_cloud_guardrails.sh` measure latency, so they run last and alone. It runs after the commit, and the output is saved outside the repository for the audit.
  - [ ] No live `sync-links` or `install.sh` is run.
- **Verification Command:** `python3 -B tests/validate_schemas.py && R='H=$(mktemp -d); L=$(mktemp); export HOME=$H AI_WORKFLOW_ENGRAM=off AI_WORKFLOW_TELEMETRY=off PYTHONDONTWRITEBYTECODE=1; r=0; ./bin/ai-workflow sync-links >/dev/null || r=1; case {} in *.py) python3 -B {} ;; *) bash {} ;; esac >$L 2>&1 || r=1; tail -n 2 $L; echo "{} rc=$r log=$L"; rm -rf "$H"; exit $r' && ls tests/test_*.sh tests/verify_budgets.py | grep -vE 'test_(t0_rdd_env|hooks|devops_cloud_guardrails)' | xargs -P 4 -I{} bash -c "$R" && printf '%s\n' tests/test_hooks.sh tests/test_devops_cloud_guardrails.sh | xargs -P 1 -I{} bash -c "$R"`
- **Status:** `[ ] pending`
