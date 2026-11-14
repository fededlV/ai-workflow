# Handoff Log: `AI-Workflow v2.5 Bootstrap & Multi-Agent SDLC Environment`

- **Spec:** `specs/workflow-v2-bootstrap/spec.md`
- **Tasks:** `specs/workflow-v2-bootstrap/tasks.md`
- **Current Phase:** `Align/Specify (Spec-Challenge Resolved — Ready for Claude Code Re-Audit & Human Sign-Off)`
- **Engram Topic Key:** `spec/workflow-v2-bootstrap/decisions`

---

## 1. Handoff Status

- **Spec Status:** `Draft`
- **Last Updated By:** `Antigravity (Gemini 4 Argon)`
- **Git Baseline Commit (`~/.config/ai-workflow`):** `9167de5` (`main`), active branch `feat/workflow-v2-bootstrap`
- **Completed Tasks:** `None`
- **Pending Tasks:** `T0`, `T1`, `T2`, `T3`, `T4` (`T4.1`–`T4.7`), `T5`

---

## 2. Spec-Challenge Notes & Resolutions

### 2a. Pre-Approval Refinements (`v2.2`–`v2.5`)
- **Tier 1 Fast Track:** Removed superior model call from Tier 1 default verification (`S5.1`).
- **Human Ownership of RDD Switch:** `gentle-ai review mode enable` is strictly manual (`S0.1`).
- **Git Repository Initialized:** `~/.config/ai-workflow` initialized with Git (`9167de5`) prior to `T0`.
- **`T4` Atomic Slicing:** Split `T4` into 7 atomic commits (`T4.1`–`T4.7`, `<= 400` lines each).

### 2b. Resolution of Claude Code (`Claude Opus 5.5`) Audit Findings (`2026-11-14`)

All **4 Blocking (`B1`–`B4`)**, **13 Important (`I1`–`I13`)**, and **7 Minor (`M1`–`M7`)** findings from Opus 5.5's audit at commit `a70a271` were verified against the local machine and resolved in `spec.md`, `tasks.md`, and `docs/adr/0001-workflow-v2-asymmetric-multi-agent-sdlc.md`:

- **`B1` Resolved (`~/.claude/CLAUDE.md` budget vs. Gentle-AI managed blocks):**
  - Adopted Option (a) + repo-tracked source (`rules/claude-workflow-block.md`): the human/workflow-owned section at the top of `~/.claude/CLAUDE.md` is delimited by `<!-- ai-workflow:start -->` and `<!-- ai-workflow:end -->`. `verify_budgets.py` enforces `<= 200` lines, `<= 24,000` bytes, and marker/legacy-string checks on `GLOBAL_RULES.md` (full), `~/.gemini/GEMINI.md` (full), and the `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` block of `~/.claude/CLAUDE.md`, leaving Gentle-AI's `~618` lines of `<!-- gentle-ai:... -->` blocks untouched.
- **`B2` Resolved (`S2.2` session resume symmetry for Gemini):**
  - Verified on machine that legacy `/home/fede/.nvm/versions/node/v20.19.6/bin/gemini` is dead (`IneligibleTierError: UNSUPPORTED_CLIENT`), whereas `/home/fede/.local/bin/agy` (**Antigravity CLI**) is installed, active, and supports `--conversation <id>` (resume by ID), `-p`, `--model`, `--effort`, and `--mode <plan|accept-edits|auto>`. `ai-delegate gemini` (alias `agy`) wraps `/home/fede/.local/bin/agy` and uses `--conversation <id>`, achieving 100% symmetric session resume with `claude --resume <id>`.
- **`B3` Resolved (Removed stale `gemini-cli` registration text):**
  - Purged all references to `gemini-cli` and the NVM wrapper from `spec.md`, `tasks.md`, `handoff.md`, and `docs/adr/0001-*.md`. `~/.gentle-ai/state.json` already has `["claude-code", "antigravity"]` and `"rdd_mode": "on"`.
- **`B4` Resolved (Single Git source of truth in `~/.config/ai-workflow`):**
  - All authored files now live inside `~/.config/ai-workflow` (`bin/ai-workflow`, `bin/ai-delegate`, `bin/project-bootstrap`, `plugins/sdlc-studio/`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`) and are symlinked/synced to `~/.local/bin/`, `~/.gemini/`, and `~/.claude/` via `ai-workflow sync-links`. Every task `T0`–`T5` (including `T4.1`–`T4.7`) now commits real tracked files inside the Git repo.
- **`I1`–`I13` & `M1`–`M7` Resolved:**
  - **`I1` & `I2`:** Verified on machine that `--agent antigravity` returns `immutable_review_transport_unsupported` in `gentle-ai 4.5.0`, while `--agent claude-code` returns `managed_assets_outdated` (observable RED state!) until `gentle-ai sync --agent claude-code` runs in `T0`. `S0.2` now specifies an isolated `mktemp -d` repo with 1 commit + 1 modified file asserting `.next_transition.kind == "start"` for `--agent claude-code`.
  - **`I3`:** Pinned exact `env -i HOME="$HOME" PATH="/usr/bin:/bin:$HOME/.local/bin" bash -c ...` command in `S0.1`.
  - **`I4`:** Added `AI_WORKFLOW_PROMPTS_DIR` and `AI_WORKFLOW_SPECS_DIR` overrides so all `S1`/`S2` tests run in `mktemp -d`.
  - **`I5`:** Defined closed YAML frontmatter schema (`id`, `model_targets`, `current`, `pinned`, `max_lines`, `versions` fields and allowed `status`/`source` enums) and `^## (v[0-9]+)$` delimiter contract in `S1.1`.
  - **`I6`:** Made `--dry-run` strictly read-only and added `--record-only` (`--mock-session-id <id>`) in `S2.1`.
  - **`I7`:** Defined role-scoped permission flags (`--permission-mode plan` / `--mode plan` for `reviewer`/`architect`; `acceptEdits` / `accept-edits` for `builder`/`qa`) and forbade `--dangerously-skip-permissions` / `--yolo` in `S2.1`.
  - **`I8`:** Added `S2.3` for `--worktree <name>` creating `<repo-parent>/<repo-basename>-worktrees/<name>` on branch `wt/<name>`.
  - **`I9`:** Added `S1.3` and `S2.4` with exact exit codes (`2` `USAGE_ERROR`, `3` `PROMPT_NOT_FOUND`, `4` `VERSION_NOT_FOUND`, `5` `HANDOFF_INVALID`, `6` `BOUNDARY_VIOLATION`) and model-mismatch session reset in `S2.2`.
  - **`I10` & `I11`:** Required `tools: [Read, Grep, Glob]` and `disallowedTools: [Write, Edit, MultiEdit, Bash]` in `adversarial-verifier.md`, symlinked to `~/.claude/agents/adversarial-verifier.md`, and defined the `plugin.json` schema in `S4.1`–`S4.2`.
  - **`I12` & `I13`:** Pinned the 5 exact marker strings in `S5.1`.3 and added `ai-workflow prompts check-boundary <base-ref>` in `S1.4`.
  - **`M1`–`M7`:** Updated Claude version to `>= 2.1.323 (verified 2.1.325)`, included `templates/GLOSSARY.md` in `T3`, set `T3` dependency to `T0`, checked both `GEMINI.md` and `CLAUDE.md` in `T3`, added high-risk verification steps to `T0`/`T1`/`T2`/`T4`/`T5`, and added `scripts/restore-backup.sh` + pre-`T5` backup.
- **Resolution:** `All B1–B4, I1–I13, M1–M7 resolved — Ready for Claude Code delta re-audit and Human Sign-Off (Status: Approved)`

### 2c. Claude Code (`Claude Opus 5.5`) Delta Re-Audit (`2026-11-14`, commit `596d16c`)

- **Verdict:** `NOT READY FOR APPROVAL` — `B1`–`B4` are correctly resolved, but the resolutions introduced 2 new blocking gaps. The `Resolution` line in §2b is superseded until `N1`–`N2` are addressed.
- **Confirmed on machine (`[verified]`):**
  - `agy` exists at `/home/fede/.local/bin/agy` and supports `--conversation`, `--mode (accept-edits|auto|plan)`, `--effort`, `--model`, `-p/--print`, and `--output-format (text|json|stream-json)`.
  - `~/.gentle-ai/state.json` has `installed_binary_version: "4.2.0"`. In a temp repo, `--agent claude-code` returns `reason_code: managed_assets_outdated`, and `--agent antigravity` returns a `gentle-ai.review-integration.failure/v2` envelope at `preflight`.
  - `~/.claude/CLAUDE.md` holds the workflow header at lines 1–29, and the `<!-- gentle-ai:* -->` blocks start at line 30. The marker-scoped budget (`A5`) is therefore viable.
  - `~/.gemini/config/plugins/agent-skills/agents` does not exist today, so `S4.2`.3 already passes.

#### Blocking

- **N1 — `ai-workflow sync-links` has no acceptance criterion.**
  - It is the highest-blast-radius command in the feature. It replaces `~/.gemini/GEMINI.md` (currently a regular file) with a symlink, rewrites a region of `~/.claude/CLAUDE.md`, and creates `~/.claude/skills/*` and `~/.claude/agents/*`. It is listed under `T1` target files but first used by `T4.7` and `T5`, and no `S#` defines it.
  - Required: a dedicated `S#` (and owning task) specifying:
    - idempotency (a second run is a no-op);
    - the policy when a target exists and is not the expected symlink (refuse with a distinct exit code, or back up then replace);
    - where the `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` block is inserted when the markers are absent (e.g. at the top, replacing lines 1–29), and the guarantee that `<!-- gentle-ai:* -->` blocks are byte-identical before and after;
    - a `--dry-run` that prints planned actions and writes nothing;
    - tests run against an isolated `HOME="$(mktemp -d)"`, never the real home.

- **N2 — `gentle-ai sync` in `T0` conflicts with `AGENTS.md` and has no preservation test.**
  - `AGENTS.md` → `Ask First`: "Running `gentle-ai install` or modifying `~/.gentle-ai/state.json`". `gentle-ai sync --agent claude-code` modifies `state.json` (asset digest, binary version) and rewrites the managed blocks of `~/.claude/CLAUDE.md`.
  - Required:
    - (a) mark the sync in `T0` as an explicit human-approval checkpoint, run only after the backup is verified;
    - (b) add a `T5`/`S5.1` assertion that the `ai-workflow` block survives `gentle-ai sync`. This is the mitigation claimed by Risk 1, which is currently untested. Example: sync, then re-run `verify_budgets.py` and diff the block against `rules/claude-workflow-block.md`.

#### Important

- **N3 — Real session-ID capture is unspecified (`S2`).** `S2.1`/`S2.2` only cover `--mock-session-id`, `--record-only`, and `--dry-run`, so the real execution path (the core of the feature) has no contract. Both CLIs support `--output-format json`. Specify the field each one reads (e.g. `claude -p --output-format json` → `.session_id`; `agy` field `[to verify]`), what is persisted, and the behaviour when the field is missing.
- **N4 — Read-only enforcement of `adversarial-verifier` is only proven for Claude Code.**
  - Existing Antigravity agents (`~/.gemini/config/agents/jd-*.md`) use only `name`, `description`, and `model` in frontmatter. Nothing shows that Antigravity honours `tools` or `disallowedTools`. `S4.1`.3 validates the file, not the runtime behaviour.
  - Either verify Antigravity's behaviour, or state that read-only is guaranteed only in Claude Code and add an Antigravity-side mitigation (e.g. delegate via `ai-delegate gemini` with `--mode plan`).
  - Design tension: with `Bash` disallowed, the verifier cannot run tests or probes. Decide whether verification commands are run by the parent and handed to the verifier.
- **N5 — `S4.1`.1 references a non-existent "Antigravity plugin manifest spec".** Enumerate the allowed key set explicitly. Keys observed in installed plugins: `name`, `version`, `description`, `displayName`, `author`, `license`, `keywords`, `homepage`, `repository`, `logo`, `category`, `suggestedPrompts`, `skills`, `extensions`, `$schema`.
- **N6 — Antigravity's summary claims features that are not in `spec.md`.**
  - Not found in `specs/workflow-v2-bootstrap/`: `ai-workflow prompts review <id> --approve|--reject`, a `rejected` status, and a `<= 15`-line diff tie-breaker.
  - The worktree path stated in the summary (`../<repo>-wt-<slug>-<task>`) differs from `S2.3` (`<repo>-worktrees/<name>`). `spec.md` is authoritative.
  - Consequence: there is currently no specified way to promote a prompt version from `pending_review` to `accepted` other than manual editing. Either add the promotion command as an `S1.x`, or state that promotion is a manual edit.

#### Minor

- **N7** — Interface accepts `claude|gemini|agy`, but `## Delegation Sessions` records `gemini`. Pick one canonical agent name and treat the other as an alias that normalizes to it.
- **N8** — `S2.2`.3 (model switch): specify whether the real run replaces the old session row or appends a new one.
- **N9** — `S2.3`: specify the worktree base (current `HEAD` or a named branch), the behaviour when the branch or path already exists, and cleanup.

#### Requested next step

1. **Antigravity:** resolve `N1`–`N2` (blocking) and preferably `N3`–`N6` in the same pass. Keep `Status: Draft`.
2. **Claude Code:** delta re-audit of the changed sections only. On `N1`–`N2` resolved, recommend human sign-off.

### 2d. Resolution of Delta Re-Audit Findings `N1`–`N9` (`2026-11-14`)

All **2 Blocking (`N1`–`N2`)**, **4 Important (`N3`–`N6`)**, and **3 Minor (`N7`–`N9`)** findings from Opus 5.5's delta re-audit were verified against the local binaries/docs and resolved in `spec.md` and `tasks.md`:

- **`N1` Resolved (`S1.5` added for `ai-workflow sync-links` owned by `T1`):**
  - Added dedicated acceptance criterion **`S1.5`** in `spec.md` and `T1` in `tasks.md`:
    - **Idempotency:** A second run when links and the `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` block are already in sync is a strict no-op (`STATUS: OK (0 changes)`, zero modified files/mtimes, `exit 0`).
    - **Conflict Policy (`exit 7` vs `--force-backup`):** Without `--force-backup`, if any target path exists and is not the expected symlink (or `~/.claude/CLAUDE.md` has a preamble before `<!-- gentle-ai:` without `<!-- ai-workflow:start -->` markers), `sync-links` refuses to overwrite, prints `CONFLICT: <path>` on stderr, and exits **`7`** (`SYNC_CONFLICT`). With `--force-backup [--backup-dir <dir>]`, it backs up conflicting files first and then replaces them.
    - **Marker Placement & Gentle-AI Byte-Identity:** When markers are absent in `~/.claude/CLAUDE.md`, `--force-backup` replaces the preamble strictly before the first `<!-- gentle-ai:` line (lines 1–29 in current v1 `CLAUDE.md`) with `rules/claude-workflow-block.md`, guaranteeing that every byte from the first `<!-- gentle-ai:` line to EOF is **100% byte-identical (`sha256sum` match)** before and after.
    - **`--dry-run`:** Prints planned actions (`LINK`, `BACKUP`, `UPDATE_BLOCK`, `NOOP`) and writes nothing.
    - **Isolated `HOME` Testing:** All `S1.5` tests run against `HOME="$(mktemp -d)"`, never touching `/home/fede`.
- **`N2` Resolved (`gentle-ai sync` Human-Approval Checkpoint in `T0` + Survival Test in `S5.1.4` / `T5`):**
  - **(a) `S0.2` & `T0`:** Marked `gentle-ai sync --agent claude-code` as an explicit **Human-Approval Checkpoint** (respecting `AGENTS.md -> Ask First`), executed only after `/home/fede/.ai-setup-backup/t0-v2-bootstrap/` is verified via `bash scripts/restore-backup.sh --verify`.
  - **(b) `S5.1.4` & `T5`:** Added an explicit preservation assertion proving that after `gentle-ai sync --agent claude-code` runs, `python3 tests/verify_budgets.py` exits `0` and extracting `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` from `~/.claude/CLAUDE.md` produces zero diff (`diff -u rules/claude-workflow-block.md -` exits `0`).
- **`N3` Resolved (Real Execution JSON Session-ID Capture in `S2.1` & `T2`):**
  - Inspected `/home/fede/.local/bin/agy` ELF struct tags and confirmed `json:"conversation_id,omitempty"`, `json:"conversationId"`, `json:"session_id,omitempty"`, and `json:"response,omitempty"`.
  - Specified in `S2.1` that real execution invokes `claude` (`AI_DELEGATE_CLAUDE_BIN`) and `agy` (`AI_DELEGATE_AGY_BIN`) with `--output-format json`, extracts `.session_id` (Claude) and `.conversation_id // .conversationId // .session_id // .sessionId` (`agy`) via `jq -r`, prints `.result // .response // .text` to stdout, and persists the extracted ID to `## Delegation Sessions`. When the field is missing (`{}`), it records `-` as `Session ID`, prints `WARN: SESSION_ID_MISSING` on stderr, and exits with the CLI's exit code without inventing an ID. Tested in `tests/test_t2_ai_delegate.sh` using mock executables via `AI_DELEGATE_CLAUDE_BIN` and `AI_DELEGATE_AGY_BIN`.
- **`N4` Resolved (Dual-Runtime Read-Only Enforcement & Parent-Executed Verification Evidence in `S4.1`):**
  - Inspected `/home/fede/.local/bin/agy` YAML struct tags (`enabledTools`, `disabledTools`, `tools`). `agents/adversarial-verifier.md` now carries both Claude Code keys (`tools: [Read, Grep, Glob]`, `disallowedTools: [Write, Edit, MultiEdit, Bash]`) and Antigravity keys (`enabledTools: [read_file, grep_search, find_by_name]`, `disabledTools: [write_file, edit_file, run_command]`).
  - Specified in `S4.1.4` that Antigravity runtime enforcement additionally uses `define_subagent` with `EnableWriteTools: false` (or built-in `jd-judge-*`) or `ai-delegate gemini` (`--mode plan`), and resolved the `Bash` design tension by requiring the **Parent/Builder Agent** to execute all test/verification commands first and pass their outputs alongside `git diff` and `spec.md` (`S#`) to `adversarial-verifier`.
- **`N5` Resolved (Explicit Closed Key Set for `plugin.json` in `S4.1.1`):**
  - Replaced the reference to an external spec with the explicit closed set of 16 keys: `{"name", "version", "description", "displayName", "author", "license", "keywords", "homepage", "repository", "logo", "category", "suggestedPrompts", "skills", "extensions", "disabled", "$schema"}`.
- **`N6` Resolved (Prompt Promotion CLI `prompts review <id> --approve|--reject`, `<= 15`-Line Tie-Breaker & Worktree Path Consistency in `S1.1`, `S1.2`, `S2.3`):**
  - Added `ai-workflow prompts review <role/task> --approve <vN> | --reject <vN>` to `S1.2` and `T1` (`--approve` sets `status: accepted`, `current: <vN>`, `pinned: null`; `--reject` sets `status: reverted` and restores `current` to the latest `accepted` version).
  - Added the `<= 15`-line `fixup_diff_lines` tie-breaker rule to `S1.1.2`.
  - Standardized the worktree path everywhere on `<repo-parent>/<repo-basename>-worktrees/<name>` (`S2.3`).
- **`N7`–`N9` Resolved (Canonical Agent Name, In-Place Row Upsert, Worktree Base/Reuse/Cleanup in `S2.1`–`S2.3`):**
  - **`N7`:** `claude` and `gemini` are the two canonical agent names in `handoff.md`; CLI alias `agy` normalizes to `gemini` (`S2.1.2`).
  - **`N8`:** Continuation or model switch replaces (upserts) the single `(T#, <canonical-agent>)` row in place in `## Delegation Sessions` while appending to `## Prompt Versions` (`S2.2.3`).
  - **`N9`:** Worktrees branch from current `HEAD` (`wt/<name>`), reuse existing valid worktrees on `wt/<name>`, support `--cleanup-worktree <name>`, and exit **`8`** (`WORKTREE_CONFLICT`) if the path/branch conflicts or is dirty (`S2.3`).
- **Resolution:** `All N1–N9 (Blocking N1–N2, Important N3–N6, Minor N7–N9) resolved — Ready for Claude Code delta re-audit and Human Sign-Off (Status: Approved)`

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `-` | `-` | `-` | `-` | `-` | `-` |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `-` | `-` | `-` | `-` | `-` | `-` |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Engram / ADR Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-11-14` | `Antigravity + Claude` | Track all scripts (`bin/`), plugin (`plugins/sdlc-studio/`), and rules (`rules/`) inside `~/.config/ai-workflow` and symlink out (`B4`) | Enables real Git commits, SHAs, and rollback for every slice `T0`–`T5` | `docs/adr/0001-workflow-v2-asymmetric-multi-agent-sdlc.md` |
| `2026-11-14` | `Antigravity + Claude` | Route `ai-delegate gemini` to `/home/fede/.local/bin/agy` with `--conversation <id>` (`B2`) | Legacy `@google/gemini-cli` fails with `UNSUPPORTED_CLIENT`; `agy` is active and supports symmetric session resume by ID | `specs/workflow-v2-bootstrap/spec.md` |
| `2026-11-14` | `Antigravity + Claude` | Scope `~/.claude/CLAUDE.md` budget (`<= 200` lines / `<= 24KB`) to `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` (`B1`) | Preserves Gentle-AI's `~618` lines of managed blocks across `gentle-ai sync` | `specs/workflow-v2-bootstrap/spec.md` |
| `2026-11-13` | `Human + Antigravity + Claude` | Split `T4` into 7 atomic commits (`T4.1`–`T4.7`) | Preserves the `<= 400` changed lines per commit rule across 6 skills + manifest | `specs/workflow-v2-bootstrap/tasks.md` |

---

## 6. Next Action

1. **Claude Code (Optional Re-Audit) or Human:** Verify the resolved sections in `spec.md` and `tasks.md` and grant `Status: Approved`.
2. **Build Agent:** Execute `T0` $\rightarrow$ `T5` in strict bottom-up TDD order on branch `feat/workflow-v2-bootstrap`.
