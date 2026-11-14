# Specification: `AI-Workflow v2.5 Bootstrap & Multi-Agent SDLC Environment`

- **Change ID:** `workflow-v2-bootstrap`
- **Tier:** `Tier 3 (Critical — Global Rules, CLI Bridges, RDD Runtime & Skills Suite)`
- **Status:** `Draft` <!-- Change to `Approved` ONLY after explicit human sign-off -->
- **Approved By:** `<pending>`
- **Approval Date:** `<pending>`
- **Author Agent:** Antigravity (`Gemini 4 Argon`) with pre-approval audit resolutions from Claude Code (`Claude Opus 5.5`)

---

## 1. Objective

Replace the legacy v1 single-track workflow (*"Gemini = Docs Only, Claude = Code Only"*) with **AI-Workflow v2.5**: a conversational, full-SDLC multi-agent environment spanning **Antigravity (`Gemini 4 Argon`, `Hydrogen`, `3.8 Flash`)** and **Claude Code (`Claude Opus 5.5`, `Sonnet 5.5`)** with:
1. **Objective Tier Triage (`Tier 1 | Tier 2 | Tier 3`):** Driven by `## High-Risk Surfaces` in `AGENTS.md` and operationalized by the `sdlc-intake-and-spec` skill (`S3.1`, `S4.1`, `S5.1`).
2. **Asymmetric Model Ladder:** Cost-efficient Builder $\rightarrow$ higher-capability read-only Verifier in Tier 2/3, and local fast-track verification in Tier 1, operationalized by `sdlc-model-router`, `adversarial-verifier`, and `ai-delegate` (`S2`, `S4`, `S5`).
3. **Versioned, Self-Optimizing Prompt Library (`~/.config/ai-workflow/prompts/`):** Backed by RDD receipt metrics, `ai-workflow prompts` CLI, and an enforced write-boundary check (`S1.1`–`S1.4`, `S4.1`).
4. **Symmetric Delegation CLI (`~/.local/bin/ai-delegate`):** Supporting `claude` (`/home/fede/.local/bin/claude`) and `gemini` (`/home/fede/.local/bin/agy`, Antigravity CLI) with `--worktree`, role-scoped permission modes, and persistent session resumption (`--resume` / `--conversation`) in `handoff.md` (`S2.1`–`S2.4`).
5. **Custom 6-Skill Suite (`sdlc-studio`):** Conforming to `agentskills/agentskills`, tracked inside `~/.config/ai-workflow/plugins/sdlc-studio/`, and shared via symlinks across Antigravity and Claude Code (`S4.1`–`S4.3`).

---

## 2. Assumptions, Preconditions & Resolved Design Decisions

- `A1 (Single Git Source of Truth in ~/.config/ai-workflow — Resolves B4):`
  Every authored script, skill, subagent, prompt, template, and global rule source lives inside the Git repository `/home/fede/.config/ai-workflow` (`main` baseline `9167de5`, feature branch `feat/workflow-v2-bootstrap`):
  - `bin/ai-workflow` $\rightarrow$ symlinked at `/home/fede/.local/bin/ai-workflow`
  - `bin/ai-delegate` $\rightarrow$ symlinked at `/home/fede/.local/bin/ai-delegate`
  - `bin/project-bootstrap` $\rightarrow$ symlinked at `/home/fede/.local/bin/project-bootstrap`
  - `plugins/sdlc-studio/` $\rightarrow$ symlinked at `/home/fede/.gemini/config/plugins/sdlc-studio`, with `skills/<name>` symlinked at `/home/fede/.claude/skills/<name>` and `agents/adversarial-verifier.md` symlinked at `/home/fede/.claude/agents/adversarial-verifier.md`
  - `GLOBAL_RULES.md`, `rules/GEMINI.md` ($\rightarrow$ symlinked at `/home/fede/.gemini/GEMINI.md`), and `rules/claude-workflow-block.md` (synced into the `<!-- ai-workflow:start -->` ... `<!-- ai-workflow:end -->` region of `/home/fede/.claude/CLAUDE.md` via `ai-workflow sync-links`).
- `A2 (Human Ownership of RDD Mode Switch):`
  Enabling or disabling Gentle-AI RDD (`gentle-ai review mode enable|disable`) is strictly a manual human operation. Agents only verify status via `gentle-ai review mode status`.
- `A3 (Gentle-AI 4.5.0 Runtime & RDD Transport Reality — Resolves B3, I1):`
  - `~/.gentle-ai/state.json` registers `["claude-code", "antigravity"]` with `"rdd_mode": "on"`.
  - In `gentle-ai 4.5.0`, native immutable RDD transport (`gentle-ai review status --contract gentle-ai.review-integration/v2 --agent <agent>`) is supported for `--agent claude-code` (whereas `--agent antigravity` returns `immutable_review_transport_unsupported`). On Antigravity, verification runs through Gentle-AI 4.5.0's `Delegated Verification Gate` (`adversarial-verifier` / `jd-judge-*`) or delegates cross-vendor review via `ai-delegate`.
  - Running `gentle-ai sync --agent claude-code` in `T0` reconciles the `4.2.0` asset digest in `~/.gentle-ai/state.json` with the `4.5.0` binary so `gentle-ai review status --agent claude-code` transitions cleanly to `start` instead of `managed_assets_outdated`.
- `A4 (Verified Local Binaries & Antigravity CLI Migration — Resolves B2, M1):`
  - Claude CLI: `/home/fede/.local/bin/claude` (`>= 2.1.323`, verified `2.1.325`), supports `-p`, `--model`, `--effort`, `--permission-mode <plan|acceptEdits>`, `--resume <session-id>`.
  - Antigravity CLI (`agy`): `/home/fede/.local/bin/agy` (active replacement for deprecated `@google/gemini-cli` which fails with `IneligibleTierError: UNSUPPORTED_CLIENT`). `agy` natively supports `-p`, `--model <id>` (e.g. `gemini-4-argon-high`, `gemini-4-hydrogen-medium`, `gemini-3.8-flash-high`), `--effort <low|medium|high|xhigh|max>`, `--mode <plan|accept-edits|auto>`, and `--conversation <id>` (symmetric session resume by ID).
  - Gentle-AI CLI: `/home/fede/.local/bin/gentle-ai` (`v4.5.0`).
  - Code Graph MCPs: `codebase-memory` in Antigravity and `codegraph` in Claude Code.
- `A5 (Budget Scoping on ~/.claude/CLAUDE.md — Resolves B1):`
  `/home/fede/.claude/CLAUDE.md` contains `~618` lines of Gentle-AI-managed blocks (`<!-- gentle-ai:... -->`) rewritten by `gentle-ai sync`. Therefore, the `<= 200` lines and `<= 24,000` bytes budget and legacy-string checks apply to:
  1. `/home/fede/.config/ai-workflow/GLOBAL_RULES.md` (entire file),
  2. `/home/fede/.gemini/GEMINI.md` (entire file), and
  3. The human/workflow-owned block delimited by `<!-- ai-workflow:start -->` and `<!-- ai-workflow:end -->` in `/home/fede/.claude/CLAUDE.md` (mirrored from `rules/claude-workflow-block.md`).

---

## 3. Tech Stack & Verification Commands

Inherited from `/home/fede/.config/ai-workflow/AGENTS.md` (`## Commands`):

- **Runtime / Stack:** `Bash 5.3`, `Python 3.14`, `jq 1.8`, `Git 2.53`, Markdown / YAML Frontmatter (`agentskills/agentskills`)
- **Test (All):** `bash tests/run_all.sh`
- **Schema & Anti-Duplication Check:** `python3 tests/validate_schemas.py`
- **Syntax / Lint Check:** `bash -n bin/ai-workflow && (test ! -f bin/ai-delegate || bash -n bin/ai-delegate)`
- **Budget & Boundary Check:** `python3 tests/verify_budgets.py`

---

## 4. Module Boundaries & File Contracts

1. **Repo Binaries, Symlinks & Gentle-AI Asset Sync (`T0`):**
   - Repo files: `bin/ai-workflow`, `bin/project-bootstrap`, `scripts/restore-backup.sh`.
   - Symlinks: `~/.local/bin/ai-workflow -> ~/.config/ai-workflow/bin/ai-workflow`, `~/.local/bin/project-bootstrap -> ~/.config/ai-workflow/bin/project-bootstrap`.
   - Backup directory: `/home/fede/.ai-setup-backup/t0-v2-bootstrap/` (stores pre-`T0` copies of `~/.gemini/GEMINI.md`, `~/.gemini/settings.json`, `~/.claude/CLAUDE.md`, and `~/.gentle-ai/state.json`, restorable via `bash scripts/restore-backup.sh <backup-dir>`).
2. **Versioned Prompt Library (`prompts/` & `bin/ai-workflow prompts` — `T1`):**
   - Files: `prompts/README.md`, `prompts/architect/{spec-challenge.md,adr-draft.md}`, `prompts/builder/{tdd-slice.md,hotfix-tier1.md}`, `prompts/reviewer/{adversarial-diff-review.md,security-audit.md}`, `prompts/qa/browser-e2e.md`.
   - Environment override: `AI_WORKFLOW_PROMPTS_DIR` (defaults to `$HOME/.config/ai-workflow/prompts`).
   - CLI subcommands in `bin/ai-workflow`:
     - `ai-workflow prompts resolve <role/task>` $\rightarrow$ outputs active version body (`pinned` if non-null, else `current`).
     - `ai-workflow prompts resolve <role/task> --meta` $\rightarrow$ outputs `<role/task>@<version>`.
     - `ai-workflow prompts review` $\rightarrow$ lists all versions across `$AI_WORKFLOW_PROMPTS_DIR/**/*.md` with `status: pending_review` or `status: reverted`.
     - `ai-workflow prompts check-boundary <base-ref>` $\rightarrow$ verifies `git diff --name-only <base-ref>..HEAD` touches only `prompts/**` (enforces the self-optimization write boundary).
3. **Symmetric Delegation CLI (`bin/ai-delegate` $\rightarrow$ `~/.local/bin/ai-delegate` — `T2`):**
   - Interface:
     `ai-delegate <claude|gemini|agy> --prompt-id <role/task> [--spec <slug>] [--task <T#>] [--model <model>] [--effort <low|medium|high|xhigh|max>] [--worktree <name>] [--dry-run] [--record-only] [--mock-session-id <id>] [prompt-text]`
   - Environment override: `AI_WORKFLOW_SPECS_DIR` (defaults to `<git-root>/specs` or `./specs`).
4. **Project Templates (`templates/` — `T3`):**
   - `templates/AGENTS.md`, `templates/CLAUDE.md`, `templates/GEMINI.md`, `templates/GLOSSARY.md`, `templates/docs/adr/0000-template.md`, `templates/specs/_template/{spec.md,tasks.md,handoff.md}`.
5. **Custom Plugin & Skills Suite (`plugins/sdlc-studio/` $\rightarrow$ `~/.gemini/config/plugins/sdlc-studio` & `~/.claude/` — `T4`):**
   - `plugins/sdlc-studio/plugin.json`, `plugins/sdlc-studio/agents/adversarial-verifier.md`, and `plugins/sdlc-studio/skills/{sdlc-intake-and-spec,sdlc-model-router,sdlc-tdd-builder,sdlc-qa-and-browser,sdlc-security-and-adversarial-review,sdlc-release-and-observability}/SKILL.md`.
6. **Global Rules (`GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md` — `T5`):**
   - `GLOBAL_RULES.md` (at repo root), `rules/GEMINI.md` (symlinked at `~/.gemini/GEMINI.md`), and `rules/claude-workflow-block.md` (synced between `<!-- ai-workflow:start -->` and `<!-- ai-workflow:end -->` in `~/.claude/CLAUDE.md` via `ai-workflow sync-links`).

---

## 5. Acceptance Criteria (Deterministic & Falsifiable)

### `S0`: Gentle-AI 4.5.0 Asset Sync, Repo Binaries Migration & Backup/Restore Hygiene (`T0`)
- **`S0.1` (Human-Owned RDD Mode & Clean Non-Interactive Shell Check — Resolves I3):**
  - **Given:** RDD mode was enabled manually by the human.
  - **When:** `gentle-ai review mode status` and `env -i HOME="$HOME" PATH="/usr/bin:/bin:$HOME/.local/bin" bash -c 'command -v claude && command -v agy && claude --version && agy --help >/dev/null'` are executed.
  - **Then:** `gentle-ai review mode status` reports `receipt-driven development: on` and the clean non-interactive shell command exits `0`.
- **`S0.2` (Repo Tracking of Binaries, Backup/Restore Script & Gentle-AI Sync — Resolves B3, B4, I1, I2, M6):**
  - **Given:** Pre-existing `~/.local/bin/ai-workflow` and `~/.local/bin/project-bootstrap` are regular files outside Git, and `gentle-ai review status --agent claude-code` currently returns `reason_code: "managed_assets_outdated"` (observable RED state before `T0`).
  - **When:** `T0` backs up `~/.gemini/GEMINI.md`, `~/.gemini/settings.json`, `~/.claude/CLAUDE.md`, and `~/.gentle-ai/state.json` to `/home/fede/.ai-setup-backup/t0-v2-bootstrap/`, creates `scripts/restore-backup.sh`, moves `ai-workflow` and `project-bootstrap` into `bin/` with symlinks at `~/.local/bin/`, and runs `gentle-ai sync --agent claude-code`.
  - **Then:**
    1. `test -L ~/.local/bin/ai-workflow && test -L ~/.local/bin/project-bootstrap` exits `0`.
    2. `bash scripts/restore-backup.sh --verify /home/fede/.ai-setup-backup/t0-v2-bootstrap/` exits `0`.
    3. In a temporary Git repo (`mktemp -d`) initialized with 1 commit (`git commit -m init`) plus 1 modified tracked file, `gentle-ai review status --cwd "$tmpd" --contract gentle-ai.review-integration/v2 --agent claude-code --next-transition` exits `0` and outputs `.next_transition.kind == "start"` (no longer `managed_assets_outdated`).

### `S1`: Versioned Prompt Library & Resolution CLI (`T1`)
- **`S1.1` (Complete Prompt Schema & `max_lines` Validation — Resolves I5):**
  - **Given:** The 7 prompt files under `prompts/` (`architect/spec-challenge.md`, `architect/adr-draft.md`, `builder/tdd-slice.md`, `builder/hotfix-tier1.md`, `reviewer/adversarial-diff-review.md`, `reviewer/security-audit.md`, `qa/browser-e2e.md`).
  - **When:** `python3 tests/validate_schemas.py --prompts` runs.
  - **Then:** Every file contains valid YAML frontmatter with closed allowed keys (`id`, `model_targets`, `current`, `pinned`, `max_lines`, `versions`), where `id` matches `<role>/<task>`, `max_lines` is `60`, each entry in `versions` contains required keys (`version`, `created`, `source` $\in$ `{initial,retro,manual}`, `status` $\in$ `{accepted,pending_review,reverted}`) and optional keys (`task`, `rdd_receipt`, `finding_category`, `metric_delta`), and each version body delimited by `^## (v[0-9]+)$` has `<= max_lines` non-delimiter lines.
- **`S1.2` (Isolated `pinned ?? current` Resolution & Review Queue — Resolves I4):**
  - **Given:** An isolated `mktemp -d` directory passed via `AI_WORKFLOW_PROMPTS_DIR` containing a fixture prompt with `current: v2` (`status: pending_review`) and `pinned: v1` (`status: accepted`).
  - **When:** `AI_WORKFLOW_PROMPTS_DIR="$tmpd" ai-workflow prompts resolve builder/tdd-slice [--meta]` and `AI_WORKFLOW_PROMPTS_DIR="$tmpd" ai-workflow prompts review` are executed.
  - **Then:** `resolve --meta` outputs `builder/tdd-slice@v1`, `resolve` outputs the exact `## v1` body, `prompts review` outputs `builder/tdd-slice@v2 [pending_review]`, and setting `pinned: null` causes `resolve --meta` to output `builder/tdd-slice@v2`.
- **`S1.3` (Deterministic Error Codes for `ai-workflow prompts` — Resolves I9):**
  - **Given:** Invalid inputs to `ai-workflow prompts`.
  - **When:** Invoked with an unknown prompt ID (`resolve unknown/id`) or a prompt file whose `pinned: v99` has no `## v99` section.
  - **Then:** Unknown prompt ID exits `3` (`PROMPT_NOT_FOUND` on stderr); missing target version section exits `4` (`VERSION_NOT_FOUND` on stderr).
- **`S1.4` (Prompt Retro Write-Boundary Enforcement — Resolves I13):**
  - **Given:** A temporary Git repo with a commit modifying a file outside `prompts/` (e.g. `GLOBAL_RULES.md`).
  - **When:** `ai-workflow prompts check-boundary HEAD~1` is run in that repo.
  - **Then:** It exits non-zero (`exit 6`, `BOUNDARY_VIOLATION` on stderr), whereas a commit modifying only `prompts/builder/tdd-slice.md` exits `0`.

### `S2`: Symmetric Delegation Bridge `bin/ai-delegate` (`T2`)
- **`S2.1` (Read-Only `--dry-run`, `--record-only`, & Role-Scoped Permission Modes — Resolves B2, I4, I6, I7):**
  - **Given:** An isolated `mktemp -d` directory with `AI_WORKFLOW_SPECS_DIR="$tmpd/specs"` and `specs/demo/handoff.md`.
  - **When:**
    1. `ai-delegate claude --prompt-id builder/tdd-slice --spec demo --task T1 --model sonnet --effort medium --dry-run "Build T1"` runs.
    2. `ai-delegate gemini --prompt-id reviewer/adversarial-diff-review --spec demo --task T1 --model gemini-4-argon-high --effort high --record-only --mock-session-id conv-999 "Review T1"` runs.
  - **Then:**
    1. `--dry-run` exits `0`, prints the compiled `claude -p --model sonnet --effort medium --permission-mode acceptEdits --append-system-prompt-file ...` command, and **leaves `specs/demo/handoff.md` completely unmodified**.
    2. `--record-only` exits `0`, maps `reviewer/*` to read-only mode (`agy -p --model gemini-4-argon-high --effort high --mode plan`), appends `reviewer/adversarial-diff-review@v1` to `## Prompt Versions` and `| T1 | gemini | gemini-4-argon-high | conv-999 | - | <date> |` to `## Delegation Sessions` in `specs/demo/handoff.md`.
    3. Neither command ever emits `--dangerously-skip-permissions` or `--yolo`.
- **`S2.2` (Symmetric Session Resume & Model-Switch Reset — Resolves B2, I9):**
  - **Given:** `specs/demo/handoff.md` has recorded sessions `| T1 | claude | sonnet | sess-123 | - | <date> |` and `| T1 | gemini | gemini-4-argon-high | conv-999 | - | <date> |`.
  - **When:**
    1. `ai-delegate claude --prompt-id builder/tdd-slice --spec demo --task T1 --model sonnet --dry-run "Continue"` runs.
    2. `ai-delegate gemini --prompt-id reviewer/adversarial-diff-review --spec demo --task T1 --model gemini-4-argon-high --dry-run "Continue"` runs.
    3. `ai-delegate claude --prompt-id builder/tdd-slice --spec demo --task T1 --model opus --dry-run "Escalate model"` runs.
  - **Then:** (1) includes `--resume sess-123`; (2) includes `--conversation conv-999`; (3) omits `--resume` because the requested model (`opus`) differs from the recorded session's model (`sonnet`).
- **`S2.3` (Sibling Git Worktree Creation & Placement — Resolves I8):**
  - **Given:** A temporary Git repository at `<tmp>/myrepo` with at least 1 commit.
  - **When:** `ai-delegate claude --prompt-id builder/tdd-slice --worktree feat-slice-1 --record-only --mock-session-id sess-wt1 "Work in worktree"` is executed inside `<tmp>/myrepo`.
  - **Then:** A git worktree is created at the sibling path `<tmp>/myrepo-worktrees/feat-slice-1` on branch `wt/feat-slice-1`, and the delegated command is configured to execute with working directory `<tmp>/myrepo-worktrees/feat-slice-1`.
- **`S2.4` (Failure Modes & Exit Codes — Resolves I9):**
  - **Given:** Invalid calls to `ai-delegate`.
  - **When:** Called with (a) unknown agent `ai-delegate foo`, (b) missing `--prompt-id`, (c) `--spec demo` without `--task`, or (d) `--spec missing-slug` where `handoff.md` does not exist.
  - **Then:** (a), (b), and (c) exit `2` (`USAGE_ERROR` on stderr); (d) exits `5` (`HANDOFF_INVALID` on stderr).

### `S3`: Project Bootstrap Templates (`T3`)
- **`S3.1` (Template Completeness & Bootstrap Verification — Resolves M2, M4):**
  - **Given:** An empty temporary directory created via `mktemp -d`.
  - **When:** `ai-workflow init <tmpdir>` and `(cd <tmpdir> && ai-workflow new-spec sample-feature)` are executed.
  - **Then:**
    1. `<tmpdir>/AGENTS.md` contains both `## Commands` and `## High-Risk Surfaces`.
    2. `<tmpdir>/GLOSSARY.md`, `<tmpdir>/CLAUDE.md`, `<tmpdir>/GEMINI.md`, and `<tmpdir>/docs/adr/0000-template.md` exist and are non-empty.
    3. `<tmpdir>/specs/sample-feature/handoff.md` contains both `## Delegation Sessions` and `## Prompt Versions`.
    4. Neither `<tmpdir>/GEMINI.md` nor `<tmpdir>/CLAUDE.md` contains `"Docs Only"` or `"NO Implementation Code"`.

### `S4`: `sdlc-studio` Plugin (`agentskills/agentskills`), Symlinks & Anti-Duplication (`T4`)
- **`S4.1` (`plugin.json`, Read-Only Verifier & `agentskills/agentskills` Schema Validation — Resolves I10, I11):**
  - **Given:** `plugins/sdlc-studio/` in the repo containing `plugin.json`, `agents/adversarial-verifier.md`, and the 6 skills (`sdlc-intake-and-spec`, `sdlc-model-router`, `sdlc-tdd-builder`, `sdlc-qa-and-browser`, `sdlc-security-and-adversarial-review`, `sdlc-release-and-observability`).
  - **When:** `python3 tests/validate_schemas.py --skills` runs.
  - **Then:**
    1. `plugin.json` is valid JSON with `name: "sdlc-studio"`, valid semver `version`, non-empty `description`, and only keys allowed by the Antigravity plugin manifest spec.
    2. Every `SKILL.md` has YAML frontmatter with `name` matching `^[a-z0-9]+(-[a-z0-9]+)*$` (`<= 64` chars) and identical to its parent directory name, non-empty `description` (`<= 1024` chars), and only specification-allowed frontmatter keys (`name`, `description`, `license`, `compatibility`, `metadata`, `allowed-tools`).
    3. `agents/adversarial-verifier.md` has YAML frontmatter with `tools: [Read, Grep, Glob]` and `disallowedTools: [Write, Edit, MultiEdit, Bash]`.
- **`S4.2` (Cross-Environment Symlink Discovery & Legacy Subagent Exclusion — Resolves I10, I11):**
  - **Given:** `ai-workflow sync-links` has linked `plugins/sdlc-studio` into Antigravity and Claude Code.
  - **When:** `bash tests/test_t4_skills.sh` runs.
  - **Then:**
    1. `~/.gemini/config/plugins/sdlc-studio` is a valid symlink to `~/.config/ai-workflow/plugins/sdlc-studio`.
    2. Each of the 6 skills has a valid symlink `~/.claude/skills/<skill>` resolving to `SKILL.md`, and `~/.claude/agents/adversarial-verifier.md` is a valid symlink to `plugins/sdlc-studio/agents/adversarial-verifier.md`.
    3. `~/.gemini/config/plugins/agent-skills/agents` does not exist (preventing re-introduction of the 4 removed generic subagents).
    4. If `ANTIGRAVITY_LS_ADDRESS` is set and reachable, `GetAllPlugins` includes `sdlc-studio` with `disabled: false` and all 6 skills listed.
- **`S4.3` (Zero Prose Duplication with `GLOBAL_RULES.md`):**
  - **Given:** All 6 `SKILL.md` files and `GLOBAL_RULES.md`.
  - **When:** `python3 tests/validate_schemas.py --no-duplication` compares normalized prose lines (`>= 50` chars, excluding headings, tables, and code blocks).
  - **Then:** Zero lines are duplicated between `GLOBAL_RULES.md` and any `SKILL.md` (`exit 0`).

### `S5`: Global Rules Finalization & Byte/Line Budgets (`T5`)
- **`S5.1` (Scoped Budgets & Deterministic Marker Verification — Resolves B1, I12, M6):**
  - **Given:** A pre-`T5` backup saved to `/home/fede/.ai-setup-backup/t5-pre-global-rules/`, and updated `GLOBAL_RULES.md`, `rules/GEMINI.md` ($\rightarrow$ `~/.gemini/GEMINI.md`), and `rules/claude-workflow-block.md` (synced between `<!-- ai-workflow:start -->` and `<!-- ai-workflow:end -->` in `~/.claude/CLAUDE.md`).
  - **When:** `python3 tests/verify_budgets.py` runs.
  - **Then:**
    1. `GLOBAL_RULES.md` (full file), `~/.gemini/GEMINI.md` (full file), and the `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` block of `~/.claude/CLAUDE.md` each measure `<= 200` lines and `<= 24,000` bytes, while all `<!-- gentle-ai:... -->` blocks in `~/.claude/CLAUDE.md` remain intact.
    2. None of those three checked targets contains `"NO Implementation Code"` or `"Docs Only"`.
    3. All three checked targets contain the 5 required deterministic markers: `## High-Risk Surfaces`, `Tier 1`, `adversarial-verifier`, `gentle-ai review mode`, and `~/.config/ai-workflow/prompts/`.

---

## 6. Risks, Edge Cases & Failure Modes

- **Risk 1 (`gentle-ai sync` overwriting top of `~/.claude/CLAUDE.md`):** Mitigated by storing the canonical header in `rules/claude-workflow-block.md` and syncing it cleanly into `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` via `ai-workflow sync-links`.
- **Risk 2 (Deprecated `@google/gemini-cli` in NVM):** Mitigated by routing `ai-delegate gemini` directly to `/home/fede/.local/bin/agy` (`Antigravity CLI`).
- **Risk 3 (Prompt bloat over time):** Mitigated by enforcing `max_lines: 60` in YAML frontmatter via `validate_schemas.py` and `ai-workflow prompts check-boundary`.
- **Risk 4 (Oversized commit in `T4`):** Mitigated by splitting `T4` into 7 atomic commits (`T4.1`–`T4.7`, each `<= 400` lines) inside the `~/.config/ai-workflow` Git repository.

---

## 7. Boundaries & Out of Scope

- **In Scope:** `T0` through `T5` as defined in `tasks.md`.
- **Out of Scope (Future Projects):** Building a stateful MCP daemon (`sdlc-router-mcp`) or automated multi-project prompt evals via `skill-creator`.
- **Never Allowed:** Running `gentle-ai review mode enable|disable` from an agent; passing `--dangerously-skip-permissions` or `--yolo` in `ai-delegate`; editing files outside `~/.config/ai-workflow/prompts/` during automatic prompt retro.

---

## 8. Open Questions

- None. All blocking (`B1`–`B4`), important (`I1`–`I13`), and minor (`M1`–`M7`) findings from Claude Code's pre-approval audit (`2026-11-14`) have been resolved and verified against the local machine. Ready for Claude Code re-audit and human sign-off (`Status: Approved`).
