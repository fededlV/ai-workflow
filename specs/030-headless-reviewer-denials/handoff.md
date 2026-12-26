# Handoff Log: `030-headless-reviewer-denials`

- **Spec:** `specs/030-headless-reviewer-denials/spec.md`
- **Tasks:** `specs/030-headless-reviewer-denials/tasks.md`
- **Current Phase:** `Complete`
- **Author Agent:** `claude`
- **Created:** `2026-12-26`

---

## 1. Handoff Status

- **Spec Status:** `Approved`
- **Completed Tasks:** `T1`–`T6`
- **Pending Tasks:** `None`

---

## 2. Spec-Challenge & Review Notes

- **`challenge-r1` (`gemini`, `2026-12-26`): `NOT_READY`.** Each finding was checked against the code and accepted:
  1. `compat --live` and `tested` are human-only: `S30.5b` has `Route: human-only`, and `T6` is split from `T5`.
  2. `compat-probe@v1` forbids the extra requests, so the probe could pass without making them: new `v2` (`S30.5c`), and result fields in `S30.5a`.
  3. `tests/test_t1_prompts.sh` expects `adversarial-diff-review@v5`: added to `T4`.
  4. Symlinks inside `.git` must not be followed: `S30.1c`.
  5. Worktree subdirectories, `--dry-run --worktree`, and `--deny-read` edge cases: `S30.1d`, `S30.2b`.
  6. `denied_actions` was not recorded: the key is absent from the JSON of all seven probe runs where a `deny` rule stopped a request (`A1` and the evidence below).
  7. `policies/tool-contracts.json` is a High-Risk Surface: `Tier` line and `T6`.

- **`challenge-r2` (`gemini`, `2026-12-26`): `READY`** (0 Blocking, 2 Important, 1 Minor). Carried as binding notes for Build; spec and tasks left unchanged so that the READY receipt stays current:
  1. Run `T4` after `T3`. `T4` also changes `@v5` to `@v6` in `tests/test_review_runner.sh` (lines 253 and 347) and runs that suite.
  2. `T5`: run `HOME=<throwaway> ./bin/ai-workflow sync-links` in each throwaway `HOME` before `tests/test_doctor.sh` and `tests/test_t4_skills.sh`.
  3. `T1`: keep `permissions.allow` in `--allow-read` order and sort only `permissions.deny`; add a case with `--deny-read` and no `--allow-read`.

- **`audit-r1` (`gemini`, `2026-12-26`): `PASS`** (0 Blocking, 1 NonBlocking), with prompt `v6` and the new deny rules in use. Follow-up, not applied because a later change makes the receipt stale: the `S30.2b` tests run with telemetry off, so they do not observe directly that a rejected `--deny-read` writes no telemetry.

### Build Notes (`2026-12-26`)

- **`T1`:** the read flags are validated before any side effect; the settings are built after the worktree exists, because `git worktree add` can add `.git/worktrees`.
- **`T3` script:** `/tmp/claude-1000/s/152809376468/scratchpad/apply_runner_impact_note.py <checkout root>`. In a copy of this branch without `.git` it applied 8 edits, a second run refused, `py_compile` passed and `tests/test_review_runner.sh` gave `78 passed, 0 failed`. On the branch without the script: `77 passed, 1 failed` (`S30.3a`, RED).
- **`T3`:** applied and committed by the human (`989cf6b`); the commit matches the script and `tests/test_review_runner.sh` gives `78 passed, 0 failed`.
- **`T4`:** `tests/test_lifecycle_templates.sh` also changed although it is not in Surfaces: `S12.4` pins the version of `adversarial-diff-review`.
- **`T5` regression:** 31 suites, four at a time, each in its own throwaway `HOME`, working tree unchanged. 28 passed at once. `test_ai_app_mobile_packs.sh`, `test_devops_cloud_guardrails.sh` and `test_sre_perf.sh` need `sync-links` in their `HOME` and passed with it; the second one also failed `S15.1` in the parallel run and passed in the repeat. `test_t0_rdd_env.sh` and `tests/run_all.sh` as a whole were not run. `validate_schemas.py` and `verify_budgets.py` exit `0`.
- **`T6` (`S30.5b`):** the human ran `./bin/ai-workflow compat --live --tool agy` in this worktree and committed `tested` `1.6.4` (`cfe032c`). Output:

  ```text
  NOTE: --live makes one model call per agent
  [PASS] agy version: 1.6.4 (last tested: 1.6.1)
  [PASS] agy help: --help
  [PASS] agy delegate: read a file and returned structured output
  ```

- **Verify deviation:** the audit uses `--evidence` instead of `--run-verify`, as in Spec 028: `tests/run_all.sh` stops at `test_t0_rdd_env.sh` because the live `~/.local/bin` links point at the `main` checkout. After the merge, run `bash tests/run_all.sh` in the `main` checkout.
- **`T4` waits for `T3`** although `tasks.md` lists only `T1` as its dependency (`challenge-r2`, note 1).

### Parent Evidence (`2026-12-26`)

Reviewers must not call MCP tools or read `.git/`; use this evidence instead.

- **Baseline Commit:** `main` is at `2199e6c92260b79e8524a299c1308a19ddb28969` with a clean tree before this draft. Only the three files of this spec are new.
- **Tool:** `agy --version` → `1.6.2`; `policies/tool-contracts.json` has `min` and `tested` at `1.6.1`.
- **Probes:** `agy --output-format json --mode plan --settings <json> -p <prompt>`, one run each, in an empty folder or a throwaway repository. Every run allowed at most `read_file(<repo>/.git/ai-workflow/audit-r2.patch)` and denied `command(*)`; all but the first also denied `mcp(*)`. "Cancelled" means an empty `response` plus `denied_actions`. In every case `agy` exited `0`. In every "Error returned" or "Both denied" row the envelope has no `denied_actions` key.

| Request | Extra deny rule | Result |
| :--- | :--- | :--- |
| `codebase-memory/list_projects` | none (no `mcp(*)`) | Cancelled |
| `codebase-memory/list_projects` | `mcp(*)` | Error returned, run finished |
| Missing `.git/ai-workflow/audit-r2.impact` | none | Cancelled |
| Missing `.git/ai-workflow/audit-r2.impact` | that exact path | Error returned, run finished |
| `.git/HEAD` | none | Cancelled |
| `.git/HEAD` | that exact path | Error returned, run finished |
| `.git/hooks/pre-commit.sample` | `read_file(<repo>/.git/hooks)` | Error returned, run finished |
| Granted patch and `.git/HEAD` | `read_file(<repo>/.git)` | Both denied, run finished |
| `<worktree>/.git` pointer file | none | Cancelled |
| `<worktree>/.git` pointer file | that exact path | Error returned, run finished |
| MCP, `.git/HEAD`, `.git/logs/HEAD` and the missing `.impact` in one run | all rules of `S30.1c` and `S30.2a` | Four errors returned, patch read, run finished |
| `/etc/hostname` | none | Content returned without a permission request |

- **Global settings:** `~/.gemini/antigravity-cli/settings.json` allows `mcp(codebase-memory/list_projects)`, and the call was still cancelled without `mcp(*)` in `deny`. Why that `allow` has no effect was not established.
- **Protected paths:** `hooks/pre-tool-guard.py` lines 22–36 list `bin/lib/review_runner.py`; `bin/ai-delegate` is not listed.
- **Follow-up outside this spec:** the last row shows that the reviewer can read at least one file outside the repository without a grant. The extent was not tested.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | gemini | gemini-4-carbon-high | 529dbf32-e9e1-408e-81fd-c0ad747dded5 | - | 2026-12-26 |
| challenge-r2 | gemini | gemini-4-carbon-high | d4862821-7e37-48df-a549-04d348be4cfe | - | 2026-12-26 |
| audit-r1 | gemini | gemini-4-carbon-high | 387f02d6-ad8b-4542-9de7-603973737504 | - | 2026-12-26 |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | architect/spec-challenge@v4 | - | gemini-4-carbon-high | - | NOT_READY |
| challenge-r2 | architect/spec-challenge@v4 | - | gemini-4-carbon-high | - | READY |
| audit-r1 | reviewer/adversarial-diff-review@v6 | - | gemini-4-carbon-high | - | PASS |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-26` | `claude` | Proposed: deny `.git` entries one by one and withhold the missing impact file with `--deny-read` | Measured: a prompt instruction alone leaves the run exposed, and denying all of `.git` blocks the granted files | `S30.1c`, `S30.2` |
| `2026-12-26` | `fede` | Approved Spec 030; the build runs in the sibling worktree `ai-workflow-worktrees/030-headless-reviewer-denials` | `~/.local/bin` links to the `main` checkout, so the live tools do not change during the build | `spec.md` |
| `2026-12-26` | `fede` | `S30.5b` and `T6` name `agy` `1.6.4` instead of `1.6.2` | `agy` was updated after the spec was approved, and `tested` must record the version that was really checked. The measurements in `A1` and section 4 stay at `1.6.2` | `S30.5b`, `T6` |
