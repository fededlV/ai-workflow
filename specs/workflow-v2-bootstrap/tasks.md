# Implementation Tasks: `AI-Workflow v2.5 Bootstrap & Multi-Agent SDLC Environment`

- **Spec Reference:** `specs/workflow-v2-bootstrap/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Bottom-up order (`T0` $\rightarrow$ `T5`), strict TDD (`Red -> Green -> Refactor`), vertical slices (`<= 400` changed lines per commit) tracked inside `~/.config/ai-workflow`. `T4` is committed as 1 atomic commit per unit (`T4.1`–`T4.7`).

---

## Task Breakdown

### `T0`: `Repo Binaries Migration, Backup/Restore Script & Gentle-AI 4.5.0 Asset Sync`
- **Covers Spec IDs:** `S0.1`, `S0.2`
- **Dependencies:** Manual prerequisite by human: `gentle-ai review mode enable` active (Verified)
- **Route:** `inline`
- **Risk Tier:** `high (High-Risk Surface: ~/.gentle-ai/state.json, ~/.local/bin/ai-workflow, ~/.local/bin/project-bootstrap)`
- **Target Modules / Files (in `~/.config/ai-workflow` + symlinks):**
  - `bin/ai-workflow` (moved from `~/.local/bin/ai-workflow` and symlinked back)
  - `bin/project-bootstrap` (moved from `~/.local/bin/project-bootstrap` and symlinked back)
  - `scripts/restore-backup.sh`
  - `tests/test_t0_rdd_env.sh`
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t0_rdd_env.sh` written. Pre-existing GREEN checks (`rdd_mode == "on"`, `GEMINI.md <= 24000` bytes, clean non-interactive `claude` + `agy` PATH check) are documented; RED is observed on: (a) `test -L ~/.local/bin/ai-workflow`, (b) `scripts/restore-backup.sh --verify`, and (c) `gentle-ai review status --agent claude-code` returning `managed_assets_outdated` instead of `start`.
  - [ ] Save backup snapshot of `~/.gemini/GEMINI.md`, `~/.gemini/settings.json`, `~/.claude/CLAUDE.md`, and `~/.gentle-ai/state.json` to `/home/fede/.ai-setup-backup/t0-v2-bootstrap/`, implement `scripts/restore-backup.sh`, and verify `bash scripts/restore-backup.sh --verify /home/fede/.ai-setup-backup/t0-v2-bootstrap/` exits `0`.
  - [ ] Move `ai-workflow` and `project-bootstrap` into `bin/` inside the Git repo and create symlinks in `~/.local/bin/`.
  - [ ] **Explicit Human-Approval Checkpoint (`AGENTS.md -> Ask First`, `N2a`):** Present verified backup confirmation to the human and obtain explicit confirmation before running `gentle-ai sync --agent claude-code` (or let the human run it directly).
  - [ ] All assertions in `bash tests/test_t0_rdd_env.sh` pass GREEN, and high-risk verification (`gentle-ai review assess` / independent verifier check) completes cleanly.
- **Verification Command:** `bash tests/test_t0_rdd_env.sh && bash -n bin/ai-workflow && bash -n bin/project-bootstrap`
- **Status:** `[ ] pending`

---

### `T1`: `Versioned Prompt Library (prompts/), ai-workflow prompts CLI & ai-workflow sync-links`
- **Covers Spec IDs:** `S1.1`, `S1.2`, `S1.3`, `S1.4`, `S1.5`
- **Dependencies:** `T0`
- **Route:** `inline`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-workflow, sync-links symlink/marker management)`
- **Target Modules / Files:**
  - `prompts/README.md`
  - `prompts/architect/{spec-challenge.md,adr-draft.md}`
  - `prompts/builder/{tdd-slice.md,hotfix-tier1.md}`
  - `prompts/reviewer/{adversarial-diff-review.md,security-audit.md}`
  - `prompts/qa/browser-e2e.md`
  - `bin/ai-workflow` (add `prompts resolve`, `prompts review [<id> --approve <vN>|--reject <vN>]`, `prompts check-boundary`, and `sync-links [--dry-run] [--force-backup] [--backup-dir <dir>]` subcommands; support `AI_WORKFLOW_PROMPTS_DIR`, `AI_WORKFLOW_ROOT`, and isolated `HOME`)
  - `tests/test_t1_prompts.sh`
  - `tests/validate_schemas.py`
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t1_prompts.sh` (using isolated `mktemp -d` via `AI_WORKFLOW_PROMPTS_DIR` and isolated `HOME="$(mktemp -d)"` + `AI_WORKFLOW_ROOT="$tmp_repo"` across all 6 `S1.5` scenarios) and `tests/validate_schemas.py --prompts` written and observed failing.
  - [ ] Create the 7 initial `v1` prompt files (`max_lines: 60`, complete `versions` schema) and `prompts/README.md` (including the `<= 15`-line diff tie-breaker rule and 2-strike rollback definition for Prompt Retro).
  - [ ] Implement `ai-workflow prompts resolve <id> [--meta]`, `ai-workflow prompts review [<id> --approve <vN>|--reject <vN>]` (preserving explicit human `pinned` override with `WARN: PINNED_OVERRIDE_ACTIVE`), and `ai-workflow prompts check-boundary <base-ref>` with deterministic exit codes (`3` `PROMPT_NOT_FOUND`, `4` `VERSION_NOT_FOUND`, `6` `BOUNDARY_VIOLATION`, `9` `VERSION_STATE_INVALID`).
  - [ ] Implement `ai-workflow sync-links [--dry-run] [--force-backup] [--backup-dir <dir>]` enforcing all 6 `S1.5` scenarios: (1) missing repo sources are skipped (`SKIP: <target> (source missing)`) and never conflict or modify targets (so `T2` and `T4.7` succeed before `T5`); (2) `--dry-run` writes nothing; (3) all-or-nothing preflight on `exit 7` (`SYNC_CONFLICT`) writes zero links when any present source conflicts without `--force-backup`; (4) `--force-backup` backs up and replaces conflicts, injecting `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` while keeping all `<!-- gentle-ai:* -->` blocks byte-identical (`sha256sum` match); (5) second run is a strict no-op (`exit 0`); (6) subsequent edits to `rules/claude-workflow-block.md` apply via `UPDATE_BLOCK` (`exit 0` without `--force-backup`) while keeping `<!-- gentle-ai:* -->` `sha256sum`-identical.
  - [ ] All tests in `bash tests/test_t1_prompts.sh` and `python3 tests/validate_schemas.py --prompts` pass GREEN, followed by high-risk independent verification.
- **Verification Command:** `bash tests/test_t1_prompts.sh && python3 tests/validate_schemas.py --prompts && bash -n bin/ai-workflow`
- **Status:** `[ ] pending`

---

### `T2`: `Symmetric Delegation Bridge (bin/ai-delegate -> ~/.local/bin/ai-delegate)`
- **Covers Spec IDs:** `S2.1`, `S2.2`, `S2.3`, `S2.4`
- **Dependencies:** `T1`
- **Route:** `inline`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-delegate)`
- **Target Modules / Files:**
  - `bin/ai-delegate` (symlinked at `/home/fede/.local/bin/ai-delegate` via `ai-workflow sync-links`, which skips not-yet-created `plugins/` and `rules/` sources cleanly per `S1.5.1`)
  - `tests/test_t2_ai_delegate.sh`
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t2_ai_delegate.sh` (using isolated `mktemp -d` fixtures, `AI_WORKFLOW_SPECS_DIR`, `AI_DELEGATE_CLAUDE_BIN`, and `AI_DELEGATE_AGY_BIN`) written and observed failing for `S2.1` (real execution JSON session-ID extraction via `jq`, missing-ID fallback `-` + `WARN: SESSION_ID_MISSING`, read-only `--dry-run`, `--record-only`, canonical `claude`/`gemini` normalization of `agy`, role-scoped `--permission-mode` / `--mode`), `S2.2` (`claude --resume <id>`, `agy --conversation <id>`, model-switch reset and in-place row upsert in `## Delegation Sessions`), `S2.3` (sibling `<repo>-worktrees/<name>` creation at `HEAD`, valid worktree reuse, standalone `--cleanup-worktree <name>` exempt from `--prompt-id` keeping unmerged branches with `WARN: BRANCH_UNMERGED_KEPT`, exit `8` `WORKTREE_CONFLICT`), and `S2.4` (exit codes `2` and `5`).
  - [ ] Implement `bin/ai-delegate` (`chmod +x`), run `ai-workflow sync-links` to link `/home/fede/.local/bin/ai-delegate`, and pass all tests in `bash tests/test_t2_ai_delegate.sh` and `bash -n bin/ai-delegate` GREEN.
  - [ ] **One-Time Human-Approved Live CLI JSON Smoke Check (`N12`):** Run one real `claude -p --output-format json "Reply OK"` and one real `agy -p --output-format json "Reply OK"` after human confirmation, record the observed top-level JSON keys (`jq 'keys'`) in `specs/workflow-v2-bootstrap/handoff.md`, and complete high-risk independent verification.
- **Verification Command:** `bash tests/test_t2_ai_delegate.sh && bash -n bin/ai-delegate`
- **Status:** `[ ] pending`

---

### `T3`: `Project Bootstrap Templates v2.5 (templates/)`
- **Covers Spec IDs:** `S3.1`
- **Dependencies:** `T0`
- **Route:** `inline`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `templates/AGENTS.md`
  - `templates/CLAUDE.md`
  - `templates/GEMINI.md`
  - `templates/GLOSSARY.md`
  - `templates/specs/_template/{spec.md,tasks.md,handoff.md}`
  - `tests/test_t3_templates.sh`
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t3_templates.sh` written and observed failing on `## High-Risk Surfaces` in `AGENTS.md`, `## Delegation Sessions` and `## Prompt Versions` in `handoff.md`, `GLOSSARY.md` v2.5 terms, and removal of `"Docs Only"` / `"NO Implementation Code"` in both `GEMINI.md` and `CLAUDE.md`.
  - [ ] Update template files and verify `ai-workflow init` + `ai-workflow new-spec` in an isolated `mktemp -d` directory pass all assertions GREEN.
- **Verification Command:** `bash tests/test_t3_templates.sh`
- **Status:** `[ ] pending`

---

### `T4`: `Custom Plugin sdlc-studio (agentskills/agentskills), Read-Only Verifier & Symlinks (7 Atomic Commits)`
- **Covers Spec IDs:** `S4.1`, `S4.2`, `S4.3`
- **Dependencies:** `T1`, `T2`, `T3`
- **Route:** `inline` (delivered as 7 atomic commits `T4.1`–`T4.7` inside `~/.config/ai-workflow`, each `<= 400` changed lines)
- **Risk Tier:** `high (High-Risk Surface: plugins/sdlc-studio/plugin.json, subagent boundaries, cross-agent skills)`
- **Target Modules / Files:**
  - `T4.1`: `plugins/sdlc-studio/plugin.json` (validated against the closed 16-key set in `S4.1.1`) + `plugins/sdlc-studio/agents/adversarial-verifier.md` (declaring Claude Code comma-separated string keys `tools: Read, Grep, Glob` and `disallowedTools: Write, Edit, MultiEdit, Bash`, Antigravity list keys `enabledTools`/`disabledTools`, and the parent-executed verification evidence contract per `S4.1.3`–`S4.1.4`) + `tests/test_t4_skills.sh` + `tests/validate_schemas.py` (`--skills`, `--no-duplication`)
  - `T4.2`: `plugins/sdlc-studio/skills/sdlc-intake-and-spec/SKILL.md`
  - `T4.3`: `plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md` + `scripts/ai-delegate.sh` symlink
  - `T4.4`: `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`
  - `T4.5`: `plugins/sdlc-studio/skills/sdlc-qa-and-browser/SKILL.md`
  - `T4.6`: `plugins/sdlc-studio/skills/sdlc-security-and-adversarial-review/SKILL.md` (documenting dual-runtime read-only verifier invocation: `EnableWriteTools: false` / `jd-judge-*` / `ai-delegate gemini --mode plan` on Antigravity and `adversarial-verifier` / `ai-delegate claude --permission-mode plan` on Claude Code, with parent-executed verification commands)
  - `T4.7`: `plugins/sdlc-studio/skills/sdlc-release-and-observability/SKILL.md` + `ai-workflow sync-links` creating symlinks at `~/.gemini/config/plugins/sdlc-studio`, `~/.claude/skills/<skill>`, and `~/.claude/agents/adversarial-verifier.md` (while cleanly skipping not-yet-created `rules/` sources per `S1.5.1` without needing `--force-backup`)
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t4_skills.sh` and `python3 tests/validate_schemas.py --skills --no-duplication` written and observed failing prior to implementation.
  - [ ] Each sub-unit `T4.1`–`T4.7` is committed separately in `~/.config/ai-workflow` (`<= 400` lines per commit).
  - [ ] All 6 skills and `plugin.json` + `adversarial-verifier.md` validate against schemas, resolve via symlinks in `~/.gemini/config/plugins/sdlc-studio` and `~/.claude/`, have zero prose duplication (`>= 50` chars) against `GLOBAL_RULES.md`, and pass high-risk independent verification.
- **Verification Command:** `bash tests/test_t4_skills.sh && python3 tests/validate_schemas.py --skills --no-duplication`
- **Status:** `[ ] pending`

---

### `T5`: `Global Rules Finalization (GLOBAL_RULES.md, rules/GEMINI.md, rules/claude-workflow-block.md)`
- **Covers Spec IDs:** `S5.1`
- **Dependencies:** `T0`, `T1`, `T2`, `T3`, `T4`
- **Route:** `inline`
- **Risk Tier:** `high (High-Risk Surface: GLOBAL_RULES.md, ~/.gemini/GEMINI.md, ~/.claude/CLAUDE.md)`
- **Target Modules / Files:**
  - `GLOBAL_RULES.md`
  - `rules/GEMINI.md` (symlinked at `/home/fede/.gemini/GEMINI.md`)
  - `rules/claude-workflow-block.md` (synced into `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` in `/home/fede/.claude/CLAUDE.md`)
  - `tests/verify_budgets.py`
  - `tests/run_all.sh`
- **Acceptance Criteria:**
  - [ ] Save pre-`T5` backup snapshot of `GLOBAL_RULES.md`, `~/.gemini/GEMINI.md`, and `~/.claude/CLAUDE.md` to `/home/fede/.ai-setup-backup/t5-pre-global-rules/`.
  - [ ] RED test `python3 tests/verify_budgets.py` written and observed failing on current v1 files (missing `<!-- ai-workflow:start -->` markers, presence of `"NO Implementation Code"`, missing v2.5 marker strings).
  - [ ] Update `GLOBAL_RULES.md`, `rules/GEMINI.md`, and `rules/claude-workflow-block.md`, run `ai-workflow sync-links --force-backup --backup-dir /home/fede/.ai-setup-backup/t5-pre-global-rules/`, and verify automated `python3 tests/verify_budgets.py` (which includes extracting the `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` block of `~/.claude/CLAUDE.md` and asserting zero diff against `rules/claude-workflow-block.md`, without ever invoking `gentle-ai sync`) passes GREEN.
  - [ ] **One-Time Human-Approved `gentle-ai sync` Survival Proof (`S5.1.4b`, `N11`):** Request explicit human approval to run `gentle-ai sync --agent claude-code` once, immediately re-run `python3 tests/verify_budgets.py` and `bash tests/run_all.sh` (100% GREEN), record the observed survival proof in `specs/workflow-v2-bootstrap/handoff.md`, and complete high-risk independent verification.
- **Verification Command:** `bash tests/run_all.sh && python3 tests/verify_budgets.py`
- **Status:** `[ ] pending`
