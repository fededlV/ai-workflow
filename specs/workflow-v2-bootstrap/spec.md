# Specification: `AI-Workflow v2.5 Bootstrap & Multi-Agent SDLC Environment`

- **Change ID:** `workflow-v2-bootstrap`
- **Tier:** `Tier 3 (Critical — Global Rules, CLI Bridges, RDD Runtime & Skills Suite)`
- **Status:** `Draft` <!-- Change to `Approved` ONLY after explicit human sign-off -->
- **Approved By:** `<pending>`
- **Approval Date:** `<pending>`
- **Author Agent:** Antigravity (`Gemini 4 Argon`) with cross-audit refinements from Claude Code (`v2.2`–`v2.5`)

---

## 1. Objective

Replace the legacy v1 single-track workflow (*"Gemini = Docs Only, Claude = Code Only"*) with **AI-Workflow v2.5**: a conversational, full-SDLC multi-agent environment spanning **Antigravity (`Gemini 4 Argon`, `Hydrogen`, `3.8 Flash`)** and **Claude Code (`Claude Opus 5.5`, `Sonnet 5.5`)** with:
1. Objective Tier triage (`Tier 1 | Tier 2 | Tier 3`) driven by `## High-Risk Surfaces` in `AGENTS.md`.
2. An asymmetric model ladder (cost-efficient Builder $\rightarrow$ higher-capability Verifier in Tier 2/3; local fast-track verification in Tier 1).
3. A versioned, self-optimizing prompt library (`~/.config/ai-workflow/prompts/`) backed by RDD receipt metrics and strict write boundaries.
4. A symmetric delegation CLI (`~/.local/bin/ai-delegate`) supporting `claude` and `gemini` with `--worktree` and persistent `session_id` (`--resume`) in `handoff.md`.
5. A custom 6-skill suite (`~/.gemini/config/plugins/sdlc-studio/`) conforming to the `agentskills/agentskills` specification and shared via symlinks with `~/.claude/skills/`.

---

## 2. Assumptions & Preconditions

- `A1 (Git Baseline):` `~/.config/ai-workflow` is initialized as a Git repository (`main` baseline `9167de5`, working branch `feat/workflow-v2-bootstrap`) so every slice records real commit SHAs and prompt history has native Git rollback.
- `A2 (Human Ownership of RDD Mode Switch):` Enabling or disabling Gentle-AI RDD (`gentle-ai review mode enable`) is strictly a manual human operation. Agents never toggle RDD mode; they only verify its status via `gentle-ai review mode status`.
- `A3 (Gentle-AI 4.5.0 Native Antigravity + Gemini CLI Support):` `gentle-ai 4.5.0` is installed with `installed_agents: ["claude-code", "antigravity"]` and `rdd_mode: "on"` in `~/.gentle-ai/state.json`. Unlike older versions, `4.5.0` isolates its rules in `~/.gemini/config/rules/gentle-ai-*.md` without overwriting `~/.gemini/GEMINI.md` (`2,835` bytes). For CLI delegation (`ai-delegate gemini`), `/home/fede/.local/bin/gemini` wraps `/home/fede/.nvm/versions/node/v20.19.6/bin/gemini`.
- `A4 (Verified Local Binaries):`
  - Claude CLI: `/home/fede/.local/bin/claude` (`v2.1.323`)
  - Gemini CLI: `/home/fede/.nvm/versions/node/v20.19.6/bin/gemini` (requires a PATH-accessible wrapper/symlink at `/home/fede/.local/bin/gemini`)
  - Gentle-AI CLI: `/home/fede/.local/bin/gentle-ai` (`v4.5.0`)
  - Code Graph MCPs: `codebase-memory` (`/home/fede/.nvm/versions/node/v20.19.6/bin/codebase-memory-mcp` in Antigravity) and `codegraph` (`/home/fede/.local/bin/codegraph` in Claude Code).

---

## 3. Tech Stack & Verification Commands

Inherited from `/home/fede/.config/ai-workflow/AGENTS.md` (`## Commands`):

- **Runtime / Stack:** `Bash 5.3`, `Python 3.14`, `jq 1.8`, `Git 2.53`, Markdown / YAML Frontmatter (`agentskills/agentskills`)
- **Test (All):** `bash tests/run_all.sh`
- **Schema & Anti-Duplication Check:** `python3 tests/validate_schemas.py`
- **Syntax / Lint Check:** `bash -n ~/.local/bin/ai-workflow && (test ! -f ~/.local/bin/ai-delegate || bash -n ~/.local/bin/ai-delegate)`
- **Budget & Boundary Check:** `python3 tests/verify_budgets.py`

---

## 4. Module Boundaries & File Contracts

1. **Gentle-AI RDD Provider Registration (`T0`):**
   - Target state: `~/.gentle-ai/state.json` includes `"gemini-cli"` in `installed_agents` alongside `"claude-code"`, `/home/fede/.local/bin/gemini` resolves cleanly in non-interactive shells, and `~/.gemini/GEMINI.md` is backed up before registration and immediately restored in the same slice (`T0`).
2. **Versioned Prompt Library (`~/.config/ai-workflow/prompts/` & `~/.local/bin/ai-workflow prompts` — `T1`):**
   - Files: `prompts/README.md`, `prompts/architect/{spec-challenge.md,adr-draft.md}`, `prompts/builder/{tdd-slice.md,hotfix-tier1.md}`, `prompts/reviewer/{adversarial-diff-review.md,security-audit.md}`, `prompts/qa/browser-e2e.md`.
   - CLI interface:
     - `ai-workflow prompts resolve <role/task>` $\rightarrow$ outputs the markdown body of the active version (`pinned` if non-null, else `current`).
     - `ai-workflow prompts resolve <role/task> --meta` $\rightarrow$ outputs `<role/task>@<version>`.
     - `ai-workflow prompts review` $\rightarrow$ lists all prompt versions across `prompts/**/*.md` whose status is `pending_review` or `reverted`.
3. **Symmetric Delegation CLI (`~/.local/bin/ai-delegate` — `T2`):**
   - Interface: `ai-delegate <claude|gemini> --prompt-id <role/task> [--spec <slug>] [--task <T#>] [--model <model>] [--effort <low|medium|high|max>] [--worktree <name>] [--dry-run] [prompt-text]`
   - Resolves the versioned prompt via `ai-workflow prompts resolve`, records `<id>@<version>` in `specs/<slug>/handoff.md` (`## Prompt Versions`), looks up or persists `session_id` in `specs/<slug>/handoff.md` (`## Delegation Sessions`), and invokes `claude` or `gemini` in headless mode (`--resume <session_id>` when a session exists for that `<agent>:<task>`).
4. **Project Templates (`~/.config/ai-workflow/templates/` — `T3`):**
   - `templates/AGENTS.md` (with `## Commands` and `## High-Risk Surfaces`), `templates/CLAUDE.md`, `templates/GEMINI.md`, `templates/GLOSSARY.md`, `templates/specs/_template/{spec.md,tasks.md,handoff.md}`.
5. **Custom Plugin & Skills Suite (`~/.gemini/config/plugins/sdlc-studio/` & `~/.claude/skills/` — `T4`):**
   - `plugin.json`, read-only subagent `agents/adversarial-verifier.md`, and 6 skills under `skills/<name>/SKILL.md` symlinked into `~/.claude/skills/<name>`.
6. **Global Rules (`GLOBAL_RULES.md`, `~/.gemini/GEMINI.md`, `~/.claude/CLAUDE.md` — `T5`):**
   - Concise principles files (`<= 200` lines, `<= 24,000` bytes each) referencing the verified artifacts from `T0`–`T4`.

---

## 5. Acceptance Criteria (Deterministic & Falsifiable)

### `S0`: Gentle-AI 4.5.0 RDD Verification, Backup/Restore Hygiene & Gemini CLI PATH Wrapper (`T0`)
- **`S0.1` (Human-Owned RDD Mode Verification):**
  - **Given:** The human has manually executed `gentle-ai review mode enable` and updated to `gentle-ai 4.5.0` with `antigravity` and `claude-code` registered.
  - **When:** The agent runs `gentle-ai review mode status` and inspects `~/.gentle-ai/state.json`.
  - **Then:** `gentle-ai review mode status` reports `receipt-driven development: on` and `jq -e '.rdd_mode == "on"' ~/.gentle-ai/state.json` exits `0`.
- **`S0.2` (PATH Wrapper, Clean `GEMINI.md` Backup/Verification & RDD Admission Test):**
  - **Given:** A timestamped backup of `~/.gemini/GEMINI.md`, `~/.gemini/settings.json`, and `~/.claude/CLAUDE.md` is stored under `/home/fede/.ai-setup-backup/t0-v2-bootstrap/`.
  - **When:** `/home/fede/.local/bin/gemini` is created as an executable wrapper to `/home/fede/.nvm/versions/node/v20.19.6/bin/gemini` and `tests/test_t0_rdd_gemini.sh` runs.
  - **Then:**
    1. `command -v gemini` resolves to `/home/fede/.local/bin/gemini` and `gemini --version` exits `0` in a clean non-interactive shell.
    2. `~/.gentle-ai/state.json` contains `"claude-code"` and `"antigravity"` in `installed_agents` with `"rdd_mode": "on"`.
    3. `~/.gemini/GEMINI.md` is intact and `<= 24,000` bytes.
    4. Running `gentle-ai review status --cwd <tmp-repo> --contract gentle-ai.review-integration/v2 --agent antigravity --next-transition` in a temporary Git repo succeeds (`exit 0`).

### `S1`: Versioned Prompt Library & Resolution CLI (`T1`)
- **`S1.1` (Initial `v1` Library & Schema Compliance):**
  - **Given:** The directory `~/.config/ai-workflow/prompts/`.
  - **When:** `python3 tests/validate_schemas.py --prompts` is executed.
  - **Then:** All 7 prompt files (`architect/spec-challenge.md`, `architect/adr-draft.md`, `builder/tdd-slice.md`, `builder/hotfix-tier1.md`, `reviewer/adversarial-diff-review.md`, `reviewer/security-audit.md`, `qa/browser-e2e.md`) exist, contain valid YAML frontmatter (`id`, `model_targets`, `current: v1`, `pinned: null`, `max_lines: 60`, `versions`), and each `## v1` section body has `<= 60` lines.
- **`S1.2` (`pinned ?? current` Resolution & Review Queue):**
  - **Given:** A prompt file where `current: v2` (`status: pending_review`) and `pinned: v1`.
  - **When:** `ai-workflow prompts resolve <id> --meta` and `ai-workflow prompts review` are executed.
  - **Then:** `resolve --meta` outputs `<id>@v1` (honoring `pinned` over `current`), `resolve` outputs the exact `## v1` body, and `prompts review` lists `<id>@v2 (pending_review)`. When `pinned: null`, `resolve --meta` outputs `<id>@v2`.

### `S2`: Symmetric Delegation Bridge `~/.local/bin/ai-delegate` (`T2`)
- **`S2.1` (Bidirectional Invocation & Prompt Injection):**
  - **Given:** A test repository containing `specs/demo/handoff.md`.
  - **When:** `ai-delegate claude --prompt-id builder/tdd-slice --spec demo --task T1 --model sonnet --effort medium --dry-run "Implement slice T1"` and `ai-delegate gemini --prompt-id reviewer/adversarial-diff-review --spec demo --task T1 --model gemini-4-argon --dry-run "Review diff"` are executed.
  - **Then:** Both exit `0`, resolve `builder/tdd-slice@v1` and `reviewer/adversarial-diff-review@v1`, append entries to `## Prompt Versions` in `specs/demo/handoff.md`, and emit the exact underlying CLI command (`claude -p --model sonnet --effort medium --append-system-prompt-file ...` and `gemini -p ... -m gemini-4-argon`).
- **`S2.2` (Session Persistence & `--resume` Reuse):**
  - **Given:** `specs/demo/handoff.md` contains a recorded session row `| T1 | claude | sonnet | sess-12345 | - | 2026-11-13 |` under `## Delegation Sessions`.
  - **When:** `ai-delegate claude --prompt-id builder/tdd-slice --spec demo --task T1 --dry-run "Continue T1"` is executed.
  - **Then:** The generated command includes `--resume sess-12345` instead of starting a cold session.

### `S3`: Project Bootstrap Templates (`T3`)
- **`S3.1` (Template Completeness & Bootstrap Verification):**
  - **Given:** An empty temporary directory created via `mktemp -d`.
  - **When:** `ai-workflow init <tmpdir>` and `ai-workflow new-spec sample-feature` (inside `<tmpdir>`) are executed.
  - **Then:**
    1. `<tmpdir>/AGENTS.md` contains both `## Commands` and `## High-Risk Surfaces`.
    2. `<tmpdir>/specs/sample-feature/handoff.md` contains both `## Delegation Sessions` and `## Prompt Versions`.
    3. `<tmpdir>/GEMINI.md` and `<tmpdir>/CLAUDE.md` contain zero occurrences of `"Docs Only"` or `"NO Implementation Code"`.

### `S4`: `sdlc-studio` Plugin (`agentskills/agentskills`), Symlinks & Anti-Duplication (`T4`)
- **`S4.1` (`agentskills/agentskills` Frontmatter & Structure Validation):**
  - **Given:** `~/.gemini/config/plugins/sdlc-studio/` containing `plugin.json`, `agents/adversarial-verifier.md`, and the 6 skills (`sdlc-intake-and-spec`, `sdlc-model-router`, `sdlc-tdd-builder`, `sdlc-qa-and-browser`, `sdlc-security-and-adversarial-review`, `sdlc-release-and-observability`).
  - **When:** `python3 tests/validate_schemas.py --skills` is executed.
  - **Then:** Every `SKILL.md` passes strict `agentskills` validation: YAML frontmatter has `name` matching `^[a-z0-9]+(-[a-z0-9]+)*$` (`<= 64` chars) and identical to its parent directory name, `description` is non-empty (`<= 1024` chars), only specification-allowed frontmatter keys are present, and `agents/adversarial-verifier.md` explicitly forbids file mutation tools.
- **`S4.2` (Cross-Environment Discovery in Claude Code & Antigravity):**
  - **Given:** Symlinks created in `~/.claude/skills/<skill>` for all 6 skills.
  - **When:** Discovery verification runs for both environments.
  - **Then:**
    1. For each of the 6 skills, `test -L ~/.claude/skills/<skill> && test -f ~/.claude/skills/<skill>/SKILL.md` exits `0`.
    2. In Antigravity, querying `GetAllPlugins` (when the language server is reachable) or inspecting `~/.gemini/config/plugins/sdlc-studio/plugin.json` + directory tree lists all 6 skills and `adversarial-verifier`, and confirms `~/.gemini/config/plugins/agent-skills/agents` does not exist.
- **`S4.3` (Zero Prose Duplication with `GLOBAL_RULES.md`):**
  - **Given:** All 6 `SKILL.md` files and `GLOBAL_RULES.md`.
  - **When:** `python3 tests/validate_schemas.py --no-duplication` compares normalized prose lines (`>= 50` chars, excluding markdown headings, tables, and code blocks).
  - **Then:** Zero lines are duplicated between `GLOBAL_RULES.md` and any `SKILL.md` (`exit 0`).

### `S5`: Global Rules Finalization & Byte/Line Budgets (`T5`)
- **`S5.1` (Budget & Content Contract for Global Rules):**
  - **Given:** Updated `GLOBAL_RULES.md`, `~/.gemini/GEMINI.md`, and `~/.claude/CLAUDE.md`.
  - **When:** `python3 tests/verify_budgets.py` is executed.
  - **Then:**
    1. Each of `GLOBAL_RULES.md`, `~/.gemini/GEMINI.md`, and `~/.claude/CLAUDE.md` is `<= 200` lines and `<= 24,000` bytes.
    2. Neither `GLOBAL_RULES.md` nor `~/.gemini/GEMINI.md` contains `"NO Implementation Code"` or `"Docs Only"`.
    3. All three files document: objective Tier 1/2/3 triage via `## High-Risk Surfaces`, Tier 1 without superior verifier by default, read-only verifier rule, human-only ownership of `gentle-ai review mode`, and agent auto-optimization write boundary restricted strictly to `~/.config/ai-workflow/prompts/`.

---

## 6. Risks, Edge Cases & Failure Modes

- **Risk 1 (`gentle-ai install` clobbering `~/.gemini/GEMINI.md`):** Mitigated in `T0` by backing up `~/.gemini/GEMINI.md` immediately before `gentle-ai install --agents gemini-cli` and restoring it inside the same slice `T0`, plus registering only `gemini-cli` (not `antigravity`).
- **Risk 2 (`gemini` binary not found in non-interactive shells):** Mitigated in `T0` by creating `/home/fede/.local/bin/gemini` wrapper that prepends `/home/fede/.nvm/versions/node/v20.19.6/bin` to `PATH`.
- **Risk 3 (Prompt bloat over time):** Mitigated in `T1`/`T4` by enforcing `max_lines: 60` in YAML frontmatter, validated by `python3 tests/validate_schemas.py`.
- **Risk 4 (Oversized commit in `T4`):** Mitigated by splitting `T4` into 7 atomic commits (`T4.1` manifest + subagent, `T4.2`–`T4.7` one commit per skill, each `<= 400` lines).

---

## 7. Boundaries & Out of Scope

- **In Scope:** `T0` through `T5` as defined in `tasks.md`.
- **Out of Scope (Future Projects):** Building a stateful MCP daemon (`sdlc-router-mcp`) or automated multi-project prompt evals via `skill-creator`.
- **Never Allowed:** Running `gentle-ai review mode enable|disable` from an agent; editing files outside `~/.config/ai-workflow/prompts/` during automatic prompt retro.

---

## 8. Open Questions

- None. All architectural and operational decisions from iterations `v2.0`–`v2.5` are locked in. Awaiting human approval (`Status: Approved`) to execute `T0`–`T5`.
