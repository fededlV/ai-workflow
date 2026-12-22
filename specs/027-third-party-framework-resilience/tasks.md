# Implementation Tasks: `027-third-party-framework-resilience`

- **Spec Reference:** `specs/027-third-party-framework-resilience/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Bottom-up TDD (`Red -> Green -> Refactor`), reviewable vertical slices (`<= 400` authored changed lines per commit; split a larger slice into `a`/`b` commits with the same `Covers Spec IDs`). Upon human approval, mark ADR `0012` `Accepted`, commit the spec and ADR on branch `feat/027-third-party-framework-resilience`, and build in the sibling worktree `../ai-workflow-worktrees/spec-027`.
- **Verify Phase Exit Criterion (outside `tasks.md`):** After `T1`–`T6` are done, run `./bin/ai-workflow spec phase 027-third-party-framework-resilience Verify`, then `./bin/ai-workflow review audit 027-third-party-framework-resilience --evidence <file> --reviewer gemini`, where `<file>` is the saved `T6` output (`--run-verify` cannot pass in a sibling worktree, Spec 026 `A9`). `T7` runs after the merge.

---

## Task Breakdown

### `T1`: Policies and their validation
- **Covers Spec IDs:** `S27.1`, `S27.2`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: policies/**)`
- **Target Modules / Files:** two commits, each `<= 400` lines
  - `T1a`: `policies/tool-contracts.json` (new), its validator in `tests/validate_schemas.py`, `tests/test_tool_compat.sh` (new), `tests/run_all.sh`
  - `T1b`: `policies/ownership.json` (new), its validator, `tests/test_tool_compat.sh` (defect copies, `sync-links` comparison)
  - `tests/test_model_routing.sh`, `tests/test_agent_security.sh` (only if a policy fixture needs the new files)
- **Acceptance Criteria:**
  - [ ] `T1a` RED then GREEN: each defect copy of `S27.1a`, asserting exit `1` and the named defect; the real file validates; `S27.1b` passes, including `min` equal to `MIN_CBM_VERSION`.
  - [ ] `T1b` RED then GREEN: each defect copy of `S27.2a`; the real file validates and avoids the retired token of spec `A9`; `S27.2b` passes.
- **Verification Command:** `python3 -B tests/validate_schemas.py --policies && bash tests/test_tool_compat.sh && bash tests/test_model_routing.sh && bash tests/test_agent_security.sh`
- **Status:** `[ ] pending`

### `T2`: `ai-workflow compat` (offline)
- **Covers Spec IDs:** `S27.3`
- **Dependencies:** `T1`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-workflow)`
- **Target Modules / Files:** two commits, each `<= 400` lines, both with tests in `tests/test_tool_compat.sh`
  - `T2a`: `bin/lib/tool_compat.py` (new: policy loading, isolated runner, version check, output), `bin/ai-workflow` (`compat` dispatch and `help` row); `S27.3a`, `S27.3d`, `S27.3e`
  - `T2b`: `bin/lib/tool_compat.py` (contract probes, Engram round trip); `S27.3b`, `S27.3c`
- **Acceptance Criteria:**
  - [ ] RED: version cases, each contract defect, round-trip variants, side-effect snapshot, and usage errors, all with mock tools.
  - [ ] GREEN: standard library only; a timeout kills the process group; throwaway directories are removed on every path.
  - [ ] `./bin/ai-workflow compat` against the installed tools reports no `FAIL`; output recorded in `handoff.md`.
- **Verification Command:** `bash -n bin/ai-workflow && python3 -B -m py_compile bin/lib/tool_compat.py && bash tests/test_tool_compat.sh`
- **Status:** `[ ] pending`

### `T3`: Fix the false `CBM-HEALTH` warning
- **Covers Spec IDs:** `S27.5d`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/lib/codebase_memory_migrate.py)`
- **Target Modules / Files:**
  - `bin/lib/codebase_memory_migrate.py` (`probe_cbm_binary`: `config --help`, stdout plus stderr, instead of `config list`)
  - `tests/test_doctor.sh`, `tests/test_codebase_memory.sh` (mocks answer `config --help`)
- **Acceptance Criteria:**
  - [ ] RED: a mock whose `config list` hangs and fails reproduces the false warning.
  - [ ] GREEN: `PASS` for that mock, `WARN` when the key is not listed; migration tests pass.
- **Verification Command:** `python3 -B -m py_compile bin/lib/codebase_memory_migrate.py && bash tests/test_doctor.sh && bash tests/test_codebase_memory.sh`
- **Status:** `[ ] pending`

### `T4`: Doctor `TOOL-COMPAT` and `OWNERSHIP`
- **Covers Spec IDs:** `S27.5a`–`S27.5c`
- **Dependencies:** `T1`, `T2`, `T3` (same test files as `T3`)
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `bin/lib/doctor.py` (reuses the version check from `tool_compat.py`)
  - `tests/test_doctor.sh`, `tests/test_codebase_memory.sh`, `tests/test_agent_security.sh`, `tests/test_telemetry_budgets.sh` (in every doctor fixture, stubs for all five tools with versions read from the policy; valid ledgers and `installed_agents` in `state.json` where the test expects no warnings)
- **Acceptance Criteria:**
  - [ ] RED: every drift and non-drift case of `S27.5b`, version cases, unavailable policies, unchanged `HOME`.
  - [ ] GREEN: no existing assertion removed; no doctor test runs a host tool; the `< 1500` ms doctor test passes.
- **Verification Command:** `python3 -B -m py_compile bin/lib/doctor.py && bash tests/test_doctor.sh && bash tests/test_codebase_memory.sh && bash tests/test_agent_security.sh && bash tests/test_telemetry_budgets.sh`
- **Status:** `[ ] pending`

### `T5`: `ai-workflow compat --live`
- **Covers Spec IDs:** `S27.4a`–`S27.4c`
- **Dependencies:** `T2`
- **Route:** `worker`
- **Risk Tier:** `high (cross-agent delegation)`
- **Target Modules / Files:**
  - `bin/lib/tool_compat.py`
  - `prompts/reviewer/compat-probe.md` (new, `v1`)
  - `tests/test_tool_compat.sh` (mocks through `AI_DELEGATE_CLAUDE_BIN` and `AI_DELEGATE_AGY_BIN`)
- **Acceptance Criteria:**
  - [ ] RED: wrong nonce, missing `structured_output`, non-zero exit, changed repository, timeout, each `list-projects` case, and skips after an offline failure or for a missing tool.
  - [ ] GREEN: exactly one call per agent; the nonce is absent from prompt and arguments. The worker never runs `--live` with real tools.
- **Verification Command:** `python3 -B tests/validate_schemas.py --prompts && bash tests/test_t1_prompts.sh && bash tests/test_tool_compat.sh`
- **Status:** `[ ] pending`

### `T6`: Playbook, records, and full regression
- **Covers Spec IDs:** `S27.6`
- **Dependencies:** `T1`, `T2`, `T3`, `T4`, `T5`
- **Route:** `worker`
- **Risk Tier:** `low (docs) + regression run`
- **Target Modules / Files:**
  - `docs/playbooks/third-party-upgrades.md` (new), `docs/roadmap/ROADMAP.md`, `GLOSSARY.md`, `CHANGELOG.md`, `README.md`
  - `tests/test_tool_compat.sh` (playbook checks)
- **Acceptance Criteria:**
  - [ ] Playbook and records match `S27.6a` and `S27.6b`; upgrade commands are checked against each tool's own help or documentation.
  - [ ] The verification command exits `0`; its output is saved outside the repository for the audit.
- **Verification Command:** `bash -n install.sh && bash -n bin/ai-workflow && python3 -B tests/validate_schemas.py && git diff --exit-code 1d77268a1581221b337694db3f896d60aad861f4 -- GLOBAL_RULES.md rules && ( TMP_H="$(mktemp -d)" && trap 'rm -rf "$TMP_H"' EXIT && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" python3 -B tests/verify_budgets.py && for t in tests/test_*.sh; do [ "$t" = tests/test_t0_rdd_env.sh ] || HOME="$TMP_H" AI_WORKFLOW_ENGRAM=off AI_WORKFLOW_TELEMETRY=off PYTHONDONTWRITEBYTECODE=1 bash "$t" || exit 1; done )`
- **Status:** `[ ] pending`

### `T7`: Live check on the real machine
- **Covers Spec IDs:** `S27.4d`
- **Dependencies:** `T6`
- **Route:** `human-only` (spends model tokens and uses the real `HOME`)
- **Risk Tier:** `low (read-only)`
- **Target Modules / Files:** `None`
- **Acceptance Criteria:**
  - [ ] After the merge, the human runs the command, and the result is recorded in `handoff.md`.
- **Verification Command:** `ai-workflow compat --live; ai-workflow doctor --global`
- **Status:** `[ ] pending`
