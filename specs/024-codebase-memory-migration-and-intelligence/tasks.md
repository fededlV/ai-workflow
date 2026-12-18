# Implementation Tasks: `024-codebase-memory-migration-and-intelligence`

- **Spec Reference:** `specs/024-codebase-memory-migration-and-intelligence/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Bottom-up TDD (`Red -> Green -> Refactor`), reviewable vertical slices (`<= 400` authored changed lines per commit). Upon human approval, mark `docs/adr/0009-codebase-memory-and-code-intelligence.md` `Status: Accepted`, commit the approved spec and ADR 0009 onto branch `feat/024-codebase-memory-migration-and-intelligence`, then build `T1`–`T7` inside sibling worktree `../ai-workflow-worktrees/spec-024` so live `$HOME` symlinks and configs stay untouched until `T8` (`Route: human-only`).
- **Verify Phase Exit Criterion (outside `tasks.md`):** After `T1`–`T7` are `[x] done` and committed (making `tasks.md` final), set `Current Phase: Verify`, capture `T7` verification output to `mktemp`, and run `./bin/ai-workflow review audit 024-codebase-memory-migration-and-intelligence --reviewer claude --evidence <file>` from the worktree root until `REVIEW_VERDICT: PASS`. Set `Current Phase: Complete` only after `PASS`.

---

## Task Breakdown

### `T1`: Update `policies/mcp-allowlist.json` & `AGENTS.md` High-Risk/Never rules and add `validate_no_retired_codegraph` in `tests/validate_schemas.py`
- **Covers Spec IDs:** `S24.1a`, `S24.1b`
- **Dependencies:** `None`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: policies/mcp-allowlist.json, AGENTS.md)`
- **Target Modules / Files:**
  - `policies/mcp-allowlist.json`
  - `AGENTS.md`
  - `tests/validate_schemas.py`
  - `tests/test_codebase_memory.sh` (initial suite + registration in `tests/run_all.sh`)
  - `tests/run_all.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_codebase_memory.sh` verify `validate_schemas.py --policies` rejects `"codegraph"` in `mcp-allowlist.json`, missing `"codebase-memory"` in `agents.antigravity` or `agents.claude`, missing `"codebase-memory-mcp"` in `known_local_clis`, empty/non-string/duplicate entries, and verifies `validate_no_retired_codegraph(targets)` (`\bcodegraph(?:\b|_)`) catches `codegraph`, `codegraph_explore`, and `mcp__codegraph__foo` across isolated copies of policy, skill, agent, prompt, rule, and glossary files while excluding historical `specs/`/`docs/` and `tests/test_t1_prompts.sh`.
  - [ ] Update `policies/mcp-allowlist.json` (`antigravity` & `claude`: `["codebase-memory", "context7", "engram"]`; `known_local_clis`: `["codebase-memory-mcp", "engram"]`), update `AGENTS.md` (`rules/codebase-memory-compact.md` and `bin/lib/codebase_memory_migrate.py` under `## High-Risk Surfaces`, `"9 SDLC skills"`, and `Never` rule for live `--apply` passing the guard), and implement schema + `validate_no_retired_codegraph` checks in `tests/validate_schemas.py`.
  - [ ] Register `tests/test_codebase_memory.sh` in `tests/run_all.sh`; existing `test_telemetry_budgets.sh` and `test_agent_security.sh` pass GREEN.
- **Verification Command:** `python3 -B tests/validate_schemas.py && bash tests/test_codebase_memory.sh && bash tests/test_telemetry_budgets.sh && bash tests/test_agent_security.sh`
- **Status:** `[ ] pending`

### `T2`: Add `rules/codebase-memory-compact.md`, extend `rules/*.md` anti-duplication, wire `sync-links`, and enforce compact caps in `tests/verify_budgets.py`
- **Covers Spec IDs:** `S24.2a`, `S24.2b`
- **Dependencies:** `T1`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: rules/codebase-memory-compact.md, bin/ai-workflow)`
- **Target Modules / Files:**
  - `rules/codebase-memory-compact.md`
  - `bin/ai-workflow`
  - `tests/validate_schemas.py`
  - `tests/verify_budgets.py`
  - `tests/test_t1_prompts.sh`
  - `tests/test_codebase_memory.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_codebase_memory.sh` and `tests/test_t1_prompts.sh` verify: (a) `validate_schemas.py --no-duplication` (with `AI_WORKFLOW_RULES_DIR` override) scans `rules/*.md` alongside `skills/*/SKILL.md` and fails (`exit 1`) when a `>= 50`-char `GLOBAL_RULES.md` prose line is injected into `codebase-memory-compact.md`; (b) `sync-links` links `~/.gemini/config/rules/ai-workflow-03-codebase-memory.md`, embeds `<!-- ai-workflow:codebase-memory:start -->` in decoupled `CLAUDE.md`, stays idempotent (`0 changes`, unchanged mtime), skips cleanly when absent in minimal repos, and preserves legacy `<!-- gentle-ai:` blocks; (c) `verify_budgets.py` (with `AI_WORKFLOW_RULES_DIR` override) fails when `codebase-memory-compact.md` is missing, `> 25` lines, or `> 1,500` bytes, and catches `UnicodeDecodeError` safely.
  - [ ] Author `rules/codebase-memory-compact.md` (`<= 25` lines, `<= 1,500` bytes, `0` duplications vs `GLOBAL_RULES.md`), extend `validate_no_duplication` in `tests/validate_schemas.py`, wire `bin/ai-workflow sync-links`, and update `tests/verify_budgets.py`.
- **Verification Command:** `bash -n bin/ai-workflow && python3 -B tests/validate_schemas.py --no-duplication && bash tests/test_t1_prompts.sh && bash tests/test_codebase_memory.sh && TMP_H="$(mktemp -d)" && trap 'rm -rf "$TMP_H"' EXIT && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" python3 -B tests/verify_budgets.py && HOME="$TMP_H" python3 -B tests/verify_budgets.py --strict-footprint`
- **Status:** `[ ] pending`

### `T3a`: Add `sdlc-code-intelligence` skill and wire mechanical 10-tool read-only Claude allowlist in `adversarial-verifier.md` & `sdlc-security-and-adversarial-review`
- **Covers Spec IDs:** `S24.3a`, `S24.3b`
- **Dependencies:** `T2`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: plugins/sdlc-studio/plugin.json, plugins/sdlc-studio/agents/adversarial-verifier.md)`
- **Target Modules / Files:**
  - `plugins/sdlc-studio/plugin.json`
  - `plugins/sdlc-studio/skills/sdlc-code-intelligence/SKILL.md`
  - `plugins/sdlc-studio/skills/sdlc-security-and-adversarial-review/SKILL.md`
  - `plugins/sdlc-studio/agents/adversarial-verifier.md`
  - `tests/validate_schemas.py`
  - `tests/test_t4_skills.sh`
  - `tests/test_codebase_memory.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_t4_skills.sh` and `tests/test_codebase_memory.sh` verify: `sdlc-code-intelligence` registered as 9th skill (`max_lines=50` negative test at `51` lines fails); `adversarial-verifier.md` frontmatter matches exact 10 read-only `mcp__codebase-memory__*` tools in `tools`, 4 mutating `mcp__codebase-memory__*` tools in `disallowedTools`, unchanged `enabledTools: ["read_file", "grep_search", "find_by_name"]` (no generic `call_mcp_tool`), and fails `validate_schemas.py --skills` if any mutating tool is allowed or read-only tool is omitted.
  - [ ] Author `sdlc-code-intelligence/SKILL.md` (`<= 50` lines, `<= 3,500 B`), update `plugin.json` (`"Nine focused SDLC skills..."`), `adversarial-verifier.md`, `sdlc-security-and-adversarial-review/SKILL.md`, and `tests/validate_schemas.py`.
- **Verification Command:** `python3 -B tests/validate_schemas.py --skills --no-duplication && bash tests/test_codebase_memory.sh && TMP_H="$(mktemp -d)" && trap 'rm -rf "$TMP_H"' EXIT && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" bash tests/test_t4_skills.sh && HOME="$TMP_H" python3 -B tests/verify_budgets.py --strict-footprint`
- **Status:** `[ ] pending`

### `T3b`: Update `adversarial-diff-review@v4`, `reverse-spec@v2`, `health-audit@v2`, `GLOSSARY.md`, and `CHANGELOG.md`
- **Covers Spec IDs:** `S24.3c`
- **Dependencies:** `T3a`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `prompts/reviewer/adversarial-diff-review.md`
  - `prompts/architect/reverse-spec.md`
  - `prompts/reviewer/health-audit.md`
  - `GLOSSARY.md`
  - `CHANGELOG.md`
  - `tests/test_t1_prompts.sh`
  - `tests/test_lifecycle_templates.sh`
  - `tests/test_review_runner.sh`
- **Acceptance Criteria:**
  - [ ] Add `## v4` (`current: v4`, `source: manual`, `status: accepted`) to `prompts/reviewer/adversarial-diff-review.md` preserving `v1`–`v3` and final `REVIEW_VERDICT: PASS|FAIL`; add `## v2` (`current: v2`) to `prompts/architect/reverse-spec.md` and `prompts/reviewer/health-audit.md` preserving `v1`.
  - [ ] Split `S21.5` in `tests/test_t1_prompts.sh` so `architect/spec-challenge` expects `@v3` while `reviewer/adversarial-diff-review` expects `@v4`; update `reviewer/adversarial-diff-review` to `@v4` in `tests/test_lifecycle_templates.sh` and `tests/test_review_runner.sh`, and export `AI_WORKFLOW_CODEBASE_MEMORY_BIN=off` at top of `tests/test_review_runner.sh` for hermetic defaults.
  - [ ] Add `Codebase Memory MCP` entry (`>= 0.12.1`) and expanded `verify_budgets.py` note to `GLOSSARY.md`, and record Spec 024 under `[Unreleased]` in `CHANGELOG.md`.
- **Verification Command:** `python3 -B tests/validate_schemas.py && bash tests/test_t1_prompts.sh && bash tests/test_lifecycle_templates.sh && bash tests/test_review_runner.sh`
- **Status:** `[ ] pending`

### `T4a`: Prepare reviewed unified patch for `bin/lib/review_runner.py` (`collect_blast_radius` & `prepare_audit`)
- **Covers Spec IDs:** `S24.4a`, `S24.4b` (patch authoring outside `PROTECTED_PATHS`)
- **Dependencies:** `T3b`
- **Route:** `worker`
- **Risk Tier:** `high (prepares patch for High-Risk Surface: bin/lib/review_runner.py)`
- **Target Modules / Files:**
  - Temporary patch file (`mktemp /tmp/spec-024-t4-review-runner.XXXXXX.patch`, path recorded in `handoff.md`; zero repo mutations to `bin/lib/review_runner.py`)
  - `specs/024-codebase-memory-migration-and-intelligence/handoff.md`
- **Acceptance Criteria:**
  - [ ] Author a concise (`<= 160` changed lines) unified patch adding `collect_blast_radius(spec, baseline_ref, diff)` and `prepare_audit` wiring to `bin/lib/review_runner.py` implementing: sequential 6-step resolution, strict JSON schema validation, WAL-snapshot dual-mode `(sha256 | mtime_ns+size)` freshness check with repo path containment (`M4`), dual-list `<= 65,536 B` truncation, pre-write `secret_scan`, and broad `except Exception` fail-open handling.
  - [ ] Verify `git apply --check <patch_file>` exits `0` against worktree `HEAD` and syntax-check the patched copy in a temp dir via `python3 -m py_compile`.
- **Verification Command:** `git apply --check "$PATCH_FILE"`
- **Status:** `[ ] pending`

### `T4b`: Apply reviewed `T4a` patch to protected `bin/lib/review_runner.py` and commit
- **Covers Spec IDs:** `S24.4a`, `S24.4b` (protected-path application; triggers `sdlc-orchestrator` §4 human stop gate)
- **Dependencies:** `T4a`
- **Route:** `human-only`
- **Risk Tier:** `high (High-Risk Surface / PROTECTED_PATHS: bin/lib/review_runner.py)`
- **Target Modules / Files:**
  - `bin/lib/review_runner.py`
- **Acceptance Criteria:**
  - [ ] Human inspects and applies `<patch_file>` to `bin/lib/review_runner.py` inside the sibling worktree (`git apply <patch_file>`), verifies `python3 -m py_compile bin/lib/review_runner.py`, existing `tests/test_review_runner.sh`, and `tests/test_review_gate.sh` pass GREEN, and commits `bin/lib/review_runner.py` (`<= 160` lines).
- **Verification Command:** `python3 -m py_compile bin/lib/review_runner.py && bash tests/test_review_runner.sh && bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T4c`: Add `S24.4a`/`S24.4b` regression tests in `tests/test_review_runner.sh`
- **Covers Spec IDs:** `S24.4a`, `S24.4b`
- **Dependencies:** `T4b`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `tests/test_review_runner.sh`
- **Acceptance Criteria:**
  - [ ] Add focused tests (`<= 280` lines) in `tests/test_review_runner.sh` covering:
    1. Exact `Path(root_path).resolve() == spec.repo.top` match on `>= 0.12.1` mock binary with verified 40-hex `ref` (`HOME=str(home)`), `audit-r<N>.impact` (`0o600`), third `--allow-read` entry, unchanged `audit_hash`, tested with BOTH real-indexer-style **empty-`sha256` `(mtime_ns, size)` `file_hashes` DB** and populated-`sha256` DB.
    2. Sequential 6-step silent skips (`0` stderr bytes, no `.impact`): `off`, missing default binary, empty cache dir (`0` spawns even with binary present, plus direct in-process `collect_blast_radius` timing check `< 150ms`), sibling-worktree non-match, and unindexed repo (even with hostile binary on `PATH`).
    3. Broad `Exception` fail-open (`WARN:` on stderr, no `.impact`, `exit 0` never `exit 1`/`2`): explicit missing `AI_WORKFLOW_CODEBASE_MEMORY_BIN`, `/.nvm/` path, `< 0.12.1` version, garbage unparseable `--version`, `PermissionError`, non-zero exit, timeout, valid JSON with wrong shape (`list_projects` non-list `"projects"` or missing `"root_path"`; `detect_changes` non-list `"impacted_symbols"` or non-int `"changed_count"`), path-traversal entry (`../outside`) in `changed_files`, `changed_count == 0` with non-empty diff, stale empty-`sha256` `(mtime_ns, size)` mismatch, stale `sha256` mismatch, and corrupt SQLite DB (`db_snapshot_error`). Also verify `changed_count > 0` with `impacted_symbols: []` writes `"warning"` inside `.impact`.
    4. Dual-list truncation (`> 65,536 B` via `impacted_symbols` AND via `changed_files` alone `> 65,536 B`) and secret in `detect_changes` output exiting `2` (`REVIEW_SECRET_DETECTED`) **before** writing `.patch`/`.evidence`/`.impact`.
- **Verification Command:** `bash tests/test_review_runner.sh && bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T5a-1`: Create shared `$HOME` discovery module (`codebase_memory_migrate.py`) & `CODEGRAPH-RETIRED` check in `bin/lib/doctor.py`
- **Covers Spec IDs:** `S24.3b` (tuple parity), `S24.5a` (`CODEGRAPH-RETIRED`)
- **Dependencies:** `T3a`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/lib/codebase_memory_migrate.py)`
- **Target Modules / Files:**
  - `bin/lib/codebase_memory_migrate.py` (`CBM_READONLY_TOOLS`, `CBM_MUTATING_TOOLS`, `MIN_CBM_VERSION = (0, 12, 1)`, `collect_codegraph_remnants()`, `read_sqlite_snapshot()`)
  - `bin/lib/doctor.py`
  - `tests/test_doctor.sh`
  - `tests/test_codebase_memory.sh`
- **Acceptance Criteria:**
  - [ ] RED tests verify: (1) `CBM_READONLY_TOOLS` & `CBM_MUTATING_TOOLS` parity with `tests/validate_schemas.py`; (2) minimal `make_clean_home` keeps `CODEGRAPH-RETIRED: PASS`, `summary.warn == 0`, `exit 0`; (3) every shared target (`~/.claude.json` top-level & `projects.*.mcpServers`, `~/.claude/settings.json`, `~/.gemini/config/mcp_config.json`, `~/.gentle-ai/state.json`, `mcp__codegraph__*` or opening/closing `codegraph-guidance` markers across `~/.claude/agents/*.md`, symlinked `~/.gemini/config/agents/*.md`, and `~/.gemini/config/gentle-ai/guidance.md`, broken/valid `~/.local/bin/codegraph`, empty/non-empty `~/.codegraph`) triggers `CODEGRAPH-RETIRED: WARN` (`exit 3`, `0 FAIL`) with zero writes.
  - [ ] Implement shared module and `CODEGRAPH-RETIRED` in `bin/lib/doctor.py` (wrapping in `except Exception` -> `WARN`).
- **Verification Command:** `python3 -m py_compile bin/lib/codebase_memory_migrate.py bin/lib/doctor.py && bash tests/test_codebase_memory.sh && TMP_H="$(mktemp -d)" && trap 'rm -rf "$TMP_H"' EXIT && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" bash tests/test_doctor.sh`
- **Status:** `[ ] pending`

### `T5a-2`: Add `CBM-HEALTH` check & uncheckpointed-WAL zero-write proof in `bin/lib/doctor.py`
- **Covers Spec IDs:** `S24.5a` (`CBM-HEALTH`)
- **Dependencies:** `T5a-1`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/lib/codebase_memory_migrate.py)`
- **Target Modules / Files:**
  - `bin/lib/codebase_memory_migrate.py` (disposable-`HOME` binary probe & `read_ignore_worktrees()` via `read_sqlite_snapshot`)
  - `bin/lib/doctor.py`
  - `tests/test_doctor.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_doctor.sh` verify:
    1. Minimal `make_clean_home` keeps `CBM-HEALTH: PASS`, `exit 0`, completing in `< 1.5s`.
    2. `CBM-HEALTH` emits `WARN` (`exit 3`, `0 FAIL`, never uncaught exit `1`) on: asymmetric registration, bare name OR `./relative` path (`os.path.isabs`), mismatched `ag_cmd != cl_cmd`, `/.nvm/` path, `< 0.12.1` version (`0.8.1`, `0.10.0`), garbage unparseable `--version`, `ignore_worktrees` unadvertised in `config list`, persisted `ignore_worktrees != "true"` (including missing `_config.db`), or corrupt/torn `_config.db` (`sqlite3.DatabaseError`).
    3. **Uncheckpointed WAL + zero-write proof:** With an open SQLite writer holding `PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0` where main `_config.db` has `"false"` and uncheckpointed `-wal` updates it to `"true"`, plus a mock binary writing `$HOME/.cache/...` if `HOME` were inherited, `doctor --global` reports `CBM-HEALTH: PASS` (`exit 0`) AND leaves `snapshot_tree` byte-identical.
  - [ ] Implement disposable-`HOME` probe and `CBM-HEALTH` in `bin/lib/codebase_memory_migrate.py` and `bin/lib/doctor.py`.
- **Verification Command:** `python3 -m py_compile bin/lib/codebase_memory_migrate.py bin/lib/doctor.py && TMP_H="$(mktemp -d)" && trap 'rm -rf "$TMP_H"' EXIT && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" bash tests/test_doctor.sh`
- **Status:** `[ ] pending`

### `T5b`: Implement `ai-workflow migrate-codebase-memory` CLI & unconditional two-gate live-`$HOME` agent guard
- **Covers Spec IDs:** `S24.5b` (CLI parsing, unconditional two-gate live-`$HOME` guard running before any target read)
- **Dependencies:** `T5a-2`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-workflow, bin/lib/codebase_memory_migrate.py)`
- **Target Modules / Files:**
  - `bin/lib/codebase_memory_migrate.py`
  - `bin/ai-workflow`
  - `tests/test_codebase_memory.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_codebase_memory.sh` verify:
    1. Missing/conflicting `--dry-run`/`--apply`, unknown flags (`--purge-codegraph-dir`), or abbreviated flags (`--app`) exit `2` (`USAGE_ERROR:`) with zero writes.
    2. **Unconditional two-gate live-`$HOME` guard + defense-in-depth:** Unit tests (injectable `real_home`, `isatty`, `env` on `check_live_home_guard`) AND CLI subprocess tests against real `$HOME` (passing `--binary "$TMP_BASE/nonexistent-cbm"` and `--backup-dir "$TMP_BASE/unused-bak"` and asserting pre/post SHA-256 of real `$HOME` config files are unchanged) confirm `--apply` exits `1` (`MIGRATE_ERROR:`) before reading any target whenever `ANTIGRAVITY_AGENT=1`, `ANTIGRAVITY_CONVERSATION_ID=x`, `CLAUDECODE=1`, `CLAUDE_CODE_ENTRYPOINT=cli`, or `AI_WORKFLOW_DELEGATED=1` is set **even with `--confirm-live-home`**, whenever `stdin` is non-TTY **even with `--confirm-live-home`**, and on a clean simulated TTY without `--confirm-live-home` (`--apply` past the guard is stubbed to exit `1` until `T5d`).
  - [ ] Wire `migrate-codebase-memory` + help text in `bin/ai-workflow` and implement CLI + two-gate guard in `bin/lib/codebase_memory_migrate.py`.
- **Verification Command:** `bash -n bin/ai-workflow && python3 -m py_compile bin/lib/codebase_memory_migrate.py && bash tests/test_codebase_memory.sh`
- **Status:** `[ ] pending`

### `T5c`: Implement two-phase preflight planner, post-plan remnant self-verification, and zero-write `--dry-run`
- **Covers Spec IDs:** `S24.5b` (two-phase planner, unbalanced-marker & post-plan remnant `MANUAL:` self-verification, zero-write `--dry-run`)
- **Dependencies:** `T5b`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/lib/codebase_memory_migrate.py)`
- **Target Modules / Files:**
  - `bin/lib/codebase_memory_migrate.py`
  - `tests/test_codebase_memory.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_codebase_memory.sh` verify:
    1. `--dry-run` across all 12 simulated Gentle-AI markdown files, `.gentle-ai-native-agent-ownership.json` (`NOOP`), `mcp_config.json` with `env.NODE_ENV="production"` (`env` values never printed), `.claude.json` (`mcpServers` + `projects.*.mcpServers`), `state.json`, `~/.local/bin/codegraph`, and `~/.codegraph` prints planned actions (`MOVE_BACKUP` for `.codegraph`, preserving unpinned `Path(binary).absolute()` when `--binary` is a symlink) and leaves `snapshot_tree` unchanged.
    2. Malformed JSON or invalid UTF-8 (`UnicodeDecodeError`) exits `1` (`MIGRATE_ERROR:`) with zero writes.
    3. Symlinked target files, `codegraph` in `~/.claude/settings.json`, unterminated/duplicated `codegraph-guidance` markers, OR `mcp__codegraph__*` in frontmatter of `~/.gemini/config/agents/*.md` or `gentle-ai/guidance.md` (post-plan remnant self-verification) print `MANUAL:` on `--dry-run` (`0` writes).
  - [ ] Implement two-phase preflight planner, post-plan `collect_codegraph_remnants` self-verification, and `--dry-run` in `bin/lib/codebase_memory_migrate.py`.
- **Verification Command:** `python3 -m py_compile bin/lib/codebase_memory_migrate.py && bash tests/test_codebase_memory.sh`
- **Status:** `[ ] pending`

### `T5d`: Implement `0o700`/`0o600` `$HOME`-relative backups (`manifest.json`), mode-preserving atomic `--apply`, behavioral binary preflight, and idempotency
- **Covers Spec IDs:** `S24.5b` (`--apply` happy path, `0o700`/`0o600` backup & preserved target permissions, behavioral binary check, idempotency)
- **Dependencies:** `T5c`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/lib/codebase_memory_migrate.py)`
- **Target Modules / Files:**
  - `bin/lib/codebase_memory_migrate.py`
  - `tests/test_codebase_memory.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_codebase_memory.sh` (inside isolated `HOME="$TMP_H"` under `umask 0022`) verify:
    1. `--apply` rejects missing, non-executable, `/.nvm/`, `< 0.12.1` (`0.10.0`), broken `cli list_projects`, or missing-`ignore_worktrees` `--binary`, and rejects all `MANUAL:` blockers (including unbalanced markers and post-plan remnants), with exit `1` and zero mutations.
    2. `--apply` with a `0.12.1` mock binary creates `--backup-dir` and all backup subdirectories at `0o700`, writes all backed-up files and `manifest.json` at `0o600`, preserves original target file modes (`0o600` on `.claude.json` and `0o640` on `mcp_config.json` across `os.replace`), records `Path(binary).absolute()` (tested with a symlinked binary), preserves `.gentle-ai-native-agent-ownership.json` untouched, preserves `env.NODE_ENV`, strips `codegraph-guidance` across all 12 Gentle-AI markdown files, replaces `mcp__codegraph__*` with the 10 read-only `mcp__codebase-memory__*` tools ONLY on the 3 Claude `jd-*` files while keeping `tools: []` on the 5 `review-*` files, moves `.codegraph` into `<backup_dir>/files/.codegraph`, runs `config set ignore_worktrees true`, and achieves `CODEGRAPH-RETIRED: PASS` + `CBM-HEALTH: PASS` in `doctor --global`.
    3. Immediate second `--apply` (including when `ignore_worktrees = "true"` resides in uncheckpointed `_config.db-wal`) prints `STATUS: OK (0 changes)` and exits `0` without creating a new backup directory.
  - [ ] Implement `0o700`/`0o600` `$HOME`-relative backup writer, behavioral binary preflight, and mode-preserving `--apply` in `bin/lib/codebase_memory_migrate.py`.
- **Verification Command:** `python3 -m py_compile bin/lib/codebase_memory_migrate.py && bash tests/test_codebase_memory.sh`
- **Status:** `[ ] pending`

### `T5e`: Implement `BaseException`-safe, per-target-isolated, non-clobbering `sha256_after` automatic rollback and failure-injection tests
- **Covers Spec IDs:** `S24.5b` (TOCTOU `sha256_before`, `BaseException` + per-target-isolated `sha256_after` rollback, `_config.db`/`-wal`/`-shm` restoration)
- **Dependencies:** `T5d`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/lib/codebase_memory_migrate.py)`
- **Target Modules / Files:**
  - `bin/lib/codebase_memory_migrate.py`
  - `tests/test_codebase_memory.sh`
- **Acceptance Criteria:**
  - [ ] RED tests in `tests/test_codebase_memory.sh` verify all five rollback paths (`exit 1` with `MIGRATE_ROLLBACK:`):
    1. **Existing `_config.db` + `-wal` failed `config set`:** Mock binary mutates an existing `_config.db` and writes `_config.db-wal` before exiting `1`; rollback restores `_config.db` byte-identically (and original mode), removes newly created `_config.db-wal`, and restores `.codegraph` + `~/.local/bin/codegraph` + all 12 Markdown & JSON files byte-identically (plus test when `_config.db` did not exist beforehand: rollback unlinks `_config.db`/`-wal`/`-shm`).
    2. **Mid-apply write `OSError` & `KeyboardInterrupt` / `SIGTERM`:** Simulated `KeyboardInterrupt` or mid-apply write `OSError` triggers full rollback restoring all earlier targets byte-identically.
    3. **Per-target rollback isolation:** If restoring one target raises `OSError` (e.g. locked directory), rollback emits `MIGRATE_ROLLBACK_FAILED: <rel_path>` and still restores all remaining targets.
    4. **Pre-replace TOCTOU:** Modifying `.claude.json` right before its `os.replace` aborts before overwriting `.claude.json`, preserves the concurrent `.claude.json` content untouched, and restores all earlier targets byte-identically.
    5. **Post-apply concurrent edit:** Modifying an already-applied file before a subsequent `config set` failure emits `MIGRATE_ROLLBACK_CONFLICT: <rel_path>`, preserves the concurrent post-apply edit, and restores all other unconflicted targets byte-identically.
  - [ ] Implement `BaseException` / `SIGTERM` rollback wrapper, per-target `OSError` isolation, pre-replace `sha256_before` check, and non-clobbering `sha256_after` rollback in `bin/lib/codebase_memory_migrate.py`.
- **Verification Command:** `python3 -m py_compile bin/lib/codebase_memory_migrate.py && bash tests/test_codebase_memory.sh`
- **Status:** `[ ] pending`

### `T6`: End-to-end integration tests across `doctor.py`, `migrate-codebase-memory`, `validate_schemas.py`, and `verify_budgets.py`
- **Covers Spec IDs:** `S24.1b`, `S24.2b`, `S24.3b`, `S24.5a`, `S24.5b`
- **Dependencies:** `T4c`, `T5e`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `tests/test_codebase_memory.sh`
- **Acceptance Criteria:**
  - [ ] Verify end-to-end throwaway-`HOME` pipeline in `tests/test_codebase_memory.sh`: `sync-links` + pre-024 `$HOME` fixture (`CODEGRAPH-RETIRED: WARN`, `CBM-HEALTH: WARN`) -> `migrate-codebase-memory --dry-run` (`0` writes) -> `migrate-codebase-memory --apply` -> `doctor --global --json` (`0` fails, `0` warns, all 8 target checks `PASS`) + `verify_budgets.py` & `verify_budgets.py --strict-footprint` (`PASS`).
- **Verification Command:** `bash tests/test_codebase_memory.sh`
- **Status:** `[ ] pending`

### `T7`: Worktree-safe pre-install full regression
- **Covers Spec IDs:** `S24.6a`
- **Dependencies:** `T1`, `T2`, `T3a`, `T3b`, `T4a`, `T4b`, `T4c`, `T5a-1`, `T5a-2`, `T5b`, `T5c`, `T5d`, `T5e`, `T6`
- **Route:** `worker`
- **Risk Tier:** `medium`
- **Target Modules / Files:**
  - `specs/024-codebase-memory-migration-and-intelligence/handoff.md`
- **Acceptance Criteria:**
  - [ ] Full worktree-safe regression (`bash -n`, `py_compile`, `validate_schemas.py`, all offline `tests/test_*.sh`, throwaway-`HOME` `sync-links` + plain `verify_budgets.py` + `verify_budgets.py --strict-footprint` + `test_t4_skills.sh` + `test_doctor.sh`) passes `0` failures.
  - [ ] Record concise verification summary in `handoff.md` (full log saved to `mktemp`). Commit finalized `tasks.md` (`T1`–`T7` `[x] done`) before setting `Current Phase: Verify`.
- **Verification Command:** `bash -c 'set -euo pipefail; export PYTHONDONTWRITEBYTECODE=1 AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off; bash -n bin/ai-delegate bin/ai-workflow bin/project-bootstrap install.sh; python3 -m py_compile bin/lib/doctor.py bin/lib/codebase_memory_migrate.py bin/lib/review_runner.py tests/validate_schemas.py tests/verify_budgets.py; python3 -B tests/validate_schemas.py; for t in tests/test_*.sh; do case "$t" in *test_t0_rdd_env.sh|*test_t4_skills.sh|*test_doctor.sh) continue;; esac; bash "$t"; done; TMP_H="$(mktemp -d)"; trap "rm -rf \"$TMP_H\"" EXIT; HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null; HOME="$TMP_H" python3 -B tests/verify_budgets.py; HOME="$TMP_H" python3 -B tests/verify_budgets.py --strict-footprint; HOME="$TMP_H" bash tests/test_t4_skills.sh; HOME="$TMP_H" bash tests/test_doctor.sh'`
- **Status:** `[ ] pending`

### `T8`: Live `$HOME` `codebase-memory-mcp >= 0.12.1` upgrade, `codegraph` retirement, merge, and post-verify old-binary cleanup
- **Covers Spec IDs:** `S24.6c`
- **Dependencies:** `T7` (and passing `Verify` audit)
- **Route:** `human-only`
- **Risk Tier:** `high (~/.local/bin/**, ~/.gemini/config/**, ~/.claude.json, ~/.gentle-ai/state.json, ~/.claude/agents/**)`
- **Target Modules / Files:**
  - `~/.local/bin/codebase-memory-mcp` (`>= 0.12.1`)
  - `~/.gemini/config/mcp_config.json`, `~/.claude.json`, `~/.gentle-ai/state.json`
  - `~/.claude/agents/*.md`, `~/.gemini/config/agents/jd-*.md`, `~/.gemini/config/gentle-ai/guidance.md`
  - `~/.local/bin/codegraph`, `~/.codegraph/`
  - `~/.nvm/versions/node/v20.19.6/bin/codebase-memory-mcp` (removed only after step 4 passes)
- **Acceptance Criteria:**
  - [ ] Close other active Claude Code / Antigravity sessions, merge `feat/024-codebase-memory-migration-and-intelligence` into `main`, and run `ai-workflow sync-links`.
  - [ ] Install `codebase-memory-mcp >= 0.12.1` at `~/.local/bin/codebase-memory-mcp` (keeping `~/.nvm/.../bin/codebase-memory-mcp` intact until verification passes) and run disposable-`HOME` pre-apply check (`~/.local/bin/codebase-memory-mcp --version`, `cli list_projects '{}'`, and `config list`).
  - [ ] From an interactive human terminal, preview `ai-workflow migrate-codebase-memory --dry-run`, then execute `ai-workflow migrate-codebase-memory --apply --confirm-live-home`.
  - [ ] Run unmodified `bash tests/run_all.sh` (exits `0`, `ALL SUITES PASSED`) and verify `ai-workflow doctor --global --json` reports all 8 target checks (`length == 8`) `PASS`.
  - [ ] Remove old `~/.nvm/versions/node/v20.19.6/bin/codebase-memory-mcp` and re-run the verification command below.
- **Verification Command:** `bash tests/run_all.sh && ai-workflow doctor --global --json | jq -e '([.checks[] | select(.id | IN("CODEGRAPH-RETIRED","CBM-HEALTH","D-01","D-01-PIN","P-03","P-03-STALE","SYMLINK-HEALTH","BUDGETS"))] | length == 8 and all(.status == "PASS"))'`
- **Status:** `[ ] pending`
