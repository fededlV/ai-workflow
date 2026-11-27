# Specification: `008-devops-ci-containers-and-dev-env`

- **Change ID:** `008-devops-ci-containers-and-dev-env`
- **Status:** `Approved` (by `fede`, `2026-11-27`)
- **Tier:** `Tier 3` (Security-critical CI/CD token permissions, hardened container/devcontainer sandbox boundaries, and cross-vendor review required by roadmap governance)
- **Surfaces:** `packs/core/**`, `packs/lang-python/**`, `packs/lang-ts/**`, `packs/lang-go/**`, `packs/lang-java/**`, `prompts/reviewer/devops-container-review.md`, `prompts/README.md`, `GLOSSARY.md`, `tests/test_devops_templates.sh`, `tests/test_t2_ai_delegate.sh`, `tests/run_all.sh`
- **IDs Covered:** `C-02`, `C-06`, `C-07`, `B-05`, `B-09`, `E-04` (partial)
- **Target Release:** `v3.0`
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md` (`Accepted`), `docs/adr/0003-unified-command-contract-task-runner.md` (`Accepted`), `docs/adr/0005-agent-execution-sandbox-devcontainer.md` (`Accepted`)

---

## 1. Problem & Objective

`ai-workflow` lacks reproducible devcontainer sandboxes, hardened container templates, reusable CI/CD pipelines, and automated SemVer/CHANGELOG release templates (`B-05` Platform/DevOps and `B-09` Release Manager roles).

**Objective:** Deliver (a) namespaced reproducible devcontainer + linter templates per language pack (`C-02`), (b) hardened multi-stage Dockerfile templates (`C-07`), (c) reusable **both** GitHub Actions and GitLab CI pipelines (**OQ-1 Accepted**) executing the 10-verb Command Contract (`make` fallback / SHA-pinned `just`, **OQ-4 Accepted**) (`C-06`), and (d) `release-please` SemVer/CHANGELOG automation + pack-scoped `sdlc-devops-and-ci` skill (`+0` global footprint) + read-only `reviewer/devops-container-review` prompt.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Dev Env & Agent Sandbox (`C-02`):**
    - Shared `.editorconfig` in `packs/core/files/.editorconfig`.
    - Strict JSON (no JSONC comments) namespaced devcontainers: `packs/lang-python/files/.devcontainer/python/devcontainer.json` and `packs/lang-ts/files/.devcontainer/ts/devcontainer.json` (plus linter configs: `ruff.toml`, `biome.json`).
    - Hard sandbox invariants enforced statically: non-root `remoteUser`, digest-pinned base image, zero mounts of `$HOME`, `.ssh`, `.aws`, `.config/gh`, or `/var/run/docker.sock`, zero `workspaceMount` escapes, zero `runArgs` with `-v`/`--mount`/`--privileged`/`--network=host`, zero `${localEnv:HOME}` or `${localEnv:*_TOKEN}` in `containerEnv`/`remoteEnv`, zero `initializeCommand`, and zero `docker-outside-of-docker` feature.
  - **Hardened Containers (`C-07`):**
    - Four namespaced multi-stage `Dockerfile` + matching `.dockerignore` templates (`packs/lang-python/files/docker/python.Dockerfile`, `packs/lang-ts/files/docker/ts.Dockerfile`, `packs/lang-go/files/docker/go.Dockerfile`, `packs/lang-java/files/docker/java.Dockerfile` and corresponding `docker/<lang>.dockerignore`).
    - Every Dockerfile has: multi-stage `AS`, real `@sha256:[0-9a-f]{64}` digest-pinned `FROM` (updatable via Renovate digest pinning), non-root `USER`, exec-form `HEALTHCHECK CMD ["..."]` with zero `curl`/`wget` calls, `LABEL org.opencontainers.image.*`, and zero `ENV`/`ARG` secret tokens (`PASSWORD|SECRET|TOKEN|API_KEY|PRIVATE_KEY`).
    - Every matching `.dockerignore` excludes `.git`, `.env*`, `*.pem`, `*.key`.
  - **CI/CD & Release (`C-06`, `B-05`, `B-09`):**
    - Both **GitHub Actions** (`packs/core/files/.github/workflows/ci.yml`) and **GitLab CI** (`packs/core/files/.gitlab-ci.yml`) per **OQ-1 Accepted** (filtered by `ci_provider` in `.ai-workflow.yml`). Exact 9-stage command mapping (stub `Makefile` recipes intentionally `exit 1` until project configures them):
      1. `lint` → `make lint`
      2. `test` → `make test`
      3. `scan` → `make scan`
      4. `build` → `make build`
      5. `sbom` → Syft CycloneDX SBOM generation (Stage 2 DevSecOps hook)
      6. `sign` → Cosign OIDC keyless image signing (Stage 2 DevSecOps hook)
      7. `deploy-preview` → preview environment deploy step (PR/MR scoped)
      8. `e2e` → `make e2e`
      9. `promote` → `make release` (human-gated production promotion)
    - GitHub Actions: 9 jobs chained via exact linear `needs:` DAG (`test`→`lint` → `scan` → `build` → `sbom` → `sign` → `deploy-preview` → `e2e` → `promote`), all `uses:` pinned to 40-hex commit SHAs, top-level `permissions: { contents: read }`, job-scoped `id-token: write` / `attestations: write` / `packages: write` on `sbom`/`sign`, zero `pull_request_target`, and `promote` job targeting `environment: production` (with inline comment documenting mandatory GitHub Protected Environment required reviewers).
    - GitLab CI: 9 ordered `stages:`, `promote` job with `when: manual`, `allow_failure: false`, and `environment: { name: production }` (documenting Protected Environment).
    - SemVer/CHANGELOG automation via **`release-please`**: `packs/core/files/release-please-config.json` and `packs/core/files/.release-please-manifest.json`.
  - **Pack-Scoped Skill & Prompt:**
    - Pack-scoped skill `packs/core/skills/sdlc-devops-and-ci/SKILL.md` (`<= 40` lines, `+0` global skills/rules, copied into projects by `007` pack bootstrap, validated by `validate_schemas.py --packs`).
    - Read-only prompt `prompts/reviewer/devops-container-review.md` (`v1`, `<= 60` lines, enforced `plan` mode via `ai-delegate`). *(Golden eval set optional/deferred to future Prompt Retro).*
  - Add glossary terms to `GLOSSARY.md`: `Agent Execution Sandbox`, `Immutable Artifact Promotion`, `OCI Hardened Image`.
- **Out of Scope:**
  - Cloud provider IaC modules (covered by `specs/010-cloud-iac-and-finops`).
  - Automatic `git push`, unattended production deploys, or running live Docker/network/Trivy builds inside `tests/run_all.sh` (optional `AI_WORKFLOW_DOCKER_CHECK=1` opt-in only).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- Both Antigravity and Claude Code discover `sdlc-devops-and-ci` inside initialized projects (`.agents/skills/` and `.claude/skills/`, `+0` global footprint) and delegate read-only container/CI audits to `reviewer/devops-container-review` (`plan` mode).
- All tests in `tests/test_devops_templates.sh` run 100% offline using `python3`, `jq`, and `PyYAML` (no `docker buildx`, `hadolint`, `mise`, `devcontainer`, or `trivy` binaries required).

---

## 4. Acceptance Criteria (Falsifiable)

- **`S8.1` (Hardened Dockerfile Static Checks — Positive + Negative):**
  - **Given:** All `packs/lang-*/files/docker/*.Dockerfile` (`>= 4` files) and matching `*.dockerignore`.
  - **When:** `bash tests/test_devops_templates.sh` runs.
  - **Then:** Exits `0`; every Dockerfile passes multi-stage `AS`, `@sha256:[0-9a-f]{64}` digest-pinned `FROM`, non-root `USER`, exec-form `HEALTHCHECK CMD ["..."]` with no `curl`/`wget`, `LABEL org.opencontainers.image.*`, matching `.dockerignore` (`.git`, `.env*`, `*.pem`, `*.key`), and zero `ENV`/`ARG` secret tokens. Negative fixture (missing non-root `USER` or unpinned `:latest` `FROM`) fails validator.
- **`S8.2` (Devcontainer Sandbox Isolation — Positive + Negative):**
  - **Given:** All `packs/lang-*/files/.devcontainer/*/devcontainer.json` (`>= 2` strict JSON files).
  - **When:** Validated by `jq` and Python in `tests/test_devops_templates.sh`.
  - **Then:** Valid strict JSON, non-root `remoteUser`, and zero forbidden host exposures (`$HOME`, `.ssh`, `.aws`, `.config/gh`, `/var/run/docker.sock`, `workspaceMount` escape, `runArgs` `-v`/`--mount`/`--privileged`/`--network=host`, `${localEnv:HOME}`, `${localEnv:*_TOKEN}`, `initializeCommand`, `docker-outside-of-docker`). Negative fixture with `/var/run/docker.sock` or `--privileged` fails validator.
- **`S8.3` (CI Pipeline Templates Syntax, DAG Order, Permissions & Human Gate — Positive + Negative):**
  - **Given:** `packs/core/files/.github/workflows/ci.yml`, `packs/core/files/.gitlab-ci.yml`, and `packs/core/files/release-please-config.json`.
  - **When:** Parsed with PyYAML (handling YAML 1.1 `on` → `True` key) and `jq` in `tests/test_devops_templates.sh`.
  - **Then:** Valid YAML/JSON; GitHub Actions defines all 9 jobs in exact linear `needs:` chain, 40-hex SHA-pinned actions, top-level `permissions: contents: read`, job-scoped `id-token: write`, `attestations: write`, and `packages: write`, zero `pull_request_target`, and `environment: production` on `promote`; GitLab CI defines all 9 ordered `stages:` and `promote` with `when: manual` + `allow_failure: false`. Negative fixtures with tag-pinned `uses: actions/checkout@v4` or `pull_request_target` fail validator.
- **`S8.4` (Pack Skill & Prompt Compliance):**
  - **Given:** `packs/core/skills/sdlc-devops-and-ci/SKILL.md` (`<= 40` lines) and `prompts/reviewer/devops-container-review.md` (`<= 60` lines).
  - **When:** `python3 tests/validate_schemas.py`, `python3 tests/verify_budgets.py`, and `bash tests/test_t2_ai_delegate.sh` run.
  - **Then:** All exit `0` with zero prose duplication, `+0` global rule bytes, and `ai-delegate` enforcing `--permission-mode plan` on `reviewer/devops-container-review`.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules and **`+0` global skills** (`sdlc-devops-and-ci` is pack-scoped inside `packs/core/skills/`).
- **Security:** Non-root containers, 64-hex SHA256 digest-pinned bases, zero host credential/socket mounts in devcontainers, least-privilege CI tokens, manual production promotion gates.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: security + delivery/env (misconfigured CI permissions or devcontainer mounts could expose host credentials)`. Mitigated by static positive + negative assertions in `tests/test_devops_templates.sh` and Tier 3 cross-vendor adversarial review.
- **Rollback:** Revert pack template and prompt commits; zero host or live CI state is mutated.
- **Tests to add/update (`tests/`):**
  - `tests/test_devops_templates.sh`: offline static validation of `S8.1`–`S8.3` with negative fixtures; registered in `tests/run_all.sh`.
  - `tests/test_t2_ai_delegate.sh`: asserts `--permission-mode plan` for `reviewer/devops-container-review` (`S8.4`).

---

## 7. Open Questions

- None blocking (**OQ-1** and **OQ-4** resolved `2026-11-27`).
