# Tasks: `018-v3.2-release-and-coauthor-policy`

- **Spec:** `specs/018-v3.2-release-and-coauthor-policy/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `hooks/commit-guard.sh`, `bin/ai-workflow`, `bin/ai-delegate`, `bin/project-bootstrap`, `install.sh`)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`GLOBAL_RULES.md`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `rules/persona-compact.md`, `templates/AGENTS.md`, `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/enforcement-matrix.md`, `hooks/commit-guard.sh` *[human-applied]*, `tests/test_hooks.sh`)
  - Remove `Co-Authored-By` / AI attribution prohibition across rules, template, skill, matrix, and add `2026-12-09` amendment to ADR 0004; add concise Error & Resolution Log behavioral guidance in `GLOBAL_RULES.md`, `templates/AGENTS.md`, and `plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md` (zero `>= 50`-char duplication); pause for human to apply the 5-line removal on `hooks/commit-guard.sh` (protected by `SELF_PROTECTION`); update `tests/test_hooks.sh` (`S3.3` + labels); verify `bin/ai-workflow sync-links --dry-run` shows `UPDATE_BLOCK: .../.claude/CLAUDE.md` as its only non-`NOOP` entry, then run `bin/ai-workflow sync-links` (no `--with-hooks`).
  - **Commit:** `chore(policy): allow agent Co-Authored-By trailers and add error-log rule`
  - **Verify:** `bash tests/test_hooks.sh && python3 -B tests/validate_schemas.py && python3 -B tests/verify_budgets.py`
  - **Risk:** `Risk: security (High-Risk Surfaces GLOBAL_RULES.md, rules/*, and human-applied hooks/commit-guard.sh; Conventional Commits and <=400-line cap preserved)`

- **T2a** (`packs/core/files/docs/error-log.md`, `packs/core/pack.json`, `bin/lib/add_module.py`, `bin/ai-workflow`, `S18.4` tests in `tests/test_e2e_fixtures.sh`) — *depends on T1 (`S18.4` grep checks `GLOBAL_RULES.md`, `templates/AGENTS.md`, `SKILL.md`)*
  - Add `packs/core/files/docs/error-log.md` (`<= 45` lines, secret-scan clean), export in `packs/core/pack.json`, wire `error-log` module in `bin/lib/add_module.py` (16 modules), append `|error-log` to `bin/ai-workflow` `cmd_help`, and add `S18.4` verification (`add error-log` dry-run, live add, idempotency, `secret_scan`, line cap, and `docs/error-log.md`/`ERRORES.md` grep across the 3 behavioral files) in `tests/test_e2e_fixtures.sh`.
  - **Commit:** `feat(packs): add opt-in error-log template, add_module wiring, and S18.4 tests`
  - **Verify:** `bash -n bin/ai-workflow && python3 -B tests/validate_schemas.py --packs && bash tests/test_smart_bootstrap.sh && bash tests/test_e2e_fixtures.sh`
  - **Risk:** `Risk: security (High-Risk Surface bin/ai-workflow help and file-copying add_module.py)`

- **T2b** (`bin/ai-delegate`, `tests/test_t2_ai_delegate.sh`, `install.sh`, `README.md`, `S18.2` tests in `tests/test_e2e_fixtures.sh`) — *depends on T2a*
  - Replace hardcoded `/home/fede/.local/bin/{claude,agy}` in `bin/ai-delegate` (preferring executable `$HOME/.local/bin/<bin>` over `command -v`), add isolated `HOME`/`PATH` lookup tests in `tests/test_t2_ai_delegate.sh`, add `local CDPATH=` and decouple `WITH_HOOKS` rollback hint in `install.sh`/`README.md`, update `README.md` to 16 modules (`error-log`), and harden `tests/test_e2e_fixtures.sh` (`GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1`, exact 16-module line, relative `CDPATH` decoy test, `\[SKIP\][[:space:]]+infra/main\.tf`, zero `/home/fede` check).
  - **Commit:** `fix(portable): remove hardcoded delegate paths and polish install, README, and E2E tests`
  - **Verify:** `bash -n install.sh && bash -n bin/ai-delegate && bash tests/test_t2_ai_delegate.sh && bash tests/test_e2e_fixtures.sh`
  - **Risk:** `Risk: security (High-Risk Surfaces bin/ai-delegate PATH precedence and install.sh)`

- **T3** (`VERSION`, `bin/project-bootstrap`, `bin/lib/upgrade.py`, `CHANGELOG.md`) — *depends on T1, T2b*
  - Bump `VERSION` and fallbacks in `bin/project-bootstrap` and `bin/lib/upgrade.py` to `3.2.0`; promote `specs/014`–`018` under `## [3.2.0] - 2026-12-09` in `CHANGELOG.md` (with `### Changed` notes for `commit-guard.sh`/`lefthook.yml` and `ai-workflow upgrade` adding `docs/error-log.md` on `full`/profile-less legacy manifests).
  - **Commit:** `chore(release): prepare v3.2.0 version and changelog`
  - **Verify:** `bin/ai-workflow version | grep -Fx "ai-workflow 3.2.0" && bash tests/run_all.sh && python3 -B tests/verify_budgets.py`
  - **Risk:** `Risk: none`
