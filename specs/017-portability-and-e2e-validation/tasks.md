# Tasks: `017-portability-and-e2e-validation`

- **Spec:** `specs/017-portability-and-e2e-validation/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-workflow`, `bin/project-bootstrap`, `bin/ai-delegate`, root `install.sh`, plus governance file `AGENTS.md`)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies (TDD-Aligned)

- **T1** (`bin/ai-workflow`, `bin/project-bootstrap`, `bin/ai-delegate`, initial `S17.3` tests in `tests/test_e2e_fixtures.sh`, register `tests/test_e2e_fixtures.sh` in `tests/run_all.sh`)
  - Portable `resolve_script_dir()`/`resolve_root()` in `bin/ai-workflow` (removing `TEMPLATES_DIR` line 7 and hardcoded `$HOME/.config/ai-workflow` in `cmd_prompts`/`cmd_sync_links`), `version`/`--version`/`-v` (with `VERSION_ERROR` exit `1`), updated `cmd_help`; portable `realpath` + batched boundary check in `bin/project-bootstrap`; portable `SCRIPT_DIR` in `bin/ai-delegate`; `S17.3` tests and `run_all.sh` registration.
  - **Commit:** `feat(cli): make CLI path resolution portable and update help and version`
  - **Verify:** `bash -n bin/ai-workflow && bash -n bin/project-bootstrap && bash -n bin/ai-delegate && test "$(grep -cE 'readlink -[fm]' bin/ai-workflow bin/project-bootstrap bin/ai-delegate | awk -F: '{s+=$2} END{print s}')" -eq 0 && bash tests/test_e2e_fixtures.sh && bash tests/test_t1_prompts.sh && bash tests/test_smart_bootstrap.sh`
  - **Risk:** `Risk: security (High-Risk Surfaces bin/ai-workflow, bin/project-bootstrap & bin/ai-delegate symlink/path-escape boundary)`

- **T2a** (`install.sh`, `AGENTS.md`, `S17.2` tests in `tests/test_e2e_fixtures.sh`, register `bash -n install.sh` in `tests/run_all.sh`) — *depends on T1*
  - Portable `install.sh` (Bash 3.2-parseable pre-check, pure-bash symlink-safe root resolution, `bash >= 4`/`git`/`python3 >= 3.10`/`PyYAML` preflight, `--dry-run`, `--with-hooks`, `--force-backup`, `--backup-dir`, `--skip-doctor`, `${SYNC_ARGS[@]+"${SYNC_ARGS[@]}"}`, non-invasive `PATH` hint, `doctor --global` rc 0/3 check + manual rollback hint), `AGENTS.md` High-Risk Surface + lint + Boundaries update, and `S17.2` tests.
  - **Commit:** `feat(portable): add portable install.sh, installer governance, and S17.2 tests`
  - **Verify:** `bash -n install.sh && bash tests/test_e2e_fixtures.sh`
  - **Risk:** `Risk: security (High-Risk Surface install.sh writes symlinks into $HOME via sync-links with conflict/backup guard)`

- **T2b** (`README.md`, `S17.1` tests in `tests/test_e2e_fixtures.sh`) — *depends on T2a*
  - Scannable root `README.md` (`<= 220` lines, secret-scan clean, covering prerequisites including macOS Bash >= 4, quickstart, profiles, packs, 15 `add` modules, `--with-hooks`, manual backup rollback, and `bash tests/run_all.sh`) and `S17.1` verification.
  - **Commit:** `docs(readme): add root onboarding README.md and S17.1 verification`
  - **Verify:** `test "$(wc -l < README.md)" -le 220 && bash tests/test_e2e_fixtures.sh`
  - **Risk:** `Risk: none`

- **T3a** (`S17.4` Fixtures 1 & 2 — API Serverless + RN/Expo — in `tests/test_e2e_fixtures.sh`) — *depends on T2a*
  - Full-lifecycle E2E tests for realistic API Serverless (`in-progress`, GitHub remote) and React Native/Expo (`in-progress`, GitHub remote) fixtures installed via `install.sh` in isolated `ISO_HOME`.
  - **Commit:** `test(e2e): add API serverless and RN/Expo real-fixture E2E tests`
  - **Verify:** `bash tests/test_e2e_fixtures.sh`
  - **Risk:** `Risk: none`

- **T3b** (`S17.4` Fixtures 3 & 4 — Monorepo + IaC/Cloud/K8s — and `S17.5` budget/duration assertion in `tests/test_e2e_fixtures.sh`, update `CHANGELOG.md`) — *depends on T2b, T3a*
  - Full-lifecycle E2E tests for Monorepo (`in-progress`, GitLab remote, 4 language Docker files preserved byte-identically on `add docker`) and IaC/Cloud/K8s (`legacy` via `k8s/`, existing `infra/main.tf` preserved, `Makefile` + `pre-tool-guard.py` JSON allow/deny), `SECONDS < 30` guard, and `CHANGELOG.md` entry.
  - **Commit:** `test(e2e): add monorepo and IaC E2E fixtures and update CHANGELOG`
  - **Verify:** `bash tests/test_e2e_fixtures.sh && bash tests/run_all.sh && python3 -B tests/verify_budgets.py && git diff --quiet 8c2bc06..HEAD -- GLOBAL_RULES.md rules/ plugins/sdlc-studio/skills/`
  - **Risk:** `Risk: none`
