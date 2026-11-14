# Project Agent Rules (`AGENTS.md`)

> This file defines project-specific commands, structure, conventions, and boundaries.  
> It supplements `~/.config/ai-workflow/GLOBAL_RULES.md` and must never weaken the `Status: Approved` spec gate.

## Commands

Fill in the exact project commands below (used by Claude Code for TDD, verification, and builds):

- **Install / Setup:** `<e.g., npm ci | uv sync | go mod download>`
- **Test (All):** `<e.g., npm test | pytest | go test ./...>`
- **Test (Single / Focused):** `<e.g., npx vitest run <path> | pytest <path> -k <test>>`
- **Typecheck:** `<e.g., npx tsc --noEmit | mypy src | cargo check>`
- **Lint / Format Check:** `<e.g., npm run lint | ruff check . | golangci-lint run>`
- **Build:** `<e.g., npm run build | go build ./...>`

## Structure

Document key directories and architectural boundaries:

- `src/` or `app/`: Core application/domain logic
- `tests/`: Automated unit, integration, and e2e test suites
- `specs/`: Change specifications (`specs/<change>/{spec.md,tasks.md,handoff.md}`)
- `docs/adr/`: Architectural Decision Records (`NNNN-<slug>.md`)
- `GLOSSARY.md`: Ubiquitous domain language definitions

## Style & Conventions

- Follow SOLID, separation of concerns, and explicit module interfaces.
- Validate all external inputs at system boundaries; use typed/structured errors.
- Keep functions small, cohesive, and free of hidden global state.
- Add stack-specific idioms here: `<e.g., strict TypeScript, Pydantic v2 models, hexagonal ports/adapters>`.

## Testing

- **Default:** Test-Driven Development (Red -> Green -> Refactor) using the commands in `## Commands`.
- Assert observable behaviour through public interfaces, covering happy paths, edge cases, and failure modes.
- External services must be isolated or tested with deterministic fixtures/fakes; never hit live production endpoints in tests.

## Boundaries

- **Always:**
  - Require `specs/<change>/spec.md` with `Status: Approved` before writing implementation code.
  - Run focused tests and lint/typecheck from `## Commands` before committing each work unit.
  - Use Conventional Commits (`<= 400` changed lines per slice) without AI attribution.
- **Ask First:**
  - Adding new third-party dependencies or upgrading major framework versions.
  - Changing database schemas, public API contracts, or authentication/authorization flows.
  - Modifying CI/CD pipelines, deployment configs, or environment variable contracts.
- **Never:**
  - Commit secrets, `.env` files, credentials, or private keys.
  - Bypass or weaken tests, linters, or the `Status: Approved` spec gate.
  - Mutate or delete existing user/production data without explicit approval and a rollback plan.

## Definition of Done

- [ ] Every requirement (`S#`) in `specs/<change>/spec.md` is satisfied and verified by tests.
- [ ] All `Test`, `Typecheck`, `Lint`, and `Build` commands in `## Commands` pass with zero errors.
- [ ] Edge cases, error paths, and regressions on shared code paths are covered.
- [ ] `specs/<change>/tasks.md` and `specs/<change>/handoff.md` are updated with final status and commits.
- [ ] Architectural decisions are recorded in `docs/adr/` and saved to Engram.
