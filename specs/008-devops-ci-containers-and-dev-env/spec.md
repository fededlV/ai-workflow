# Specification: `008-devops-ci-containers-and-dev-env`

- **Change ID:** `008-devops-ci-containers-and-dev-env`
- **Status:** `Draft`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: CI/CD pipelines, container builds, release automation, and devcontainer agent sandbox boundaries)
- **IDs Covered:** `C-02`, `C-06`, `C-07`, `B-05`, `B-09`, `E-04` (partial)
- **Target Release:** `v3.0`
- **Related ADRs:** `docs/adr/0003-unified-command-contract-task-runner.md`, `docs/adr/0005-agent-execution-sandbox-devcontainer.md`

---

## 1. Problem & Objective

`ai-workflow` v2.5 lacks reproducible dev environments, hardened container templates, reusable CI/CD pipelines, and automated SemVer releases (`B-05` Platform/DevOps and `B-09` Release Manager roles are absent).

**Objective:** Deliver (a) reproducible devcontainer + linter templates per pack (`C-02`), (b) hardened multi-stage Dockerfile templates (`C-07`), (c) reusable GitHub Actions and GitLab CI pipelines executing the Command Contract (`C-06`), and (d) automated SemVer/CHANGELOG release templates while preserving strict human authorization for `git push` and production deploys.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Dev Env & Agent Sandbox (`C-02`):** `.devcontainer/devcontainer.json` templates per pack (non-root, digest-pinned base, workspace-only bind mount — zero `$HOME`/`~/.ssh`/`~/.aws` mounts), `.editorconfig`, `mise.toml` optional variant, and per-language linter configs (`ruff`, `biome`/`eslint`, `golangci-lint`, `spotless`).
  - **Hardened Containers (`C-07`):** Multi-stage `Dockerfile` templates per pack (`python`, `node/ts`, `go`, `java`) with: digest-pinned base images (`image@sha256:...`), minimal/distroless runtime stage, non-root `USER`, `HEALTHCHECK`, `.dockerignore`, OCI labels (`org.opencontainers.image.*`), zero secrets in build layers, and `trivy image` scan step.
  - **CI/CD & Release (`C-06`, `B-05`, `B-09`):**
    - Reusable pipeline templates for **GitHub Actions** (`.github/workflows/ci.yml`) and **GitLab CI** (`.gitlab-ci.yml`) following the exact stage sequence: `lint → test → scan → build → SBOM → sign → deploy preview → e2e → promote`.
    - Immutable artifact promotion (*build once, deploy many*), trunk-based short-lived branches, preview environments per PR, feature-flag guidance, and SemVer/CHANGELOG automation (`release-please` or `changesets` template).
    - Human approval gate on `promote` / production deploy jobs (`environment: production` / `when: manual`).
  - **Skill & Prompt:** New on-demand skill `plugins/sdlc-studio/skills/sdlc-devops-and-ci/SKILL.md` (`<= 40` lines) + read-only prompt `prompts/reviewer/devops-container-review.md` (`v1`, `<= 60` lines).
- **Out of Scope:**
  - Cloud provider IaC modules (covered by `specs/010-cloud-iac-and-finops`).
  - Automatic `git push` or unattended production deploys by agents.

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- Both Antigravity and Claude Code load `sdlc-devops-and-ci` on demand when working on Dockerfiles, devcontainers, or CI pipelines, and delegate read-only reviews to `reviewer/devops-container-review` (`plan` mode).
- CI templates call the exact 10-verb Command Contract (`<runner> lint`, `<runner> test`, `<runner> scan`, `<runner> build`) so local and CI execution are identical.

**Proposed `GLOSSARY.md` additions:** `Agent Execution Sandbox`, `Immutable Artifact Promotion`, `OCI Hardened Image`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S8.1` (Hardened Dockerfile Static Checks):**
  - **Given:** All `Dockerfile` templates across `packs/lang-*/`.
  - **When:** `tests/test_devops_templates.sh` inspects each template.
  - **Then:** Every Dockerfile has multi-stage `AS`, `@sha256:` digest-pinned `FROM`, non-root `USER`, `HEALTHCHECK`, `LABEL org.opencontainers.image.*`, matching `.dockerignore`, and zero `ENV`/`ARG` secret patterns.
- **`S8.2` (Devcontainer Sandbox Isolation):**
  - **Given:** All `.devcontainer/devcontainer.json` templates.
  - **When:** Validated by `jq` and `tests/test_devops_templates.sh`.
  - **Then:** Valid JSON, `remoteUser` is non-root, and zero bind mounts reference `$HOME`, `.ssh`, `.aws`, or `.config/gh`.
- **`S8.3` (CI Pipeline Templates Syntax & Human Gate):**
  - **Given:** GitHub Actions and GitLab CI templates.
  - **When:** Parsed with Python YAML parser in `tests/test_devops_templates.sh`.
  - **Then:** Valid YAML, includes all 9 ordered stages (`lint` through `promote`), and production promotion job enforces manual human approval (`environment:` / `when: manual`).
- **`S8.4` (Skill & Prompt Compliance):**
  - **Given:** `sdlc-devops-and-ci/SKILL.md` and `prompts/reviewer/devops-container-review.md`.
  - **When:** `python3 tests/validate_schemas.py` and `python3 tests/verify_budgets.py` run.
  - **Then:** Both exit `0` with zero duplication and `+0` global rule bytes.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules; `+1` on-demand skill (pack-scoped).
- **Security:** Non-root containers, digest-pinned bases, zero host credential mounts in devcontainers, manual production promotion gates.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: security + delivery/env (misconfigured CI permissions or over-privileged GITHUB_TOKEN / Docker builds can leak credentials or publish unverified artifacts)`. Mitigated by least-privilege `permissions: contents: read` in GitHub Actions templates and Tier 3 adversarial review.
- **Rollback:** Revert pack templates and skill commits; no host or live CI state is mutated.
- **Tests to add (`tests/`):**
  - `tests/test_devops_templates.sh`: validates `S8.1`–`S8.4` (and `docker build --check` if Docker supports it).

---

## 7. Open Questions

- **OQ-1:** Priority CI provider (GitHub Actions, GitLab CI, or both from start) — tracked in `docs/roadmap/open-questions.md`.
