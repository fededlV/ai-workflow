# Implementation Tasks: `026-mechanical-anti-hallucination`

- **Spec Reference:** `specs/026-mechanical-anti-hallucination/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Bottom-up TDD (`Red -> Green -> Refactor`), reviewable slices (`<= 400` authored changed lines per commit). Upon human approval, mark `docs/adr/0011-mechanical-anti-hallucination.md` `Status: Accepted`, commit the approved spec and ADR onto branch `feat/026-mechanical-anti-hallucination`, then build inside sibling worktree `../ai-workflow-worktrees/spec-026`. Protected files (`bin/lib/review_runner.py`, `bin/lib/review_gate.py`, spec `A6`) change only through the reviewed patches from `T4` and `T5`, applied by the human in `T6`. `T1` and `T3` are planned as two commits each (`a`/`b`); any other slice that exceeds `400` lines is split the same way, keeping its `Covers Spec IDs`.
- **Verify Phase Exit Criterion (outside `tasks.md`):** After `T1`–`T7` are `[x] done` and committed, run `./bin/ai-workflow spec phase 026-mechanical-anti-hallucination Verify`, then, from the worktree root, `./bin/ai-workflow review audit 026-mechanical-anti-hallucination --evidence <file> --reviewer gemini`, where `<file>` is the `T7` throwaway-`HOME` regression output saved with `mktemp` outside the repository (`--run-verify` cannot pass in a sibling worktree here, spec `A9`/`R3`). Repeat until `REVIEW_VERDICT: PASS`, then run `./bin/ai-workflow spec phase 026-mechanical-anti-hallucination Complete`.

---

## Task Breakdown

### `T1`: `ai-workflow spec lint`
- **Covers Spec IDs:** `S26.1`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-workflow)`
- **Target Modules / Files:**
  - `T1a`: `tests/test_spec_lint.sh` (new, RED), `tests/run_all.sh`
  - `T1b`: `bin/lib/spec_tools.py` (new: `lint` subcommand and the exact `S26.1` grammar), `bin/ai-workflow` (`cmd_spec` dispatch via `resolve_script_dir` and `python3 -B`, `help` rows)
- **Acceptance Criteria:**
  - [ ] `T1a` RED: fixture specs in a temporary git repo for every rule `SL01`–`SL14`, one defect per fixture, asserting exit `1`, the exact `<file>:<line>: <RULE>` prefix, and sort order; empty header value → `SL01`; §3 without leaves → `SL06`; group/leaf ID collision → `SL08`; range cases (valid letter range, group coverage, reversed range, gap in range, mixed prefixes → `SL11`); leaf with a parenthesized label; `--json` shape; usage errors → exit `2` with one `ERROR:` line; clean fixture → `LINT_OK`; `git status --porcelain --ignored` unchanged after lint.
  - [ ] `T1b` GREEN: standard library only, no network, no writes.
  - [ ] Dogfood: `./bin/ai-workflow spec lint 026-mechanical-anti-hallucination` exits `0`.
- **Verification Command:** `bash -n bin/ai-workflow && python3 -B -m py_compile bin/lib/spec_tools.py && bash tests/test_spec_lint.sh && ./bin/ai-workflow spec lint 026-mechanical-anti-hallucination`
- **Status:** `[ ] pending`

### `T2`: `ai-workflow spec phase`
- **Covers Spec IDs:** `S26.5`
- **Dependencies:** `T1`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-workflow)`
- **Target Modules / Files:**
  - `bin/lib/spec_tools.py` (`phase` subcommand; inserts `str(Path(__file__).resolve().parent)` into `sys.path`, then imports `review_runner` for `Spec`, `read_receipt`, `challenge_hash`, `content_hash`, `OPPOSITE`, and `review_gate` for `parse_tasks`, all read-only)
  - `bin/ai-workflow` (`spec phase` routing and help)
  - `tests/test_spec_phase.sh` (new), `tests/run_all.sh`
- **Acceptance Criteria:**
  - [ ] RED: every allowed transition in `S26.5a` with fixture receipts written in the runner's format (current, stale, same-vendor, and wrong-verdict variants); every refusal in `S26.5b`, including an unresolvable Baseline Commit for `Verify → Complete`; usage and help cases in `S26.5c`; byte-identical `handoff.md` on refusal and only the `Current Phase` line changed on success (`cmp` against an expected copy); file mode preserved.
  - [ ] GREEN: atomic write; never touches `Status`/`Approved By`/`Approval Date`.
- **Verification Command:** `bash -n bin/ai-workflow && python3 -B -m py_compile bin/lib/spec_tools.py && bash tests/test_spec_phase.sh && bash tests/test_spec_lint.sh`
- **Status:** `[ ] pending`

### `T3`: Verdict schemas, prompt versions, `ai-delegate --json-schema`
- **Covers Spec IDs:** `S26.3a`, `S26.3b`, `S26.3e`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-delegate, policies/**)`
- **Target Modules / Files:**
  - `T3a`: `policies/review-verdict-challenge.schema.json`, `policies/review-verdict-audit.schema.json` (new); `tests/validate_schemas.py` (`validate_verdict_schemas`: `A1` keyword subset, every property required, `additionalProperties: false` on every object); `prompts/architect/spec-challenge.md` (`v4`), `prompts/reviewer/adversarial-diff-review.md` (`v5`); `tests/test_t1_prompts.sh` (expected `@v4`/`@v5` and the structured-output contract)
  - `T3b`: `bin/ai-delegate` (`--json-schema <file>` validated during argument parsing, argv placement, `structured_output` extraction, `EMPTY_RESPONSE` exemption, `SCHEMA_MISSING` after existing statuses); `tests/test_ai_delegate_schema.sh` (new), `tests/run_all.sh`
- **Acceptance Criteria:**
  - [ ] `T3a` RED then GREEN: schema validator negative copies (`S26.3a`); prompt `current` versions, unchanged earlier versions, updated `test_t1_prompts.sh` (`S26.3e`).
  - [ ] `T3b` RED then GREEN: mock `claude`/`agy` argv and stdout; invalid schema file → exit `2` with zero CLI calls and no handoff/telemetry write; `CLAUDE_ERROR`/`READ_DENIED`/non-`SUCCESS` precedence over `SCHEMA_MISSING`; object `structured_output` with empty `result`/`response` → success; missing `structured_output` → exit `7` (`S26.3b`). Existing delegate suites pass unchanged.
- **Verification Command:** `bash -n bin/ai-delegate && python3 -B tests/validate_schemas.py --policies && python3 -B tests/validate_schemas.py --prompts && bash tests/test_t1_prompts.sh && bash tests/test_ai_delegate_schema.sh && for t in tests/test_*delegate*.sh; do bash "$t" || exit 1; done`
- **Status:** `[ ] pending`

### `T4`: Tests plus reviewed patch A for `review_runner.py` (preflight order, lint gate, structured verdicts)
- **Covers Spec IDs:** `S26.2`, `S26.3c`, `S26.3d`
- **Dependencies:** `T1`, `T3`
- **Route:** `worker` *(protected path: writes tests and a patch file; never edits `review_runner.py`)*
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_runner.py)`
- **Target Modules / Files:**
  - `tests/test_review_runner.sh`: new RED cases; existing mock CLIs return `structured_output` envelopes; `Approved` fixtures get real `Approved By`/`Approval Date` values; prompt version assertions move to `@v4`/`@v5` (spec `R7`)
  - `tests/test_review_gate.sh`: mock `agy`/`claude` return `structured_output` envelopes; `mk_spec` fixtures become lint-clean (approval fields, `Author Agent`, §3 leaves covered by tasks); no decision assertion changes
  - Patch A `$(mktemp --suffix=.patch)` for `bin/lib/review_runner.py` (path recorded in `handoff.md` §1)
- **Acceptance Criteria:**
  - [ ] RED cases for `S26.2a`/`S26.2b` (zero mock calls, no marker, exit `8`/`2`, and the existing Tier/Status/Baseline/round-limit cases still exit `2`/`9`), `S26.3c` (schema flag, `<kind>-r<N>.json`, rendering, unchanged receipts and rounds), and each `S26.3d` case (exit `7`, one line, no traceback, no receipt change, marker kept, `.invalid.json`).
  - [ ] Patch A: the `S26.2` preflight order; lint subprocess (`<BIN>/ai-workflow spec lint <slug> --json`, spec `A7`) with output shape check; `--json-schema` in `delegate()`; `parse_structured(kind, text, criteria)` (shape re-check, then consistency) replacing `parse_verdict`; rendering; `.json`/`.invalid.json` persistence. `<= 400` changed lines; `git apply --check` succeeds on the worktree.
  - [ ] Parent applies patch A in a disposable copy of the worktree (`cp -a` into `mktemp -d`, then `rm -rf "$COPY/.git" && git -C "$COPY" init -q`) and runs the verification command there: GREEN; the real worktree stays RED until `T6`.
- **Verification Command (in the disposable copy):** `git apply "$PATCH_A" && python3 -B -m py_compile bin/lib/review_runner.py && bash tests/test_review_runner.sh && bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T5`: Tests plus reviewed patch B for `review_runner.py` and `review_gate.py` (`--run-verify`, gate wording)
- **Covers Spec IDs:** `S26.4`, `S26.6a`
- **Dependencies:** `T4`
- **Route:** `worker` *(protected paths: writes tests and a patch file; never edits the protected files)*
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_runner.py, bin/lib/review_gate.py)`
- **Target Modules / Files:**
  - `tests/test_review_runner.sh`, `tests/test_review_gate.sh` (new RED cases)
  - Patch B `$(mktemp --suffix=.patch)` on top of patch A (path recorded in `handoff.md` §1)
- **Acceptance Criteria:**
  - [ ] RED cases for `S26.4a` (bullet form with baseline-vs-working-tree `AGENTS.md`; table form with `justfile`, with only `Makefile`, and with neither), `S26.4b` (each refusal, a marker file proving no command ran, a `--yolo` fixture command denied by the guard), `S26.4c` (failing command, `sleep 30 & wait` with `AI_WORKFLOW_VERIFY_TIMEOUT=1` returning within `10` s, zero mock calls, `verify-latest.log` contents), `S26.4d` (evidence layout, truncation, receipt `evidence` values, corrupt `evidence` value), `S26.4e` (tree change); `S26.6a` reminder texts.
  - [ ] Patch B: `--run-verify` (`--evidence` becomes optional); `git show <baseline>:AGENTS.md` parsing of both formats; guard check of every command before the first runs; sequential `bash -c` with `start_new_session=True`, `os.killpg(..., SIGKILL)` on timeout, output caps; `verify-latest.log`; evidence composition; before/after audit hash; receipt `evidence` key and `read_receipt` validation; the two reminder sentences in `review_gate.py`. `<= 400` changed lines; `git apply --check` succeeds after patch A.
  - [ ] Parent applies patches A then B in a fresh disposable copy (same steps as `T4`) and runs the verification command there: GREEN.
- **Verification Command (in the disposable copy):** `git apply "$PATCH_A" && git apply "$PATCH_B" && python3 -B -m py_compile bin/lib/review_runner.py bin/lib/review_gate.py && bash tests/test_review_runner.sh && bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T6`: Apply the reviewed patches A and B
- **Covers Spec IDs:** `S26.2`, `S26.3c`, `S26.3d`, `S26.4`, `S26.6a`
- **Dependencies:** `T5`
- **Route:** `human-only` (`hooks/pre-tool-guard.py` self-protection)
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_runner.py, bin/lib/review_gate.py)`
- **Acceptance Criteria:**
  - [ ] Human runs `git apply` for patch A then patch B in the worktree and commits each as its own Conventional Commit.
- **Verification Command:** `python3 -B -m py_compile bin/lib/review_runner.py bin/lib/review_gate.py && bash tests/test_review_runner.sh && bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T7`: Skills, records, and full regression
- **Covers Spec IDs:** `S26.6b`, `S26.7`
- **Dependencies:** `T2`, `T6`
- **Route:** `worker`
- **Risk Tier:** `medium (skills and records; no High-Risk Surface)`
- **Target Modules / Files:**
  - `plugins/sdlc-studio/skills/sdlc-intake-and-spec/SKILL.md`, `plugins/sdlc-studio/skills/sdlc-orchestrator/SKILL.md`
  - `docs/adr/0011-mechanical-anti-hallucination.md`, `docs/roadmap/ROADMAP.md`, `GLOSSARY.md`, `CHANGELOG.md`, `README.md`
- **Acceptance Criteria:**
  - [ ] Skill wording per `S26.6b` within budgets and with no `>= 50`-char duplication against `GLOBAL_RULES.md`.
  - [ ] Records per `S26.7a`.
  - [ ] Full regression: the verification command below exits `0`; its output is saved to a `mktemp` file outside the repository for the Verify-phase `--evidence`.
- **Verification Command:** `bash -n install.sh && bash -n bin/ai-workflow && bash -n bin/ai-delegate && python3 -B tests/validate_schemas.py && ( TMP_H="$(mktemp -d)" && trap 'rm -rf "$TMP_H"' EXIT && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" python3 -B tests/verify_budgets.py && for t in tests/test_*.sh; do [ "$t" = tests/test_t0_rdd_env.sh ] || HOME="$TMP_H" AI_WORKFLOW_ENGRAM=off AI_WORKFLOW_TELEMETRY=off PYTHONDONTWRITEBYTECODE=1 bash "$t" || exit 1; done )`
- **Status:** `[ ] pending`
