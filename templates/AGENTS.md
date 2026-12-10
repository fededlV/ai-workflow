# Project Agent Rules (`AGENTS.md`)

> Single source of project-specific commands, high-risk surfaces, architecture layout, and agent boundaries for **AI-Workflow**.

## Commands

Unified 10-verb Command Contract (`just` primary, `make` fallback — local, hooks, and CI run the exact same verbs):

| Verb | Purpose | Command |
| :--- | :--- | :--- |
| `setup` | Install deps / bootstrap local dev env | `just setup` / `make setup` |
| `lint` | Static analysis & style checks | `just lint` / `make lint` |
| `fmt` | Format check (`fmt-fix` to auto-format) | `just fmt` / `make fmt` |
| `test` | Full automated test suite | `just test` / `make test` |
| `test-diff` | Fast targeted tests + diff coverage/mutation | `just test-diff` / `make test-diff` |
| `build` | Compile / bundle / build artifacts | `just build` / `make build` |
| `scan` | Local DevSecOps checks (secrets, SAST, SCA) | `just scan` / `make scan` |
| `e2e` | End-to-end / browser / integration suite | `just e2e` / `make e2e` |
| `release` | Dry-run / package release (human-authorized) | `just release` / `make release` |
| `doctor` | Project-level environment & contract check | `just doctor` / `make doctor` |

## High-Risk Surfaces

Touching **any** path or domain below automatically classifies the change as **Tier 3 (Critical)**:

```globs
**/auth/**
**/migrations/**
**/db/*.sql
**/db/schema.*
**/*schema*.sql
**/seed.sql
**/wrangler.toml
**/wrangler.json
**/wrangler.jsonc
**/serverless.*
**/vercel.json
**/sst.config.*
**/samconfig.toml
.github/workflows/**
.gitlab-ci.yml
Dockerfile*
infra/**
terraform/**
k8s/**
helm/**
```

- Authentication, authorization, permissions, credentials, and secrets handling
- Database migrations, schema changes, or destructive data transformations
- Public API contracts, external webhooks, or shared configuration schemas
- CI/CD pipelines, deployment manifests, installers, and runtime environment scripts

## Structure

- `src/`: Application source code
- `tests/`: Automated test suites
- `specs/`: Change specifications (`specs/<change>/{spec.md,tasks.md,handoff.md}`)
- `docs/adr/`: Architectural Decision Records (`NNNN-<slug>.md`)
- `GLOSSARY.md`: Project ubiquitous domain language

## Boundaries

- **Always:**
  - Triage every change into `Tier 1 | Tier 2 | Tier 3` using `## High-Risk Surfaces`.
  - Require `specs/<change>/spec.md` with `Status: Approved` before executing Tier 2/3 implementation tasks.
  - Keep work-unit commits reviewable (`<= 400` authored changed lines) with Conventional Commits.
  - When this repo tracks `docs/error-log.md` (or `ERRORES.md`), append an entry after resolving any non-trivial build, pipeline, infra, or runtime failure (root cause, fix, prevention; omit secrets/PII).
- **Ask First:**
  - Destructive database operations, production deployments, or external publishing (`git push`, PR creation, releases).
  - Modifying security/permission configs or shared environment state.
- **Never:**
  - Allow a reviewer/verifier subagent (`adversarial-verifier`) to edit source files.
  - Pass `--dangerously-skip-permissions` or `--yolo` to delegated CLI runs.
  - Commit secrets, tokens, or unverified test claims.
