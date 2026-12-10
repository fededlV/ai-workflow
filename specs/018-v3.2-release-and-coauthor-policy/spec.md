# Specification: `018-v3.2-release-and-coauthor-policy`

- **Change ID:** `018-v3.2-release-and-coauthor-policy`
- **Status:** `Approved` <!-- Approved by human on 2026-12-09 after Round 5 Spec-Challenge READY FOR APPROVAL -->
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `hooks/commit-guard.sh`, `bin/ai-workflow`, `bin/ai-delegate`, `bin/project-bootstrap`, `install.sh`)
- **Surfaces:** `GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `rules/persona-compact.md`, `hooks/commit-guard.sh` *(human-applied edit)*, `templates/AGENTS.md`, `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/enforcement-matrix.md`, `tests/test_hooks.sh`, `bin/ai-delegate`, `tests/test_t2_ai_delegate.sh`, `install.sh`, `README.md`, `packs/core/files/docs/error-log.md`, `packs/core/pack.json`, `bin/lib/add_module.py`, `bin/ai-workflow`, `tests/test_e2e_fixtures.sh`, `VERSION`, `bin/project-bootstrap`, `bin/lib/upgrade.py`, `CHANGELOG.md`
- **Product Brief:** `N/A (Allow agent Co-Authored-By trailers, add opt-in Error & Resolution Log workflow, close portability polish from 017, and cut v3.2.0 release metadata)`
- **Target Release:** `v3.2.0`
- **Related ADRs:** `docs/adr/0001-workflow-v2-asymmetric-multi-agent-sdlc.md`, `docs/adr/0002-pack-and-profile-architecture.md`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`
- **Baseline Commit:** `1c9261c`
- **Created:** `2026-12-09`

---

## 1. Problem & Objective

Before tagging and publishing `v3.2.0`, four targeted changes are needed:

1. **Remove `Co-Authored-By` prohibition:** Nine source/doc files (`GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `rules/persona-compact.md`, `hooks/commit-guard.sh`, `templates/AGENTS.md`, `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/enforcement-matrix.md`) plus `tests/test_hooks.sh` currently forbid `Co-Authored-By` / AI attribution trailers. The repo owner wants agents to be allowed to include `Co-Authored-By` trailers while keeping Conventional Commits and the `<= 400` authored changed lines cap intact. Because `hooks/commit-guard.sh` is protected by `SELF_PROTECTION` in `hooks/pre-tool-guard.py`, the 5-line removal in `hooks/commit-guard.sh` is **human-applied** (never bypassing the guard).
2. **Add Error & Resolution Log workflow (`docs/error-log.md` + `ai-workflow add error-log`):** Teams and agents currently have no standardized, low-noise template or behavioral rule to record non-trivial errors encountered during development (build, pipeline, infra, runtime, or setup issues) together with their root cause, resolution, and prevention steps. Adding `packs/core/files/docs/error-log.md` (opt-in via `ai-workflow add error-log`, included in `--profile full`, zero noise on `minimal`/`standard`) plus concise behavioral guidance in `GLOBAL_RULES.md`, `templates/AGENTS.md`, and `sdlc-tdd-builder/SKILL.md` gives every project a structured error/resolution history (supporting both `docs/error-log.md` and custom logs like `ERRORES.md`).
3. **Close pre-release portability polish from `017`:** `bin/ai-delegate:14-15` still hardcodes `/home/fede/.local/bin/{claude,agy}`; `install.sh` and `README.md` couple the `--with-hooks` rollback hint to `--force-backup`; `install.sh` `resolve_repo_root` does not guard both `cd -P` calls against exported `CDPATH`; and `tests/test_e2e_fixtures.sh` can inherit host git configs in `init_git_repo`, uses substring matches for `S17.1` modules, and does not assert `[SKIP]` on `infra/main.tf`.
4. **Prepare `v3.2.0` release metadata:** `VERSION` is still `3.1.0` (with fallback `"3.1.0"` in `bin/project-bootstrap` and `"3.0.0"` in `bin/lib/upgrade.py`), and `CHANGELOG.md` still lists `specs/014`–`017` under `## [Unreleased]`.

**Objective:** Remove the `Co-Authored-By` prohibition cleanly across all 9 source/doc files + `tests/test_hooks.sh` (with the `hooks/commit-guard.sh` edit applied by the human), add the opt-in Error & Resolution Log (`packs/core/files/docs/error-log.md`, `ai-workflow add error-log`, and behavioral guidance), eliminate hardcoded `/home/fede` paths from all distributed/executable paths (`bin/`, `hooks/`, `scripts/`, `install.sh`, `README.md`, `templates/`, `packs/`, `plugins/`), close the `install.sh`/`README.md`/E2E polish items, bump `VERSION` and `CHANGELOG.md` to `3.2.0`, sync the updated managed block in `~/.claude/CLAUDE.md` via `bin/ai-workflow sync-links` (without `--with-hooks`), and pass `bash tests/run_all.sh` + `verify_budgets.py` with strictly non-increasing Antigravity/Claude global context footprint (`<= 4666 B` Antigravity / `<= 4823 B` Claude).

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Policy, ADR & Hook Update (Allow `Co-Authored-By`):**
    - `GLOBAL_RULES.md`: remove "and no `Co-Authored-By` trailers" from `Change Hygiene` (keep `<= 400` authored changed lines and Conventional Commits).
    - `rules/GEMINI.md`: remove ", no `Co-Authored-By` or AI attribution lines" from `Commit Hygiene`.
    - `rules/claude-workflow-block.md`: remove ", no `Co-Authored-By` trailers" from `Commit Hygiene`.
    - `rules/persona-compact.md`: remove "; never add `Co-Authored-By` or AI attribution lines" from `Commit Hygiene`.
    - `templates/AGENTS.md`: remove "and no `Co-Authored-By` lines".
    - `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`: remove "and no `Co-Authored-By` trailers".
    - `docs/adr/0004-dual-agent-mechanical-enforcement.md`: add an explicit **Amendment (`2026-12-09`, `specs/018`)** recording that `commit-guard.sh` no longer rejects `Co-Authored-By` trailers while keeping Conventional Commits, exemptions, and the `<= 400` authored-line cap.
    - `docs/enforcement-matrix.md`: remove `no AI Co-Authored-By` from the `commit-msg` row (keeping Conventional Commits + exemptions).
    - `hooks/commit-guard.sh` *(human-applied edit — protected by `SELF_PROTECTION`)*: remove lines 16–20 (the `Co-Authored-By` rejection block) while keeping `Merge`/`Revert`/`fixup!`/`squash!` exemptions, Conventional Commits enforcement, and `pre-commit` `<= 400` authored changed lines enforcement. The agent supplies the exact diff and pauses for the human to apply it before T1 verification.
    - `tests/test_hooks.sh`: update `S3.3` and its comments/pass-message labels (lines 196, 222) so `m_co` (`Co-Authored-By: Claude <noreply@anthropic.com>`) and `m_co_ai` (`Co-Authored-By: AI Assistant <bot@example.com>`) are **accepted** (`exit 0`), while `m_bad` (non-Conventional Commit) and `> 400` staged authored lines remain **rejected** (`exit 1`).
    - Precondition before live sync: run `bin/ai-workflow sync-links --dry-run` and verify the only non-`NOOP` entry is `UPDATE_BLOCK: .../.claude/CLAUDE.md` (zero conflicts, zero unexpected links). Then run `bin/ai-workflow sync-links` (strictly without `--with-hooks`, without touching `~/.claude/settings.json` or `~/.gentle-ai/state.json`) so `verify_budgets.py` passes with zero diff vs `rules/claude-workflow-block.md`.
  - **Error & Resolution Log (`docs/error-log.md` + `ai-workflow add error-log`):**
    - `packs/core/files/docs/error-log.md` (`<= 45` lines, secret-scan clean): scannable template with an index table (`ID | Date | Area | Symptom | Root Cause | Resolution | Status`), structured entry template (`Context / Symptom`, `Root Cause`, `Resolution`, `Prevention / Follow-up`, `Verification`), and a secret/PII redaction rule (never paste literal credentials, tokens, or raw PII).
    - `packs/core/pack.json`: add `"docs/error-log.md"` to `exports` (scaffolded under `--profile full`; omitted in `minimal` and `standard` so existing file-count budgets stay unchanged).
    - `bin/lib/add_module.py`: add `"error-log"` to `VALID_MODULES` (16 modules total) copying `docs/error-log.md` from `core` pack with full `--dry-run`, idempotency, `--force` backup, and symlink `exit 6` enforcement.
    - `bin/ai-workflow`: append `|error-log` to the `add <module>` help line in `cmd_help`.
    - Behavioral guidance (distinct wording across files so `validate_schemas.py` reports `0` prose duplication `>= 50` chars):
      - `GLOBAL_RULES.md` (`## 4. Universal Engineering Standards`): add concise bullet instructing agents that when a repository maintains an error log (`docs/error-log.md` or `ERRORES.md`), non-trivial development/infra/pipeline errors must be recorded with root cause, fix, and prevention (no secrets/PII).
      - `templates/AGENTS.md`: add concise `Always:` bullet instructing agents to update `docs/error-log.md` (or `ERRORES.md`) when present after resolving non-trivial build, pipeline, infra, or runtime failures.
      - `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`: add short final step reminding builders to log non-trivial defects and their fixes in `docs/error-log.md` / `ERRORES.md` if tracked, omitting credentials.
  - **Portability & E2E Polish:**
    - `bin/ai-delegate`: replace `/home/fede/.local/bin/{claude,agy}` (lines 14–15) with a safe lookup that prefers `"$HOME/.local/bin/<bin>"` when executable (`[ -x "$HOME/.local/bin/<bin>" ]`), falling back to `command -v <bin>` and finally `"$HOME/.local/bin/<bin>"` (so project-local `node_modules/.bin` cannot hijack an installed `~/.local/bin/<bin>`). Preserve existing missing-binary behavior (non-zero exit when the resolved binary is not executable).
    - `tests/test_t2_ai_delegate.sh`: add tests with `AI_DELEGATE_CLAUDE_BIN` unset and `HOME="$TMP_DELEGATE_HOME"` (throwaway temp dir) verifying (a) `$TMP_DELEGATE_HOME/.local/bin/claude` wins over a competing `claude` earlier on `PATH`, and (b) when `$TMP_DELEGATE_HOME/.local/bin/claude` is absent, `PATH="$MOCK_DIR:/usr/bin:/bin"` resolves the mock `claude` via `command -v claude` (never invoking real `~/.local/bin/claude`).
    - `install.sh`: add `local CDPATH=` at the top of `resolve_repo_root` (protecting both `cd -P` calls at lines 29 and 36); decouple the `WITH_HOOKS="1"` rollback hint from `FORCE_BACKUP="1"` so on post-install `doctor --global` failure with `--with-hooks`, it prints: `ROLLBACK (hooks): restore antigravity-hooks.json -> ~/.gemini/config/hooks.json and claude-settings.json -> ~/.claude/settings.json from ${BACKUP_DIR:-$HOME/.ai-setup-backup/sync-links-*}.` *(Verified by code review.)*
    - `README.md`: update `Supported modules (16):` line to include `` `error-log` `` and separate the `--with-hooks` backup restore bullet from `--force-backup` (clarifying `sync_hooks.py` always backs up modified hook configs).
    - `tests/test_e2e_fixtures.sh`:
      - Run git commands inside `init_git_repo` with `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1`.
      - Assert the exact 16-module list line in `S17.1`: ``Supported modules (16): `ci`, `docker`, `devcontainer`, `sre`, `docs`, `api-contracts`, `data-docs`, `release`, `templates`, `k8s-gitops`, `cloud-aws`, `cloud-gcp`, `toolchain`, `ai-app`, `mobile`, `error-log`.``
      - Update `S17.3(d)` help check to include `|error-log`.
      - Assert relative-path `CDPATH` isolation with a same-named decoy directory in `S17.2`: create `$TMP_BASE/cdpath_decoy/$(basename "$REPO_ROOT")` and run `(cd "$(dirname "$REPO_ROOT")" && CDPATH="$TMP_BASE/cdpath_decoy" HOME="$DRY_HOME" bash "$(basename "$REPO_ROOT")/install.sh" --dry-run)` asserting `rc == 0` and no `PREREQ_ERROR`.
      - Explicitly assert `printf '%s' "$iac_init" | grep -qE '\[SKIP\][[:space:]]+infra/main\.tf'` in `S17.4(4)`.
      - Assert `ai-workflow add error-log` dry-run, live install, idempotency, and `secret_scan.scan_file()` cleanliness on `packs/core/files/docs/error-log.md`.
      - Assert zero `/home/fede` matches across `bin/`, `hooks/`, `scripts/`, `install.sh`, `README.md`, `templates/`, `packs/`, `plugins/`.
  - **Release `v3.2.0` Metadata:**
    - `VERSION`: update `3.1.0` → `3.2.0`.
    - `bin/project-bootstrap`: update fallback `"3.1.0"` → `"3.2.0"` (line 19).
    - `bin/lib/upgrade.py`: update fallback `"3.0.0"` → `"3.2.0"` (line 100).
    - `CHANGELOG.md`: keep empty `## [Unreleased]`, promote `specs/014`, `specs/015`, `specs/016`, `specs/017`, and `specs/018` under `## [3.2.0] - 2026-12-09`, with explicit `### Changed` entries noting (a) `hooks/commit-guard.sh` (used directly by `templates-optional/lefthook.yml`) and global rules now permit agent `Co-Authored-By` trailers, and (b) `ai-workflow upgrade` on `full` / profile-less legacy manifests adds `docs/error-log.md` non-destructively (existing files preserved).
- **Out of Scope:**
  - Machine-specific `tests/test_t0_rdd_env.sh` and repo-local `CLAUDE.md` (not distributed to target projects).
  - Adding a git `remote`, pushing to GitHub/GitLab, or creating the `v3.2.0` git tag (human-owned after dogfooding on real projects).
  - Running live `install.sh` against the real `$HOME` or modifying `~/.claude/settings.json` / `~/.gentle-ai/state.json`.

---

## 3. Acceptance Criteria (Falsifiable)

- **`S18.1` (`Co-Authored-By` Allowed Across Rules, ADR, Matrix, Hook, Templates, Skill & Tests):**
  - **Given:** Updated `GLOBAL_RULES.md`, `rules/{GEMINI,claude-workflow-block,persona-compact}.md`, `templates/AGENTS.md`, `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/enforcement-matrix.md`, human-applied `hooks/commit-guard.sh`, and `tests/test_hooks.sh`.
  - **When:** Inspecting the updated files and running `bash tests/test_hooks.sh` + `python3 -B tests/validate_schemas.py`.
  - **Then:**
    - `grep -iE 'co-authored-by|ai attribution'` returns `0` matches across `GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `rules/persona-compact.md`, `hooks/commit-guard.sh`, `templates/AGENTS.md`, `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`, and `docs/enforcement-matrix.md`.
    - `docs/adr/0004-dual-agent-mechanical-enforcement.md` includes the `2026-12-09` (`specs/018`) amendment noting `Co-Authored-By` trailers are permitted.
    - `hooks/commit-guard.sh commit-msg` exits `0` for Conventional Commits containing `Co-Authored-By: Claude <noreply@anthropic.com>` and `Co-Authored-By: AI Assistant <bot@example.com>`, and exits `1` for non-Conventional Commit messages and `> 400` authored staged lines (`bash tests/test_hooks.sh` exits `0`).
    - `validate_schemas.py` exits `0` with `0` prose duplication.

- **`S18.2` (Zero Hardcoded User Paths in Distributed Dirs & Portability/E2E Polish):**
  - **Given:** Updated `bin/ai-delegate`, `tests/test_t2_ai_delegate.sh`, `install.sh`, `README.md`, and `tests/test_e2e_fixtures.sh`.
  - **When:** Running `bash tests/test_t2_ai_delegate.sh` and `bash tests/test_e2e_fixtures.sh`.
  - **Then:**
    - Zero `/home/fede` matches exist in `bin/`, `hooks/`, `scripts/`, `install.sh`, `README.md`, `templates/`, `packs/`, or `plugins/`.
    - `bin/ai-delegate` prefers `$HOME/.local/bin/<bin>` when executable and falls back to `command -v <bin>` when absent (verified in `tests/test_t2_ai_delegate.sh` with isolated `HOME="$TMP_DELEGATE_HOME"` and controlled `PATH="$MOCK_DIR:/usr/bin:/bin"`).
    - `install.sh` sets `local CDPATH=` in `resolve_repo_root` (verified with relative-path invocation + same-named decoy under `CDPATH`, `rc == 0` and no `PREREQ_ERROR`) and prints the hooks rollback hint independently of `FORCE_BACKUP` when `WITH_HOOKS="1"` *(verified by code review)*.
    - `tests/test_e2e_fixtures.sh` uses `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1` in `init_git_repo`, asserts the exact 16-module line in `S17.1`, asserts `\[SKIP\][[:space:]]+infra/main\.tf` in `S17.4(4)`, and exits `0` in `< 30s`.

- **`S18.3` (`v3.2.0` Release Metadata, Context Budget & Full Suite Zero Side Effects):**
  - **Given:** Updated `VERSION`, `bin/project-bootstrap`, `bin/lib/upgrade.py`, `CHANGELOG.md`, and synced `~/.claude/CLAUDE.md` managed block (after `sync-links --dry-run` confirms the only non-`NOOP` entry is `UPDATE_BLOCK: .../.claude/CLAUDE.md`).
  - **When:** Running `bin/ai-workflow version`, `python3 -B tests/verify_budgets.py`, and `bash tests/run_all.sh`.
  - **Then:**
    - `VERSION` is `3.2.0` and `bin/ai-workflow version` prints `ai-workflow 3.2.0`.
    - `CHANGELOG.md` contains `## [3.2.0] - 2026-12-09` documenting `specs/014`–`018`, including `### Changed` entries for (a) the `commit-guard.sh` / `lefthook.yml` `Co-Authored-By` policy change and (b) `ai-workflow upgrade` adding `docs/error-log.md` non-destructively on `full` / profile-less legacy manifests.
    - `verify_budgets.py` exits `0` with zero diff vs `rules/claude-workflow-block.md` and strictly non-increasing Antigravity/Claude global rule footprint (`<= 4666 B` Antigravity, `<= 4823 B` Claude).
    - `bash tests/run_all.sh` exits `0` (`ALL SUITES PASSED T0–T5`, `S13.4` zero side effects).

- **`S18.4` (Opt-In Error & Resolution Log Template, Module & Behavioral Guidance):**
  - **Given:** `packs/core/files/docs/error-log.md`, updated `packs/core/pack.json`, `bin/lib/add_module.py`, `bin/ai-workflow`, `GLOBAL_RULES.md`, `templates/AGENTS.md`, and `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`.
  - **When:** Running `python3 -B tests/validate_schemas.py`, `ai-workflow add error-log <repo> --dry-run`, live `ai-workflow add error-log <repo>`, a second idempotent `add error-log`, and `secret_scan.scan_file()` on `packs/core/files/docs/error-log.md`.
  - **Then:**
    - `packs/core/files/docs/error-log.md` is `<= 45` lines, contains the index table + entry template (`Root Cause`, `Resolution`, `Prevention`) + no-secrets/PII rule, and returns `0` findings from `secret_scan.scan_file()`.
    - `validate_schemas.py` exits `0` with `0` collisions and `0` prose duplication (`>= 50` chars) between `GLOBAL_RULES.md` and `SKILL.md`.
    - `ai-workflow add error-log --dry-run` exits `0` listing `docs/error-log.md` with zero writes; live `add error-log` creates `docs/error-log.md`; second run reports `Done: 0 created, 0 overwritten, 1 preserved.`; `minimal` and `standard` bootstrap file counts remain unaffected (`S14.1` still passes).
    - `grep -Fq 'docs/error-log.md'` and `grep -Fq 'ERRORES.md'` both match all three files: `GLOBAL_RULES.md`, `templates/AGENTS.md`, and `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`.

---

## 4. Non-Functional Requirements (NFRs)

- **Context Budget:** Antigravity and Claude global rule footprints decrease or stay equal vs baseline `1c9261c` (`<= 4666 B` Antigravity, `<= 4823 B` Claude); all 5 required markers in `verify_budgets.py` remain intact; `GLOBAL_RULES.md` stays well under `200` lines and `24,000` bytes.
- **Security & Portability:** Zero hardcoded `/home/fede` paths in distributed dirs; `$HOME/.local/bin/<bin>` takes precedence over `PATH` in `bin/ai-delegate`; `SELF_PROTECTION` in `pre-tool-guard.py` is never bypassed (`hooks/commit-guard.sh` edit is human-applied); Conventional Commits and `<= 400`-line cap remain enforced; `docs/error-log.md` explicitly prohibits logging literal secrets or raw PII.

---

## 5. Rollback

- **Repository & Antigravity symlinks:** Revert the `018` slice commits via `git revert <T1>^..<T3>`. Note that `~/.gemini/GEMINI.md` and `~/.gemini/config/rules/ai-workflow-01-persona.md` are live symlinks to the repo, so edits take effect immediately and revert automatically upon `git revert`.
- **Claude Code managed block:** Re-run `bin/ai-workflow sync-links` (without `--with-hooks`) to restore the prior managed block in `~/.claude/CLAUDE.md`.
