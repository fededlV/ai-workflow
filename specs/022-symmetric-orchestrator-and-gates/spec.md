# Specification: `022-symmetric-orchestrator-and-gates`

- **Change ID:** `022-symmetric-orchestrator-and-gates`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `bin/ai-delegate`, `bin/ai-workflow`, `bin/lib/review_gate.py`, `bin/lib/review_runner.py`, `hooks/pre-tool-guard.py`, `hooks/sync_hooks.py`, `plugins/sdlc-studio/plugin.json`, `~/.gemini/config/hooks.json`, `~/.claude/settings.json`)
- **Surfaces:** `GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `bin/ai-delegate`, `bin/ai-workflow`, `bin/lib/review_gate.py`, `bin/lib/review_runner.py`, `hooks/pre-tool-guard.py`, `hooks/sync_hooks.py`, `install.sh`, `plugins/sdlc-studio/plugin.json`, `plugins/sdlc-studio/skills/sdlc-orchestrator/**`, `plugins/sdlc-studio/skills/sdlc-intake-and-spec/SKILL.md`, `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`, `templates/specs/_template/tasks.md`, `templates/specs/_template/handoff.md`, `tests/**`, `docs/adr/0008-symmetric-orchestrator-and-autonomous-gates.md`, `docs/enforcement-matrix.md`, `AGENTS.md`, `README.md`, `GLOSSARY.md`, `CHANGELOG.md`
- **Product Brief:** `N/A (Phase 1 of symmetric multi-agent orchestration roadmap)`
- **Status:** `Approved`
- **Approved By:** `Federico de la Vega`
- **Approval Date:** `2026-12-17`
- **Review Gate:** `auto`
- **Baseline Commit:** `23a02b44ffb130b88149ffc522c9f4b3d9f4ed82`
- **Created:** `2026-12-17`

---

## 1. Objective

Spec 021 introduced a Claude-only `Stop` review gate and a one-way (`Claude -> Gemini`) review runner. Real-world sessions exposed four operational gaps:

1. **Challenge re-run gap:** When `Spec-Challenge` returns `NOT_READY`, `review_gate.py` treated a current `NOT_READY` receipt as satisfied and exited immediately whenever `stop_hook_active` was `true`. After addressing findings in the same turn, the agent stopped and asked the human to approve an un-reverified spec.
2. **Build-slice interruption gap:** `review_gate.py` ignored `(Approved, Build)` completely, and `sdlc-tdd-builder` lacked an explicit multi-task autonomous loop, causing the agent to pause after each task (`T2a`) to ask permission for local commits and before continuing to `T2b`.
3. **Antigravity asymmetry:** Antigravity had no `Stop` hook in `~/.gemini/config/hooks.json`, and `review_runner.py` hardcoded `gemini` as the reviewer — breaking cross-vendor separation when Antigravity is the authoring agent.
4. **Monolithic inline execution & context bloat:** `GLOBAL_RULES.md` enforced `Inline Default` across all tiers, encouraging a single parent agent to read files, run noisy test logs, and edit every slice inline instead of acting as a token-lean **Orchestrator** dispatching isolated workers.

**Outcome:** Both **Claude Code** and **Antigravity** run under the same mechanical `Stop` gate and bidirectional cross-vendor `review_runner.py` (`Claude <-> Gemini`). Within a gated spec (`Review Gate: auto`), `Challenge`, `Build`, and `Verify` loop autonomously without infinite loops (progress-fingerprinted continuations, session-owned `Build` arming, and `Author Agent`-anchored cross-vendor verification) and with token-lean Orchestrator/Worker separation for Tier 2/3. Human stop gates remain explicit and minimal: spec approval (after `READY`), round-limit escalation (`3` failed rounds), genuine blockers, `Route: human-only` steps, and `git push`/PR/destructive actions.

---

## 2. Assumptions & Preconditions

Verified on this machine on 2026-12-17:

- `A1` **(Antigravity `Stop` hook contract):** Verified from `agy-customizations/docs/hooks.md`. In `~/.gemini/config/hooks.json`, `Stop` is a **flat array** of handler objects (no `matcher`/`hooks` wrapper). Input JSON uses camelCase (`continuationActive`, `terminationReason`, `fullyIdle`, `conversationId`, `cwd`, `workspacePaths`). Output is parsed strictly with protojson: `{"decision":"continue","reason":"..."}` blocks stop and continues the loop; `{"decision":""}` allows stop. Blocking is only valid when `terminationReason == "NO_TOOL_CALL"` (or absent) and `fullyIdle` is not `false`.
- `A2` **(Claude `plan` mode strict read-only allowlist):** Empirically verified on 2026-12-17 (`claude` CLI) with `claude -p --output-format json --model sonnet --effort low --permission-mode plan --tools "Read,Grep,Glob" --strict-mcp-config -- "<prompt>"`:
  - In both the main repository and a linked sibling worktree, Claude reads `<git-common-dir>/ai-workflow/reviews/demo/audit-r1.patch` with `is_error: false` and `permission_denials: []`.
  - Asking Claude to list all available tools returned strictly `Glob, Grep, Read` (zero shell, zero edit, zero `Monitor`, zero `Agent`, zero MCP tools).
  - `--` **must** precede the positional prompt so variadic tool flags never consume the prompt.
- `A3` **(Legacy specs compatibility):** Audited all 24 existing specs in `~/.config/ai-workflow/specs/`: **11** completed legacy specs (`004`, `005`, `006b`, `007`, `008`, `009`, `010`, `011`, `012`, `013`, `014`) still have `Current Phase: Build` and no `Review Gate:` header. Therefore, `Review Gate: auto` (emitted automatically by `ai-workflow new-spec`) **must remain** the gate activation marker so legacy specs are never reopened; `Review Gate: manual` serves as the explicit opt-out.
- `A4` **(Skill auto-sync & throwaway-`HOME` testability):** `bin/ai-workflow sync-links` dynamically discovers every directory under `plugins/sdlc-studio/skills/*/SKILL.md` and symlinks it to `~/.claude/skills/<name>`, while `~/.gemini/config/plugins/sdlc-studio` symlinks the whole plugin directory. Empirically verified on 2026-12-17 that `HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null` followed by `HOME="$TMP_H" python3 -B tests/verify_budgets.py`, `HOME="$TMP_H" bash tests/test_t4_skills.sh`, and `HOME="$TMP_H" bash tests/test_doctor.sh` all pass completely (`verify_budgets.py`: PASS; `test_t4_skills.sh`: 7/7 PASS; `test_doctor.sh`: 7/7 PASS) in an isolated throwaway `HOME`.
- `A5` **(Self-protection boundary):** `hooks/pre-tool-guard.py` forbids agent edits to `hooks/*`, `bin/lib/review_gate.py`, `bin/lib/review_runner.py`, `bin/lib/engram_sync.py`, `bin/lib/secret_scan.py`, `~/.claude/settings.json`, and `~/.gemini/config/hooks.json`. As in Spec 021 (`A6`), changes to protected paths during implementation and live `$HOME` installation are applied by the human (tests run against throwaway `HOME` directories).
- `A6` **(Global context budget):** `tests/verify_budgets.py` enforces `<= 200` lines / `<= 24,000` bytes per individual rule file (`GLOBAL_RULES.md`, `~/.gemini/GEMINI.md`, `~/.claude/CLAUDE.md` workflow block), `<= 10,000` bytes combined global rules for both Antigravity (`~/.gemini/GEMINI.md` + `~/.gemini/config/rules/*.md`) and Claude Code (`~/.claude/CLAUDE.md`), `<= 150` lines for `~/.claude/CLAUDE.md`, and all 5 `REQUIRED_MARKERS`. `tests/validate_schemas.py` enforces zero `>= 50`-char prose duplication between `GLOBAL_RULES.md` and any `SKILL.md`.
- `A7` **(Model naming hygiene):** `Argon` is retired from `agy` and must not be introduced in any new Spec 022 artifact; full deterministic model routing (`Hydrogen` / `Carbon` / `Neon` / `Orchestrator` / `Sonnet 5.5` / `Opus 5.5` in `policies/model-routing.json`) is scoped to follow-up Spec 023.

---

## 3. Acceptance Criteria (Deterministic & Falsifiable)

### `S22.1`: Bidirectional Cross-Vendor Review Runner & Symmetric Claude `plan` Safety
- **`S22.1a` (Short-circuit reviewer precedence & `allow_abbrev=False`):**
  - `ai-workflow review challenge <slug>` and `ai-workflow review audit <slug> --evidence <file>` accept optional `--reviewer <gemini|agy|claude>`.
  - `bin/lib/review_runner.py` sets `allow_abbrev=False` on the top-level `ArgumentParser` and every subparser (`status`, `challenge`, `audit`) so abbreviated flags such as `--force` exit `2` instead of matching `--force-round`.
  - Reviewer resolution evaluates sources in strict **short-circuit** order (only the first non-empty source is validated; lower-priority env vars are ignored when a higher-priority source is present):
    1. `--reviewer` CLI argument (`gemini` | `agy` -> `gemini` | `claude`). Invalid -> exit `2` (`REVIEW_ERROR:`).
    2. `AI_WORKFLOW_REVIEWER` env var (`gemini` | `agy` -> `gemini` | `claude`). Invalid -> exit `2` (`REVIEW_ERROR:`).
    3. `specs/<slug>/handoff.md` `- **Author Agent:**` header (`claude` -> `gemini`, `antigravity` -> `claude`). Empty, `-`, or angle-bracket placeholder (`<...>`) is treated as unset and falls through to step 4; any other literal value -> exit `2` (`REVIEW_ERROR:`).
    4. `AI_WORKFLOW_HOST_AGENT` env var (`antigravity` -> `claude`, `claude` -> `gemini`). Invalid -> exit `2` (`REVIEW_ERROR:`).
    5. Default: `gemini` (preserves backward compatibility with Spec 021).
- **`S22.1b` (Claude read-only allowlist symmetry in `bin/ai-delegate`):**
  - When `AGENT == "claude"` and `RESOLVED_ROLE_MODE == "plan"`, `bin/ai-delegate` appends `--tools Read,Grep,Glob --strict-mcp-config` and separates the positional prompt with `--` (zero shell, edit, `Monitor`, `Agent`, or MCP write tools, verified in `A2`).
  - When `AGENT == "claude"` and `RESOLVED_ROLE_MODE == "plan"`, `bin/ai-delegate` fails closed with **exact exit code `7`** (overriding any other non-zero CLI exit code such as `1`), empty stdout, and `DELEGATE_STATUS_ERROR: status=<CODE>` on stderr when any of these holds:
    - stdout does not parse as a JSON object -> `status=INVALID_JSON`.
    - `.is_error == true` -> `status=CLAUDE_ERROR`.
    - `.permission_denials` is a list containing an entry with `.tool_name == "Read"` -> `status=READ_DENIED`.
    - `.result` is missing, empty, or whitespace-only -> `status=EMPTY_RESPONSE`.
  - `edit` delegations for `claude` are unchanged and not turned into retryable failures. `S21.2c` (`--allow-read` for `gemini` in `plan` mode) remains unchanged; `review_runner.py` passes `--allow-read` only when `reviewer == "gemini"`.
- **`S22.1c` (Receipts, handoff, & cross-vendor attribution):**
  - `Receipt` dataclass in `bin/lib/review_runner.py` gains `reviewer: str = "gemini"`. `write_receipt()` writes `"reviewer": "<gemini|claude>"` into `<git-common-dir>/ai-workflow/reviews/<slug>/<kind>.json` (`schema_version: 1`). `read_receipt()` accepts Spec 021 receipts without `"reviewer"` (defaulting `reviewer` to `"gemini"`) and treats any value outside `("gemini", "claude")` as corrupt.
  - `sync_review()` attributes the actual reviewer (`"Claude <kind>..."` vs `"Gemini <kind>..."`) in the Engram observation.
  - All three hardcoded `"Gemini audit"` strings in `bin/lib/review_gate.py` (Verify reason, Complete-unverified reason, and `save_closure()` Engram summary) are replaced with reviewer-aware attribution (`"Claude"` vs `"Gemini"`, derived from `expected_reviewer` for active gate prompts and `receipt.reviewer` for closures).
  - `review status <slug>` keeps the exact Spec 021 output line format (`<kind>: <state> verdict=<v> round=<N> failed_rounds=<n>`).

### `S22.2`: Dual-Agent `Stop` Gate Symmetry (`Claude Code` & `Antigravity`)
- **`S22.2a` (Fail-open CLI parsing & output schema):** `bin/lib/review_gate.py` parses `--agent <claude|antigravity>` (default `claude`) **without** `argparse` exiting `2`. An unrecognized or missing `--agent` value logs one `WARN` on stderr, fails open, and exits `0` with empty stdout (never returning exit `2`, which Claude treats as "keep working").
  - `--agent claude`: emits `{"decision":"block","reason":"..."}` when blocking, or empty stdout when allowing stop.
  - `--agent antigravity`: emits `{"decision":"continue","reason":"..."}` when blocking, or `{"decision":""}` when allowing stop (strict protojson). On malformed stdin, global exemptions, or internal fail-open errors, `--agent antigravity` emits `{"decision":""}` and exits `0`.
- **`S22.2b` (Antigravity input normalization, exemptions, cross-vendor identity, & `S21.9` scope):**
  - Continuation flag reads `continuationActive` (for `antigravity`) or `stop_hook_active` (for `claude`).
  - For `antigravity`: if `terminationReason` is non-empty and `!= "NO_TOOL_CALL"`, or if `fullyIdle` is explicitly `false`, emit `{"decision":""}` and exit `0` immediately (skipping gate blocks and closure saves).
  - Working directory resolves `payload.get("cwd")`, else first non-empty string element of `payload.get("workspacePaths")`, else `os.getcwd()`.
  - Session ID resolves `payload.get("conversationId") or payload.get("session_id")`.
  - **Author-anchored cross-vendor enforcement (no host ping-pong, no reopening `Complete`):**
    - For `Complete`: `audit_passed(spec)` accepts a `PASS` receipt from **either** valid reviewer (`"gemini"` or `"claude"`), and in a fresh clone accepts the highest `audit-r<N>` row marked `PASS` in `handoff.md` regardless of which host (`--agent claude` or `--agent antigravity`) is stopping. A finished Claude-audited spec stays silent in Claude Code, and a Gemini-audited spec stays silent in Antigravity.
    - For `Challenge` and `Verify`: `expected_reviewer(spec, host_agent)` checks `handoff.md` `- **Author Agent:**` (defined as the author of the content currently under review) first (`antigravity` -> `"claude"`, `claude` -> `"gemini"`). If `Author Agent` has an unrecognized non-placeholder literal value, emit one `WARN` on stderr and skip the spec (per-spec exemption, matching invalid `Tier`). Only when `Author Agent` is unset/placeholder does it fall back to opposite of `host_agent` (`"claude"` for `--agent antigravity`, `"gemini"` for `--agent claude`). If `session-owner.json` exists and its `agent` differs from `Author Agent`, emit one `WARN` on stderr so stale `Author Agent` headers are surfaced immediately. A receipt whose `reviewer != expected_reviewer` is treated as not current (blocking same-vendor self-review without ping-ponging across hosts).
  - Block reasons always pass `--reviewer <expected>` explicitly so host env overrides like `AI_WORKFLOW_REVIEWER` cannot misroute the suggested command: `ai-workflow review challenge <slug> --reviewer <expected>` and `ai-workflow review audit <slug> --evidence <file> --reviewer <expected>`.
  - Scope of `S21.9` transcript-based memory reminder: `S21.9` (`unsaved_commit`) remains **Claude-only** in Spec 022 (never runs under `--agent antigravity`). Antigravity still receives deterministic `S21.8` review and closure saves to Engram via `review_runner.py` and `review_gate.py`.
- **`S22.2c` (Antigravity `hooks.json` installation via `hooks/sync_hooks.py`):**
  - `ai-workflow sync-links --with-hooks` writes both `PreToolUse` and flat `Stop` inside `"ai-workflow-guard"` in `~/.gemini/config/hooks.json`:
    - `Stop` handler command: `if [ -f <root>/bin/lib/review_gate.py ]; then python3 -B <root>/bin/lib/review_gate.py --agent antigravity; else printf '{"decision":""}\n'; fi` with `"timeout": 10`.
  - Other top-level hook sets (e.g., `orca-status`) stay byte-identical; `--dry-run` writes nothing; a second run outputs `MERGE_HOOKS: OK (0 changes)` without creating backups.
  - Executing the installed Antigravity `Stop` command when `review_gate.py` is missing exits `0` and prints `{"decision":""}`.

### `S22.3`: Loop-Safe, Session-Scoped Autonomous `Challenge`, `Build`, and `Verify` Loops
Given a repository containing a spec with `- **Review Gate:** \`auto\`` (`manual` or absent is skipped, preserving `A3` / `S21.1`):

| Spec state | Blocks when | State fingerprint (`slug`, `gate_key`, `fp`) | Reason instructs agent to |
| :--- | :--- | :--- | :--- |
| Tier 3, `Draft`, phase `Challenge` | No current expected-reviewer challenge receipt | `(slug, "challenge-run", challenge_sha256)` | Run `ai-workflow review challenge <slug> --reviewer <expected>` |
| Tier 3, `Draft`, phase `Challenge` *(only for the owning session)* | Current expected-reviewer receipt has `verdict == "NOT_READY"` and `failed_rounds < 3` | `(slug, "challenge-fix", challenge_sha256, round)` | Address findings in `spec.md`/`tasks.md` and re-run `review challenge` until `READY` (unless the user asked to pause or asked an unrelated question, in which case answer and stop) |
| Tier 2 or 3, `Approved`, phase `Build` *(only for the owning session)* | `tasks.md` has `>= 1` actionable pending task (`T#`) | `(slug, "build", sha256(actionable_pending_ids + head_sha))` | Continue executing and committing local slices for pending `<T#...>` without pausing between tasks (unless the user asked to pause or asked an unrelated question, in which case answer and stop) |
| Tier 2 or 3, `Approved`, phase `Build` *(only for the owning session)* | `tasks.md` has `>= 1` valid parsed task, `0` actionable pending tasks, `0` `blocked` tasks, and `0` unparsed task-like headings | `(slug, "build-to-verify", head_sha)` | Finalize `tasks.md`, set `Current Phase: Verify` in `handoff.md`, and run verification + cross-vendor audit (unless the user asked to pause) |
| Tier 2 or 3, `Approved`, phase `Verify` | No current expected-reviewer audit receipt | `(slug, "audit-run", audit_sha256)` | Run verification commands to `mktemp` outside repo and run `ai-workflow review audit <slug> --evidence <file> --reviewer <expected>` |
| Tier 2 or 3, `Approved`, phase `Verify` *(only for the owning session)* | Current expected-reviewer receipt has `verdict == "FAIL"` and `failed_rounds < 3` | `(slug, "audit-fix", audit_sha256, round)` | Fix audit findings, re-run verification, and re-run `review audit` until `PASS` (unless the user asked to pause or asked an unrelated question, in which case answer and stop) |
| Tier 2 or 3, `Approved`, phase `Complete` | Audit not `PASS` (from either valid reviewer) | `(slug, "complete-unverified", slug)` | Return to `Verify` and finish the audit |

- **`S22.3a` (Deterministic `tasks.md` parser — excludes `human-only`, `blocked`, and non-task headings, warns on malformed task-like headings):**
  - Matches level-3 task headings whose ID starts with a letter and contains at least one digit, allowing common separators (`:`, `.`, `-`, `–`, `—`, or end-of-line): `^###\s+`?([A-Za-z][A-Za-z0-9._-]*[0-9][A-Za-z0-9._-]*)`?(?:\s*[:.\-\u2013\u2014]|\s*$)` (covers `` ### `T1`: ``, `### T1 - Title`, `` ### `T2` — Title ``, `### T3. Title`). Ordinary prose headings (`### Notes`, `### Background`) are ignored.
  - Any `### ` heading matching a task-like prefix (`^###\s+`?(?:[A-Za-z]+[0-9]|Task\s+[0-9])`, case-insensitive) that fails the heading regex OR lacks a `- **Status:**` line emits one `WARN` on stderr and increments `unparsed_task_headings`. When `unparsed_task_headings > 0`, `build-to-verify` is **never emitted** (preventing premature transition to `Verify`).
  - Within each valid task section:
    - Reads `- **Route:** <value>` (if present). If the first normalized token (stripped of backticks/whitespace, lowercased) is `human-only`, the task is classified **human-only** and excluded from the agent's actionable set.
    - Reads `- **Status:** <value>` (case-insensitive): first checks for `[x]` -> **done** or `[!]` -> **blocked**; otherwise strips backticks and any leading checkbox (`[ ]`, `[x]`, `[!]`) before extracting the first normalized word (`done`/`complete`/`completed`/`skipped` -> **done**; `blocked` -> **blocked**; anything else -> **actionable pending**, unless `Route: human-only`).
  - Fallback: only when zero task-like `### ` headings exist in `tasks.md`, parse top-level `- [ ] ` / `- [x] ` items under `## Task Breakdown` (or the whole file if that heading is absent).
  - If `tasks.md` yields zero valid parsed tasks, fail open with one `WARN` on stderr (never block). If actionable pending is `0` and `>= 1` task is `blocked`, allow stop with one `WARN` (human must unblock).
- **`S22.3b` (Session-owned arming, cross-turn `Build` fingerprint, progress-aware continuation, closures, & memory reminder):**
  - **Spec session ownership:** `build`, `build-to-verify`, `challenge-fix`, and `audit-fix` fire **only** when `<git-common-dir>/ai-workflow/reviews/<slug>/session-owner.json` exists AND its `session_sha256` matches `sha256(session_id)` AND its `agent` matches the stopping `--agent` (`claude` or `antigravity`). If no `session-owner.json` exists, `session_id` is missing, or another session/host owns the spec, those gates stay silent (unrelated Q&A sessions and secondary hosts are never hijacked).
  - **Automatic ownership claim (orchestrator-only):** In `hooks/pre-tool-guard.py`, whenever an **allowed** file-edit tool call (`Edit|Write|MultiEdit|edit_file|write_file|replace_file_content|multi_replace_file_content|write_to_file`) targets `specs/<slug>/spec.md`, `specs/<slug>/handoff.md`, or `specs/<slug>/tasks.md` inside a Git repository, `AI_WORKFLOW_DELEGATED != "1"`, and the hook payload carries `session_id` (Claude) or `conversationId` (Antigravity), `pre-tool-guard.py` atomically writes `{"schema_version":1,"session_sha256":"<sha256>","agent":"<claude|antigravity>","updated":<epoch>}` to `<git-common-dir>/ai-workflow/reviews/<slug>/session-owner.json` (mode `0600`, strictly fail-open so a write error never denies an edit). Skipping `AI_WORKFLOW_DELEGATED=1` ensures delegated workers in linked worktrees never steal ownership from the orchestrator.
  - **Per-session gate state:** Persisted atomically at `<git-common-dir>/ai-workflow/gate-state/<sha256(session_id)>.json` (mode `0600`; files older than 30 days pruned opportunistically), storing `count` (continuations in current turn), `last_fp` (last non-build fingerprint string `"<slug>:<gate_key>:<fp>"`), and `last_build_fp` (last `build`/`build-to-verify` fingerprint string `"<slug>:<gate_key>:<fp>"`, **preserved across user turns**).
  - **When continuation flag is `false` (new user turn):** Reset `count = 0` and `last_fp = null`, while **keeping `last_build_fp`**. Evaluate candidate `(slug, gate_key, fp)`:
    - For `build` / `build-to-verify`: if candidate matches `last_build_fp` (e.g., user asked the owner session to pause and explain, so `pending_ids` and `HEAD` did not change), **allow stop immediately**! Otherwise set `last_build_fp = candidate`, `count = 1`, persist gate-state, and block.
    - For every non-build block (`challenge-run`, `challenge-fix`, `audit-run`, `audit-fix`, `complete-unverified`): set `last_fp = candidate`, `count = 1`, persist gate-state, and block.
    - If persisting gate-state fails on a new turn (unwritable state dir), log one `WARN` on stderr and still emit the first block; on any subsequent continuation turn where gate-state cannot be read/written, fail-safe allow stop.
  - **When continuation flag is `true`:**
    - If `session_id` / `conversationId` is missing, or gate-state cannot be read/written -> allow stop (fail-safe; preserves `S21.7` global safety).
    - Compare candidate against `last_build_fp` (for `build`/`build-to-verify`) or `last_fp` (for other keys). If identical (zero progress) **OR** `count >= 8` (`MAX_CONTINUATIONS_PER_TURN = 8`) -> allow stop immediately.
    - If different AND `count < 8` -> increment `count`, persist the updated fingerprint (`last_build_fp` or `last_fp`), and block.
  - **Closures & memory reminder on continuations:**
    - `save_closures()` (`S21.8`) ALWAYS runs whenever no spec gate blocks, **including on continuation turns**, so autonomous completion into `Complete` saves the Engram closure immediately.
    - `memory_reminder()` (`S21.9`, Claude-only) runs when no spec gate blocks and no closure was saved in this stop; on a continuation turn it respects `count < 8` (using fingerprint `("_session", "memory-reminder", session_id)`) and still triggers at most once per session via its existing session marker.
- **`S22.3c` (Preserved stop gates & performance):**
  - Tier 3 `Draft` with current expected-reviewer `READY` receipt allows stop (human approval gate).
  - `failed_rounds >= 3` warns on stderr and allows stop (human decides).
  - Outage pause (`1` hour after attempt without verdict), `flock` held lock skip, `Align/Specify` non-blocking, `Complete` non-reopening across both hosts, and `< 1` second runtime with 50 specs remain intact.
  - Supersedes Spec 021 `S21.7` rows where `Build` never blocked and where current `NOT_READY`/`FAIL` (`< 3` rounds) stayed silent; `tests/test_review_gate.sh` is updated accordingly.

### `S22.4`: Token-Lean `sdlc-orchestrator` Skill & Global Contract Alignment
- **`S22.4a` (`sdlc-orchestrator` skill):**
  - Create `plugins/sdlc-studio/skills/sdlc-orchestrator/SKILL.md` (`<= 55` lines, valid YAML frontmatter, zero `>= 50`-char prose duplication against `GLOBAL_RULES.md`).
  - Register `"skills/sdlc-orchestrator"` in `plugins/sdlc-studio/plugin.json` (updating `description` count from seven to eight), in `tests/validate_schemas.py` (`REQUIRED_SKILLS` + `SKILL_MAX_LINES["sdlc-orchestrator"] = 55`), and in `tests/test_t4_skills.sh` (including a `> 55`-line negative test).
  - Encodes:
    1. Orchestrator role for Tier 2/3 (`Status: Approved`): set `- **Author Agent:**` in `handoff.md` and coordinate `tasks.md` without flooding main context with raw file dumps or verbose passing test logs.
    2. Isolated worker dispatch (`--worktree` / subagents) scoped strictly to each `T#`'s files and `S#` criteria.
    3. Compact worker handback contract (`<= 15` lines: task ID, commit/diff summary, files changed, verify cmd + exit code + concise summary with full log in `mktemp`, `Risk:`).
    4. Autonomous execution across actionable `T1..Tn` and local slice commits (`<= 400` lines) without pausing between tasks; finalize and commit `tasks.md` **before** entering `Verify` so the audit receipt stays current.
    5. Exact 5 Human Stop Gates: spec approval after `READY`, 3-round review limit, genuine blocker/product ambiguity, `Route: human-only` steps, and `git push`/PR/destructive ops.
    6. Clean phase boundary recommendation (fresh session or `/compact` after `Status: Approved`).
- **`S22.4b` (Global rules & companion skill updates):**
  - Update `GLOBAL_RULES.md`, `rules/GEMINI.md`, and `rules/claude-workflow-block.md`: scope `Inline Default` to **Tier 1 (`<= 100` lines)** and designate **Orchestrator Mode** for approved Tier 2/3 specs.
  - `tests/verify_budgets.py` (enforcing `<= 200` lines / `<= 24,000` bytes per individual rule file, `<= 10,000` bytes combined global rules, `<= 150` lines for `~/.claude/CLAUDE.md`, and all 5 `REQUIRED_MARKERS`) and `tests/validate_schemas.py` (zero `>= 50`-char prose duplication) pass with exit `0` — verified in throwaway `HOME` prepared by `./bin/ai-workflow sync-links` before live `$HOME` sync (`T5`, `T7`), and against live `$HOME` after `T8`.
  - Update `plugins/sdlc-studio/skills/sdlc-intake-and-spec/SKILL.md` (set `- **Author Agent:**`, cross-vendor `--reviewer claude` from Antigravity, automatic `Challenge` loop until `READY`) and `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md` (update `- **Author Agent:**` when entering `Build`, continuous slice execution, finalizing `tasks.md` before `Verify`, and concise test output hygiene).

### `S22.5`: Scoped Local-Automation Guardrails, Templates, ADR 0008, & Docs
- **`S22.5a` (Mechanical human-gate guards in `hooks/pre-tool-guard.py`):**
  - `pre-tool-guard.py` emits `"ask"` (`HUMAN_AUTH_REQUIRED`) for the 4 CLI/script entrypoints (matched by basename so invocations like `cd hooks && python3 sync_hooks.py` and `bash install.sh --with-hooks` are covered) that mutate hooks or pass `--force*`:
    1. `ai-workflow` `sync-links` with `--with-hooks` and without `--dry-run`.
    2. `install.sh` with `--with-hooks` and without `--dry-run`.
    3. Direct invocation of `sync_hooks.py` (unless its third positional arg `dry_run` is `"1"`).
    4. `ai-workflow review ...` or direct `review_runner.py ...` with `--force-round` or any `--force*` flag.
  - Plain `ai-workflow review challenge|audit|status` (without `--force*`), `ai-workflow sync-links --dry-run`, and `install.sh --dry-run` stay `"allow"`. Covered by unit tests in `tests/test_hooks.sh` (`T4`).
- **`S22.5b` (Scoped human `permissions.allow` / `permissions.ask` recommendation):**
  - Document the exact scoped rules for human opt-in installation in `~/.claude/settings.json` (never mutated by `sync_hooks.py`):
    - `permissions.allow`: `Bash(ai-workflow review challenge:*)`, `Bash(ai-workflow review audit:*)`, `Bash(ai-workflow review status:*)`, `Bash(ai-workflow prompts resolve:*)`, `Bash(ai-delegate:*)`, `Bash(git add:*)`, `Bash(git commit:*)`.
    - `permissions.ask`: `Bash(git push:*)`, `Bash(ai-workflow sync-links:*)`, `Bash(ai-workflow review *--force*)`.
- **`S22.5c` (Templates, ADR 0008, & docs):**
  - Update `templates/specs/_template/tasks.md` `Route:` hint to `worker | parallel-worktree | inline (Tier 1 only) | human-only` while keeping `- **Status:** \`[ ] pending\``.
  - Update `templates/specs/_template/handoff.md` with `- **Author Agent:** \`<claude | antigravity>\``.
  - Author `docs/adr/0008-symmetric-orchestrator-and-autonomous-gates.md` (superseding ADR 0007's Claude-only, one-way runner, `Build`-silent, and single-continuation rules).
  - Update `AGENTS.md` (`8 SDLC skills`, `Dual-agent Stop review gate`), `install.sh` help text (`dual-agent Stop review gate`), `docs/enforcement-matrix.md`, `bin/ai-workflow` help text (`--reviewer`), `README.md`, `GLOSSARY.md`, and `CHANGELOG.md`.

### `S22.6`: Worktree-Safe Pre-Install Regression, Live Proof, `Verify` Exit Audit, & Post-Install Verification
- **`S22.6a` (Pre-install verification — `T7`, before `Verify`, fail-fast & worktree-safe):**
  - Executed inside a `set -euo pipefail` subshell with `PYTHONDONTWRITEBYTECODE=1 AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off`:
    1. Syntax checks on `install.sh`, `bin/ai-workflow`, `bin/ai-delegate`, `bin/project-bootstrap`, `scripts/restore-backup.sh`.
    2. `python3 -B tests/validate_schemas.py`.
    3. Every `tests/test_*.sh` **except** the 3 `$HOME`-symlink-coupled suites (`tests/test_t0_rdd_env.sh`, `tests/test_t4_skills.sh`, `tests/test_doctor.sh`).
    4. `tests/verify_budgets.py`, `tests/test_t4_skills.sh`, and `tests/test_doctor.sh` executed under a throwaway `HOME` prepared with `HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null` (so the worktree's own `bin/ai-workflow` and rules are tested).
    5. `tests/test_t0_rdd_env.sh` is explicitly deferred to post-merge live `$HOME` `T8` (because it checks live `$HOME/.local/bin/{claude,agy,ai-workflow,project-bootstrap}` and `gentle-ai review mode status`).
  - Live cross-vendor proof in a throwaway repository using `./bin/ai-workflow review challenge <slug> --reviewer claude` verifying real Claude `plan` mode (`--tools Read,Grep,Glob --strict-mcp-config --`) returns a parsed `REVIEW_VERDICT`, writes a receipt with `"reviewer": "claude"`, and records the session ID in `handoff.md`.
- **`S22.6b` (`Verify` phase exit criterion — outside `tasks.md`):**
  - After `T1`–`T7` are marked `[x] done` and committed (making `tasks.md` final), set `Current Phase: Verify`, capture `T7` verification evidence to `mktemp`, and run `./bin/ai-workflow review audit 022-symmetric-orchestrator-and-gates --reviewer gemini --evidence <file>` until `REVIEW_VERDICT: PASS`. Then set `Current Phase: Complete`.
- **`S22.6c` (Post-install live `$HOME` verification — human `T8`):**
  - After merging to `main` and running `ai-workflow sync-links --with-hooks` on live `$HOME`, unmodified `bash tests/run_all.sh` (including `tests/test_t0_rdd_env.sh` and `S13.4` zero-side-effect snapshot) exits `0` (`ALL SUITES PASSED (T0–T5)`).

---

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | `Stop` gate completes in `< 1` second with 50 specs on both Claude Code and Antigravity; zero network/model calls inside `review_gate.py`. |
| **Security** | Both `gemini` (`deny: ["command(*)"]`) and `claude` (`--tools Read,Grep,Glob --strict-mcp-config`) enforce strict allowlist/zero-shell, zero-edit read-only boundaries in `plan` mode. `pre-tool-guard.py` mechanically gates all 4 hook-mutation / `--force*` routes with `ask`, and `review_runner.py` disables argparse flag abbreviation (`allow_abbrev=False`). |
| **Accessibility** | N/A: CLI, hooks, and markdown skills only. |
| **Privacy/PII** | Secret scanning (`secret_scan.py`) runs identically before sending specs/diffs/evidence to either `gemini` or `claude`. Gate state and `session-owner.json` store only hashes, agent names, and timestamps (`0600`). |
| **Availability** | `review_gate.py` fails open on errors, invalid `--agent`, missing session IDs, unparseable `tasks.md`, and repeated identical state fingerprints (`MAX_CONTINUATIONS_PER_TURN = 8`). Verdict parsing and read-only `ai-delegate` checks fail closed (`exit 7`). |
| **Cost** | Hard cap of `3` failed review rounds (`MAX_FAILED_ROUNDS`) and `8` continuations per turn (`MAX_CONTINUATIONS_PER_TURN`). Token-lean Orchestrator contract reduces main-window context growth across multi-slice builds. |
| **Compatibility** | Legacy specs without `Review Gate: auto` (including `specs/001`–`021`) remain untouched. Existing `ai-workflow review` calls without `--reviewer` default to `gemini`. Spec 021 receipts without `"reviewer"` remain readable (defaulting to `"gemini"`). `Complete` specs accept `PASS` from either reviewer on both hosts. |

---

## 5. Risks, Edge Cases & Failure Modes

- **Risk 1 (Infinite continuation loop if an agent repeatedly edits without finishing):**
  - *Mitigation:* Two independent breakers: (1) identical `(slug, gate_key, fp)` stops immediately on the very next stop; (2) hard cap `MAX_CONTINUATIONS_PER_TURN = 8` stops the turn even when state keeps changing.
- **Risk 2 (Antigravity protojson strictness on `Stop` hook stdout):**
  - *Mitigation:* `--agent antigravity` emits strictly `{"decision":"continue","reason":"..."}` or `{"decision":""}` with no extra keys, including on every early-return and fail-open path, and the installed shell wrapper prints `{"decision":""}` if `review_gate.py` is absent.
- **Risk 3 (Unrelated Q&A session, second host, or human pause during `Build` / `Challenge` / `Verify`):**
  - *Mitigation:* `build`, `build-to-verify`, `challenge-fix`, and `audit-fix` fire only for the session matching `session-owner.json` (unrelated sessions and other hosts stay silent; delegated workers with `AI_WORKFLOW_DELEGATED=1` never steal ownership). `last_build_fp` persists across user turns so pausing without editing tasks/HEAD allows stop immediately, and block reasons explicitly tell the agent to stop if the user asked to pause or asked an unrelated question. Marking a task `blocked` also stops immediately with a `WARN`.
- **Risk 4 (Live checkout edits & untracked spec files before worktree creation):**
  - *Mitigation:* Because live `~/.local/bin/*`, `~/.gemini/GEMINI.md`, and the installed Claude `Stop` hook symlink to `~/.config/ai-workflow/`, first commit the approved `specs/022-symmetric-orchestrator-and-gates/` and `docs/adr/0008-symmetric-orchestrator-and-autonomous-gates.md` onto branch `feat/022-symmetric-orchestrator-and-gates` split into two commits (`<= 400` authored lines each: `spec.md` + `handoff.md`, then `tasks.md` + `ADR 0008`), then create the sibling worktree (`git worktree add ../ai-workflow-worktrees/spec-022 feat/022-symmetric-orchestrator-and-gates`) so the worktree contains the spec and live `$HOME` symlinks stay untouched during build (or set `AI_WORKFLOW_REVIEW_GATE=off`).
- **Risk 5 (`--tools` swallowing positional prompt in `claude` CLI):**
  - *Mitigation:* Verified in `A2`; `bin/ai-delegate` unconditionally places `--` before `"$USER_PROMPT"` when invoking `claude` in `plan` mode, verified by unit tests in `T1` and live proof in `T7`.
- **Risk 6 (Rollback):**
  - *Mitigation:* Set `AI_WORKFLOW_REVIEW_GATE=off` for immediate bypass; restore pre-sync backups of `~/.gemini/config/hooks.json` and `~/.claude/settings.json`; revert commits.

---

## 6. Boundaries & Out of Scope

- **In Scope:**
  - Bidirectional `review_runner.py` (`--reviewer`, `AI_WORKFLOW_REVIEWER`, `Author Agent`, `AI_WORKFLOW_HOST_AGENT`, `allow_abbrev=False`) and Claude `plan`-mode allowlist hardening in `bin/ai-delegate`.
  - Dual-agent `review_gate.py` (`--agent claude|antigravity`, fail-open CLI parsing), `Author Agent`-anchored cross-vendor checks (`Complete` non-reopening on either host), session-owned `Build` arming via `pre-tool-guard.py`, cross-turn `Build` fingerprint, progress-aware continuation, autonomous `Challenge` / `Build` / `Verify` loops, and Antigravity `Stop` hook sync in `hooks/sync_hooks.py`.
  - Mechanical `ask` guards in `hooks/pre-tool-guard.py` for all 4 hook-mutation / `--force*` routes, plus scoped human `permissions.allow` / `permissions.ask` documentation.
  - `sdlc-orchestrator` skill, `GLOBAL_RULES.md` / mirror updates, `sdlc-intake-and-spec` / `sdlc-tdd-builder` updates, `tasks.md` & `handoff.md` template updates, ADR 0008, `AGENTS.md` and docs updates, and full test coverage.
- **Out of Scope (Explicitly Deferred):**
  - **`Spec 023`:** `policies/model-routing.json` (`Hydrogen` / `Carbon` / `Neon` / `Orchestrator` / `Sonnet 5.5` / `Opus 5.5`), cleaning up `Argon`/`3.8 Flash` in `sdlc-model-router/SKILL.md`, duplicate `context7` MCP cleanup, and `verify_budgets.py` skill/MCP bloat checks.
  - **`Spec 024`:** `ai-workflow spec lint`, `--run-verify` runner-collected evidence, `--json-schema` structured review outputs, and CLI-enforced phase transitions.
  - Antigravity `S21.9` transcript parser, automatic human approval of specs, unattended `git push`, `VERSION` bump, or mutating `permissions.allow` inside `sync_hooks.py`.
