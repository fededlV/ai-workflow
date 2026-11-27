# ADR 0005: Reproducible Dev Environment & Agent Execution Sandbox (Devcontainer)

- **Date:** `2026-11-27`
- **Status:** `Accepted` (by `fede`, `2026-11-27`)
- **Related IDs:** `C-02`, `D-04`
- **Related Specs:** `specs/008-devops-ci-containers-and-dev-env/spec.md`, `specs/009-expanded-sdlc-roles/spec.md`

---

## Context

Running AI coding agents directly on the developer's Linux host exposes `$HOME`, `~/.ssh`, `~/.aws`, `~/.config/gh`, browser profiles, and unrelated repositories. While Claude Code's `permissions.deny` blocks 23 sensitive path patterns, a shell command or compromised dependency script (`npm postinstall`, `pytest` plugin) running outside a container can still read host files or exfiltrate environment variables.

Additionally, projects across Python, TypeScript, Go, and Java require reproducible toolchains without polluting the host OS. `docker` is already installed (`/usr/bin/docker`).

## Decision

Adopt a **two-tier reproducible environment & sandboxing strategy**:

1. **Standard Devcontainer Template per Pack (`.devcontainer/devcontainer.json`):**
   - Every language/domain pack ships a minimal, non-root devcontainer with pinned base image digest, language toolchain, linters/formatters, and optional DevSecOps CLIs (`gitleaks`, `semgrep`, `trivy`).
   - `.editorconfig` and stack linter configs (`ruff`, `biome`/`eslint`, `golangci-lint`, `spotless`) are included in pack templates.
2. **Opt-in Agent Execution Sandbox (Required for untrusted repos & Tier 3 execution when enabled):**
   - Inside the devcontainer, **only the project workspace** is bind-mounted. `$HOME`, `~/.ssh`, `~/.aws`, and host credential stores are **never** mounted.
   - Git signing/pushing remains on the host (human-owned), reinforcing the no-auto-push boundary.
   - Network egress restriction (allowlist for package registries only) is documented as an optional hardening profile for high-sensitivity projects.
3. **Host-local fallback:**
   - Projects not using devcontainers use `mise.toml` (or native version files `.python-version`, `.nvmrc`, `.go-version`) + `.editorconfig` while relying on Layer 1–3 hooks (`ADR 0004`) and `permissions.deny`.

## Alternatives Considered

- **Mandatory VM / Firecracker microVM for every task:** Strongest isolation, but heavy setup friction for daily local development.
- **Host-only execution relying solely on `permissions.deny`:** Insufficient against malicious build scripts or accidental shell commands outside the agent's Read/Edit tool wrappers.

## Consequences

- **Positive:** Reproducible environments across machines and CI; strong blast-radius containment when running untrusted third-party repos or autonomous builder slices; avoids installing 15+ security CLIs globally on the host.
- **Negative / Tradeoffs:** Slight startup latency and Docker disk usage; agent CLIs (`claude`, `agy`) running inside a container require forwarding only minimal API auth tokens, never full host dotfiles.
