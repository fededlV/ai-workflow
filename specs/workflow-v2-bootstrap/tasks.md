# Implementation Tasks: `AI-Workflow v2.5 Bootstrap & Multi-Agent SDLC Environment`

- **Spec Reference:** `specs/workflow-v2-bootstrap/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Bottom-up order (`T0` $\rightarrow$ `T5`), strict TDD (`Red -> Green -> Refactor`), vertical slices (`<= 400` changed lines per commit). `T4` is committed as 1 atomic commit per skill (`T4.1`–`T4.7`).

---

## Task Breakdown

### `T0`: `Gentle-AI RDD Verification & Surgical gemini-cli Registration (with Immediate Backup/Restore)`
- **Covers Spec IDs:** `S0.1`, `S0.2`
- **Dependencies:** Manual prerequisite by human: run `gentle-ai review mode enable`
- **Route:** `inline`
- **Risk Tier:** `high (High-Risk Surface: ~/.gentle-ai/state.json, ~/.local/bin/gemini, ~/.gemini/GEMINI.md)`
- **Target Modules / Files:**
  - `/home/fede/.local/bin/gemini` (PATH wrapper to NVM node v20.19.6 `gemini`)
  - `/home/fede/.gentle-ai/state.json` (via `gentle-ai install --agents gemini-cli`)
  - `/home/fede/.config/ai-workflow/tests/test_t0_rdd_gemini.sh`
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t0_rdd_gemini.sh` written asserting: `gentle-ai review mode status` is `on`, `/home/fede/.local/bin/gemini --version` succeeds, `gemini-cli` (and not `antigravity`) is in `~/.gentle-ai/state.json`, and `~/.gemini/GEMINI.md` is intact (`<= 24000` bytes).
  - [ ] Backup `~/.gemini/GEMINI.md`, `~/.gemini/settings.json`, and `~/.claude/CLAUDE.md` to `/home/fede/.ai-setup-backup/t0-pre-gemini-cli/`.
  - [ ] Create `/home/fede/.local/bin/gemini` wrapper, run `printf "n\n" | gentle-ai install --agents gemini-cli`, and **immediately within `T0`** restore `~/.gemini/GEMINI.md` from backup and clean any duplicate skill directories created in `~/.gemini/` or `~/.agents/`.
  - [ ] Run a test RDD review cycle in an isolated `mktemp -d` repo verifying `gemini-cli` admission and receipt generation.
- **Verification Command:** `bash tests/test_t0_rdd_gemini.sh`
- **Status:** `[ ] pending`

---

### `T1`: `Versioned Prompt Library (~/.config/ai-workflow/prompts/) & ai-workflow prompts CLI`
- **Covers Spec IDs:** `S1.1`, `S1.2`
- **Dependencies:** `T0`
- **Route:** `inline`
- **Risk Tier:** `high (High-Risk Surface: ~/.local/bin/ai-workflow)`
- **Target Modules / Files:**
  - `/home/fede/.config/ai-workflow/prompts/README.md`
  - `/home/fede/.config/ai-workflow/prompts/architect/{spec-challenge.md,adr-draft.md}`
  - `/home/fede/.config/ai-workflow/prompts/builder/{tdd-slice.md,hotfix-tier1.md}`
  - `/home/fede/.config/ai-workflow/prompts/reviewer/{adversarial-diff-review.md,security-audit.md}`
  - `/home/fede/.config/ai-workflow/prompts/qa/browser-e2e.md`
  - `/home/fede/.local/bin/ai-workflow` (add `prompts resolve` and `prompts review` subcommands)
  - `/home/fede/.config/ai-workflow/tests/test_t1_prompts.sh`
  - `/home/fede/.config/ai-workflow/tests/validate_schemas.py`
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t1_prompts.sh` and `tests/validate_schemas.py --prompts` written and observed failing.
  - [ ] Create the 7 initial `v1` prompt files (`max_lines: 60`) and `prompts/README.md`.
  - [ ] Implement `ai-workflow prompts resolve <id> [--meta]` (respecting `pinned ?? current`) and `ai-workflow prompts review`.
  - [ ] All tests in `tests/test_t1_prompts.sh` and `python3 tests/validate_schemas.py --prompts` pass GREEN.
- **Verification Command:** `bash tests/test_t1_prompts.sh && python3 tests/validate_schemas.py --prompts`
- **Status:** `[ ] pending`

---

### `T2`: `Symmetric Delegation Bridge (~/.local/bin/ai-delegate)`
- **Covers Spec IDs:** `S2.1`, `S2.2`
- **Dependencies:** `T1`
- **Route:** `inline`
- **Risk Tier:** `high (High-Risk Surface: ~/.local/bin/ai-delegate)`
- **Target Modules / Files:**
  - `/home/fede/.local/bin/ai-delegate`
  - `/home/fede/.config/ai-workflow/tests/test_t2_ai_delegate.sh`
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t2_ai_delegate.sh` written testing `ai-delegate claude` and `ai-delegate gemini` prompt resolution, `## Prompt Versions` logging in `handoff.md`, `## Delegation Sessions` persistence, `--resume <session_id>` reuse on subsequent calls, and `--worktree` flag handling.
  - [ ] Implement `/home/fede/.local/bin/ai-delegate` (`chmod +x`) passing all tests in `tests/test_t2_ai_delegate.sh` and `bash -n ~/.local/bin/ai-delegate`.
- **Verification Command:** `bash tests/test_t2_ai_delegate.sh && bash -n ~/.local/bin/ai-delegate`
- **Status:** `[ ] pending`

---

### `T3`: `Project Bootstrap Templates v2.5 (~/.config/ai-workflow/templates/)`
- **Covers Spec IDs:** `S3.1`
- **Dependencies:** `T2`
- **Route:** `inline`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `/home/fede/.config/ai-workflow/templates/AGENTS.md`
  - `/home/fede/.config/ai-workflow/templates/CLAUDE.md`
  - `/home/fede/.config/ai-workflow/templates/GEMINI.md`
  - `/home/fede/.config/ai-workflow/templates/specs/_template/{spec.md,tasks.md,handoff.md}`
  - `/home/fede/.config/ai-workflow/tests/test_t3_templates.sh`
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t3_templates.sh` written asserting presence of `## High-Risk Surfaces` in `AGENTS.md`, `## Delegation Sessions` and `## Prompt Versions` in `handoff.md`, and removal of `"Docs Only"` / `"NO Implementation Code"` in `GEMINI.md`.
  - [ ] Update template files and verify `ai-workflow init` + `ai-workflow new-spec` in an isolated `mktemp -d` directory pass all assertions.
- **Verification Command:** `bash tests/test_t3_templates.sh`
- **Status:** `[ ] pending`

---

### `T4`: `Custom Plugin sdlc-studio (agentskills/agentskills), Read-Only Verifier & Claude Symlinks (1 Commit per Skill)`
- **Covers Spec IDs:** `S4.1`, `S4.2`, `S4.3`
- **Dependencies:** `T1`, `T2`, `T3`
- **Route:** `inline` (delivered as 7 atomic commits `T4.1`–`T4.7`, each `<= 400` changed lines)
- **Risk Tier:** `high (High-Risk Surface: plugin.json, subagent boundaries, cross-agent skills)`
- **Target Modules / Files:**
  - `T4.1`: `~/.gemini/config/plugins/sdlc-studio/plugin.json` + `agents/adversarial-verifier.md` + `tests/test_t4_skills.sh`
  - `T4.2`: `skills/sdlc-intake-and-spec/SKILL.md` (+ symlink `~/.claude/skills/sdlc-intake-and-spec`)
  - `T4.3`: `skills/sdlc-model-router/SKILL.md` + `scripts/ai-delegate.sh` symlink (+ symlink `~/.claude/skills/sdlc-model-router`)
  - `T4.4`: `skills/sdlc-tdd-builder/SKILL.md` (+ symlink `~/.claude/skills/sdlc-tdd-builder`)
  - `T4.5`: `skills/sdlc-qa-and-browser/SKILL.md` (+ symlink `~/.claude/skills/sdlc-qa-and-browser`)
  - `T4.6`: `skills/sdlc-security-and-adversarial-review/SKILL.md` (+ symlink `~/.claude/skills/sdlc-security-and-adversarial-review`)
  - `T4.7`: `skills/sdlc-release-and-observability/SKILL.md` (+ symlink `~/.claude/skills/sdlc-release-and-observability`)
- **Acceptance Criteria:**
  - [ ] RED test `tests/test_t4_skills.sh` and `python3 tests/validate_schemas.py --skills --no-duplication` written and failing prior to implementation.
  - [ ] Each sub-unit `T4.1`–`T4.7` is committed separately (`<= 400` lines per commit).
  - [ ] All 6 skills validate against the `agentskills/agentskills` schema, resolve via symlinks in `~/.claude/skills/`, appear in Antigravity's plugin inventory, and have zero prose duplication (`>= 50` chars) against `GLOBAL_RULES.md`.
- **Verification Command:** `bash tests/test_t4_skills.sh && python3 tests/validate_schemas.py --skills --no-duplication`
- **Status:** `[ ] pending`

---

### `T5`: `Global Rules Finalization (GLOBAL_RULES.md, ~/.gemini/GEMINI.md, ~/.claude/CLAUDE.md)`
- **Covers Spec IDs:** `S5.1`
- **Dependencies:** `T0`, `T1`, `T2`, `T3`, `T4`
- **Route:** `inline`
- **Risk Tier:** `high (High-Risk Surface: GLOBAL_RULES.md, ~/.gemini/GEMINI.md, ~/.claude/CLAUDE.md)`
- **Target Modules / Files:**
  - `/home/fede/.config/ai-workflow/GLOBAL_RULES.md`
  - `/home/fede/.gemini/GEMINI.md`
  - `/home/fede/.claude/CLAUDE.md`
  - `/home/fede/.config/ai-workflow/tests/verify_budgets.py`
  - `/home/fede/.config/ai-workflow/tests/run_all.sh`
- **Acceptance Criteria:**
  - [ ] RED test `python3 tests/verify_budgets.py` written asserting v2.5 invariants, absence of legacy `"NO Implementation Code"` / `"Docs Only"`, and size budgets (`<= 200` lines and `<= 24,000` bytes per file).
  - [ ] Update `GLOBAL_RULES.md`, `~/.gemini/GEMINI.md`, and `~/.claude/CLAUDE.md` to v2.5.
  - [ ] Full suite `bash tests/run_all.sh` (running `T0`–`T5` checks, schema checks, anti-duplication, and byte/line budgets) passes 100% GREEN.
- **Verification Command:** `bash tests/run_all.sh && python3 tests/verify_budgets.py`
- **Status:** `[ ] pending`
