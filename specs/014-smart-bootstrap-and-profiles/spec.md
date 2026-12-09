# Specification: `014-smart-bootstrap-and-profiles`

- **Change ID:** `014-smart-bootstrap-and-profiles`
- **Status:** `Approved` (by `fede`, `2026-12-09`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/project-bootstrap`, `bin/ai-workflow`)
- **Surfaces:** `bin/project-bootstrap`, `bin/ai-workflow`, `bin/lib/detect_packs.py`, `bin/lib/wire_tasks.py`, `bin/lib/add_module.py`, `bin/lib/upgrade.py`, `bin/lib/doctor.py`, `tests/test_smart_bootstrap.sh`, `tests/test_t3_templates.sh`, `tests/test_packs_upgrade.sh`, `tests/test_entry_modes.sh`, `tests/run_all.sh`
- **Product Brief:** `N/A (derived from empirical dogfooding on FinanceApp: finance-api serverless + finance-app React Native/Expo)`
- **Target Release:** `v3.2` (Block 1)
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md`, `docs/adr/0003-unified-command-contract-task-runner.md`
- **Created:** `2026-12-09`

---

## 1. Problem & Objective

Empirical dogfooding of `ai-workflow init --dry-run` (`v3.1.0`) against two production repositories (`finance-api` serverless TypeScript API and `finance-app` React Native/Expo mobile app) exposed five concrete usability and accuracy defects:

1. **Bootstrap noise on existing repos:** `in-progress` init proposed creating **29–43 files** at once (including Diátaxis docs, `decommission-checklist.md`, `postmortem-blameless.md`, `release-please*`, `specs/_template/*`, both `justfile` and `Makefile`, and both GitHub Actions and GitLab CI).
2. **Task runner & CI duplication:** `--task-runner just` still emitted `Makefile`; `--ci-provider` defaulted to `both` instead of inferring GitHub vs. GitLab from `git remote`.
3. **False positives & false negatives in pack detection:**
   - React Native/Expo (`finance-app`) triggered `web` because `"react"` appears in `package.json`, injecting `perf/lighthouserc.json` into a mobile app.
   - Serverless TypeScript API (`finance-api`) missed `api` and `data`, and `lang-ts` injected `docker/ts.Dockerfile` and `biome.json` into both a mobile app and a serverless API without checking for existing ESLint/Prettier configs.
   - Monorepos (`apps/*`, `services/*`, `packages/*`), IaC repos (`*.tf`, `Chart.yaml`, `kustomization.yaml`, `ansible.cfg`), and AI apps (`openai`, `@anthropic-ai/sdk`, `@google/genai`, `langchain`, Vercel `ai`) are not detected.
4. **Unwired Command Contract:** Generated `justfile`/`Makefile` always contain `TODO: ... exit 1` stubs even when `package.json`, `pyproject.toml`, or `go.mod` declare standard lint/test/build scripts.
5. **No on-demand scaffolding:** Users cannot start lean (`minimal`) and later add individual capabilities (`ci`, `docker`, `sre`, `docs`, `api-contracts`, `data-docs`, `release`, `devcontainer`, `templates`) as a project matures.

**Objective:** Make `ai-workflow init` noise-free, conflict-aware, and immediately runnable on day 1 across any project type and lifecycle stage via `--profile minimal|standard|full`, accurate stack/trait detection, safe auto-wiring of `justfile`/`Makefile`, and on-demand `ai-workflow add <module>`, with `+0` bytes added to global rules.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Bootstrap Profiles (`--profile minimal|standard|full`):**
    - `bin/project-bootstrap` accepts `--profile <minimal|standard|full>` (invalid value exits `2` `USAGE_ERROR`).
    - Default when omitted: `minimal` for `in-progress` and `legacy` modes; `standard` for `greenfield` mode.
    - **`minimal`:** Creates only operational essentials: `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `GLOSSARY.md`, one task runner (`justfile` OR `Makefile`), mode-specific entry doc (`docs/reverse-spec-report.md` for `in-progress`; `docs/legacy-health-audit.md` + `docs/characterization-test-plan.md` for `legacy`), `.ai-workflow.yml`, and domain pack skills (excluding `core` CI/DevOps skill unless `standard`/`full`). Target footprint for `in-progress` repos: `<= 10` files.
    - **`standard`:** Everything in `minimal` + `README.md` (if missing), `docs/adr/0000-template.md`, `.editorconfig`, single CI workflow (auto-detected or `--ci-provider`), `core` pack skills, core domain checklists/starters (`docs/api-contract-checklist.md`, `docs/web-quality-checklist.md`, `infra/*`), non-conflicting linter configs (`biome.json`/`ruff.toml`), and `docker/` exports ONLY when neither `mobile` nor `serverless` trait is detected.
    - **`full`:** Everything in `standard` + all remaining pack exports (SRE docs, Diátaxis docs, `release-please*`, `.devcontainer/*`, `perf/*`, `specs/_template/*`, `api-versioning-sunset.md`/`ci/openapi-diff.yml`, `data-docs`). Note: `biome.json` conflict skip applies across both `standard` and `full` when ESLint/Prettier is already configured.
  - **Single Task Runner & Auto-Detected CI Provider:**
    - `bin/project-bootstrap` emits ONLY `justfile` when `--task-runner just`, and ONLY `Makefile` when `--task-runner make`.
    - `--ci-provider` accepts `auto|both|github-actions|gitlab-ci` (default: `auto`). `auto` inspects `.git/config` / `git remote get-url origin` locally (zero network calls): URLs matching `gitlab` → `gitlab-ci`; `github.com` or fallback → `github-actions`.
  - **Accurate Pack, Trait & Monorepo Detection (`bin/lib/detect_packs.py`):**
    - Fix `mobile → web` false positive: when `react-native` or `expo` is detected, do NOT add `web` from `"react"` alone; add `web` only if an explicit web framework (`next`, `vite`, `svelte`, `vue`, `nuxt`, `@remix-run/react`, `astro`, `angular`) is present.
    - Detect `serverless` trait from files (`serverless.yml`, `serverless.ts`, `wrangler.toml`, `wrangler.jsonc`, `vercel.json`, `sst.config.ts`, `sst.config.mjs`, `samconfig.toml`) or `package.json` deps (`hono`, `elysia`, `@trpc/server`, `aws-lambda`, `@cloudflare/workers-types`, `@vercel/node`).
    - Expand `api` detection: Node/TS (`hono`, `elysia`, `@trpc/server`, `koa`, `express`, `fastify`, `@nestjs/core`), Python (`fastapi`, `flask`, `django`), Go (`gin-gonic/gin`, `labstack/echo`, `gofiber/fiber`), Java (`spring-boot-starter-web`).
    - Add `data` detection: files (`prisma/schema.prisma`, `drizzle.config.*`, `alembic.ini`, `dbt_project.yml`, `supabase/config.toml`) or deps (`prisma`, `@prisma/client`, `drizzle-orm`, `typeorm`, `mongoose`, `@supabase/supabase-js`, `sqlalchemy`, `alembic`, `kysely`).
    - Add `infra` detection: `*.tf` (root, `infra/`, `terraform/`), `Chart.yaml`, `kustomization.yaml`, `ansible.cfg`, `Pulumi.yaml`.
    - Add `ai-app` detection: deps (`openai`, `@anthropic-ai/sdk`, `anthropic`, `@google/genai`, `@google/generative-ai`, `langchain`, `@langchain/core`, `llamaindex`, `litellm`, `"ai"` in `package.json`).
    - Bounded monorepo detection: scan direct children of `apps/`, `services/`, `packages/` (depth 2, max 20 subdirs, rejecting symlinks and skipping `node_modules`/`.git`/`dist`/`build`/`.venv`).
    - Conflict-aware filtering: skip `biome.json` if target already contains `.eslintrc*`, `eslint.config.*`, `.prettierrc*`, or `prettier.config.*` (reporting `[SKIP-CONFLICT]`).
  - **Safe Task Runner Auto-Wiring (`bin/lib/wire_tasks.py`):**
    - Statically reads `package.json` (detecting `pnpm`/`yarn`/`bun`/`npm` from lockfile), `pyproject.toml`, `go.mod`, or `infra/*.tf` to wire verifiable `setup`, `lint`, `fmt`, `fmt-fix`, `test`, `build` recipes into the generated `justfile` or `Makefile`.
    - Strict anti-injection guard: validates script keys against `^[A-Za-z0-9:_-]+$` and invokes them via `<pm> run <script>` (never interpolating raw script values or executing project code). Unmatched verbs keep explicit `TODO` stubs.
  - **On-Demand Scaffolding (`ai-workflow add <module> [path] [--dry-run] [--force] [--ci-provider ...]`):**
    - New `bin/lib/add_module.py` wired into `bin/ai-workflow add`.
    - Supported modules: `ci`, `docker`, `devcontainer`, `sre`, `docs`, `api-contracts`, `data-docs`, `release`, `templates`.
    - Enforces identical symlink/path-escape preflight (`exit 6`), `--dry-run` (zero writes), non-destructive `[SKIP]` default, and `--force` backup to `~/.ai-setup-backup/`. Unknown module exits `2` (`USAGE_ERROR`).
  - **Manifest & Upgrade Compatibility:**
    - `.ai-workflow.yml` records `profile: <minimal|standard|full>`.
    - `bin/lib/upgrade.py` honors `profile` from `.ai-workflow.yml` (defaulting to `full` when absent on `3.0.x`/`3.1.x` manifests for full backward compatibility).
- **Out of Scope:**
  - Populating `packs/ai-app` or `packs/mobile` domain content (Block 3).
  - Adding `kubectl`/`helm`/cloud CLI hooks in `pre-tool-guard.py` (Block 2).
  - Modifying `GLOBAL_RULES.md`, `rules/*.md`, or global skills (`+0` B budget impact).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- `bin/lib/detect_packs.py` returns both `packs` and `traits` (e.g., `["serverless"]`, `["monorepo"]`, `["existing-eslint"]`) in `--json` and filters `--list-files` by `--profile`, `--ci-provider`, and conflict guards.
- `bin/lib/wire_tasks.py` renders `justfile` or `Makefile` deterministically from detected stack signals without executing any untrusted project files.
- `bin/lib/add_module.py` provides composable, idempotent opt-in scaffolding for teams that start with `--profile minimal` and adopt modules incrementally.
- `bin/project-bootstrap` and `bin/ai-workflow` remain the single entrypoints for both Antigravity and Claude Code.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S14.1` (Minimal Profile & Zero-Noise Brownfield Bootstrap):**
  - **Given:** Two fixture `in-progress` git repos: (a) a React Native/Expo repo (`package.json` with `"react"`, `"react-native"`, `"expo"`, `"eslint"`, `babel.config.js`, `.eslintrc.json`, GitHub remote) and (b) a serverless TypeScript API repo (`package.json` with `"hono"`, `"drizzle-orm"`, `wrangler.toml`, `src/index.ts`, GitHub remote).
  - **When:** `ai-workflow init <repo> --dry-run` runs without `--mode`, `--packs`, or `--profile`.
  - **Then:**
    - Both default to `entry_mode=in-progress` and `profile=minimal`, proposing `<= 10` files to create (zero Diátaxis docs, zero `decommission-checklist.md`, zero `release-please*`, zero `.gitlab-ci.yml`, zero `Makefile` when `--task-runner just`, zero `docker/ts.Dockerfile`, zero `biome.json`).
    - Repo (a) detects `packs=[core,lang-ts,mobile]` (NOT `web`, zero `lighthouserc.json`).
    - Repo (b) detects `packs=[core,lang-ts,api,data]` and `traits` includes `serverless`.
- **`S14.2` (Monorepo, Infra & AI-App Detection + Conflict-Aware Standard Profile):**
  - **Given:** Fixture repos for (a) a monorepo with `apps/web/package.json` (`next`) + `services/api/pyproject.toml` (`fastapi`, `openai`) + `infra/main.tf`, and (b) a TypeScript repo with `.eslintrc.json` and `package.json` (`express`).
  - **When:** `detect_packs.py <repo> --json` and `ai-workflow init <repo> --profile standard --dry-run` run.
  - **Then:**
    - Monorepo detects `[core,lang-python,lang-ts,ai-app,api,infra,web]` and `traits` includes `monorepo`; symlinks inside `apps/` or `services/` are ignored safely.
    - Repo (b) under `--profile standard` emits `[SKIP-CONFLICT]` for `biome.json`, emits `.github/workflows/ci.yml` (NOT `.gitlab-ci.yml`), emits `justfile` (NOT `Makefile`), and emits `docker/ts.Dockerfile` (since not mobile/serverless).
- **`S14.3` (Safe Auto-Wiring of Task Runner):**
  - **Given:** A fixture repo with `pnpm-lock.yaml` and `package.json` containing scripts `{"lint": "eslint .", "test": "vitest run", "build": "tsc", "evil;rm -rf /": "echo pwned"}`.
  - **When:** `ai-workflow init <repo> --profile minimal --yes` runs (for both `--task-runner just` and `--task-runner make`).
  - **Then:**
    - Generated `justfile` (or `Makefile`) wires `lint` → `pnpm run lint`, `test` → `pnpm run test`, `build` → `pnpm run build`, and `setup` → `pnpm install --frozen-lockfile`.
    - Malicious script key `"evil;rm -rf /"` is rejected and never appears in the generated file; unmapped verbs (`e2e`, `release`) remain `TODO` stubs.
- **`S14.4` (On-Demand `ai-workflow add <module>` & Security Boundaries):**
  - **Given:** A repo initialized with `--profile minimal`.
  - **When:** Running `ai-workflow add sre <repo> --dry-run`, `ai-workflow add sre <repo>`, `ai-workflow add invalid-mod <repo>`, and `ai-workflow add ci <symlink-escape-repo>`.
  - **Then:**
    - `--dry-run` exits `0` with zero filesystem writes and lists `docs/sre/*`, `docs/health-logging-contract.md`, `perf/smoke-load.js`.
    - Live `add sre` exits `0`, creates only those files, and a second run skips all existing files (`0` overwritten).
    - Unknown module exits `2` (`USAGE_ERROR`).
    - Symlink destination or path escape exits `6` (`BOUNDARY_VIOLATION`) with zero writes.
- **`S14.5` (Backward Compatibility with `upgrade` & Existing Suite):**
  - **Given:** A `3.1.0` fixture `.ai-workflow.yml` without a `profile` key, plus the full existing test suite.
  - **When:** `ai-workflow upgrade <repo> --dry-run` and `bash tests/run_all.sh` run.
  - **Then:** `upgrade` treats missing `profile` as `full` (zero regressions), `upgrade` respects explicit `profile: minimal` (does not flood minimal repos with `full` files), and `bash tests/run_all.sh` exits `0` with zero drift.

---

## 5. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | `detect_packs.py` + `project-bootstrap --dry-run` completes in `<= 500ms` on monorepos (bounded depth 2, max 20 subdirs, 64KB read cap per file). |
| **Security** | Zero code execution of target project files; strict script-key regex `^[A-Za-z0-9:_-]+$` in `wire_tasks.py`; symlink and path-traversal preflight (`exit 6`) in both `project-bootstrap` and `add_module.py`. |
| **Accessibility** | `N/A`: CLI-only tooling. |
| **Privacy/PII** | `N/A`: operates strictly on local repo metadata; zero network calls. |
| **Availability** | Graceful degradation: unreadable git config or malformed `package.json` falls back cleanly to safe defaults (`github-actions`, `TODO` stubs) without crashing. |
| **Cost** | Zero new external dependencies (stdlib Python 3 + `pyyaml` + `bash` only). |
| **Compatibility** | `+0` lines / `+0` bytes in `GLOBAL_RULES.md` and `rules/*.md`; `--profile full` preserves `v3.1.0` output; legacy `.ai-workflow.yml` without `profile` defaults to `full` in `upgrade.py`. |

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: shared contracts (changing default bootstrap profile for in-progress/legacy repos and --ci-provider default from 'both' to 'auto' may affect existing test assertions expecting v3.1 full output)`. Mitigated by keeping `--profile full` and `--ci-provider both` explicit, defaulting `upgrade.py` missing-profile manifests to `full`, and auditing/updating existing tests in `T2`–`T4`.
- **Risk:** `Risk: security (auto-wiring recipes from untrusted package.json/pyproject.toml could enable command injection into justfile/Makefile)`. Mitigated by strict allowlist regex on script keys, fixed `<pm> run <key>` templates (never embedding raw script bodies), and negative injection tests in `S14.3`.
- **Rollback:** Revert `bin/project-bootstrap`, `bin/ai-workflow`, `bin/lib/{detect_packs,wire_tasks,add_module,upgrade}.py`, and `tests/test_smart_bootstrap.sh`.
- **Tests to add (`tests/`):**
  - `tests/test_smart_bootstrap.sh`: covers `S14.1`–`S14.5` (registered in `tests/run_all.sh`).
