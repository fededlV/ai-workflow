# Project Agent Rules (`AGENTS.md`)

> Single source of project-specific commands, high-risk surfaces, architecture layout, and agent boundaries for **AI-Workflow v2.5**.

## Commands

Fill in the verified commands for this repository:

- **Install / Setup:** `<install-command>`
- **Test (All):** `<test-all-command>`
- **Test (Focused):** `<test-single-command>`
- **Typecheck / Schema Check:** `<typecheck-command>`
- **Lint / Format Check:** `<lint-command>`
- **Build:** `<build-command>`

## High-Risk Surfaces

Touching **any** path or domain below automatically classifies the change as **Tier 3 (Critical)**:

- Authentication, authorization, permissions, credentials, and secrets handling
- Database migrations, schema changes, or destructive data transformations
- Public API contracts, external webhooks, or shared configuration schemas
- CI/CD pipelines, deployment manifests, installers, and runtime environment scripts
- `<add-project-specific-critical-paths>`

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
  - Keep work-unit commits reviewable (`<= 400` authored changed lines) with Conventional Commits and no `Co-Authored-By` lines.
- **Ask First:**
  - Destructive database operations, production deployments, or external publishing (`git push`, PR creation, releases).
  - Modifying security/permission configs or shared environment state.
- **Never:**
  - Allow a reviewer/verifier subagent (`adversarial-verifier`) to edit source files.
  - Pass `--dangerously-skip-permissions` or `--yolo` to delegated CLI runs.
  - Commit secrets, tokens, or unverified test claims.
