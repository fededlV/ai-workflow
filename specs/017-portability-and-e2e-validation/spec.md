# Specification: `017-portability-and-e2e-validation`

- **Change ID:** `017-portability-and-e2e-validation`
- **Status:** `Approved` <!-- Approved by human on 2026-12-09 after Round 3 Spec-Challenge READY FOR APPROVAL -->
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-workflow`, `bin/project-bootstrap`, `bin/ai-delegate`, root `install.sh`, plus governance file `AGENTS.md`)
- **Surfaces:** `README.md`, `install.sh`, `bin/ai-workflow`, `bin/project-bootstrap`, `bin/ai-delegate`, `AGENTS.md`, `tests/test_e2e_fixtures.sh`, `tests/run_all.sh`, `CHANGELOG.md`
- **Product Brief:** `N/A (Block 4 of v3.2: Portability, root onboarding documentation, portable installer, CLI help update, and real-fixture E2E validation)`
- **Target Release:** `v3.2` (Block 4)
- **Related ADRs:** `docs/adr/0001-workflow-v2-asymmetric-multi-agent-sdlc.md`, `docs/adr/0002-pack-and-profile-architecture.md`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`
- **Baseline Commit:** `8c2bc06`
- **Created:** `2026-12-09`

---

## 1. Problem & Objective

Blocks 1–3 (`specs/014`–`016`) delivered smart profile-aware bootstrap, DevOps/Cloud/K8s guardrails, and full `ai-app` + `mobile` domain packs, but four portability and verification gaps prevent a fresh developer or CI runner from adopting and validating `ai-workflow` end-to-end:

1. **No root `README.md`:** The repository root has `AGENTS.md`, `GLOBAL_RULES.md`, `GLOSSARY.md`, and `CHANGELOG.md`, but no user-facing `README.md` explaining what `ai-workflow` is, prerequisites (including macOS Bash >= 4), 60-second quickstart, profiles (`minimal`/`standard`/`full`), packs, `ai-workflow add` modules, guardrails, and manual backup rollback.
2. **No portable `install.sh`:** Installing `ai-workflow` on Linux or macOS (Bash >= 4) currently requires manually invoking `bin/ai-workflow sync-links` with `AI_WORKFLOW_ROOT`, without prerequisite checks (`bash >= 4`, `git`, `python3 >= 3.10`, `PyYAML`), `PATH` guidance, or post-install `doctor --global` validation.
3. **Incomplete `bin/ai-workflow` help & GNU-only `readlink` calls:** `bin/ai-workflow` lacks a `version`/`--version`/`-v` subcommand, its `cmd_help` omits a concise summary of profiles, packs, and installer usage, `cmd_prompts` and `cmd_sync_links` hardcode `$HOME/.config/ai-workflow` fallbacks, and `bin/ai-workflow`, `bin/project-bootstrap`, and `bin/ai-delegate` rely on GNU-only `readlink -f`/`readlink -m` (failing on macOS without GNU coreutils).
4. **No full-lifecycle E2E fixture suite:** Existing tests verify individual subsystems in isolation, but there is no single end-to-end test suite (`tests/test_e2e_fixtures.sh`) exercising the full CLI lifecycle (`install.sh` → `init` → `add` → `new-spec` → `status` → `doctor --project --json` → `upgrade` → `pre-tool-guard.py`) against four realistic multi-file project fixtures: **API Serverless**, **React Native / Expo**, **Monorepo**, and **IaC / Cloud / K8s**.

**Objective:** Add a scannable root `README.md`, a portable idempotent `install.sh` (Linux + macOS with Bash >= 4), portable path resolution across `bin/ai-workflow`, `bin/project-bootstrap`, and `bin/ai-delegate`, updated `help`/`version` in `bin/ai-workflow`, register `install.sh` as a High-Risk Surface in `AGENTS.md`, and add a 100% offline E2E validation suite (`tests/test_e2e_fixtures.sh`) covering `install.sh` and four realistic project fixtures, while keeping global rule footprint strictly `+0` bytes vs baseline `8c2bc06`.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **CLI Portability & Help Update (`bin/ai-workflow`, `bin/project-bootstrap`, `bin/ai-delegate`):**
    - In `bin/ai-workflow`:
      - Remove unused `TEMPLATES_DIR` variable (line 7).
      - Add shared portable helpers `resolve_script_dir()` (using `python3 -c 'import os,sys; print(os.path.dirname(os.path.realpath(sys.argv[1])))' "${BASH_SOURCE[0]}"`) and `resolve_root()` (returning `"${AI_WORKFLOW_ROOT:-$(cd "$(resolve_script_dir)/.." && pwd -P)}"`), replacing **all** `readlink -f` calls and hardcoded `$HOME/.config/ai-workflow` fallbacks (including `cmd_prompts`, `cmd_sync_links`, `cmd_init`, `cmd_new_spec`, `cmd_doctor`, `cmd_metrics`, `cmd_add`, `cmd_upgrade`).
      - Add `version` / `--version` / `-v` command reading `$(resolve_root)/VERSION`: prints `ai-workflow <version>` and exits `0`; if `VERSION` is missing or empty, prints `VERSION_ERROR: VERSION file not found` to stderr and exits `1`.
      - Update `cmd_help` to document `version` (`--version`, `-v`), all 15 `add <module>` names, and concise `PROFILES:`, `PACKS:` (11 packs), and `INSTALL:` (`./install.sh [--dry-run] [--with-hooks] [--force-backup]`) sections.
    - In `bin/project-bootstrap`:
      - Replace `readlink -f` / `readlink -m` for `REPO_ROOT` (line 8) and `RESOLVED_TARGET` (lines 191, 193) with a portable `python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))'` helper.
      - Batch the per-file destination boundary check (lines 283–301) into a single `python3` invocation over all planned `REL_PATHS` (checking both no-symlink components and resolved-parent containment inside `RESOLVED_TARGET`, exiting `6` with `BOUNDARY_VIOLATION:` on violation) so `init` does not spawn a Python subprocess per file.
    - In `bin/ai-delegate`:
      - Replace `readlink -f` (line 9) for `SCRIPT_DIR` with `python3 -c 'import os,sys; print(os.path.dirname(os.path.realpath(sys.argv[1])))' "${BASH_SOURCE[0]}"`.
  - **Portable Root `install.sh` (`chmod +x`):**
    - `#!/usr/bin/env bash` + `set -euo pipefail`; zero GNU-only commands (`readlink -f`, `readlink -m`, `sha256sum`, `sed -i`, `stat -c`). Must remain parseable by Bash 3.2 up to and including the `BASH_VERSINFO[0] >= 4` check (no `declare -A`, `${x,,}`, `mapfile`, etc. before it — verified by code review).
    - Pure-bash symlink-safe repo root resolution BEFORE any `python3` invocation (walking symlinks via POSIX `readlink` without `-f` + `cd ... && pwd -P`), followed by validation that `$REPO_ROOT/bin/ai-workflow` and `$REPO_ROOT/VERSION` exist (exiting `1` with `PREREQ_ERROR` if not).
    - Flags:
      - `--dry-run`: runs prerequisite checks + `ai-workflow sync-links --dry-run`; strictly zero filesystem writes; skips `doctor --global`. If conflicts exist, mirrors `sync-links --dry-run` (`exit 0`, prints `CONFLICT:` lines, zero writes).
      - `--with-hooks`: forwards `--with-hooks` to `sync-links` (opt-in `PreToolUse` guardrails).
      - `--force-backup`: forwards `--force-backup` to `sync-links`.
      - `--backup-dir <dir>` / `--backup-dir=<dir>`: forwards `--backup-dir <dir>` to `sync-links`.
      - `--skip-doctor`: skips post-install `ai-workflow doctor --global`.
      - `-h` / `--help`: prints usage and exits `0`.
      - Unknown option or missing flag argument: prints `USAGE_ERROR: ...` to stderr and exits `2`.
    - Preflight checks (read-only, run before any writes):
      - Required: `BASH_VERSINFO[0] >= 4` (with `brew install bash` hint for macOS), `git`, `python3` (`sys.version_info >= (3, 10)`), and `import yaml` (`PyYAML`). On any missing/incompatible prerequisite, prints `PREREQ_ERROR: ...` to stderr with actionable hint and exits `1` with zero writes to `$HOME`.
      - Optional (informational only, never fails): `just`, `make`, `jq`.
    - Sync step: invokes `AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" sync-links ${SYNC_ARGS[@]+"${SYNC_ARGS[@]}"}` (safe empty-array expansion under `set -u` on Bash 4.0–4.3). If `sync-links` exits `7` (`CONFLICT`), prints actionable hint to re-run with `--force-backup` and exits `7`.
    - Post-install verification (when not `--dry-run` and not `--skip-doctor`): runs `AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" doctor --global`. Treats exit `0` (all pass) and exit `3` (0 failures, optional-config warnings on clean machines) as success; if any other non-zero exit code occurs after links were written, prints manual recovery guidance explaining how to restore backed-up files from `<backup-dir>/<name>` via `cp -P` (and remove managed symlinks) and propagates the non-zero exit code.
    - Non-invasive `PATH` check: if `$HOME/.local/bin` is not present in `:$PATH:`, prints a copy-pasteable `export PATH="$HOME/.local/bin:$PATH"` hint without modifying `~/.bashrc`, `~/.zshrc`, or `~/.profile`.
    - Never invokes `gentle-ai` or modifies `~/.gentle-ai/state.json`.
  - **Root `README.md`:**
    - Concise, scannable onboarding document (`<= 220` lines) covering:
      - Value proposition & supported agents (`Antigravity`, `Claude Code`).
      - Prerequisites (`Linux` or `macOS` with `Bash >= 4` via `brew install bash`, `git`, `python3 >= 3.10`, `PyYAML`; optional `just`, `make`, `jq`).
      - Quickstart (`git clone` → `./install.sh` / `./install.sh --with-hooks` → `ai-workflow init`).
      - Bootstrap profiles (`minimal`, `standard`, `full`) and entry modes (`greenfield`, `in-progress`, `legacy`) summary table.
      - Domain & language packs table (all 11 packs) and all 15 `ai-workflow add <module>` modules.
      - Core CLI commands reference (including `version`, `help`, `doctor`, `upgrade`, `sync-links`).
      - Opt-in mechanical guardrails (`--with-hooks`), manual backup rollback (`~/.ai-setup-backup/sync-links-*/` via `cp -P`), and verification (`bash tests/run_all.sh`).
      - Zero literal secrets (passes `secret_scan.scan_file()`).
  - **Governance (`AGENTS.md`):**
    - Add `install.sh` to `## High-Risk Surfaces`.
    - Add `bash -n install.sh` to `## Commands` (`Lint / Format Check`).
    - Add to `## Boundaries` (`Never:`): running live `install.sh` against the real `$HOME` from an agent (agents may only run `install.sh` with `--dry-run` or with `HOME` pointed at a throwaway directory).
  - **E2E Validation Suite (`tests/test_e2e_fixtures.sh`):**
    - 100% offline, fail-fast guard verifying `ISO_HOME` is under `TMP_BASE` and `!= REAL_HOME`, with `AI_WORKFLOW_ROOT`, `XDG_CONFIG_HOME`, and `AI_WORKFLOW_ENFORCE` explicitly unset during fixture runs, and local git author configured per fixture repo.
    - Covers `S17.1`–`S17.5` across 4 realistic fixtures (API Serverless, RN/Expo, Monorepo, IaC/Cloud/K8s) and asserts total suite wall-clock runtime `SECONDS < 30`.
    - Register `bash tests/test_e2e_fixtures.sh` in `tests/run_all.sh` (in T1) and `bash -n install.sh` in `tests/run_all.sh` (in T2a), and record Block 4 in `CHANGELOG.md` (in T3b).
- **Out of Scope:**
  - Bumping `VERSION` (remains `3.1.0` until an explicit release bump is requested).
  - Network installs (`curl | sh`), package-manager installs (`brew`/`apt`), or modifying user shell rc files (`~/.bashrc`/`~/.zshrc`).
  - Modifying `GLOBAL_RULES.md`, `rules/*.md`, `plugins/sdlc-studio/skills/**`, or `hooks/pre-tool-guard.py`.

---

## 3. Acceptance Criteria (Falsifiable)

- **`S17.1` (Root `README.md` Completeness, Budget & Secret Hygiene):**
  - **Given:** Root `README.md`.
  - **When:** Inspecting line count, required headings/keywords, and running `bin/lib/secret_scan.scan_file()` on `README.md`.
  - **Then:**
    - `README.md` exists at repo root and is `<= 220` lines.
    - Contains sections/references for: prerequisites (`Bash >= 4`, `brew install bash`, `python3`, `PyYAML`), quickstart (`./install.sh`), all 3 profiles (`minimal`, `standard`, `full`), all 11 packs (`core`, `lang-ts`, `lang-python`, `lang-go`, `lang-java`, `api`, `web`, `mobile`, `data`, `infra`, `ai-app`), all 15 `add` modules, `--with-hooks`, manual backup rollback (`~/.ai-setup-backup/`), and `bash tests/run_all.sh`.
    - `secret_scan.scan_file()` returns `0` findings.

- **`S17.2` (Portable `install.sh` Behavior, Idempotency, Conflict Guard & Prerequisite Checks):**
  - **Given:** `install.sh` at repo root and isolated `ISO_HOME` directories (verified `!= REAL_HOME`).
  - **When:** Executing `bash -n install.sh` and running `install.sh` across: (a) `--help`, (b) `--unknown-flag`, (c) `--dry-run` (clean & with conflict), (d) clean live install, (e) second live install (idempotency), (f) conflicting non-symlink `~/.gemini/GEMINI.md` without and with `--force-backup --backup-dir <dir>`, (g) `--with-hooks`, (h) missing `python3` shim, Python `< 3.10` shim, and missing `PyYAML` shim, and (i) symlinked `install.sh` invoked from another directory.
  - **Then:**
    - `bash -n install.sh` exits `0`; `install.sh` contains zero occurrences of `readlink -f`, `readlink -m`, `sha256sum`, `sed -i`, or `stat -c`.
    - (a) `--help` exits `0` and prints usage; (b) `--unknown-flag` exits `2` with `USAGE_ERROR` on stderr.
    - (c) `--dry-run` on clean `ISO_HOME` exits `0` and leaves `$ISO_HOME` empty (0 files/dirs created); `--dry-run` with a conflicting `~/.gemini/GEMINI.md` exits `0`, prints `CONFLICT:`, and leaves the file byte-identical.
    - (d) Clean live install exits `0`, creates symlinks in `$ISO_HOME/.local/bin/{ai-workflow,ai-delegate,project-bootstrap}` and `$ISO_HOME/.gemini/GEMINI.md` plus `$ISO_HOME/.claude/CLAUDE.md`, prints `export PATH="$HOME/.local/bin:$PATH"` when `$ISO_HOME/.local/bin` is absent from `PATH`, and does NOT create `~/.bashrc` or `~/.zshrc`.
    - (e) Second live install exits `0` and outputs `STATUS: OK (0 changes)`.
    - (f) Conflicting `~/.gemini/GEMINI.md` without `--force-backup` exits `7` (`CONFLICT`) without overwriting; re-running with `--force-backup --backup-dir "$ISO_HOME/bak"` exits `0`, backs up the original file under `$ISO_HOME/bak/GEMINI.md`, and replaces it with the managed symlink.
    - (g) `--with-hooks` exits `0` and writes valid JSON hooks to `$ISO_HOME/.claude/settings.json` and `$ISO_HOME/.gemini/config/hooks.json`.
    - (h) Missing `python3`, Python `< 3.10` shim, and missing `PyYAML` shim each exit `1` with `PREREQ_ERROR` on stderr and zero writes to `$ISO_HOME`.
    - (i) Symlinked `install.sh` invoked from outside the repo resolves the real repo root and passes `--dry-run` (`exit 0`).

- **`S17.3` (`bin/ai-workflow`, `bin/project-bootstrap` & `bin/ai-delegate` Portability, Help & Version):**
  - **Given:** Working tree copied (excluding `.git`) into `$TMP_BASE/custom-clone/ai-workflow` with `AI_WORKFLOW_ROOT` and `XDG_CONFIG_HOME` unset, plus a symlink pointing to `bin/ai-workflow`.
  - **When:** Running `help`, `version`, `--version`, `-v`, `prompts resolve reviewer/adversarial-diff-review`, and `HOME="$ISO_HOME" ... sync-links --dry-run` via the symlinked binary; plus testing `version` on a copy with `VERSION` removed.
  - **Then:**
    - `grep -cE 'readlink -[fm]' bin/ai-workflow bin/project-bootstrap bin/ai-delegate` equals `0` for all three files.
    - `version`, `--version`, and `-v` exit `0` and print `ai-workflow <VERSION>` matching `VERSION`; with `VERSION` missing, `version` exits `1` with `VERSION_ERROR` on stderr.
    - `help` exits `0` and lists `version`, all 15 `add` modules, `PROFILES:`, `PACKS:`, and `./install.sh`.
    - `sync-links --dry-run` (with `HOME="$ISO_HOME"`) and `prompts resolve` via the symlinked binary resolve targets from the resolved real path of `$TMP_BASE/custom-clone/ai-workflow` (not `$HOME/.config/ai-workflow`) and exit `0`.

- **`S17.4` (Real-Fixture E2E Validation — API Serverless, RN/Expo, Monorepo, IaC):**
  - **Given:** Four isolated git fixtures created in `$TMP_BASE` using `ISO_HOME` installed via `install.sh`, with `AI_WORKFLOW_ROOT`, `XDG_CONFIG_HOME`, and `AI_WORKFLOW_ENFORCE` unset.
  - **When:** Running the full CLI lifecycle (`init`, `add`, `new-spec`, `status`, `doctor --project --json`, `upgrade`, and `pre-tool-guard.py` for IaC) on each fixture.
  - **Then:**
    - **API Serverless (`in-progress`, GitHub remote):** `init --yes` selects `minimal`, `[core,lang-ts,api,data,ai-app]`, wires `pnpm run` in `justfile`, omits `biome.json`/`docker/ts.Dockerfile`/`Makefile`; `add ci` creates `.github/workflows/ci.yml` only; `add api-contracts` + `add ai-app` install expected exports and are idempotent; `new-spec add-webhooks` creates `Status: Draft` spec; `status` exits `0`; `doctor --project --json` parses as valid JSON with `summary.fail == 0`; `upgrade --dry-run` exits `0`.
    - **RN/Expo (`in-progress`, GitHub remote):** `init --yes` selects `minimal` (`<= 10` files), `[core,lang-ts,mobile]` (NO `web`), wires `yarn run` in `justfile`, omits `perf/lighthouserc.json`/`docker/ts.Dockerfile`/`biome.json`; `add mobile` installs all 6 mobile exports; `status` exits `0`; `doctor --project --json` has `summary.fail == 0`; `upgrade` preserves user-customized `AGENTS.md` byte-identically.
    - **Monorepo (`in-progress`, GitLab remote):** `init --profile standard --yes` detects `[core,lang-python,lang-ts,api,web,data]` + `monorepo` trait, emits `.gitlab-ci.yml` only (NO `.github/workflows/ci.yml`), omits `Makefile`, and creates all 4 language Docker files (`docker/python.Dockerfile`, `docker/python.dockerignore`, `docker/ts.Dockerfile`, `docker/ts.dockerignore`); `add docker` reports `Done: 0 created, 0 overwritten, 4 preserved.` leaving all 4 files byte-identical; `add sre` installs SRE docs; `status` exits `0`; `doctor --project --json` has `summary.fail == 0`.
    - **IaC / Cloud / K8s (`legacy` via `k8s/`, GitHub remote):** `init --profile standard --task-runner make --yes` detects `legacy` entry mode and `[core,infra]`, preserves the fixture's existing `infra/main.tf` byte-identically (`[SKIP]`), and emits `Makefile` only (NO `justfile`) with `tofu` recipes; `add k8s-gitops`, `add cloud-aws`, `add toolchain` install expected files; `hooks/pre-tool-guard.py --agent claude` (with `AI_WORKFLOW_ENFORCE` unset) exits `0` with JSON `hookSpecificOutput.permissionDecision == "deny"` for `tofu apply -auto-approve` (`IAC_APPLY_FORBIDDEN`) and `kubectl apply -f k8s/` (`CLOUD_MUTATION_FORBIDDEN`), and `"allow"` for `tofu plan` and `kubectl get pods`; `status` exits `0`; `doctor --project --json` has `summary.fail == 0`.

- **`S17.5` (Zero Global Context Regression, Runtime Budget & Full Suite Zero Side Effects):**
  - **Given:** Baseline commit `8c2bc06`.
  - **When:** Running `bash tests/test_e2e_fixtures.sh`, `bash tests/run_all.sh`, `python3 -B tests/verify_budgets.py`, and `git diff --quiet 8c2bc06..HEAD -- GLOBAL_RULES.md rules/ plugins/sdlc-studio/skills/`.
  - **Then:** All commands exit `0`; `tests/test_e2e_fixtures.sh` asserts `SECONDS < 30`; `run_all.sh` passes `S13.4` zero-side-effect check; global rule footprint remains strictly `+0` B (Antigravity `4666 B`, Claude `4823 B`).

---

## 4. Non-Functional Requirements (NFRs)

- **Portability:** `install.sh`, `bin/ai-workflow`, `bin/project-bootstrap`, and `bin/ai-delegate` run on Linux and macOS (Bash >= 4) without GNU-only coreutils flags (`readlink -f`, `readlink -m`, `sha256sum`, `sed -i`, `stat -c`).
- **Security:** `install.sh` is a High-Risk Surface in `AGENTS.md`, never executes remote code, never mutates shell rc files, never overwrites existing files without `--force-backup`, and never invokes `gentle-ai`; `README.md` passes `secret_scan.scan_file()` with `0` findings.
- **Performance & Context Budget:** Global rule footprint change vs `8c2bc06` is strictly `+0` bytes; `tests/test_e2e_fixtures.sh` runs 100% offline in `< 30s` (asserted via `SECONDS`).

---

## 5. Rollback

- **Repository rollback:** Revert the Block 4 slice commits cleanly via `git revert <T1>^..<T3b>` (additive files `README.md`, `install.sh`, `tests/test_e2e_fixtures.sh` are removed and `bin/ai-workflow`, `bin/project-bootstrap`, `bin/ai-delegate`, `AGENTS.md`, `tests/run_all.sh`, `CHANGELOG.md` return to baseline `8c2bc06`).
- **User `$HOME` rollback:** If a user ran `install.sh --force-backup` and wants to restore prior files, remove the managed symlinks and copy each saved file from `~/.ai-setup-backup/sync-links-*/<name>` (or custom `--backup-dir`) back over its original location via `cp -P` (documented in `README.md` and printed on post-sync `doctor` failure).
