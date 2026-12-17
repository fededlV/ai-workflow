# Implementation Tasks: `022-symmetric-orchestrator-and-gates`

- **Spec Reference:** `specs/022-symmetric-orchestrator-and-gates/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Bottom-up TDD (`Red -> Green -> Refactor`), reviewable vertical slices (`<= 400` authored changed lines per commit). Commit the approved spec and ADR 0008 onto branch `feat/022-symmetric-orchestrator-and-gates` across two commits (`<= 400` lines each), then build in sibling worktree `../ai-workflow-worktrees/spec-022` (or with `AI_WORKFLOW_REVIEW_GATE=off`) so live `$HOME` symlinks stay untouched (`Risk 4`).
- **Verify Phase Exit Criterion (outside `tasks.md`):** After `T1`–`T7` are `[x] done` and committed (making `tasks.md` final), set `Current Phase: Verify`, capture `T7` verification evidence to `mktemp`, and run `./bin/ai-workflow review audit 022-symmetric-orchestrator-and-gates --reviewer gemini --evidence <file>` from the worktree root until `REVIEW_VERDICT: PASS`. Set `Current Phase: Complete` only after `PASS`.

---

## Task Breakdown

### `T1`: Harden `bin/ai-delegate` for Claude `plan`-mode Allowlist Symmetry (`S22.1b`)
- **Covers Spec IDs:** `S22.1b`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-delegate)`
- **Target Modules / Files:**
  - `bin/ai-delegate`
  - `tests/test_t2_ai_delegate.sh`
- **Acceptance Criteria:**
  - [ ] RED tests added in `tests/test_t2_ai_delegate.sh` for Claude `plan` mode `--tools Read,Grep,Glob --strict-mcp-config --`, and fail-closed exit `7` (empty stdout, even when CLI exits `1`) on `INVALID_JSON`, `CLAUDE_ERROR` (`.is_error == true`), `READ_DENIED` (`.permission_denials` contains `Read`), and `EMPTY_RESPONSE`, while keeping `edit`-mode and `S21.2c` unchanged.
  - [ ] Minimal implementation in `bin/ai-delegate` passes all tests GREEN.
  - [ ] Verification command exits `0`.
- **Verification Command:** `bash -n bin/ai-delegate && bash tests/test_t2_ai_delegate.sh`
- **Status:** `[ ] pending`

### `T2`: Bidirectional Cross-Vendor `review_runner.py` & `allow_abbrev=False` (`S22.1a`, `S22.1c`)
- **Covers Spec IDs:** `S22.1a`, `S22.1c`
- **Dependencies:** `T1`
- **Route:** `worker` *(protected path per `A5`: human-applied patch or reviewed handoff)*
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_runner.py, bin/ai-workflow)`
- **Target Modules / Files:**
  - `bin/lib/review_runner.py`
  - `bin/ai-workflow`
  - `tests/test_review_runner.sh`
- **Acceptance Criteria:**
  - [ ] RED tests added in `tests/test_review_runner.sh` covering short-circuit precedence (`--reviewer` > `AI_WORKFLOW_REVIEWER` > `Author Agent` in `handoff.md` > `AI_WORKFLOW_HOST_AGENT` > `gemini`, verifying an invalid lower-priority env var does not fail when `--reviewer` is valid, and angle-bracket placeholder `Author Agent` falls through), invalid selected value exit `2`, `allow_abbrev=False` (`--force` exits `2`), omitting `--allow-read` for Claude, `Receipt.reviewer` field (and reading Spec 021 receipts without it), and reviewer attribution in `sync_review()`.
  - [ ] Minimal implementation in `bin/lib/review_runner.py` and help text in `bin/ai-workflow` passes GREEN.
  - [ ] Verification command exits `0`.
- **Verification Command:** `bash -n bin/ai-workflow && bash tests/test_review_runner.sh`
- **Status:** `[ ] pending`

### `T3a`: Dual-Agent I/O & Author-Anchored Cross-Vendor Checks in `review_gate.py` (`S22.1c`, `S22.2a`, `S22.2b`)
- **Covers Spec IDs:** `S22.1c`, `S22.2a`, `S22.2b`
- **Dependencies:** `T2`
- **Route:** `worker` *(protected path per `A5`: human-applied patch or reviewed handoff)*
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_gate.py)`
- **Target Modules / Files:**
  - `bin/lib/review_gate.py`
  - `tests/test_review_gate.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_review_gate.sh` for: invalid `--agent` fail-open exit `0` (`M3`); `--agent antigravity` (`{"decision":"continue",...}` vs `{"decision":""}` including fail-open/exemptions, `terminationReason != NO_TOOL_CALL`, `fullyIdle: false`, `workspacePaths`, `conversationId`, explicit `--reviewer <expected>` in block reasons, `S21.9` disabled on Antigravity); `Author Agent`-anchored `expected_reviewer` rejecting same-vendor receipts in `Challenge`/`Verify`, warning + skipping on invalid `Author Agent`, and warning when `Author Agent` differs from `session-owner.json`; `Complete` accepting `PASS` from either reviewer on BOTH hosts (Claude-audited `Complete` stays silent under `--agent claude`, Gemini-audited `Complete` stays silent under `--agent antigravity`); and reviewer-aware strings in Verify, Complete, and `save_closure()`.
  - [ ] Minimal implementation in `bin/lib/review_gate.py` passes GREEN (`<= 400` lines).
  - [ ] Verification command exits `0`.
- **Verification Command:** `bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T3b`: Deterministic `tasks.md` Parser, Gate-State Persistence, & Session-Owned `Build` Gate (`S22.3`, `S22.3a`, `S22.3b`)
- **Covers Spec IDs:** `S22.3`, `S22.3a`, `S22.3b`
- **Dependencies:** `T3a`
- **Route:** `worker` *(protected path per `A5`: human-applied patch or reviewed handoff)*
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_gate.py)`
- **Target Modules / Files:**
  - `bin/lib/review_gate.py`
  - `tests/test_review_gate.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_review_gate.sh` for: `tasks.md` parser (`### \`T1\`:`, `### T1 - Title`, `### \`T2\` — Title`, `### T3. Title`, ignoring prose `### Notes`, stripping leading `[ ]` before status word like `[ ] blocked`, warning & suppressing `build-to-verify` on malformed task-like or `### Task 2:` headings or missing `- **Status:**`, `Route: human-only` exclusion, `blocked` stop with warning, fallback checklist, empty fail-open); per-session `gate-state/<sha256>.json` persistence + 30-day pruning; `session-owner.json` scoping (unrelated session silent, second host silent, owner session blocks with pause-friendly wording, `last_build_fp` preserved across user turns so a pause turn stops immediately, `build-to-verify` when only `human-only` tasks remain, legacy specs without `Review Gate: auto` untouched).
  - [ ] Minimal implementation in `bin/lib/review_gate.py` passes GREEN (`<= 400` lines).
  - [ ] Verification command exits `0`.
- **Verification Command:** `bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T3c`: Progress-Aware Continuation Loops (`Challenge`/`Verify`) & Ownership Enforcement (`S22.3b`, `S22.3c`)
- **Covers Spec IDs:** `S22.3b`, `S22.3c`
- **Dependencies:** `T3b`
- **Route:** `worker` *(protected path per `A5`: human-applied patch or reviewed handoff)*
- **Risk Tier:** `high (High-Risk Surface: bin/lib/review_gate.py)`
- **Target Modules / Files:**
  - `bin/lib/review_gate.py`
  - `tests/test_review_gate.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_review_gate.sh` for: first non-build block recording `(slug, gate_key, fp)` (`count = 1`); unwritable gate-state fail-open on new turn + allow-stop on continuation; `Challenge` `NOT_READY` -> fix -> re-run in same turn; `Verify` `FAIL` -> fix -> re-run in same turn; `challenge-fix` / `audit-fix` scoped to owning `session-owner.json` with pause-friendly wording (unrelated session silent); identical-fingerprint immediate loop break; `MAX_CONTINUATIONS_PER_TURN = 8` cap; missing `session_id` fail-safe on continuation; closure saves running on continuations; `S21.9` memory reminder respecting cap on continuations; 50-spec `< 1s` timing.
  - [ ] Minimal implementation in `bin/lib/review_gate.py` passes GREEN (`<= 400` lines).
  - [ ] Verification command exits `0`.
- **Verification Command:** `bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T4`: Antigravity `Stop` Hook Sync, Session-Owner Claim, & Scoped Guardrails (`S22.2c`, `S22.3b`, `S22.5a`)
- **Covers Spec IDs:** `S22.2c`, `S22.3b`, `S22.5a`
- **Dependencies:** `T3c`
- **Route:** `worker` *(protected path per `A5`: human-applied patch or reviewed handoff)*
- **Risk Tier:** `high (High-Risk Surface: hooks/sync_hooks.py, hooks/pre-tool-guard.py)`
- **Target Modules / Files:**
  - `hooks/sync_hooks.py`
  - `hooks/pre-tool-guard.py`
  - `tests/test_hooks.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_hooks.sh` verifying: (1) `sync_hooks.py` installs flat `Stop` inside `ai-workflow-guard` in `~/.gemini/config/hooks.json`, preserves Orca hooks byte-identically, is idempotent, respects `--dry-run`, and emits `{"decision":""}` with exit `0` when `review_gate.py` is missing; (2) `pre-tool-guard.py` returns `ask` using basename matching for `ai-workflow sync-links --with-hooks` (without `--dry-run`), `bash install.sh --with-hooks` / `./install.sh --with-hooks` (without `--dry-run`), `cd hooks && python3 sync_hooks.py` / `hooks/sync_hooks.py` (with `dry_run != 1`), and `ai-workflow review ... --force*` / `review_runner.py ... --force*`, while keeping plain `review challenge|audit|status`, `sync-links --dry-run`, and `install.sh --dry-run` `allow`; (3) allowed file edit on `specs/<slug>/{spec,handoff,tasks}.md` with `session_id`/`conversationId` atomically writes `session-owner.json` (fail-open) and **skips** claiming when `AI_WORKFLOW_DELEGATED=1`.
  - [ ] Minimal implementation passes all tests GREEN.
  - [ ] Verification command exits `0`.
- **Verification Command:** `bash tests/test_hooks.sh`
- **Status:** `[ ] pending`

### `T5`: Add `sdlc-orchestrator` Skill & Align Global/Skill Contracts (`S22.4`)
- **Covers Spec IDs:** `S22.4a`, `S22.4b`
- **Dependencies:** `T2`, `T3c`
- **Route:** `parallel-worktree`
- **Risk Tier:** `high (High-Risk Surface: GLOBAL_RULES.md, rules/GEMINI.md, rules/claude-workflow-block.md, plugins/sdlc-studio/plugin.json)`
- **Target Modules / Files:**
  - `plugins/sdlc-studio/skills/sdlc-orchestrator/SKILL.md`
  - `plugins/sdlc-studio/plugin.json`
  - `plugins/sdlc-studio/skills/sdlc-intake-and-spec/SKILL.md`
  - `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`
  - `GLOBAL_RULES.md`
  - `rules/GEMINI.md`
  - `rules/claude-workflow-block.md`
  - `tests/validate_schemas.py`
  - `tests/test_t4_skills.sh`
- **Acceptance Criteria:**
  - [ ] RED schema check added in `tests/validate_schemas.py` (`REQUIRED_SKILLS` + `SKILL_MAX_LINES["sdlc-orchestrator"] = 55`) and `tests/test_t4_skills.sh` (`sdlc-orchestrator` symlink check + `>55` line negative test).
  - [ ] `sdlc-orchestrator/SKILL.md`, `plugin.json`, companion skills, and compact global rule updates pass `validate_schemas.py`, `verify_budgets.py`, and `test_t4_skills.sh` in a throwaway `HOME` prepared by `./bin/ai-workflow sync-links` with zero `>= 50`-char prose duplication.
  - [ ] Verification command exits `0`.
- **Verification Command:** `(set -euo pipefail; TMP_H="$(mktemp -d)"; trap 'rm -rf "$TMP_H"' EXIT; HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null; python3 -B tests/validate_schemas.py; HOME="$TMP_H" python3 -B tests/verify_budgets.py; HOME="$TMP_H" bash tests/test_t4_skills.sh)`
- **Status:** `[ ] pending`

### `T6`: Update Templates, ADR 0008, `AGENTS.md`, and Workflow Docs (`S22.5b`, `S22.5c`)
- **Covers Spec IDs:** `S22.5b`, `S22.5c`
- **Dependencies:** `T4`, `T5`
- **Route:** `parallel-worktree`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `templates/specs/_template/tasks.md`
  - `templates/specs/_template/handoff.md`
  - `docs/adr/0008-symmetric-orchestrator-and-autonomous-gates.md`
  - `docs/enforcement-matrix.md`
  - `AGENTS.md`
  - `install.sh`
  - `README.md`
  - `GLOSSARY.md`
  - `CHANGELOG.md`
- **Acceptance Criteria:**
  - [ ] `templates/specs/_template/tasks.md` updated with orchestrator `Route:` guidance (`worker | parallel-worktree | inline (Tier 1 only) | human-only`) and `templates/specs/_template/handoff.md` updated with `- **Author Agent:** \`<claude | antigravity>\``.
  - [ ] `docs/adr/0008-symmetric-orchestrator-and-autonomous-gates.md` marked `Accepted` with approval date; `AGENTS.md` (`8 SDLC skills`, `Dual-agent Stop review gate`), `install.sh` help text (`dual-agent Stop review gate`), `docs/enforcement-matrix.md`, `README.md` (scoped `permissions.allow`/`permissions.ask`), `GLOSSARY.md`, and `CHANGELOG.md` updated.
  - [ ] Verification command exits `0`.
- **Verification Command:** `bash tests/test_t3_templates.sh && bash tests/test_lifecycle_templates.sh`
- **Status:** `[ ] pending`

### `T7`: Worktree-Safe Pre-Install Full Regression & Live Cross-Vendor Proof (`S22.6a`)
- **Covers Spec IDs:** `S22.6a`
- **Dependencies:** `T1`, `T2`, `T3c`, `T4`, `T5`, `T6`
- **Route:** `worker`
- **Risk Tier:** `high (Tier 3 pre-verify regression)`
- **Target Modules / Files:**
  - `specs/022-symmetric-orchestrator-and-gates/handoff.md`
  - `specs/022-symmetric-orchestrator-and-gates/tasks.md`
- **Acceptance Criteria:**
  - [ ] Fail-fast pre-install verification subshell exits `0` (all syntax checks, `validate_schemas.py`, every `tests/test_*.sh` except `test_t0_rdd_env.sh`, with `verify_budgets.py`, `test_t4_skills.sh`, and `test_doctor.sh` executed under throwaway `HOME` synced from `./bin/ai-workflow`).
  - [ ] Live proof in throwaway repo runs `./bin/ai-workflow review challenge <slug> --reviewer claude` and records receipt (`"reviewer": "claude"`) + session ID in `handoff.md`.
  - [ ] `tasks.md` (`T1`–`T7` marked `[x] done`, `T8` remaining `Route: human-only`) is committed **before** entering `Verify`.
- **Verification Command:** `(set -euo pipefail; export PYTHONDONTWRITEBYTECODE=1 AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off; for s in install.sh bin/ai-workflow bin/ai-delegate bin/project-bootstrap scripts/restore-backup.sh; do bash -n "$s"; done; python3 -B tests/validate_schemas.py; for t in tests/test_*.sh; do case "$t" in tests/test_t0_rdd_env.sh|tests/test_t4_skills.sh|tests/test_doctor.sh) continue ;; esac; bash "$t"; done; TMP_H="$(mktemp -d)"; trap 'rm -rf "$TMP_H"' EXIT; HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null; HOME="$TMP_H" python3 -B tests/verify_budgets.py; HOME="$TMP_H" bash tests/test_t4_skills.sh; HOME="$TMP_H" bash tests/test_doctor.sh)`
- **Status:** `[ ] pending`

### `T8`: Human Live `$HOME` Installation, Scoped Permissions, & Post-Install Full Suite (`A5`, `S22.5b`, `S22.6c`)
- **Covers Spec IDs:** `S22.2c`, `S22.4a`, `S22.5b`, `S22.6c`
- **Dependencies:** `T7` *(runs after `Verify` returns `PASS` and branch is merged to `main`)*
- **Route:** `human-only`
- **Risk Tier:** `high (High-Risk Surface: ~/.gemini/config/hooks.json, ~/.claude/settings.json, ~/.claude/CLAUDE.md)`
- **Target Modules / Files:**
  - `~/.gemini/config/hooks.json` *(via `ai-workflow sync-links --with-hooks`)*
  - `~/.claude/settings.json` *(human adds scoped `permissions.allow` + `permissions.ask` rules per `S22.5b`)*
  - `~/.claude/CLAUDE.md` & `~/.claude/skills/sdlc-orchestrator` *(via `ai-workflow sync-links --with-hooks`)*
- **Acceptance Criteria:**
  - [ ] Human merges branch to `main`, runs `ai-workflow sync-links --with-hooks --dry-run`, then `ai-workflow sync-links --with-hooks`.
  - [ ] Human optionally adds the scoped `permissions.allow` and `permissions.ask` rules (`S22.5b`) to `~/.claude/settings.json`.
  - [ ] Unmodified `bash tests/run_all.sh` (including `tests/test_t0_rdd_env.sh` and `S13.4` zero-side-effect snapshot) exits `0` (`ALL SUITES PASSED (T0–T5)`) against live `$HOME`.
- **Verification Command:** `ai-workflow sync-links --with-hooks --dry-run && bash tests/run_all.sh`
- **Status:** `[ ] pending`
