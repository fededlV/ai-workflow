# ADR 0012: Third-Party Ownership Map and Tool Contracts

- **Date:** `2026-12-21`
- **Status:** `Accepted` (approved `2026-12-21` alongside `specs/027-third-party-framework-resilience`)
- **Related Specs:** `specs/027-third-party-framework-resilience/spec.md`

---

## Context

`ai-workflow` calls five tools with their own release cycles (`claude`, `agy`, `engram`, `gentle-ai`, `codebase-memory-mcp`), and several of them write to the same directories in `$HOME`. The flags and output shapes we rely on are implicit in code and in mock-based tests, so an upgrade can break reviews or memory saves without a failing test. Nothing records which tool owns a shared path, or which vendor files we edited on purpose.

## Decision

- Record both facts as reviewed policy: `policies/tool-contracts.json` (minimum version, last tested version, read-only probes) and `policies/ownership.json` (path, owner, how it is updated, intended local edits).
- Check contracts with `ai-workflow compat`. By default it uses no tokens and a throwaway `HOME`; `--live` makes one real call per agent through `ai-delegate`.
- Let `doctor --global` report version and ownership drift as `WARN`. It never repairs anything.
- Keep upgrades, and the `tested` version that records them, in human hands, guided by a playbook.

## Alternatives Considered

- **Pin exact versions and fail on any difference:** rejected; `claude` releases patches often, so the check would fail most of the time.
- **Run the contract probes inside doctor:** rejected; it would slow down a quick health check. Doctor reads versions only.
- **Compare vendor files with our own stored hashes:** rejected; every vendor update would need a policy change. The vendor's ledger plus a list of intended edits is enough.
- **Repair drift automatically:** rejected; two tools rewriting the same file would undo each other, and `doctor` is read-only by design.

## Consequences

- **Positive:** a renamed flag or replaced symlink can be reported by name, with a remedy, before it breaks a review; each upgrade has a before/after check and a rollback.
- **Negative / Tradeoffs:** two more policy files to maintain; help-text probes do not prove behaviour, so `--live` is still needed after an upgrade; content changes to a file marked as locally patched are not reported.
