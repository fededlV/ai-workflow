# ADR 0003: Unified Command Contract & Task Runner (`just` vs `make` vs `mise`)

- **Date:** `2026-11-27`
- **Status:** `Accepted` (by `fede`, `2026-11-27`)
- **Related IDs:** `A-03`, `C-02`
- **Related Specs:** `specs/001-command-contract-and-spec-nfr/spec.md`

---

## Context

Each language stack exposes different build/test/lint invocations (`pytest`, `npm test`, `go test ./...`, `mvn test`). Agents, pre-commit hooks, `ai-workflow doctor`, and CI pipelines need a single stable interface so that **local execution, hooks, and CI run the exact same commands** (local/CI parity).

Host baseline (`00-baseline.md`) verified: `make` is installed (`/usr/bin/make`); `just` and `mise` are currently absent.

## Decision

Define a **10-verb Command Contract** mandatory across all `ai-workflow`-managed repositories (declared in `AGENTS.md ## Commands` and implemented by the project's task runner):

| Verb | Purpose | Required in Core? |
| :--- | :--- | :--- |
| `setup` | Install deps / bootstrap local dev env | Yes |
| `lint` | Static analysis & style checks (non-mutating) | Yes |
| `fmt` | Format check (or auto-format with `fmt-fix`) | Yes |
| `test` | Full automated test suite | Yes |
| `test-diff` | Fast targeted tests + diff coverage/mutation check | Recommended |
| `build` | Compile / bundle / build artifacts | Yes |
| `scan` | Local DevSecOps checks (secrets, SAST, SCA) | Yes (graceful skip if scanner absent) |
| `e2e` | End-to-end / browser / integration suite | Pack-dependent |
| `release` | Dry-run / package release (never auto-publishes without human gate) | Pack-dependent |
| `doctor` | Project-level environment & contract check | Yes |

**Task runner recommendation:** **`just` (`justfile`) as primary recommended runner, with `Makefile` as zero-dependency fallback** (especially where `just` is not installed). `mise` is evaluated as an optional toolchain version manager alongside `just`, not as the sole required runner, so projects without `mise` still work.

## Alternatives Considered

| Option | Pros | Cons |
| :--- | :--- | :--- |
| **`just`** (Recommended primary) | Purpose-built command runner (not file-build tool), clean syntax, `.env` support, recipe args, cross-platform, self-documenting (`just --list`). | Not pre-installed on Linux (`ABSENT` on host); requires 1-binary install. |
| **`make`** (Supported fallback) | Pre-installed everywhere (`PRESENT` on host), zero extra tooling, ubiquitous in CI images. | `.PHONY` boilerplate, tab-sensitivity, awkward argument passing, shell quoting footguns. |
| **`mise tasks`** | Unifies runtime version pinning (`python`, `node`, `go`, `java`) + task running in one `mise.toml`. | Higher adoption barrier for teams not using `mise`; currently `ABSENT` on host. |

## Consequences

- **Positive:** Agents and CI pipelines call stable verbs (`<runner> lint`, `<runner> test`, `<runner> scan`) regardless of stack; zero drift between local and CI.
- **Negative / Tradeoffs:** Templates must ship both a `justfile` and `Makefile` variant (or generate the chosen one during `project-bootstrap`). **Decision recorded (OQ-4, `fede`, 2026-11-27):** `just` primary + `Makefile` zero-dependency fallback. Recipe names use hyphens (`test-diff`, `fmt-fix`) because `just` identifiers do not allow colons.
