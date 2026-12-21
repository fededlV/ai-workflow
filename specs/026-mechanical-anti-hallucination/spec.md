# Specification: `026-mechanical-anti-hallucination`

- **Change ID:** `026-mechanical-anti-hallucination`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-workflow`, `bin/ai-delegate`, `bin/lib/review_runner.py`, `bin/lib/review_gate.py`, `policies/**`)
- **Surfaces:** `bin/ai-workflow`, `bin/ai-delegate`, `bin/lib/spec_tools.py` (new), `bin/lib/review_runner.py`, `bin/lib/review_gate.py`, `policies/review-verdict-challenge.schema.json` (new), `policies/review-verdict-audit.schema.json` (new), `prompts/architect/spec-challenge.md`, `prompts/reviewer/adversarial-diff-review.md`, `plugins/sdlc-studio/skills/sdlc-intake-and-spec/SKILL.md`, `plugins/sdlc-studio/skills/sdlc-orchestrator/SKILL.md`, `tests/validate_schemas.py`, `tests/test_spec_lint.sh` (new), `tests/test_spec_phase.sh` (new), `tests/test_ai_delegate_schema.sh` (new), `tests/test_t1_prompts.sh`, `tests/test_review_runner.sh`, `tests/test_review_gate.sh`, `tests/run_all.sh`, `docs/adr/0011-mechanical-anti-hallucination.md`, `docs/roadmap/ROADMAP.md`, `GLOSSARY.md`, `CHANGELOG.md`, `README.md`
- **Product Brief:** `docs/roadmap/ROADMAP.md` (§9 Post-v3.3 Roadmap — Spec 026, formerly Phase 3 / Spec 024 in ADR 0008) & `docs/adr/0011-mechanical-anti-hallucination.md`
- **Status:** `Approved`
- **Approved By:** `Federico de la Vega`
- **Approval Date:** `2026-12-21`
- **Review Gate:** `auto`
- **Baseline Commit:** `8d1ef7af3dd2000694bdc02956339f2d0aa8d13a`
- **Created:** `2026-12-20`

---

## 1. Objective

Today every safety property of a review rests on text an LLM wrote or an agent assembled:

1. **Structure is checked by tokens.** A spec with a missing `Then`, a duplicate `S#`, or a criterion no task covers is only caught by a paid cross-vendor Spec-Challenge round, which also counts toward the 3-round limit.
2. **Evidence is self-reported.** `review audit --evidence <file>` accepts whatever the authoring agent saved. Nothing proves the verification commands ran, ran on this tree, or passed.
3. **Verdicts are parsed from prose.** `parse_verdict` reads one last line. A reviewer can print `REVIEW_VERDICT: PASS` next to an unmet criterion or a Blocking finding, and the runner cannot tell; nothing checks that every `S#` was assessed.
4. **Phases are hand-edited.** `Current Phase` in `handoff.md` drives the Stop gate, but any agent can jump from `Build` to `Complete` with no check that tasks are done or that receipts exist.

**Outcome:** four deterministic mechanisms, `0` LLM tokens each:

- `ai-workflow spec lint <slug>`: a structural linter for `spec.md`/`tasks.md`/`handoff.md`. `review challenge` and `review audit` refuse to call a reviewer while it fails.
- `review audit --run-verify`: the runner itself executes the project's verification commands from `AGENTS.md` at the Baseline Commit, refuses to call a reviewer when any fails, and hands the reviewer runner-captured evidence.
- Strict structured verdicts: the runner passes a JSON Schema (`policies/review-verdict-*.schema.json`) through `ai-delegate --json-schema`, reads the CLI's `structured_output`, and rejects verdicts that are malformed, contradict their own findings, or skip a spec criterion.
- `ai-workflow spec phase <slug> <Phase>`: the sanctioned way to move `Current Phase`, refusing transitions whose preconditions (lint, approval, task completion, current cross-vendor receipts) are not met.

---

## 2. Assumptions & Preconditions

- `A1` **(Structured output, probed `2026-12-20`, Claude Code `2.1.353`, `agy 1.6.1`; full commands and outputs in `handoff.md` Parent Evidence):** both CLIs accept `--json-schema` in print mode and return the constrained object in a top-level `structured_output` field, with the same JSON as text in `result` (Claude) / `response` (agy).
  - Verified with `ai-delegate`'s exact plan-mode shapes: Claude `-p --output-format json --permission-mode plan --append-system-prompt-file <f> --tools Read,Grep,Glob --strict-mcp-config --json-schema '<compact JSON>' -- "<prompt>"`, and agy `--output-format json --mode plan --settings '<json>' --json-schema <absolute path> -p "<prompt>"`. Both read a file with their read tool first and still returned `structured_output` (nested array of objects with enums), `is_error: false` / `status: SUCCESS`, non-empty `result`/`response`.
  - Only `type`, `properties`, `required`, `enum`, `items`, and `additionalProperties` are relied on. Every semantic rule (shape re-check, ID sets, verdict consistency) is enforced by the runner, not trusted to the CLI.
- `A2` **(Current verdict path):** `review_runner.delegate()` returns `ai-delegate` stdout, which is `.result // .response` of the envelope; `parse_verdict()` accepts only a final `REVIEW_VERDICT: <V>` line. In plan mode `ai-delegate` maps an empty `.response`/`.result` to `EMPTY_RESPONSE` and Claude envelope errors to `INVALID_JSON`/`CLAUDE_ERROR`/`READ_DENIED` (exit `7`). Runner exit codes in use: `0` pass, `1` `NOT_READY`/`FAIL`, `2` error, `7` delegate failure or missing verdict, `9` round limit. Exit `8` is unused in `review_runner.py`, `bin/ai-workflow`, and their tests.
- `A3` **(Verification command formats):** this repository's `AGENTS.md` `## Commands` uses bullets `- **<Label>:** \`<command>\`` (`Test (All)`, `Typecheck / Schema Check`, `Lint / Format Check`, `Build / Verify Budgets` are runnable; `Test (Single / Focused)` holds a `<path-to-test-script.sh>` placeholder; `Install / Setup` is not verification). `templates/AGENTS.md`, which `ai-workflow init` scaffolds, uses a table `| Verb | Purpose | Command |` whose `lint`, `fmt`, `test`, `build` rows hold `` `just <verb>` / `make <verb>` ``.
- `A4` **(Guard reuse):** `hooks/pre-tool-guard.py --agent claude` reads a PreToolUse JSON payload (`{"tool_name":"Bash","tool_input":{"command":…}}`) on stdin and prints `{"hookSpecificOutput":{"permissionDecision":"allow"|…}}`; `bash tests/run_all.sh` returned `allow`. `AI_WORKFLOW_ENFORCE=off` makes it allow everything.
- `A5` **(Phase vocabulary):** the template uses `Align/Specify`; specs `021`–`025` use `Challenge`, `Build`, `Verify`, `Complete`; `review_gate.due_gate` acts on `(Draft, Challenge)`, `(Approved, Build)`, `(Approved, Verify)`, `(Approved, Complete)`. `review_gate.parse_tasks` already classifies tasks (`TASK_RE`, `DONE_WORDS`, a `Route` whose first token is `human-only` is skipped). Historical specs are not rewritten.
- `A6` **(Self-protection boundary):** `hooks/pre-tool-guard.py` `PROTECTED_PATHS` includes `bin/lib/review_runner.py` and `bin/lib/review_gate.py`. As in Spec 025 `A6`, a worker writes tests and a reviewed unified patch for those files; the human applies and commits the patch. `bin/ai-delegate`, `bin/ai-workflow`, `policies/**`, and the new `bin/lib/spec_tools.py` are not protected.
- `A7` **(Import graph):** `review_gate.py` imports `review_runner.py`, so any module `review_runner.py` imports becomes part of the protected Stop gate. `review_runner.py` therefore calls the linter as a subprocess (`<BIN>/ai-workflow spec lint <slug> --json`, as it already does for `prompts resolve`) and never imports `spec_tools.py`. `spec_tools.py` imports `review_runner` and `review_gate` read-only, after inserting its own directory into `sys.path`.
- `A8` **(Test environment):** all tests use mock CLIs (`AI_DELEGATE_AGY_BIN`, `AI_DELEGATE_CLAUDE_BIN`), throwaway `HOME`, `AI_WORKFLOW_ENGRAM=off`, `AI_WORKFLOW_TELEMETRY=off`, and temporary git repositories. No test calls a real model. Existing review suites (`tests/test_review_runner.sh`, `tests/test_review_gate.sh`, `tests/test_t1_prompts.sh`) use text-verdict mocks, lint-failing fixtures (`Approved` with `<pending>` approval fields, placeholder `Author Agent`), and hard-coded prompt versions; this spec migrates them (`T3`, `T4`).
- `A9` **(Worktree verification):** `tests/test_t0_rdd_env.sh` and `tests/test_t4_skills.sh` assert that `$HOME` symlinks resolve to the repository root, so this repository's `bash tests/run_all.sh` fails inside a sibling worktree and `test_t0_rdd_env.sh` fails in a throwaway `HOME`. Spec 025 therefore verified with a throwaway-`HOME` loop that skips `test_t0_rdd_env.sh`.

---

## 3. Acceptance Criteria (Deterministic & Falsifiable)

Unless stated otherwise, every refused or failed path writes nothing to `specs/`, consumes no review round, and leaves existing receipts byte-identical.

### `S26.1`: `ai-workflow spec lint <slug> [--json]`

**Output contract:** one line per finding, `specs/<slug>/<file>:<line>: <RULE> <message>`, sorted by file, then line, then rule; exit `0` with stdout exactly `LINT_OK <slug>` when there are no findings, `1` when there are findings, `2` on usage errors (unknown option, missing or invalid slug, unreadable spec file) with one `ERROR:` line on stderr. `--json` prints one object `{"slug", "ok", "findings":[{"file","line","rule","message"}], "criteria":[{"id","line","human_only"}]}` with the same exit codes `0`/`1`. Lint never writes a file.

**Grammar (exact):** an *ID* is `S[0-9][0-9A-Za-z.]*`. Within spec §3, a *group* is a line matching ``^### `(ID)`:``; a *leaf* is a line matching ``^- \*\*`(ID)`(?: \([^)\n]*\))?:\*\*`` (an optional parenthesized label is allowed, as in this spec). A leaf's *block* runs to the next leaf, `###`, or `##` line. A leaf is *human-only* when its block contains `Route: human-only`. A *task* is a `tasks.md` line matching ``^### `(T[0-9][0-9A-Za-z.]*)`:``; its block runs to the next `###` or `##` line. A header field is a line ``^- \*\*<Name>:\*\*`` before the first `##`; its value has HTML comments and backticks removed and is trimmed.

- **`S26.1a` (header):**
  - **Given:** a spec whose header lacks, or has an empty value for, one of `Change ID`, `Tier`, `Surfaces`, `Status`, `Approved By`, `Approval Date`, `Review Gate`, `Baseline Commit`, `Created`; or whose `Change ID` differs from the directory slug; or whose `Tier` does not name exactly one of `Tier 2`/`Tier 3`; or whose `Status` first word is not `Draft`/`Approved`.
  - **When:** `ai-workflow spec lint <slug>` runs.
  - **Then:** exit `1` with one `SL01` (missing or empty field), `SL02` (slug mismatch), `SL03` (tier), or `SL04` (status) finding per defect, at the field's line (line `1` when absent).
- **`S26.1b` (approval fields):**
  - **Given:** `Status: Approved` with `Approved By` or `Approval Date` still `<pending>`, an `Approval Date` not matching `^[0-9]{4}-[0-9]{2}-[0-9]{2}$`, or a `Baseline Commit` that `git rev-parse --verify <v>^{commit}` cannot resolve; or `Status: Draft` with a `Baseline Commit` that is neither resolvable nor a `<…>` placeholder.
  - **When:** lint runs.
  - **Then:** exit `1` with `SL05` per defect. `Status: Draft` with `<pending>` approval fields is clean.
- **`S26.1c` (sections and criteria):**
  - **Given:** a spec missing any of the headings `## 1.` through `## 6.` or with them out of order; a §3 with zero leaves; a leaf whose block lacks `**Given:**`, `**When:**`, or `**Then:**` in that order; an ID used twice anywhere among groups and leaves (duplicate group, duplicate leaf, or a group and a leaf with the same ID); or a group with no leaves.
  - **When:** lint runs.
  - **Then:** exit `1` with `SL06` (section, or no leaves in §3, reported at the `## 3.` line), `SL07` (Given/When/Then), `SL08` (duplicate ID, at the second occurrence), or `SL09` (empty group) per defect.
- **`S26.1d` (task coverage):**
  - **Given:** a task without a `- **Covers Spec IDs:**`, `- **Status:**`, or `- **Verification Command` line; a covered ID that matches no leaf or group; a malformed range; or a leaf that no task covers.
  - **When:** lint runs.
  - **Then:** exit `1` with `SL10` (task field), `SL11` (unknown ID or malformed range), or `SL12` (uncovered leaf, at the leaf's line in `spec.md`). Covered IDs are the backticked IDs on the `Covers Spec IDs` line. A covered group covers all its leaves. A range `` `<P><x>`–`<P><y>` `` (en dash or `-` between the two backticked IDs) covers every leaf `<P><c>` for letters `x <= c <= y`; it is malformed (`SL11`) unless both ends share the prefix `<P>`, end in a single lowercase letter, `x <= y`, and every leaf in between exists.
- **`S26.1e` (handoff):**
  - **Given:** a `handoff.md` whose `Current Phase` is not one of `Align/Specify`, `Challenge`, `Build`, `Verify`, `Complete`; or whose `Author Agent` is not `claude`/`antigravity` while the phase is not `Align/Specify`.
  - **When:** lint runs.
  - **Then:** exit `1` with `SL13` (phase) or `SL14` (author).
- **`S26.1f` (clean fixture, JSON, dogfood):**
  - **Given:** the fixture spec in `tests/test_spec_lint.sh` with leaves `S1.1a`, `S1.1b` (human-only, with a parenthesized label), `S1.2`, covered by a range and a group; then `specs/026-mechanical-anti-hallucination` itself after `T1`.
  - **When:** `ai-workflow spec lint <slug>` and `ai-workflow spec lint <slug> --json` run.
  - **Then:** both exit `0`; the text form prints exactly `LINT_OK <slug>`; the fixture's JSON has `"ok": true`, `"findings": []`, criteria ids `["S1.1a","S1.1b","S1.2"]` with `human_only` `[false,true,false]`; the fixture tree's `git status --porcelain --ignored` output is unchanged.

### `S26.2`: Review preflight order and the lint gate

**Preflight order** for `review challenge` and `review audit` (the first failing step decides the exit code; nothing after it runs):

1. Argument parsing (including `--evidence`/`--run-verify` presence and `AI_WORKFLOW_VERIFY_TIMEOUT` validity), `Spec.load`, Tier, Status, `resolve_reviewer`, round limit, and for audits `--evidence` readability and the Baseline Commit diff (`build_diff`): exit `2` or `9`, exactly as today.
2. `spec lint`: exit `8` or `2` (`S26.2a`, `S26.2b`).
3. `scan_spec_files`: exit `2`.
4. Audits with `--run-verify`: command selection and guard checks (exit `2`), execution (exit `8`), tree-integrity check (exit `2`) (`S26.4`).
5. Diff/evidence/impact secret scan: exit `2`.
6. Failure marker, then `delegate()`.

- **`S26.2a` (lint failure):**
  - **Given:** a Draft Tier 3 spec with one `SL07` finding and the mock reviewer CLIs; then an Approved spec with the same defect and a valid `--evidence <file>`.
  - **When:** `ai-workflow review challenge <slug>` runs; then `review audit <slug> --evidence <file>`.
  - **Then:** both exit `8`; stderr's first line is `REVIEW_LINT_FAILED: 1 finding(s); run ai-workflow spec lint <slug>`, followed by the finding line; the mock CLIs record zero calls; no `<kind>.unavailable` marker is created; `handoff.md` is byte-identical. Every existing exit-`2`/`9` assertion in `tests/test_review_runner.sh` (Tier, Status, Baseline Commit, round limit) still yields `2`/`9`, because step 1 runs first.
- **`S26.2b` (lint unavailable):**
  - **Given:** the `ai-workflow` the runner resolves (`<BIN>/ai-workflow`) exits `2`, or prints output that is not a JSON object with boolean `ok` and list `findings`/`criteria`.
  - **When:** a review runs.
  - **Then:** exit `2` with `REVIEW_ERROR: spec lint unavailable`; the mock CLIs record zero calls.

### `S26.3`: Strict structured verdicts

**Schemas.** `policies/review-verdict-challenge.schema.json`: object with required `verdict` (`READY`|`NOT_READY`), `summary` (string), `findings` (array of objects with required `severity` (`Blocking`|`Important`|`Minor`), `title`, `detail` (strings), `refs` (array of strings)). `policies/review-verdict-audit.schema.json`: required `verdict` (`PASS`|`FAIL`), `summary`, `criteria` (array of objects with required `id` (string), `status` (`met`|`unmet`|`human_only`), `evidence` (string)), `findings` (array of objects with required `severity` (`Blocking`|`NonBlocking`), `title`, `detail`, `refs`). Every object, at every level, lists all its properties as `required` and has `additionalProperties: false`.

- **`S26.3a` (schemas are valid policy):**
  - **Given:** the two schema files.
  - **When:** `python3 tests/validate_schemas.py --policies` runs; then against copies where one nested object lacks `additionalProperties: false`, where a property is not `required`, or where a keyword outside `A1`'s list appears.
  - **Then:** exit `0` on the real files; exit `1` naming the file and JSON path on each defective copy.
- **`S26.3b` (`ai-delegate --json-schema <file>`):**
  - **Given:** mock `claude` and `agy` that record argv and return a configurable envelope.
  - **When:** `ai-delegate claude|gemini --prompt-id architect/spec-challenge --json-schema <file> -- "<prompt>"` runs.
  - **Then:**
    - The file is validated during argument parsing, before any worktree, handoff, or telemetry side effect: a missing path, non-regular file, invalid JSON, non-object, or object without `"type": "object"` exits `2` with `ERROR: invalid --json-schema`, and the CLI is never called.
    - `claude` receives `--json-schema <compact JSON of the file>` before `--tools` and before `--`; `agy` receives `--json-schema <absolute path>`.
    - Status precedence is unchanged for existing failures: `INVALID_JSON`, `CLAUDE_ERROR`, `READ_DENIED`, and any non-`SUCCESS` agy status win over schema checks. With `--json-schema`, an object `structured_output` satisfies the `EMPTY_RESPONSE` check even when `result`/`response` is empty; a `SUCCESS` envelope without an object `structured_output` exits `7` with `DELEGATE_STATUS_ERROR: status=SCHEMA_MISSING …` on stderr and nothing on stdout.
    - On success, stdout is exactly `jq -c .structured_output` of the envelope.
    - Without `--json-schema`, argv and stdout are unchanged from baseline (existing delegate suites pass unchanged).
- **`S26.3c` (runner uses the schema and renders it):**
  - **Given:** a lint-clean spec and a mock reviewer returning a valid, consistent structured verdict.
  - **When:** `review challenge` or `review audit` runs.
  - **Then:** `ai-delegate` is invoked with `--json-schema <BIN>/../policies/review-verdict-<kind>.schema.json`; the raw JSON is saved to `<state>/<kind>-r<N>.json` (mode `0600`); stdout is a Markdown rendering (the summary, then one `- [<severity>] <title>: <detail>` line per finding, then for audits one `- <id>: <status>` line per criterion) whose last line is `REVIEW_VERDICT: <verdict>`; the receipt, the handoff Findings cell, exit codes `0`/`1`, and the round counters behave exactly as before.
- **`S26.3d` (shape and consistency are enforced):**
  - **Given:** a mock reviewer whose stdout is any of: not a JSON object; an object violating the schema's shape (missing or extra key at any level, wrong type, value outside an enum); challenge `READY` with a `Blocking` finding; challenge `NOT_READY` with no `Blocking` finding; audit `PASS` with an `unmet` criterion or a `Blocking` finding; audit `FAIL` with no `unmet` criterion and no `Blocking` finding; audit `criteria` missing a leaf ID from `spec lint --json`, naming an unknown ID, or naming an ID twice; `human_only` on a leaf whose `human_only` is `false`.
  - **When:** the review runs.
  - **Then:** exit `7` with one stderr line `REVIEW_VERDICT_INVALID: <reason>` naming the rule and, where relevant, the JSON path or ID; no traceback; no receipt is written or changed; the `<kind>.unavailable` marker remains (same accounting as today's `REVIEW_VERDICT_MISSING`); the raw output is saved to `<state>/<kind>-r<N>.invalid.json` (mode `0600`).
- **`S26.3e` (prompts):**
  - **Given:** `prompts/architect/spec-challenge.md` and `prompts/reviewer/adversarial-diff-review.md`.
  - **When:** `ai-workflow prompts resolve <id> --meta`, `python3 tests/validate_schemas.py --prompts`, and `bash tests/test_t1_prompts.sh` run.
  - **Then:** `current` is `v4` and `v5` respectively (new `manual`, `accepted` versions within `max_lines`); each new version tells the reviewer that the runner enforces a JSON schema whose `verdict`, `findings`, and (audit) per-`S#` `criteria` fields replace the final `REVIEW_VERDICT` line, and states the consistency rules of `S26.3d`. Earlier versions are byte-identical. `tests/test_t1_prompts.sh` expects `@v4`/`@v5` and checks the new structured-output contract instead of the `REVIEW_VERDICT` line; all three commands exit `0`.

### `S26.4`: `review audit --run-verify`

- **`S26.4a` (command source):**
  - **Given:** an Approved spec whose Baseline Commit's `AGENTS.md` `## Commands` section has bullets labelled `Test (All)`, `Lint / Format Check`, `Test (Single / Focused)`, and `Install / Setup`, and whose working-tree `AGENTS.md` lists a different `Test (All)` command; then a second fixture whose baseline `AGENTS.md` uses the `templates/AGENTS.md` table, with a `justfile` (first case) or only a `Makefile` (second case) at the Baseline Commit.
  - **When:** `review audit <slug> --run-verify` runs.
  - **Then:** Bullet form: exactly the baseline `Test (All)` and `Lint / Format Check` commands run, in file order (a bullet is selected when its label starts with `Test (All)`, `Typecheck`, `Lint`, or `Build`; its command is the first backticked span after the label). Table form: the `lint`, `fmt`, `test`, `build` rows run in file order; from each Command cell's backticked spans, the first whose first word is `just` is used when `justfile` or `Justfile` exists at the Baseline Commit, else the first whose first word is `make` when `Makefile` exists, else the row is skipped. The working-tree command never runs.
- **`S26.4b` (refusals before running anything):**
  - **Given:** any of: neither `--run-verify` nor `--evidence`; no `AGENTS.md` at the Baseline Commit; no selected command; `AI_WORKFLOW_VERIFY_TIMEOUT` not an integer in `1..86400`; a selected command (in the fixture: a command containing `--yolo`) for which `hooks/pre-tool-guard.py --agent claude`, run from the runner's own checkout with `AI_WORKFLOW_ENFORCE` removed from its environment, does not answer `allow`.
  - **When:** `review audit <slug> [--run-verify]` runs.
  - **Then:** exit `2` with one stderr line, respectively `REVIEW_ERROR: audit needs --run-verify, --evidence, or both`; `REVIEW_ERROR: AGENTS.md not found at Baseline Commit`; `REVIEW_ERROR: no verification commands in AGENTS.md ## Commands`; `REVIEW_ERROR: invalid AI_WORKFLOW_VERIFY_TIMEOUT`; `REVIEW_VERIFY_REFUSED: <label>: <guard reason>`. Every guard check happens before the first command runs, so no command has run (a marker file the first selected command would create is absent); the mock CLIs record zero calls.
- **`S26.4c` (failing build costs no tokens):**
  - **Given:** two selected commands, the first exiting `3` and the second exiting `0`; then one command `sleep 30 & wait` with `AI_WORKFLOW_VERIFY_TIMEOUT=1`.
  - **When:** `review audit <slug> --run-verify` runs.
  - **Then:** every selected command runs in order (no early stop); each runs in its own session (`start_new_session=True`) and on timeout its whole process group is killed with `SIGKILL`, so the run returns within `10` seconds; exit `8` with `REVIEW_VERIFY_FAILED: <label> exited 3; see <state>/verify-latest.log` (or `REVIEW_VERIFY_FAILED: <label> timed out after 1s; see …`); the log (mode `0600`) holds each command's label, command line, exit code or `timeout`, duration, and combined stdout/stderr; the mock CLIs record zero calls; no round is consumed.
- **`S26.4d` (evidence handed to the reviewer):**
  - **Given:** all selected commands exit `0`; optionally `--evidence <file>` as well.
  - **When:** the audit runs.
  - **Then:** `<state>/audit-r<N>.evidence` starts with `# Runner-captured verification evidence`, names `AGENTS.md@<baseline sha>` and the audit content hash, and holds each command's label, command, `exit=0`, duration, and the last `65536` bytes of its output (prefixed `[truncated <n> bytes]` when cut); a parent file, if given, follows under `# Parent-supplied evidence (not runner-verified)`. The existing secret scan covers the whole file. Commands run via `bash -c` with cwd at the repository top and stdin from `/dev/null`. The receipt gains `"evidence"` with value `runner`, `parent`, or `runner+parent`; `read_receipt` accepts receipts without the key and treats any other value as corrupt.
- **`S26.4e` (tree integrity):**
  - **Given:** a selected command that edits a tracked file or creates a non-ignored untracked file.
  - **When:** `review audit <slug> --run-verify` runs.
  - **Then:** exit `2` with `REVIEW_ERROR: verification commands changed the tree`; the mock CLIs record zero calls. (The audit content hash is computed before and after the commands; a change means the evidence does not describe the reviewed tree.)

### `S26.5`: `ai-workflow spec phase <slug> <Phase>`

**Contract:** exit `0` printing `PHASE <slug>: <from> -> <to>`; `1` printing one stderr line `PHASE_REFUSED: <reason>`; `2` on usage errors (one `ERROR:` line). On success only the `Current Phase` line of `handoff.md` changes (atomic write, mode kept); every other byte, `spec.md`, and `tasks.md` are unchanged. The command never edits `Status`, `Approved By`, or `Approval Date`. A receipt is *current and cross-vendor* when `read_receipt` returns it, its `content_sha256` equals the current hash of its kind, and its `reviewer` equals `OPPOSITE[Author Agent]`.

- **`S26.5a` (allowed transitions):**
  - **Given:** fixtures meeting each precondition.
  - **When:** each transition runs.
  - **Then:** exit `0` for:
    - `Align/Specify → Challenge`: lint clean, `Status: Draft`, `Author Agent` is `claude` or `antigravity`.
    - `Challenge → Align/Specify`: no precondition.
    - `Align/Specify|Challenge → Build`: lint clean, `Status: Approved`, and for Tier 3 a current and cross-vendor `challenge` receipt with verdict `READY`.
    - `Build → Verify`: `Status: Approved` and `review_gate.parse_tasks` reports `total >= 1`, no pending, no blocked, and no unparsed task (so tasks whose `Route` starts with `human-only` are skipped exactly as the Stop gate skips them).
    - `Verify → Build`: no precondition.
    - `Verify → Complete`: `Status: Approved` and a current and cross-vendor `audit` receipt with verdict `PASS`.
    - Same-phase requests exit `0` printing `PHASE <slug>: <p> (unchanged)` and write nothing.
- **`S26.5b` (refused transitions):**
  - **Given:** each precondition in `S26.5a` violated once (lint finding; wrong status; `Author Agent` placeholder or `robot`; missing, stale, `NOT_READY`, or same-vendor challenge receipt; a pending task; missing, stale, `FAIL`, or same-vendor audit receipt; the current audit hash cannot be computed, e.g. an unresolvable Baseline Commit); any transition out of `Complete`; any pair not listed in `S26.5a` (e.g. `Build → Complete`).
  - **When:** the transition runs.
  - **Then:** exit `1` with a `PHASE_REFUSED:` line naming the failed precondition (for the hash case, `PHASE_REFUSED: cannot compute the current audit content: <reason>`); `handoff.md` is byte-identical.
- **`S26.5c` (usage and help):**
  - **Given:** an unknown phase name, a missing argument, an invalid slug, or a handoff whose current phase is outside the `S26.1e` set; then `ai-workflow help`, `ai-workflow spec`, and `ai-workflow spec bogus`.
  - **When:** each runs.
  - **Then:** the four usage cases exit `2` with one `ERROR:` line and write nothing; `help` lists `spec lint` and `spec phase`; `ai-workflow spec` and `ai-workflow spec bogus` exit `1` with usage on stderr.

### `S26.6`: Gate and skill wording point to the mechanisms

- **`S26.6a`:**
  - **Given:** `review_gate.py` after the patch.
  - **When:** the `audit-run` reminder and the build-finished reminder fire.
  - **Then:** the audit reminder names `ai-workflow review audit <slug> --run-verify --reviewer <r>` and says to add or use `--evidence <file>` when the project's commands cannot run in this checkout; the build-finished reminder names `ai-workflow spec phase <slug> Verify`. Which gate fires, receipts, and owners are unchanged. `tests/test_review_gate.sh` keeps every decision assertion; only assertions quoting the two changed sentences change, plus the fixture migration of `T4` (structured mock verdicts, lint-clean `mk_spec` fixtures).
- **`S26.6b`:**
  - **Given:** the `sdlc-intake-and-spec` and `sdlc-orchestrator` skills.
  - **When:** `python3 tests/verify_budgets.py` and `python3 tests/validate_schemas.py --skills --no-duplication` run (throwaway `HOME` after `sync-links`).
  - **Then:** intake step 5 runs `ai-workflow spec lint` before the challenge and moves phases with `ai-workflow spec phase`; the orchestrator's Verify step uses `--run-verify` with `--evidence` as the fallback; both checks exit `0`; `GLOBAL_RULES.md`, `rules/GEMINI.md`, and `rules/claude-workflow-block.md` are byte-identical to baseline.

### `S26.7`: Records
- **`S26.7a`:**
  - **Given:** `docs/roadmap/ROADMAP.md`, `GLOSSARY.md`, `CHANGELOG.md`, `README.md`, ADR `0011`.
  - **When:** the change is complete.
  - **Then:** ROADMAP §9 marks Spec 026 done with a link to this spec; GLOSSARY defines `Spec Lint`, `Runner-Captured Evidence`, `Structured Verdict`, and `Phase Transition`; CHANGELOG has an `Unreleased` entry; README's command table lists `spec lint`, `spec phase`, and `review audit --run-verify`; ADR `0011` is `Accepted`. The exact `T7` verification command (throwaway `HOME`, every `tests/test_*.sh` except `test_t0_rdd_env.sh`, per `A9`) exits `0`.

---

## 4. Non-Functional Requirements

- **Tokens:** lint, `--run-verify` refusals and failures, schema validation, and phase checks spend `0` LLM tokens. A structurally broken spec or a red build never reaches a reviewer.
- **Determinism:** lint output is sorted and byte-stable across runs; the schemas use a fixed keyword subset (`A1`); the runner re-checks shape itself.
- **Compatibility:** receipts keep `schema_version: 1` (new optional `evidence` key); Spec 021–025 receipts and the Stop gate keep working. `--evidence` alone remains valid.
- **Security:** `--run-verify` runs only commands from `AGENTS.md` at the Baseline Commit (the change under audit cannot alter them) and only after the guard an agent's own `Bash` call would face; output is secret-scanned before it is sent. Neither the runner nor `spec phase` ever sets `Status: Approved`.
- **Size:** every commit `<= 400` authored changed lines; each protected-file patch `<= 400` lines.

---

## 5. Risks, Edge Cases & Failure Modes

- **R1 — Schema support drift:** a future CLI may drop or change `structured_output`. Mitigation: `SCHEMA_MISSING` exits `7` (no verdict, no receipt, nothing silently passes); CLI contract checks belong to Spec 027. Rollback: revert the runner patch; `ai-delegate` without `--json-schema` is unchanged.
- **R2 — False lint positives on legitimate specs:** a too-strict linter blocks reviews. Mitigation: the grammar is exact and matches the template and this spec; each finding names file, line, and rule; `S26.1f` lints this spec itself. No test or gate lints historical specs.
- **R3 — Verification commands depend on the environment:** e.g. this repository's `run_all.sh` fails in a sibling worktree (`A9`). `--run-verify` then exits `8` with a log; the agent uses `--evidence` instead (or in addition), and the receipt records which evidence was used. This spec's own audit runs from the worktree with `--evidence` (`tasks.md` Verify exit criterion).
- **R4 — Long-running commands:** the default `AI_WORKFLOW_VERIFY_TIMEOUT` is `1800` seconds per command; the review lock is held meanwhile, so the Stop gate does not start a second audit. Timeouts kill the whole process group.
- **R5 — Commands are not seen by the auto-mode classifier:** the runner executes them in a child process. Mitigation: they come from the human-owned `AGENTS.md` at a committed baseline and must pass `pre-tool-guard.py` first (`S26.4b`).
- **R6 — Manual `Current Phase` edits still work:** `spec phase` is the sanctioned path, not an enforced one. Blocking direct edits would require `hooks/**` changes (out of scope); the Stop gate keeps reacting to whatever phase is set.
- **R7 — Test migration weakens coverage:** migrating review suites to structured mocks could drop assertions. Mitigation: `T4` keeps every existing exit-code and decision assertion; fixture edits are limited to structured responses, lint-clean headers, and prompt version strings.

---

## 6. Boundaries & Out of Scope

- **In Scope:** `S26.1`–`S26.7` as written; the reviewed patches to `review_runner.py` and `review_gate.py` applied by the human (`A6`).
- **Out of Scope:** `hooks/**` changes (including blocking direct `Current Phase` edits or adding `spec_tools.py` to `PROTECTED_PATHS`); linting or rewriting historical specs; running `tasks.md` verification commands from the runner; a text-verdict fallback when `structured_output` is missing; making this repository's `run_all.sh` pass inside sibling worktrees; `VERSION` bump; CLI contract checks and the compat smoke suite (Spec 027); Spec 028 (Stop gate failed saves).
