# Specification: `AI-Workflow v2.5 Bootstrap & Multi-Agent SDLC Environment`

- **Change ID:** `workflow-v2-bootstrap`
- **Tier:** `Tier 3 (Critical — Global Rules, CLI Bridges, RDD Runtime & Skills Suite)`
- **Status:** `Approved`
- **Approved By:** `fede`
- **Approval Date:** `2026-11-25`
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
- `A3 (Gentle-AI 4.5.0 Runtime, Human-Approved Asset Sync & RDD Transport Reality — Resolves B3, I1, N2):`
  - `~/.gentle-ai/state.json` registers `["claude-code", "antigravity"]` with `"rdd_mode": "on"`.
  - In `gentle-ai 4.5.0`, native immutable RDD transport (`gentle-ai review status --contract gentle-ai.review-integration/v2 --agent <agent>`) is supported for `--agent claude-code` (whereas `--agent antigravity` returns `immutable_review_transport_unsupported`). On Antigravity, verification runs through Gentle-AI 4.5.0's `Delegated Verification Gate` (`jd-judge-*` or `define_subagent` with `EnableWriteTools: false`) or delegates via `ai-delegate gemini` (`--mode plan`).
  - Because `gentle-ai sync --agent claude-code` mutates `~/.gentle-ai/state.json` and `~/.claude/CLAUDE.md` (an `Ask First` boundary in `AGENTS.md`), `T0` treats `gentle-ai sync --agent claude-code` as an **explicit human-approval checkpoint** executed only after `/home/fede/.ai-setup-backup/t0-v2-bootstrap/` is verified via `scripts/restore-backup.sh --verify`.
- `A4 (Verified Local Binaries & Antigravity CLI Migration — Resolves B2, M1, N3, N12):`
  - Claude CLI: `/home/fede/.local/bin/claude` (`>= 2.1.323`, verified `2.1.325`), overridable in tests via `AI_DELEGATE_CLAUDE_BIN`; supports `-p`, `--output-format json` (emitting `.session_id` and `.result`), `--model`, `--effort`, `--permission-mode <plan|acceptEdits>`, `--resume <session-id>`.
  - Antigravity CLI (`agy`): `/home/fede/.local/bin/agy` (active replacement for deprecated `@google/gemini-cli`), overridable in tests via `AI_DELEGATE_AGY_BIN`; supports `-p`, `--output-format json` (binary struct tags verified for `conversation_id`, `conversationId`, and `response`; observed runtime top-level keys verified via `T2` smoke check), `--model <id>`, `--effort <low|medium|high|xhigh|max>`, `--mode <plan|accept-edits|auto>`, and `--conversation <id>` (symmetric session resume by ID).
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
2. **Versioned Prompt Library & Link Synchronizer (`prompts/`, `bin/ai-workflow prompts`, `bin/ai-workflow sync-links` — `T1`):**
   - Files: `prompts/README.md`, `prompts/architect/{spec-challenge.md,adr-draft.md}`, `prompts/builder/{tdd-slice.md,hotfix-tier1.md}`, `prompts/reviewer/{adversarial-diff-review.md,security-audit.md}`, `prompts/qa/browser-e2e.md`.
   - Environment override: `AI_WORKFLOW_PROMPTS_DIR` (defaults to `$HOME/.config/ai-workflow/prompts`).
   - CLI subcommands in `bin/ai-workflow`:
     - `ai-workflow prompts resolve <role/task>` $\rightarrow$ outputs active version body (`pinned` if non-null, else `current`).
     - `ai-workflow prompts resolve <role/task> --meta` $\rightarrow$ outputs `<role/task>@<version>`.
     - `ai-workflow prompts review` $\rightarrow$ lists all versions across `$AI_WORKFLOW_PROMPTS_DIR/**/*.md` with `status: pending_review` or `status: reverted`.
     - `ai-workflow prompts review <role/task> --approve <vN> | --reject <vN>` $\rightarrow$ promotes a `pending_review` version to `accepted` (`current: <vN>`, `pinned: null`) or marks it `reverted` (`current` restored to latest `accepted` version).
     - `ai-workflow prompts check-boundary <base-ref>` $\rightarrow$ verifies `git diff --name-only <base-ref>..HEAD` touches only `prompts/**` (enforces the self-optimization write boundary).
     - `ai-workflow sync-links [--dry-run] [--force-backup] [--backup-dir <dir>]` $\rightarrow$ idempotently links repo-tracked binaries, skills, subagent, and rule files into `$HOME` and updates the `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` region of `$HOME/.claude/CLAUDE.md` while guaranteeing byte-identity of all `<!-- gentle-ai:* -->` blocks (`S1.5`).
3. **Symmetric Delegation CLI (`bin/ai-delegate` $\rightarrow$ `~/.local/bin/ai-delegate` — `T2`):**
   - Interface:
     `ai-delegate <claude|gemini|agy> --prompt-id <role/task> [--spec <slug>] [--task <T#>] [--model <model>] [--effort <low|medium|high|xhigh|max>] [--worktree <name>] [--cleanup-worktree <name>] [--dry-run] [--record-only] [--mock-session-id <id>] [prompt-text]`
   - Canonical agent names in `handoff.md`: `claude` and `gemini` (`agy` is accepted on the CLI as an alias and normalized to `gemini`).
   - Environment overrides: `AI_WORKFLOW_SPECS_DIR` (defaults to `<git-root>/specs` or `./specs`), `AI_DELEGATE_CLAUDE_BIN` (defaults to `/home/fede/.local/bin/claude`), `AI_DELEGATE_AGY_BIN` (defaults to `/home/fede/.local/bin/agy`).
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
- **`S0.2` (Repo Tracking of Binaries, Backup/Restore Script & Human-Gated Gentle-AI Sync — Resolves B3, B4, I1, I2, M6, N2):**
  - **Given:** Pre-existing `~/.local/bin/ai-workflow` and `~/.local/bin/project-bootstrap` are regular files outside Git, and `gentle-ai review status --agent claude-code` currently returns `reason_code: "managed_assets_outdated"` (observable RED state before `T0`).
  - **When:**
    1. `T0` backs up `~/.gemini/GEMINI.md`, `~/.gemini/settings.json`, `~/.claude/CLAUDE.md`, and `~/.gentle-ai/state.json` to `/home/fede/.ai-setup-backup/t0-v2-bootstrap/`, creates `scripts/restore-backup.sh`, and verifies the backup via `bash scripts/restore-backup.sh --verify /home/fede/.ai-setup-backup/t0-v2-bootstrap/`.
    2. `T0` moves `ai-workflow` and `project-bootstrap` into `bin/` inside the Git repo and creates symlinks in `~/.local/bin/`.
    3. **Explicit Human-Approval Checkpoint (`AGENTS.md -> Ask First`):** Only after backup verification passes (`exit 0`), the agent pauses for explicit human confirmation before running `gentle-ai sync --agent claude-code` (or the human runs it directly), because `gentle-ai sync` modifies `~/.gentle-ai/state.json` and `~/.claude/CLAUDE.md`.
  - **Then:**
    1. `test -L ~/.local/bin/ai-workflow && test -L ~/.local/bin/project-bootstrap` exits `0`.
    2. `bash scripts/restore-backup.sh --verify /home/fede/.ai-setup-backup/t0-v2-bootstrap/` exits `0`.
    3. In a temporary Git repo (`mktemp -d`) initialized with 1 commit (`git commit -m init`) plus 1 modified tracked file, `gentle-ai review status --cwd "$tmpd" --contract gentle-ai.review-integration/v2 --agent claude-code --next-transition` exits `0` and outputs `.action == "start"`, `.next_transition.kind == "execute"`, `.next_transition.reason_code == "fresh_target_ready"`, and `.next_transition.execute.operation == "review.start"` (verified `gentle-ai.review-integration.status/v9` shape; no longer `managed_assets_outdated`).

### `S1`: Versioned Prompt Library, Resolution CLI & `sync-links` (`T1`)
- **`S1.1` (Complete Prompt Schema, `max_lines` Validation, 2-Strike Rollback & Retro Tie-Breaker — Resolves I5, N6, N13):**
  - **Given:** The 7 prompt files under `prompts/` (`architect/spec-challenge.md`, `architect/adr-draft.md`, `builder/tdd-slice.md`, `builder/hotfix-tier1.md`, `reviewer/adversarial-diff-review.md`, `reviewer/security-audit.md`, `qa/browser-e2e.md`).
  - **When:** `python3 tests/validate_schemas.py --prompts` runs.
  - **Then:**
    1. Every file contains valid YAML frontmatter with closed allowed keys (`id`, `model_targets`, `current`, `pinned`, `max_lines`, `versions`), where `id` matches `<role>/<task>`, `max_lines` is `60`, each entry in `versions` contains required keys (`version`, `created`, `source` $\in$ `{initial,retro,manual}`, `status` $\in$ `{accepted,pending_review,reverted}`) and optional keys (`task`, `rdd_receipt`, `finding_category`, `metric_delta`), and each version body delimited by `^## (v[0-9]+)$` has `<= max_lines` non-delimiter lines.
    2. `prompts/README.md` and `sdlc-release-and-observability` document the deterministic Prompt Retro comparison and **2-strike rollback** rules:
       - Metrics are derived from git/test outputs (`rdd_findings_count`, `test_failures_before_green`, `fixup_diff_lines` from `git diff --shortstat`).
       - **Tie-breaker:** A `fixup_diff_lines` delta of `<= 15` lines when both `rdd_findings_count == 0` and `test_failures_before_green == 0` is treated as a **tie** (not a regression).
       - **2-strike rollback definition:** When a newly promoted or `pending_review` version `v(n)` is used across two consecutive tasks (`T_a`, `T_b` recorded in `## Prompt Versions`) and **both** tasks exhibit worse objective metrics than `v(n-1)`'s baseline (`rdd_findings_count > baseline`, or `test_failures_before_green > baseline`, or `fixup_diff_lines - baseline > 15`), Prompt Retro marks `v(n)` as `status: reverted`, restores `current: v(n-1)`, and clears the temporary safety pin (`pinned: null`).
- **`S1.2` (Isolated `pinned ?? current` Resolution & Review Queue Promotion/Rejection — Resolves I4, N6, N13):**
  - **Given:** An isolated `mktemp -d` directory passed via `AI_WORKFLOW_PROMPTS_DIR` containing a fixture prompt `builder/tdd-slice.md` with `current: v2` (`status: pending_review`) and `pinned: v1` (`status: accepted`).
  - **When:**
    1. `AI_WORKFLOW_PROMPTS_DIR="$tmpd" ai-workflow prompts resolve builder/tdd-slice [--meta]` and `AI_WORKFLOW_PROMPTS_DIR="$tmpd" ai-workflow prompts review` are executed.
    2. `AI_WORKFLOW_PROMPTS_DIR="$tmpd" ai-workflow prompts review builder/tdd-slice --approve v2` is executed (and on a second copy, `--reject v2` is executed).
  - **Then:**
    1. Initially, `resolve --meta` outputs `builder/tdd-slice@v1`, `resolve` outputs the exact `## v1` body, and `prompts review` outputs `builder/tdd-slice@v2 [pending_review]`.
    2. Running `prompts review builder/tdd-slice --approve v2` updates `v2` in `versions` from `status: pending_review` to `status: accepted` and sets `current: v2`. If `pinned` equaled the previous `accepted` safety version (`v1`) or was `null`, `pinned` is cleared to `null` (so `resolve --meta` outputs `builder/tdd-slice@v2`); if `pinned` was explicitly set by a human to a different version, `pinned` is preserved and `WARN: PINNED_OVERRIDE_ACTIVE (<pinned>)` is printed on stderr.
    3. Running `prompts review builder/tdd-slice --reject v2` updates `v2` to `status: reverted`, sets `current: v1` (the latest `accepted` version) and clears the temporary safety pin (`pinned: null`), and subsequent `resolve --meta` outputs `builder/tdd-slice@v1`.
- **`S1.3` (Deterministic Error Codes for `ai-workflow prompts` — Resolves I9, N13):**
  - **Given:** Invalid inputs to `ai-workflow prompts`.
  - **When:** Invoked with (a) an unknown prompt ID (`resolve unknown/id`), (b) a prompt file whose `pinned: v99` has no `## v99` section or `--approve v99` where `v99` is absent, or (c) `review <id> --approve v1` / `--reject v1` where `v1` exists in `versions` but its `status` is not `pending_review` (e.g. already `accepted` or `reverted`).
  - **Then:** (a) exits **`3`** (`PROMPT_NOT_FOUND` on stderr); (b) exits **`4`** (`VERSION_NOT_FOUND` on stderr); (c) exits **`9`** (`VERSION_STATE_INVALID` on stderr).
- **`S1.4` (Prompt Retro Write-Boundary Enforcement — Resolves I13):**
  - **Given:** A temporary Git repo with a commit modifying a file outside `prompts/` (e.g. `GLOBAL_RULES.md`).
  - **When:** `ai-workflow prompts check-boundary HEAD~1` is run in that repo.
  - **Then:** It exits non-zero (`exit 6`, `BOUNDARY_VIOLATION` on stderr), whereas a commit modifying only `prompts/builder/tdd-slice.md` exits `0`.
- **`S1.5` (`ai-workflow sync-links` Source-Presence Rule, All-or-Nothing Atomicity, `UPDATE_BLOCK`, Idempotency & `--dry-run` in Isolated `HOME` — Resolves N1, N10):**
  - **Given:** An isolated `HOME="$(mktemp -d)"` containing a simulated `~/.gemini/GEMINI.md` (regular file) and `~/.claude/CLAUDE.md` (lines 1–29 legacy preamble + lines 30+ `<!-- gentle-ai:persona -->`...`<!-- /gentle-ai:codegraph-guidance -->` blocks), and a repo root override `AI_WORKFLOW_ROOT="$tmp_repo"`.
  - **When:** `HOME="$tmp_home" AI_WORKFLOW_ROOT="$tmp_repo" ai-workflow sync-links` is tested across 6 scenarios in `tests/test_t1_prompts.sh`:
    1. **Missing-Source Skip (`N10a` — simulates `T2` and `T4.7` before `T5`):** `$tmp_repo` has `bin/*` and `plugins/sdlc-studio/*`, but `rules/GEMINI.md` and `rules/claude-workflow-block.md` do **not** exist yet. Run `sync-links` without `--force-backup`.
    2. **`--dry-run`:** Populate `rules/GEMINI.md` and `rules/claude-workflow-block.md` in `$tmp_repo`, then run `--dry-run` (with and without `--force-backup`).
    3. **All-or-Nothing Conflict Refusal (`N10b` — `exit 7`):** Remove `$tmp_home/.local/bin/ai-workflow` so one valid link target is pending while regular file `$tmp_home/.gemini/GEMINI.md` conflicts, and run `sync-links` without `--force-backup`.
    4. **Initial Migration (`--force-backup --backup-dir "$tmp_home/backup"`):** Run `sync-links --force-backup --backup-dir "$tmp_home/backup"`.
    5. **Idempotency:** Immediate second run of `sync-links` (without `--force-backup`).
    6. **In-Place `UPDATE_BLOCK` (`N10c`):** Append a comment line inside `$tmp_repo/rules/claude-workflow-block.md` (keeping `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->`) and run `sync-links` **without `--force-backup`**.
  - **Then:**
    1. **Source-Presence Rule (`N10a`):** Any managed target whose repo source file/directory does not exist is skipped (`SKIP: <target> (source missing)` on stdout), **never** reported as `CONFLICT`, and **never** modified. Scenario 1 links `bin/*` and `plugins/*`, leaves pre-existing regular `~/.gemini/GEMINI.md` and unmarked `~/.claude/CLAUDE.md` untouched, and exits `0`.
    2. **`--dry-run`:** Prints planned actions (`LINK`, `BACKUP`, `UPDATE_BLOCK`, `SKIP`, `NOOP`) to stdout and leaves `$tmp_home` 100% unmodified.
    3. **All-or-Nothing Atomicity on `exit 7` (`N10b`):** `sync-links` executes a two-phase preflight-then-apply check over all targets whose repo source exists. In Scenario 3, without `--force-backup`, it prints `CONFLICT: <path>` on stderr and exits **`7`** (`SYNC_CONFLICT`) **before writing or linking any target** (`$tmp_home/.local/bin/ai-workflow` remains uncreated — strict all-or-nothing atomicity).
    4. **Backup & Replace (`--force-backup`):** Scenario 4 saves conflicting files into `$tmp_home/backup/`, replaces `~/.gemini/GEMINI.md` with a symlink to `rules/GEMINI.md`, links all present repo sources, and replaces the preamble strictly before the first `<!-- gentle-ai:` line in `~/.claude/CLAUDE.md` with `rules/claude-workflow-block.md`. Every byte from the first `<!-- gentle-ai:` line to EOF in `~/.claude/CLAUDE.md` is **byte-identical (`sha256sum` match)** before and after.
    5. **Idempotency:** Scenario 5 exits `0`, prints `STATUS: OK (0 changes)`, and modifies zero files or mtimes.
    6. **In-Place `UPDATE_BLOCK` (`N10c`):** When `<!-- ai-workflow:start -->` and `<!-- ai-workflow:end -->` already exist in `~/.claude/CLAUDE.md` and `rules/claude-workflow-block.md` changes, Scenario 6 (without `--force-backup`) prints `UPDATE_BLOCK`, updates the inclusive marker region in place, keeps the `<!-- gentle-ai:* -->` region `sha256sum`-identical, and exits `0`.

### `S2`: Symmetric Delegation Bridge `bin/ai-delegate` (`T2`)
- **`S2.1` (Real Execution JSON Capture, Live Smoke Check, Read-Only `--dry-run`, `--record-only`, Canonical Agent Names & Role-Scoped Permissions — Resolves B2, I4, I6, I7, N3, N7, N12):**
  - **Given:** An isolated `mktemp -d` directory with `AI_WORKFLOW_SPECS_DIR="$tmpd/specs"` and `specs/demo/handoff.md`.
  - **When:**
    1. `ai-delegate claude --prompt-id builder/tdd-slice --spec demo --task T1 --model sonnet --effort medium --dry-run "Build T1"` runs.
    2. `ai-delegate agy --prompt-id reviewer/adversarial-diff-review --spec demo --task T1 --model gemini-4-argon-high --effort high --record-only --mock-session-id conv-999 "Review T1"` runs.
    3. Real execution runs (without `--dry-run` or `--record-only`) using mock CLI executables injected via `AI_DELEGATE_CLAUDE_BIN` (emitting `{"session_id":"real-claude-42","result":"Done"}`) and `AI_DELEGATE_AGY_BIN` (emitting `{"conversation_id":"real-agy-84","response":"Clean"}`), plus a third run where the mock CLI emits `{}` (missing ID field).
    4. During `T2`, a one-time, human-approved live smoke check runs `claude -p --output-format json "Reply OK"` and `agy -p --output-format json "Reply OK"` and records the observed top-level JSON keys in `specs/workflow-v2-bootstrap/handoff.md`.
  - **Then:**
    1. `--dry-run` exits `0`, prints the compiled `claude -p --output-format json --model sonnet --effort medium --permission-mode acceptEdits --append-system-prompt-file ...` command, and **leaves `specs/demo/handoff.md` completely unmodified**.
    2. `--record-only` normalizes the `agy` CLI alias to canonical agent name **`gemini`**, maps `reviewer/*` to read-only mode (`agy -p --output-format json --model gemini-4-argon-high --effort high --mode plan`), appends `reviewer/adversarial-diff-review@v1` to `## Prompt Versions`, and upserts `| T1 | gemini | gemini-4-argon-high | conv-999 | - | <date> |` in `## Delegation Sessions`.
    3. On real execution, `ai-delegate` passes `--output-format json` to `claude` and `agy`, extracts `.session_id` (for `claude`) and `.conversation_id // .conversationId` (for `gemini`/`agy`) via unified `jq -r '.session_id // .conversation_id // .conversationId // empty'`, prints `.result // .response // .text` to stdout, and persists `real-claude-42` / `real-agy-84` into `## Delegation Sessions`. When the ID field is missing (`{}`), it records `-` as the `Session ID`, prints `WARN: SESSION_ID_MISSING` on stderr, and exits with the CLI's exit code without inventing a session ID.
    4. Neither command ever emits `--dangerously-skip-permissions` or `--yolo`.
- **`S2.2` (Symmetric Session Resume, Model-Switch Reset & In-Place Row Upsert — Resolves B2, I9, N8):**
  - **Given:** `specs/demo/handoff.md` has recorded sessions `| T1 | claude | sonnet | sess-123 | - | <date> |` and `| T1 | gemini | gemini-4-argon-high | conv-999 | - | <date> |`.
  - **When:**
    1. `ai-delegate claude --prompt-id builder/tdd-slice --spec demo --task T1 --model sonnet --dry-run "Continue"` runs.
    2. `ai-delegate gemini --prompt-id reviewer/adversarial-diff-review --spec demo --task T1 --model gemini-4-argon-high --dry-run "Continue"` runs.
    3. `ai-delegate claude --prompt-id builder/tdd-slice --spec demo --task T1 --model opus --record-only --mock-session-id sess-opus-456 "Escalate model"` runs.
  - **Then:** (1) includes `--resume sess-123`; (2) includes `--conversation conv-999`; (3) omits `--resume` because the requested model (`opus`) differs from the recorded session's model (`sonnet`), and **replaces (upserts) the existing `(T1, claude)` row in place** in `## Delegation Sessions` with `| T1 | claude | opus | sess-opus-456 | - | <date> |` (leaving exactly one `(T1, claude)` row in `## Delegation Sessions`, while appending the new invocation to `## Prompt Versions`).
- **`S2.3` (Sibling Git Worktree Creation, Reuse, Conflict Detection & Standalone Cleanup — Resolves I8, N6, N9, N14):**
  - **Given:** A temporary Git repository at `<tmp>/myrepo` with at least 1 commit at `HEAD`.
  - **When:**
    1. `ai-delegate claude --prompt-id builder/tdd-slice --worktree feat-slice-1 --record-only --mock-session-id sess-wt1 "Work in worktree"` is executed inside `<tmp>/myrepo`.
    2. The same command is executed a second time (worktree reuse).
    3. Standalone cleanup `ai-delegate --cleanup-worktree feat-slice-1` (or `ai-delegate claude --cleanup-worktree feat-slice-1`, exempt from `--prompt-id`) is executed inside `<tmp>/myrepo` both when `wt/feat-slice-1` is merged and (on a second worktree `feat-unmerged`) when `wt/feat-unmerged` has an unmerged commit.
    4. A non-worktree directory `<tmp>/myrepo-worktrees/bad-wt` is created manually (or a worktree has uncommitted changes) and `--worktree bad-wt` / `--cleanup-worktree dirty-wt` runs.
  - **Then:**
    1. On (1), a git worktree rooted at current `HEAD` is created at the sibling path `<tmp>/myrepo-worktrees/feat-slice-1` on branch `wt/feat-slice-1`, and the delegated command executes with working directory `<tmp>/myrepo-worktrees/feat-slice-1`.
    2. On (2), the existing valid worktree on branch `wt/feat-slice-1` is reused cleanly (`exit 0`).
    3. On (3), `--cleanup-worktree` is a standalone mode that does **not** require `--prompt-id`: for a clean worktree whose branch `wt/<name>` is merged, it removes `<tmp>/myrepo-worktrees/<name>` and deletes `wt/<name>` (`exit 0`); if `wt/<name>` has **unmerged** commits, it removes the clean worktree directory, **keeps branch `wt/<name>`**, prints `WARN: BRANCH_UNMERGED_KEPT (wt/<name>)` on stderr, and exits `0`.
    4. On (4), when the target path exists and is not a valid worktree for `wt/<name>`, or `--cleanup-worktree` is called on a worktree with uncommitted changes, `ai-delegate` exits **`8`** (`WORKTREE_CONFLICT` on stderr).
- **`S2.4` (Failure Modes & Exit Codes — Resolves I9, N14):**
  - **Given:** Invalid calls to `ai-delegate` (when `--cleanup-worktree` is not passed).
  - **When:** Called with (a) unknown agent `ai-delegate foo`, (b) missing `--prompt-id` (outside `--cleanup-worktree` mode), (c) `--spec demo` without `--task`, or (d) `--spec missing-slug` where `handoff.md` does not exist.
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
- **`S4.1` (`plugin.json` Closed Key Set, Dual-Runtime Read-Only Verifier & `agentskills/agentskills` Schema Validation — Resolves I10, I11, N4, N5, N15):**
  - **Given:** `plugins/sdlc-studio/` in the repo containing `plugin.json`, `agents/adversarial-verifier.md`, and the 6 skills (`sdlc-intake-and-spec`, `sdlc-model-router`, `sdlc-tdd-builder`, `sdlc-qa-and-browser`, `sdlc-security-and-adversarial-review`, `sdlc-release-and-observability`).
  - **When:** `python3 tests/validate_schemas.py --skills` runs.
  - **Then:**
    1. `plugin.json` is valid JSON with `name: "sdlc-studio"`, valid semver `version`, non-empty `description`, and every top-level key belongs to the explicit closed set `{"name", "version", "description", "displayName", "author", "license", "keywords", "homepage", "repository", "logo", "category", "suggestedPrompts", "skills", "extensions", "disabled", "$schema"}`.
    2. Every `SKILL.md` has YAML frontmatter with `name` matching `^[a-z0-9]+(-[a-z0-9]+)*$` (`<= 64` chars) and identical to its parent directory name, non-empty `description` (`<= 1024` chars), and only specification-allowed frontmatter keys (`name`, `description`, `license`, `compatibility`, `metadata`, `allowed-tools`).
    3. `agents/adversarial-verifier.md` has YAML frontmatter declaring both Claude Code comma-separated string keys (`tools: Read, Grep, Glob`, `disallowedTools: Write, Edit, MultiEdit, Bash`, matching verified `~/.claude/agents/jd-judge-a.md`) and Antigravity list keys (`enabledTools: [read_file, grep_search, find_by_name]`, `disabledTools: [write_file, edit_file, run_command]`).
    4. **Runtime Read-Only Enforcement & Evidence Contract (`N4`):** `agents/adversarial-verifier.md` and `sdlc-security-and-adversarial-review/SKILL.md` explicitly specify that:
       - In **Claude Code**, runtime read-only behavior is enforced by `~/.claude/agents/adversarial-verifier.md` (`disallowedTools: Write, Edit, MultiEdit, Bash`) and `--permission-mode plan` in `ai-delegate claude`.
       - In **Antigravity**, runtime read-only behavior is enforced by invoking `define_subagent` with `EnableWriteTools: false` (or built-in read-only `jd-judge-a`/`jd-judge-b`) or delegating via `ai-delegate gemini` (`--mode plan`).
       - Because shell execution (`Bash` / `run_command`) is disabled in the verifier to prevent state mutation, **the Parent/Builder Agent runs all test suites, linters, and verification probes beforehand** and supplies their exact command outputs alongside `git diff` and `spec.md` (`S#`) to `adversarial-verifier`.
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

### `S5`: Global Rules Finalization, Byte/Line Budgets & `gentle-ai sync` Survival (`T5`)
- **`S5.1` (Scoped Budgets, Deterministic Markers & Survival Across `gentle-ai sync` — Resolves B1, I12, M6, N2, N11):**
  - **Given:** A pre-`T5` backup saved to `/home/fede/.ai-setup-backup/t5-pre-global-rules/`, and updated `GLOBAL_RULES.md`, `rules/GEMINI.md` ($\rightarrow$ `~/.gemini/GEMINI.md`), and `rules/claude-workflow-block.md` (synced between `<!-- ai-workflow:start -->` and `<!-- ai-workflow:end -->` in `~/.claude/CLAUDE.md` via `ai-workflow sync-links --force-backup`).
  - **When:** `python3 tests/verify_budgets.py` runs (and the one-time human-approved `gentle-ai sync --agent claude-code` check runs in `T5`).
  - **Then:**
    1. `GLOBAL_RULES.md` (full file), `~/.gemini/GEMINI.md` (full file), and the `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` block of `~/.claude/CLAUDE.md` each measure `<= 200` lines and `<= 24,000` bytes, while all `<!-- gentle-ai:... -->` blocks in `~/.claude/CLAUDE.md` remain byte-identical.
    2. None of those three checked targets contains `"NO Implementation Code"` or `"Docs Only"`.
    3. All three checked targets contain the 5 required deterministic markers: `## High-Risk Surfaces`, `Tier 1`, `adversarial-verifier`, `gentle-ai review mode`, and `~/.config/ai-workflow/prompts/`.
    4. **Block Diff & One-Time Human-Approved `gentle-ai sync` Survival Proof (`N2b`, `N11`):**
       - **(a) Automated check in `verify_budgets.py` / `run_all.sh`:** Extracts the `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` region of `~/.claude/CLAUDE.md` and asserts zero diff against `rules/claude-workflow-block.md` (`awk '/^<!-- ai-workflow:start -->$/{f=1} f{print} /^<!-- ai-workflow:end -->$/{exit}' ~/.claude/CLAUDE.md | diff -u rules/claude-workflow-block.md -` exits `0`). The automated test suite **never** invokes `gentle-ai sync`, preserving the `Ask First` boundary on every test run.
       - **(b) One-Time Human-Approved Survival Proof in `T5`:** During `T5`, after `sync-links --force-backup` and initial `verify_budgets.py` pass GREEN, the agent requests explicit human approval to execute `gentle-ai sync --agent claude-code` once, immediately re-runs `python3 tests/verify_budgets.py`, and records the observed `exit 0` and zero-diff output in `specs/workflow-v2-bootstrap/handoff.md`.

---

## 6. Risks, Edge Cases & Failure Modes

- **Risk 1 (`gentle-ai sync` overwriting top of `~/.claude/CLAUDE.md`):** Mitigated by storing the canonical header in `rules/claude-workflow-block.md`, syncing it cleanly into `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` via `ai-workflow sync-links`, and verifying survival in `S5.1.4`.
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

- None. All initial audit findings (`B1`–`B4`, `I1`–`I13`, `M1`–`M7`), first delta findings (`N1`–`N9`), and second delta findings (`N10`–`N15`) from Claude Code (`Claude Opus 5.5`) have been resolved and verified against the local machine. Ready for Claude Code final delta check (`S1.5`, `S5.1.4`, `T2`, `T4.7`, `T5`) and human sign-off (`Status: Approved`).
