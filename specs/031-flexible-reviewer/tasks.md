# Implementation Tasks: `031-flexible-reviewer`

- **Spec Reference:** `specs/031-flexible-reviewer/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Red-Green on branch `feat/031-flexible-reviewer` (one commit per task, `<= 400` authored changed lines). `bin/lib/review_runner.py` and `bin/lib/review_gate.py` change only through the human-applied scratch script in `T6` (spec `A6`).
- **Verify Phase Exit Criterion (outside `tasks.md`):** After `T1`–`T8` are `[x] done` and committed, run `ai-workflow spec phase 031-flexible-reviewer Verify` and `ai-workflow review audit 031-flexible-reviewer --reviewer auto --evidence <file>` until `REVIEW_VERDICT: PASS`. The file has the output of the `T8` verification command. `--run-verify` cannot pass before the merge: `T8` changes `rules/claude-workflow-block.md`, and the live `~/.claude/CLAUDE.md` keeps the old copy until the human runs `sync-links`. After the merge, the human runs `sync-links` and `bash tests/run_all.sh` in the `main` checkout.

---

## Task Breakdown

### `T1`: Models by kind of review
- **Covers Spec IDs:** `S31.1a`–`S31.1c`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surfaces: policies/**, bin/ai-delegate)`
- **Target Modules / Files:** `policies/model-routing.json`, `bin/ai-delegate`, `prompts/architect/spec-challenge.md` (`model_targets` only), `tests/validate_schemas.py`, `tests/test_model_routing.sh`, `tests/test_t2_ai_delegate.sh`, `tests/test_review_runner.sh`
- **Acceptance Criteria:**
  - [ ] RED first: one case per prompt, tier and agent, one invalid policy per condition of `S31.1c`, and the fallback to `routes` for a tier or agent that is left out.
  - [ ] Existing assertions that expect Carbon high or Opus high for challenges or Tier 2 audits are updated; those for Tier 3 audits are unchanged.
- **Verification Command:** `python3 -B tests/validate_schemas.py && bash tests/test_model_routing.sh && bash tests/test_t2_ai_delegate.sh && bash tests/test_review_runner.sh`
- **Status:** `[ ] pending`

### `T2`: Exit code `6` for a used-up quota
- **Covers Spec IDs:** `S31.2a`–`S31.2c`
- **Dependencies:** `T1`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-delegate)`
- **Target Modules / Files:** `bin/ai-delegate`, `tests/test_t2_ai_delegate.sh`, `tests/test_ai_delegate_schema.sh`
- **Acceptance Criteria:**
  - [ ] RED first, with mock agents that return the errors of spec `A2` and `A3`, in plan, edit and schema mode.
  - [ ] Regression guards for `S31.2c`: a review that discusses quotas, a `500` error and an empty response.
  - [ ] `ai-delegate --help` documents exit code `6`.
- **Verification Command:** `bash -n bin/ai-delegate && bash tests/test_t2_ai_delegate.sh && bash tests/test_ai_delegate_schema.sh`
- **Status:** `[ ] pending`

### `T3`: Token use in telemetry and metrics
- **Covers Spec IDs:** `S31.7a`, `S31.7b`
- **Dependencies:** `T2`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-delegate)`
- **Target Modules / Files:** `bin/ai-delegate`, `bin/lib/telemetry.py`, `bin/lib/metrics.py`, `tests/test_telemetry_budgets.sh`
- **Acceptance Criteria:**
  - [ ] RED first: both envelopes, missing and invalid values, `--record-only`, and a log that mixes old and new records.
  - [ ] The closed list of telemetry keys and its test name the six new fields.
- **Verification Command:** `bash -n bin/ai-delegate && bash tests/test_telemetry_budgets.sh && bash tests/test_t2_ai_delegate.sh`
- **Status:** `[ ] pending`

### `T4`: Quota check
- **Covers Spec IDs:** `S31.3a`, `S31.3b`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: policies/**)`
- **Target Modules / Files:** `bin/lib/quota.py`, `policies/tool-contracts.json` (a token-free probe of `agy usage --help`; `min` and `tested` unchanged), `tests/test_quota.sh`, `tests/run_all.sh`, `tests/test_tool_compat.sh`
- **Acceptance Criteria:**
  - [ ] RED first with a mock `agy`: both sides of `0.05`, the weekly and the 5-hour bucket, a missing `reset_time`, and every condition of `S31.3b`.
  - [ ] It finds `agy` in the same order as `ai-delegate`, `AI_DELEGATE_AGY_BIN` included.
- **Verification Command:** `bash tests/test_quota.sh && bash tests/test_tool_compat.sh && python3 -B tests/validate_schemas.py`
- **Status:** `[ ] pending`

### `T5`: Runner and gate tests (RED) and scratch edit script
- **Covers Spec IDs:** `S31.4a`–`S31.4e`, `S31.5c`–`S31.5e`, `S31.6a`–`S31.6c`
- **Dependencies:** `T1`, `T2`, `T4`
- **Route:** `worker` *(protected paths: tests plus a scratch script; never edits `review_runner.py` or `review_gate.py`)*
- **Risk Tier:** `high (High-Risk Surfaces: bin/lib/review_runner.py, bin/lib/review_gate.py)`
- **Target Modules / Files:** `tests/test_review_runner.sh`, `tests/test_review_gate.sh`, `tests/test_hooks.sh` (committed RED); scratch script `apply_flexible_reviewer.py` in the session scratchpad (path recorded in `handoff.md`)
- **Acceptance Criteria:**
  - [ ] RED cases for each criterion; `S31.5d` and `S31.5e` are regression guards. The `S22.2b` assertions that reject a same-vendor receipt or name a vendor are updated.
  - [ ] One function in `review_runner.py` classifies a passing receipt as other vendor, own vendor, or own vendor that needs confirmation; the gate and `spec_tools.py` share it and act on it as `S31.5` and `S31.6` say.
  - [ ] The script refuses to run unless each of its edits matches exactly once.
  - [ ] In a disposable copy of the repository without `.git`, the script applies, `py_compile` passes, and both suites are GREEN.
- **Verification Command:** `bash tests/test_hooks.sh && bash tests/test_review_runner.sh && bash tests/test_review_gate.sh` (the last two are RED until `T6`)
- **Status:** `[ ] pending`

### `T6`: Apply the scratch script
- **Covers Spec IDs:** `S31.4a`–`S31.4e`, `S31.5c`, `S31.5e`, `S31.6a`–`S31.6c`
- **Dependencies:** `T5`
- **Route:** `human-only` (`hooks/pre-tool-guard.py` self-protection)
- **Risk Tier:** `high (High-Risk Surfaces: bin/lib/review_runner.py, bin/lib/review_gate.py)`
- **Target Modules / Files:** `bin/lib/review_runner.py`, `bin/lib/review_gate.py`
- **Acceptance Criteria:**
  - [ ] Human runs the script, then the verification command, and commits `feat(review): choose the reviewer and switch on quota`.
- **Verification Command:** `python3 -B -m py_compile bin/lib/review_runner.py bin/lib/review_gate.py && bash tests/test_review_runner.sh && bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T7`: Phase transitions with same-vendor receipts
- **Covers Spec IDs:** `S31.5a`, `S31.5b`, `S31.5e`
- **Dependencies:** `T6`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-workflow)`
- **Target Modules / Files:** `bin/lib/spec_tools.py`, `bin/ai-workflow` (help text for `--reviewer auto` and `review confirm`), `tests/test_spec_phase.sh`
- **Acceptance Criteria:**
  - [ ] RED first: both tiers, both authors, confirmed and unconfirmed. The two assertions that expect `same vendor` refusals are updated.
- **Verification Command:** `bash -n bin/ai-workflow && bash tests/test_spec_phase.sh && bash tests/test_spec_lint.sh`
- **Status:** `[ ] pending`

### `T8`: Rules, documentation and offline regression
- **Covers Spec IDs:** `S31.8a`, `S31.8b`
- **Dependencies:** `T3`, `T7`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surfaces: GLOBAL_RULES.md, rules/**)`
- **Target Modules / Files:** `GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `GLOSSARY.md`, `templates/GLOSSARY.md`, `templates/GEMINI.md`, the four skills of `S31.8a`, `docs/adr/0013-flexible-reviewer.md`, `docs/enforcement-matrix.md`, `README.md`, `CHANGELOG.md`, `tests/test_model_routing.sh`, `tests/test_t4_skills.sh`
- **Acceptance Criteria:**
  - [ ] RED first: a text check that fails while a file of `S31.8a` calls the other vendor mandatory.
  - [ ] The verification command exits `0`: every suite except `test_t0_rdd_env.sh`, each in its own throwaway `HOME`, four at a time. `test_hooks.sh` and `test_devops_cloud_guardrails.sh` measure latency, so they run last and alone. The output is saved outside the repository for the audit.
  - [ ] No live `sync-links` or `install.sh` is run.
- **Verification Command:** `python3 -B tests/validate_schemas.py && R='H=$(mktemp -d); L=$(mktemp); export HOME=$H AI_WORKFLOW_ENGRAM=off AI_WORKFLOW_TELEMETRY=off PYTHONDONTWRITEBYTECODE=1; r=0; ./bin/ai-workflow sync-links >/dev/null || r=1; case {} in *.py) python3 -B {} ;; *) bash {} ;; esac >$L 2>&1 || r=1; tail -n 2 $L; echo "{} rc=$r log=$L"; rm -rf "$H"; exit $r' && ls tests/test_*.sh tests/verify_budgets.py | grep -vE 'test_(t0_rdd_env|hooks|devops_cloud_guardrails)' | xargs -P 4 -I{} bash -c "$R" && printf '%s\n' tests/test_hooks.sh tests/test_devops_cloud_guardrails.sh | xargs -P 1 -I{} bash -c "$R"`
- **Status:** `[ ] pending`
