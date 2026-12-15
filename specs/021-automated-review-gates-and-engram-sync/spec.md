# Specification: `021-automated-review-gates-and-engram-sync`

- **Change ID:** `021-automated-review-gates-and-engram-sync`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-delegate`, `bin/ai-workflow`, `hooks/**`, `install.sh`, `~/.claude/settings.json`)
- **Surfaces:** `bin/ai-delegate`, `bin/ai-workflow`, `bin/lib/review_runner.py`, `bin/lib/review_gate.py`, `bin/lib/engram_sync.py`, `hooks/sync_hooks.py`, `hooks/pre-tool-guard.py`, `prompts/architect/spec-challenge.md`, `prompts/reviewer/adversarial-diff-review.md`, `templates/specs/_template/**`, `templates-optional/spec-variants/**`, `tests/**`, `plugins/sdlc-studio/skills/**`, `AGENTS.md`, `README.md`, `GLOSSARY.md`, `CHANGELOG.md`, `docs/**`, `install.sh`
- **Product Brief:** `N/A (direct user request)`
- **Status:** `Approved` <!-- Approved by human on 2026-12-15 after Round 3 Spec-Challenge READY FOR APPROVAL -->
- **Approved By:** `fede`
- **Approval Date:** `2026-12-15`
- **Baseline Commit:** `042ecca`
- **Created:** `2026-12-15`

---

## 1. Objective

Three workflow steps depend on an agent remembering prose rules:

1. Running the cross-vendor Spec-Challenge on a Tier 3 draft.
2. Running the post-build adversarial audit with Gemini.
3. Saving durable project knowledge to Engram. The plugin hooks already record sessions and prompts, but observations depend on the model: `ai-workflow` has 56 sessions and 7 observations.

**Outcome:** in Claude Code, a `Stop` hook detects a due review and makes Claude run it through one command. That command calls Gemini, records a verifiable receipt, and saves the result to the Engram project of the current repository. Human approval stays manual.

### Design

| Part | Responsibility |
| :--- | :--- |
| `ai-workflow review challenge\|audit\|status <slug>` (`bin/lib/review_runner.py`) | Builds the input, calls `ai-delegate gemini`, parses the verdict, writes the receipt, triggers the Engram save |
| `bin/lib/review_gate.py` (Claude `Stop` hook) | Fast local state check. Never calls a model. Blocks the stop once, with the exact command to run |
| `bin/lib/engram_sync.py` | Saves to Engram with a stable topic key. Never fails its caller |

The hook does not call Gemini itself: a review takes minutes, needs test evidence from the parent, and its findings must be visible to Claude and the user.

## 2. Assumptions & Preconditions

Verified on this machine on 2026-12-15 (`claude` 2.1.347, `agy` 1.5.30, `engram` 3.7.2):

- `A1`: `agy` can return `status: "SUCCESS"`, exit `0`, an empty `response`, and `denied_actions: [{"action":"read_file"}]` (conversation `869b6a5a-a9ba-42ef-a30f-36a32d2869c1`). `bin/ai-delegate` currently treats this as success.
- `A2`: In `plan` mode with `deny: ["command(*)"]`, `agy` reads an ordinary workspace file without an allow rule. A file under `.git/` is denied without a rule (`31e99586-52d4-41a0-9efc-bd5537a350ea`). Two such files were read when each had an exact `read_file(<absolute path>)` allow rule (`72aa5abf-bb8b-4256-9a03-8b975d402f9a`). Settings and raw responses are in `handoff.md`.
- `A3`: One argv string of 131,072 bytes fails with `E2BIG`. `ai-delegate` passes the prompt as one argv string, so a diff must be passed as a file.
- `A4`: `engram save --topic <key>` updates the existing observation in the same project (tested against an isolated `ENGRAM_DATA_DIR`).
- `A5`: `engram hook resolve-hook-project` maps `{"cwd": ...}` on stdin to the project name only for repositories that already have memories; for others it prints `{}`. `engram save` without `--project` detects the project from its working directory and binds it. (Corrected during T3.)
- `A6`: `hooks/pre-tool-guard.py` forbids agents from editing `hooks/` and `~/.claude/settings.json`. The human applies those changes.

From the Claude Code hooks documentation: `Stop` input includes `stop_hook_active`; `decision: "block"` with `reason` continues the turn; hooks also run under `claude -p`. `transcript_path` is a common hook input; its JSONL format is internal, so code reading it must fail open.

## 3. Acceptance Criteria (Deterministic & Falsifiable)

### `S21.1`: Opt-in per spec
- **Given:** a repository with specs.
- **When:** `ai-workflow new-spec demo` runs (any `--type`).
- **Then:** `spec.md` contains `- **Review Gate:** \`auto\`` and `- **Baseline Commit:** \`<full HEAD SHA>\`` (`none` outside a Git repository or when it has no commit). Specs without `Review Gate: auto` never trigger the review gate, so existing specs are unaffected.

### `S21.2`: `ai-delegate` fails closed on reviews that did not happen
- `S21.2a` and `S21.2b` apply to `plan` mode. An `edit` delegation may have changed files already, so its result is not turned into a retryable failure.
- **`S21.2a`:** Given an `agy` mock returning `SUCCESS` with an empty `response`, then exit is `7`, stderr contains `DELEGATE_STATUS_ERROR: status=EMPTY_RESPONSE`, and stdout is empty.
- **`S21.2b`:** Given a non-empty `response` and `denied_actions` containing an object with `"action": "read_file"`, then exit is `7`, stderr contains `DELEGATE_STATUS_ERROR: status=READ_DENIED`, and stdout is empty. Denied `command` actions alone, or no `denied_actions` key, stay exit `0`. Failures that `ai-delegate` already reported before this change keep their current stdout behavior.
- **`S21.2c`:** `--allow-read <path>` is repeatable. Each use adds exactly `read_file(<resolved absolute path>)` to `permissions.allow` for `gemini` in `plan` mode; `deny: ["command(*)"]` is always kept. It exits `2`, before any delegation, when: the agent or mode differs; the execution directory is not in a Git repository; the path is not a regular file inside `<git-common-dir>/ai-workflow/` after resolving symlinks (a relative common dir is resolved against the execution directory); or the resolved path contains `(`, `)`, `*`, `?`, `[`, `]`, or a control character. The settings value is built with a JSON encoder.

- **`S21.2d`:** Both delegated CLIs receive `AI_WORKFLOW_DELEGATED=1` in their environment.

### `S21.3`: Common review command contract
- Exit codes for `challenge` and `audit`: `0` for `READY`/`PASS`; `1` for `NOT_READY`/`FAIL`; `7` when delegation fails or the verdict cannot be parsed; `9` (`REVIEW_ROUND_LIMIT`) after 3 consecutive completed rounds without `READY`/`PASS`; `2` for everything else that prevents the review: bad arguments, invalid slug, missing `spec.md`, `tasks.md` or `handoff.md`, a `Tier` line that does not name exactly one of Tier 2 or Tier 3 (the unedited template names both), wrong `Status`, or a held lock (`REVIEW_IN_PROGRESS`).
- Only rounds with a parsed verdict count toward the limit. `READY`/`PASS` resets the count. Each `--force-round` invocation allows one round beyond the limit and is used only when the human asks for it.
- Each attempt uses the task ID `<kind>-r<N>`, where `N` is one more than the highest `<kind>-r` number in the `Task` column of the `handoff.md` tables. A failed attempt therefore never resumes an earlier conversation.
- `--tier` passed to `ai-delegate` comes from the spec's `Tier` line.
- All text sent or granted to Gemini by the runner is secret-scanned in memory before anything is written or sent: `spec.md`, `tasks.md`, `handoff.md`, the diff, and the evidence. A finding exits `2` with `REVIEW_SECRET_DETECTED` and shows only source, rule, and line. Diff text is scanned per file after removing the one-character diff marker (`+`, `-`, or space) from each hunk line, because a marker in column 0 hides assignments from the scanner. The existing `tests/fixtures/` and `secret-scan: allow-fixture` exemptions apply.
- After a parsed verdict, the runner writes it (`READY`, `NOT_READY`, `PASS`, or `FAIL`) to the `Findings` column of the attempt's row in the `Prompt Versions` table of `handoff.md`. Failed attempts keep `-`.
- The commands never change `Status`, `Approved By`, or `Approval Date`.

### `S21.4`: `challenge` and `audit` inputs
- **`S21.4a`:** `ai-workflow review challenge <slug>` requires `Status: Draft` and calls `architect/spec-challenge`.
- **`S21.4b`:** `ai-workflow review audit <slug> --evidence <file>` requires `Status: Approved`, and calls `reviewer/adversarial-diff-review`. `--evidence` must be a non-empty, regular, non-symlink UTF-8 file, and not an untracked, non-ignored file inside the repository, because it would enter the diff and its hash. `Baseline Commit` is resolved with `git rev-parse --verify --end-of-options <value>^{commit}`; `none`, an unresolvable value, or an empty diff exits `2`.
- **`S21.4c`:** The diff runs from baseline to the current tree, including uncommitted and untracked non-ignored files, and excluding `specs/<slug>/handoff.md`. It is written to `<git-common-dir>/ai-workflow/reviews/<slug>/audit-r<N>.patch`, with the evidence at `audit-r<N>.evidence` (files `0600`, directory `0700`). Both are passed through `--allow-read`.
- **`S21.4d`:** The diff uses a temporary `GIT_INDEX_FILE`. The user's index and working tree are unchanged, apart from the `handoff.md` rows written by `ai-delegate` and the runner.

### `S21.5`: Machine-readable verdicts
- **Given:** new accepted versions of both prompts (`max_lines` unchanged).
- **Then:** the last non-empty line must be exactly `REVIEW_VERDICT: READY|NOT_READY` (challenge) or `REVIEW_VERDICT: PASS|FAIL` (audit). Any other output is unparseable: exit `7`, no receipt. Text such as `NOT READY FOR APPROVAL` elsewhere never counts as a pass.

### `S21.6`: Content-bound receipts
- A completed review atomically writes `<git-common-dir>/ai-workflow/reviews/<slug>/<kind>.json` with `schema_version`, `slug`, `kind`, `content_sha256`, `verdict`, `round` (the attempt number `N`), `failed_rounds` (consecutive completed rounds without `READY`/`PASS`), `prompt`, `created`.
- Challenge hash: `spec.md` + `tasks.md`, ignoring only lines of `spec.md` that match `^- \*\*(Status|Approved By|Approval Date):\*\*`. Approving a spec keeps its receipt valid; any other edit makes it stale.
- Audit hash: the exact diff from `S21.4` plus `spec.md`. Any later code change makes it stale.
- `review status <slug>` prints `<kind>: <current|stale|missing|invalid> verdict=<verdict|-> round=<N|-> failed_rounds=<n>` for each kind and exits `0`, or `2` for an unknown slug. A corrupt receipt is `invalid`, is treated as missing, and is replaced by the next completed review.

### `S21.7`: `Stop` gate
Given `review_gate.py` receives a Claude `Stop` payload in a repository containing a spec with `Review Gate: auto`, it emits `{"decision":"block","reason":...}` when one of these holds:

| Spec state | Blocks when | Reason tells Claude to |
| :--- | :--- | :--- |
| Tier 3, `Draft`, phase `Challenge` | No current challenge receipt | Run `review challenge` |
| Tier 2 or 3, `Approved`, phase `Verify` | No current audit receipt | Run the tests, save the output outside the repository with `mktemp`, run `review audit` |
| Tier 2 or 3, `Approved`, phase `Complete` | The audit receipt exists and is not `PASS`, or there is no receipt and the highest `audit-r<N>` row in `handoff.md` is absent or not marked `PASS` | Return to `Verify` and finish the audit |

- The phase is the first word of `Current Phase` in `handoff.md`.
- In `Challenge` and `Verify`, a current receipt with any verdict satisfies the gate. Findings lead to an edit, which makes the receipt stale and the review due again. Claude can therefore stop to report a `FAIL`.
- `Complete` never computes a diff or checks staleness. Later unrelated commits cannot reopen a finished spec, and a new clone relies on the verdict in `handoff.md`.
- `Align/Specify` and `Build` never block.
- After an attempt without a verdict (Gemini unavailable, out of quota, or unparseable output), the gate skips that review with one `WARN` for one hour instead of blocking. A completed review ends the pause.
- The repository is resolved from the payload's `cwd`, or from the process directory when it is missing.
- **Global exemptions** stop the whole hook, including `S21.9`, with no output and exit `0`: `stop_hook_active` is true, `AI_WORKFLOW_DELEGATED=1`, `AI_WORKFLOW_REVIEW_GATE=off`, the directory is not a Git repository, or the payload is malformed.
- **Per-spec exemptions** skip only that spec and continue with the rest: its review lock is held (silent); or, with one `WARN` line on stderr, the round limit was reached, the tier is ambiguous, the baseline is `none` or unresolvable, the diff is empty, or evaluating the spec raised an error.
- At most one block per stop: `S21.7` before `S21.9`, and specs in slug order.
- It makes no network or model call. With 50 specs, one of them in `Verify`, it finishes in under 1 second. Closure saves (`S21.8`) are excluded: they run whenever `S21.7` does not block, before `S21.9` is evaluated, and share one 5-second budget per stop.

### `S21.8`: Deterministic Engram saves
- After each completed review, and once when the gate sees `Complete` with a `PASS` receipt (marked by `closure.saved` beside the receipt, written only after a successful save), `engram_sync.py` runs `engram save <title> <content> --type decision --topic <key>` without a shell, with the repository as working directory so Engram selects the project. The key is `sdlc/<slug>/challenge`, `sdlc/<slug>/audit`, or `sdlc/<slug>/closure`.
- Review entries contain verdict, round, prompt version, and commit. The closure entry contains the spec objective and the `Durable Decisions` rows of `handoff.md`. Content is capped at 8,000 characters. Diffs, prompts, and raw model output are never saved.
- Running the same save twice leaves one observation for that topic. Two repositories with the same slug write to their own projects.
- If Engram is missing, fails, exceeds 5 seconds, or cannot resolve a project, the caller's exit code is unchanged and stderr contains `WARN: ENGRAM_SYNC_SKIPPED`. A secret-scan finding also skips the save with the same warning and no secret value. `AI_WORKFLOW_ENGRAM=off` disables saves.

### `S21.9`: Engram reminder for commits without saved knowledge
- **Given:** a workflow repository (`.ai-workflow.yml`, or `AGENTS.md` with `## High-Risk Surfaces`) and a session transcript whose last successful `git commit` Bash call is not followed by a tool call ending in `mem_save` or `mem_session_summary`, or by `engram save`.
- **When:** Claude stops, in any spec phase or with no spec.
- **Then:** the gate blocks once per session, asking Claude to save durable decisions, fixes, or discoveries, or to finish if there are none. A marker keyed by the SHA-256 of `session_id` in `<git-common-dir>/ai-workflow/sessions/` enforces this; markers older than 30 days are removed.
- A closure save that succeeds during the same stop counts as saved knowledge.
- It does not block when `session_id` is missing, the transcript is unreadable or unknown, the marker cannot be written, `AI_WORKFLOW_ENGRAM=off`, or a global exemption from `S21.7` applies.

### `S21.10`: Hook installation and protection
- `ai-workflow sync-links --with-hooks` adds one entry to `hooks.Stop`: `{"hooks":[{"type":"command","command":"test ! -f <root>/bin/lib/review_gate.py || python3 -B <root>/bin/lib/review_gate.py","timeout":10}]}`, found on later runs by the marker `bin/lib/review_gate.py`. A missing script exits `0`: `python3` would exit `2`, which blocks every stop. An update replaces only this handler and keeps others in the same entry.
- Other hooks stay byte-identical. Both the Antigravity and Claude files are parsed and validated before any backup or write. When `PreToolUse` and `Stop` both change, there is one backup, holding the original file, and one atomic write. A second run reports 0 changes. `--dry-run` writes nothing. A `hooks.Stop` that is not a list exits `1` with `HOOK_MERGE_ERROR`, and neither file changes.
- `pre-tool-guard.py` denies agent edits to `bin/lib/review_gate.py` and to every repository module it imports (`bin/lib/review_runner.py`, `bin/lib/engram_sync.py`, `bin/lib/secret_scan.py`). `AGENTS.md` lists the same files as High-Risk Surfaces.
- All tests use a throwaway `HOME`. The human performs the real installation.

### `S21.11`: Regression and live proof
- `bash tests/run_all.sh`, `python3 -B tests/validate_schemas.py`, and `python3 -B tests/verify_budgets.py` exit `0`.
- A live `review audit` in a throwaway repository with one planted defect returns `FAIL` and names the defect; after the fix it returns `PASS`. Conversation IDs are copied to this spec's `handoff.md`.

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | `Stop` gate under 1 second with 50 specs; Engram save limited to 5 seconds |
| **Security** | Gemini keeps zero shell access; read grants are exact files; no shell interpolation of slugs or paths; slugs match `^[a-z0-9][a-z0-9._-]*$` |
| **Accessibility** | N/A: CLI and hooks only |
| **Privacy/PII** | `Review Gate: auto` consents to sending that spec and its diff to Gemini; the secret scan runs first; Engram stores summaries locally |
| **Availability** | Gate and Engram fail open; verdict parsing and receipts fail closed |
| **Cost** | At most 3 automatic rounds per review kind and spec; reviews use the existing Gemini account |
| **Compatibility** | Specs without the new field and existing `ai-delegate` calls behave as before, except that `S21.2` failures now exit `7` |

## 5. Risks, Edge Cases & Failure Modes

- **The agent never advances `Current Phase`:** the gate stays silent. `sdlc-intake-and-spec` and `sdlc-tdd-builder` are updated to set `Challenge` and `Verify`. This remains a prose dependency; the alternative, reviewing every draft at every stop, would spend rounds on unfinished work.
- **Fabricated evidence:** the parent writes the evidence file, as today. The auditor still checks it against the diff.
- **Interaction with other `Stop` hooks** (Gentle-AI, Orca): each runs independently. `stop_hook_active` prevents this gate from extending a chain.
- **Model-initiated `mem_save` can be blocked in Claude auto mode:** on 2026-12-15 a `mcp__engram__mem_save` call was not executed because a hook changed its input after the auto mode review. `S21.9` depends on that tool, so its reminder must tell Claude to report a blocked save and finish, not to retry or use another route. `S21.8` does not depend on it: the human-approved runner and hook save their own summaries through the `engram` CLI. Approving this spec approves that path.
- **Concurrent sessions:** a per-spec, per-kind `flock` prevents duplicate reviews; the second call exits `2` with `REVIEW_IN_PROGRESS`.
- **Receipts are local:** they are not proof for CI or other machines. `handoff.md` remains the shared record.
- **Rollback:** set `AI_WORKFLOW_REVIEW_GATE=off` for immediate effect, restore the `settings.json` backup, then revert the commits.

## 6. Boundaries & Out of Scope

- **Out of scope:** automatic human approval; a `Stop` gate for Antigravity (its reviews still save to Engram through the shared runner); background daemons; CI enforcement; backfilling old specs or memories; changes to `GLOBAL_RULES.md`, the Engram plugin, or Gentle-AI review mode; a `VERSION` bump.
