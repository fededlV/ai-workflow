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
  - [ ] Save backup snapshot of `~/.gemini/GEMINI.md`, `~/.gemini/settings.json`, `~/.claude/CLAUDE.md`, and `~/.gentle-ai/state.json` to `/home/fede/.ai-setup-backup/t0-v2-bootstrap/` and implement `scripts/restore-backup.sh`.
  - [ ] Move `ai-workflow` and `project-bootstrap` into `bin/` inside the Git repo, create symlinks in `~/.local/bin/`, and run `gentle-ai sync --agent claude-code`.
  - [ ] All assertions in `bash tests/test_t0_rdd_env.sh` pass GREEN, and high-risk verification (`gentle-ai review assess` / independent verifier check) completes cleanly.
- **Verification Command:** `bash tests/test_t0_rdd_env.sh && bash -n bin/ai-workflow && bash -n bin/project-bootstrap`
- **Status:** `[ ] pending`

---

### `T1`: `Versioned Prompt Library (prompts/) & ai-workflow prompts CLI`
- **Covers Spec IDs:** `S1.1`, `S1.2`, `S1.3`, `S1.4`
- **Dependencies:** `T0`
- **Route:** `inline`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-workflow)`
- **Target Modules / Files:**
  - `prompts/README.md`
  - `prompts/architect/{spec-challenge.md,adr-draft.md}`
  - `prompts/builder/{tdd-slice.md,hotfix-tier1.md}`
  - `prompts/reviewer/{adversarial-diff-review.md,security-audit.md}`
  - `prompts/qa/browser-e2e.md`
  - `bin/ai-workflow` (add `prompts resolve`, `prompts review`, `prompts check-boundary`, and `sync-links` subcommands; support `AI_WORKFLOW_PROMPTS_DIR`)
  - `tests/test_t1_prompts.sh`
  - `tests/validate_schemas.py`
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t1_prompts.sh` (using isolated `mktemp -d` via `AI_WORKFLOW_PROMPTS_DIR`) and `tests/validate_schemas.py --prompts` written and observed failing.
  - [ ] Create the 7 initial `v1` prompt files (`max_lines: 60`, complete `versions` schema) and `prompts/README.md`.
  - [ ] Implement `ai-workflow prompts resolve <id> [--meta]`, `ai-workflow prompts review`, and `ai-workflow prompts check-boundary <base-ref>` with deterministic exit codes (`3` `PROMPT_NOT_FOUND`, `4` `VERSION_NOT_FOUND`, `6` `BOUNDARY_VIOLATION`).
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
  - `bin/ai-delegate` (symlinked at `/home/fede/.local/bin/ai-delegate`)
  - `tests/test_t2_ai_delegate.sh`
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t2_ai_delegate.sh` (using isolated `mktemp -d` fixtures and `AI_WORKFLOW_SPECS_DIR`) written and observed failing for `S2.1` (read-only `--dry-run`, `--record-only`, role-scoped `--permission-mode` / `--mode`), `S2.2` (`claude --resume <id>`, `agy --conversation <id>`, model-switch reset), `S2.3` (sibling `<repo>-worktrees/<name>` creation), and `S2.4` (exit codes `2` and `5`).
  - [ ] Implement `bin/ai-delegate` (`chmod +x`), create symlink `/home/fede/.local/bin/ai-delegate`, and pass all tests in `bash tests/test_t2_ai_delegate.sh` and `bash -n bin/ai-delegate` GREEN, followed by high-risk independent verification.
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
  - `T4.1`: `plugins/sdlc-studio/plugin.json` + `plugins/sdlc-studio/agents/adversarial-verifier.md` (`tools: [Read, Grep, Glob]`, `disallowedTools: [Write, Edit, MultiEdit, Bash]`) + `tests/test_t4_skills.sh` + `tests/validate_schemas.py` (`--skills`, `--no-duplication`)
  - `T4.2`: `plugins/sdlc-studio/skills/sdlc-intake-and-spec/SKILL.md`
  - `T4.3`: `plugins/sdlc-studio/skills/sdlc-model-router/SKILL.md` + `scripts/ai-delegate.sh` symlink
  - `T4.4`: `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`
  - `T4.5`: `plugins/sdlc-studio/skills/sdlc-qa-and-browser/SKILL.md`
  - `T4.6`: `plugins/sdlc-studio/skills/sdlc-security-and-adversarial-review/SKILL.md`
  - `T4.7`: `plugins/sdlc-studio/skills/sdlc-release-and-observability/SKILL.md` + `ai-workflow sync-links` creating symlinks at `~/.gemini/config/plugins/sdlc-studio`, `~/.claude/skills/<skill>`, and `~/.claude/agents/adversarial-verifier.md`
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
  - [ ] Update `GLOBAL_RULES.md`, `rules/GEMINI.md`, and `rules/claude-workflow-block.md`, run `ai-workflow sync-links`, and verify `python3 tests/verify_budgets.py` and full suite `bash tests/run_all.sh` pass 100% GREEN, followed by high-risk independent verification.
- **Verification Command:** `bash tests/run_all.sh && python3 tests/verify_budgets.py`
- **Status:** `[ ] pending`
