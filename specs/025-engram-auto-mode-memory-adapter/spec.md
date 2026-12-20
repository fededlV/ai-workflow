# Specification: `025-engram-auto-mode-memory-adapter`

- **Change ID:** `025-engram-auto-mode-memory-adapter`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-workflow`, `bin/lib/engram_sync.py`, `bin/lib/review_gate.py`, `rules/claude-workflow-block.md`, plus `Route: human-only` live `sync-links` and a `~/.claude/settings.json` probe)
- **Surfaces:** `bin/ai-workflow`, `bin/lib/engram_sync.py`, `bin/lib/review_gate.py`, `rules/claude-workflow-block.md`, `docs/adr/0010-engram-auto-mode-memory-adapter.md`, `docs/roadmap/ROADMAP.md`, `GLOSSARY.md`, `CHANGELOG.md`, `tests/test_memory_save.sh`, `tests/test_engram_sync.sh`, `tests/test_review_gate.sh`, `tests/run_all.sh`, and `Route: human-only` targets `~/.claude/CLAUDE.md` (via `ai-workflow sync-links`) and `~/.claude/settings.json` (`permissions.allow` probe only)
- **Product Brief:** `docs/roadmap/ROADMAP.md` (§9 Post-v3.3 Roadmap — Spec 025, split on `2026-12-20`) & `docs/adr/0010-engram-auto-mode-memory-adapter.md`
- **Status:** `Approved`
- **Approved By:** `Federico de la Vega`
- **Approval Date:** `2026-12-20`
- **Review Gate:** `auto`
- **Baseline Commit:** `fb4bff7498ada603fda5c95801fbf5ba477d7344`
- **Created:** `2026-12-20`

---

## 1. Objective

Claude Code auto mode cannot save memories to Engram:

1. The `engram@engram` plugin (`0.1.16`) registers a `PreToolUse` hook (`engram hook claude-pre-tool-use`, `onFailure: block`) on every mutating `mcp__engram__*` tool. The hook always returns `hookSpecificOutput.updatedInput` (it injects `session_id`).
2. Auto mode reviews the original input. Because a hook changed it afterwards, the classifier returns no verdict and the call is refused (reproduced live on `2026-12-20`; see `A1`).
3. The workflow therefore loses durable decisions in every auto-mode session. The Stop gate's `memory_reminder` currently tells the agent to report and stop, so nothing is saved.

**Outcome:** a sanctioned, auditable CLI route, `ai-workflow memory save`, that agents call through `Bash` (which the Engram hook does not match). It reuses `engram_sync.py` and its `secret_scan` guard, and unlike the fail-open closure path it reports failure through a non-zero exit code so the agent can tell the user. `review_gate.py` counts the adapter as a save. The Claude rule block and the gate reminder name the adapter as the single fallback when `mem_save` is refused for this reason. A human-only probe records whether a `permissions.allow` entry makes `mem_save` work directly; the adapter stays as the fallback either way. Third-party framework resilience (ownership/tool-contract policies, drift checks, smoke suite, upgrade playbook) moves to a separate Spec 027 (`S25.5`).

---

## 2. Assumptions & Preconditions

- `A1` **(Live reproduction, `2026-12-20`, `engram 3.7.2`, plugin `0.1.16`, Claude Code `2.1.353`):**
  - Hook output for a sample `mcp__engram__mem_save` payload: `{"hookSpecificOutput":{"hookEventName":"PreToolUse","updatedInput":{"content":"c","session_id":"x","title":"t"}}}` (exit `0`).
  - A real `mcp__engram__mem_save` call in auto mode was refused with: "a hook changed this call's input after auto mode reviewed it, so the review does not cover what would run".
  - The hook matcher is `^(mcp__engram__|mcp__plugin_engram_engram__)(mem_save|mem_update|…|mem_compare)$`; it never matches `Bash`.
  - Read-only Engram MCP tools (`mem_search`, `mem_get_observation`) are not matched and work in auto mode.
- `A2` **(Engram CLI behavior, verified in a throwaway `ENGRAM_DATA_DIR`):**
  - `engram save <title> <content> [--type T] [--project P] [--scope S] [--topic K]` exits `0` and upserts by `--topic` (a second save with the same topic reported `Memory saved: #1`). Without `--type` Engram stores type `manual`.
  - Engram does **not** validate `--type` (`--type bogus` exits `0`), so the adapter must.
  - `engram save` has no stdin mode; content is passed as an argument (already true of `engram_sync.save`).
  - **Leading dash:** a positional starting with `-` is parsed as a flag: `engram save t "- What: x"` exits `1` with `engram: unknown save flag: - What: x`; a `-`-prefixed title fails the same way; `--` is not supported (`save requires exactly two positional arguments`). A single leading space avoids flag parsing, and Engram trims it on storage (`" - What: x"` was stored and returned as `- What: x`). Embedded newlines followed by `-` are stored intact.
- `A3` **(Bash route is not rewritten):** `hooks/pre-tool-guard.py --agent claude` returns `permissionDecision: allow` with no `updatedInput` for `printf %s body | ai-workflow memory save --topic t --title x`. The other `PreToolUse` hooks in `~/.claude/settings.json` emit `{}`.
- `A4` **(No duplicate Engram MCP registration remains):** `~/.claude.json` defines `mcpServers.engram` (`engram mcp --tools=agent`). Plugin `0.1.16` ships no `.mcp.json` and no `mcpServers` in `plugin.json`, so ROADMAP §2 `P-03` is resolved upstream: the plugin now contributes only hooks and a skill. This spec records `P-03` as resolved and does not edit `~/.claude.json`.
- `A5` **(Budgets):** `rules/claude-workflow-block.md` is `19` lines / `1,832 B`. The Claude global footprint cap in `tests/verify_budgets.py` (`10,000 B` / `150` lines) leaves room for one added line.
- `A6` **(Self-protection boundary):** `hooks/pre-tool-guard.py` `PROTECTED_PATHS` includes `bin/lib/engram_sync.py` and `bin/lib/review_gate.py` (substring match, enforced in sibling worktrees too). As in Spec 022 `A5` and Spec 024 `T4a`/`T4b`, a worker prepares a reviewed unified patch for those files plus the tests (tests are not protected); the human applies and commits the patch.
- `A7` **(Test environment):** `tests/run_all.sh` exports `AI_WORKFLOW_ENGRAM=off`; any suite that expects saves must `unset AI_WORKFLOW_ENGRAM ENGRAM_PROJECT` first (as `tests/test_engram_sync.sh` does).

---

## 3. Acceptance Criteria (Deterministic & Falsifiable)

All tests run with `HOME` and `ENGRAM_DATA_DIR` pointed at throwaway directories, `AI_WORKFLOW_ENGRAM` and `ENGRAM_PROJECT` unset (`A7`), and a mock `engram` first on `PATH` (pattern of `tests/test_engram_sync.sh`). No test touches the real Engram store.

### `S25.1`: `ai-workflow memory save` CLI contract

**Command:** `ai-workflow memory save --topic <K> --title <T> [--type <TYPE>] [--project <P>] [--cwd <DIR>]`, content on stdin. Each option accepts `--opt <value>` and `--opt=<value>`; the token after `--opt` is consumed verbatim as the value even when it starts with `-` (explicit argv parser, not `argparse`). `-h`/`--help` prints usage to stdout and exits `0` before any other step.

**Evaluation order (first failing step decides the exit code):** (1) argument parsing and validation → `2`; (2) `AI_WORKFLOW_ENGRAM=off` → `5`; (3) secret scan → `3`; (4) locating and running `engram` → `4`; success → `0`. Every non-zero exit writes exactly one stderr line and nothing to stdout.

- **`S25.1a` (success):**
  - **Given:** a git repository as cwd and the mock `engram` exiting `0`.
  - **When:** `printf 'What: x\n' | ai-workflow memory save --topic arch/x --title "X" --type architecture` runs from that cwd.
  - **Then:** exit `0`; stdout is exactly `SAVED topic=arch/x type=architecture`; the mock receives argv `save X "What: x" --type architecture --topic arch/x` with cwd equal to the caller's cwd. The command works from any caller cwd (the dispatcher resolves `engram_sync.py` via `resolve_script_dir`).
- **`S25.1b` (project and cwd):**
  - **Given:** `--project p1 --cwd <dir>` where `<dir>` is an existing directory.
  - **When:** the command runs.
  - **Then:** the mock receives `--project p1` and runs with cwd `<dir>`; without `--project`, no `--project` flag is passed (Engram resolves it from cwd, as `engram_sync.save` does today).
- **`S25.1c` (type allowlist):**
  - **Given:** `--type` outside `{decision, architecture, bugfix, discovery, pattern, config, preference}`, or omitted.
  - **When:** the command runs.
  - **Then:** an unknown type exits `2` with `ERROR: invalid --type` and the mock is never called; an omitted type defaults to `decision`.
- **`S25.1d` (input validation):**
  - **Given:** any of: missing `--topic` or `--title`; an option given without a value; a repeated option; an unknown, abbreviated, or positional argument; a title that is empty or whitespace-only; a topic not matching `^[a-z0-9][a-z0-9._/-]{0,127}$`; `--project` that is empty, whitespace-only, or starts with `-`; `--cwd` that is not an existing directory; content empty after `strip()`; content longer than `8000` characters after removing trailing newlines (`rstrip("\n")`).
  - **When:** the command runs.
  - **Then:** exit `2`, exactly one stderr line starting with `ERROR:` (no multi-line `usage:` block), and the mock is never called. Content is never truncated on this path (the closure path keeps its existing truncation). The value passed to `engram` is the `rstrip("\n")` content.
- **`S25.1e` (secret refusal):**
  - **Given:** `topic`, `project`, `title`, or content matching any `secret_scan.scan_text` pattern.
  - **When:** the command runs.
  - **Then:** exit `3`; stderr is exactly `REFUSED: secret pattern detected (redacted)` and contains none of the matched text; the mock is never called.
- **`S25.1f` (engram failure):**
  - **Given:** the mock exits non-zero; sleeps past the `5 s` budget; is executable but its shebang names a missing interpreter (`#!/nonexistent/interp`, so `subprocess.run` raises `FileNotFoundError`); or no `engram` is found (`PATH=/usr/bin:/bin` and an empty throwaway `HOME`, so neither `shutil.which` nor `~/.local/bin/engram` resolves).
  - **When:** the command runs.
  - **Then:** exit `4` with one line `ERROR: engram save failed: <reason>`, where `<reason>` is one of `exit <N>`, `timeout`, `not installed`, or `<OSError class name>`; it never echoes title or content.
- **`S25.1g` (disabled):**
  - **Given:** `AI_WORKFLOW_ENGRAM=off` and otherwise valid arguments.
  - **When:** the command runs.
  - **Then:** exit `5` with `SKIPPED: AI_WORKFLOW_ENGRAM=off`; the mock is never called.
- **`S25.1h` (leading dash):**
  - **Given:** content `- What: x`, or title `-T` given as `--title -T` and as `--title=-T`.
  - **When:** the command runs.
  - **Then:** exit `0`; the mock receives that positional prefixed with exactly one space (`" - What: x"`, `" -T"`), per `A2`; values not starting with `-` are passed unchanged.
- **`S25.1i` (help and routing):**
  - **Given:** `ai-workflow help`, `ai-workflow memory`, or `ai-workflow memory bogus`.
  - **When:** each runs.
  - **Then:** `help` lists `memory save`; the two incomplete forms exit `1` with usage on stderr.

### `S25.2`: Shared engine stays fail-open for closures
- **`S25.2a`:**
  - **Given:** the existing `tests/test_engram_sync.sh` suite.
  - **When:** it runs after `engram_sync.py` gains the strict entry point used by `S25.1`.
  - **Then:** every existing case passes unchanged; `engram_sync.save()` keeps returning `bool`, never raises (now also catching `OSError` from the subprocess), still passes `--type decision`, and still truncates at `8000` characters. It also applies the `S25.1h` leading-space rule (a bug fix: closure content starting with `-` used to fail).

### `S25.3`: Stop gate recognizes the adapter
- **`S25.3a`:**
  - **Given:** a transcript where a successful `git commit` is followed by a `Bash` `tool_use` whose command contains `ai-workflow memory save`.
  - **When:** `unsaved_commit(transcript)` runs.
  - **Then:** it returns `False`. A transcript with only the commit still returns `True`, and existing `engram save` / `mem_save` cases keep passing.
- **`S25.3b`:**
  - **Given:** `memory_reminder` fires.
  - **When:** its text is read.
  - **Then:** it still contains `mem_save` and `do not retry` (existing `S21.9` assertions pass unchanged), names `ai-workflow memory save` as the one fallback when `mem_save` is refused because a hook changed its input, and says to tell the user and finish if that also fails.

### `S25.4`: Agents learn the route without new global prose
- **`S25.4a`:**
  - **Given:** `rules/claude-workflow-block.md`.
  - **When:** `python3 tests/verify_budgets.py` and `python3 tests/validate_schemas.py --no-duplication` run (throwaway `HOME` after `sync-links`).
  - **Then:** the block contains exactly one added line naming `ai-workflow memory save` (content on stdin) as the fallback for a hook-refused `mem_save`; both checks exit `0`; `GLOBAL_RULES.md` and `rules/GEMINI.md` are byte-identical to baseline.
- **`S25.4b` (`Route: human-only`, post-merge):**
  - **Given:** the merged change on `main`.
  - **When:** the human runs `ai-workflow sync-links --dry-run`, then `ai-workflow sync-links`, then `bash tests/run_all.sh` against the live `$HOME`.
  - **Then:** the live `~/.claude/CLAUDE.md` workflow block contains the new line, all three commands exit `0`, and `handoff.md` §5 records it.

### `S25.5`: Roadmap split and records
- **`S25.5a`:**
  - **Given:** `docs/roadmap/ROADMAP.md`.
  - **When:** read after this change.
  - **Then:** the §9 heading reads `Specs 023–027`; Spec 025 is titled `Engram Auto Mode Memory Adapter`; Spec 026 (Mechanical Anti-Hallucination) is unchanged; a new Spec 027 row, `Third-Party Framework Resilience`, holds `policies/ownership.json`, `policies/tool-contracts.json`, `doctor.py` drift/compat checks, the live compat smoke suite, and the upgrade playbook; §2 `P-03` is marked resolved with the `A4` evidence.
- **`S25.5b`:**
  - **Given:** `docs/adr/0010-engram-auto-mode-memory-adapter.md`, `GLOSSARY.md`, `CHANGELOG.md`.
  - **When:** read.
  - **Then:** ADR 0010 records the decision and the rejected alternatives; `GLOSSARY.md` defines `Memory Adapter`; `CHANGELOG.md` has an `Unreleased` entry.

### `S25.6`: Human-only `permissions.allow` probe (`Route: human-only`)
- **`S25.6a`:**
  - **Given:** the human adds `"mcp__engram__mem_save"` to `permissions.allow` in `~/.claude/settings.json` and starts a new auto-mode session.
  - **When:** the agent calls `mcp__engram__mem_save` once with a harmless probe observation.
  - **Then:** `handoff.md` §5 records the outcome (`saved` or the refusal text) and whether the entry is kept. The adapter ships regardless; no code depends on the result.

---

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | Adapter wall time `<= 5 s` (existing `DEFAULT_BUDGET`); no network calls of its own. |
| **Security** | `secret_scan` over topic, project, title, and content before any process spawn; error messages never echo content or matched text; type, topic, and project validation; no shell interpolation (argv list via `subprocess.run`). Content still appears in the `engram` argv (process list) for the call's lifetime — same as today's closure saves, accepted in ADR 0010. |
| **Accessibility** | N/A: CLI only. |
| **Privacy/PII** | Same store and scope as `mem_save`; no new logging of content. |
| **Availability** | Strict failure for interactive saves (exit `2`–`5`) so the agent can report; closure saves stay fail-open (`S25.2a`). |
| **Cost** | Zero new dependencies or infrastructure. |
| **Compatibility** | Works for any agent with shell access (Antigravity included); `engram >= 3.7.2` CLI `save` flags as in `A2`. |

---

## 5. Risks, Edge Cases & Failure Modes

- **R1 — Route-around concern:** auto mode refuses the MCP call on purpose. Mitigation: the adapter performs the same write the user already opted into (Engram protocol), is reviewed by the classifier as an ordinary `Bash` call, keeps the secret guard, and is named in rules as a single fallback, not a retry loop.
- **R2 — Lost `session_id` binding:** CLI saves are not tied to the Claude session the hook would inject. Mitigation: topic upserts and project scoping still work (`A2`); session summaries keep using `mem_session_summary` when it is allowed.
- **R3 — Engram CLI drift:** a future `engram` may change `save` flags or flag parsing. Mitigation: exit `4` surfaces the failure; contract checks belong to Spec 027.
- **R4 — Argv exposure:** see Security row; bounded to `8000` characters and already secret-scanned.
- **R5 — Plugin fixes the hook upstream:** the adapter remains harmless and the probe (`S25.6`) shows when `mem_save` works directly.
- **Rollback:** repository changes revert with `git revert <merge>` followed by `ai-workflow sync-links` (restores the live `CLAUDE.md` block); the `S25.6` probe reverts by removing `"mcp__engram__mem_save"` from `permissions.allow`.

---

## 6. Boundaries & Out of Scope

- **In Scope:** `S25.1`–`S25.6` exactly as listed.
- **Out of Scope:** editing `~/.claude.json`, disabling or patching the `engram@engram` plugin or its hooks, `mem_update` / `mem_session_summary` adapters, Engram upgrades (`3.8.0` is available), and all Spec 027 resilience work.
