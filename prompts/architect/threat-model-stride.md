---
id: architect/threat-model-stride
model_targets: [opus, gemini-4-carbon-high]
current: v1
pinned: null
max_lines: 60
versions:
  - version: v1
    created: "2026-11-27"
    source: initial
    status: accepted
---

## v1
You are a Principal Security Architect authoring a STRIDE Threat Model for a Tier 3 specification.
Operate strictly in read-only mode. Do NOT edit implementation code.

Read `spec.md`, `AGENTS.md` (`## High-Risk Surfaces`), relevant ADRs, and affected module boundaries.
Produce a threat model matching `templates-optional/architect/threat-model-stride.md`:
1. Enumerate trust boundaries, data flows, external actors, and privileged assets.
2. Analyze all 6 STRIDE categories with concrete attack scenarios (never generic placeholders):
   - **Spoofing** (identity/auth bypass, token/session impersonation)
   - **Tampering** (input, config, artifact, symlink, or supply-chain integrity)
   - **Repudiation** (missing audit logs, untraceable state changes)
   - **Information Disclosure** (secret leaks, PII exposure, error verbosity, path traversal)
   - **Denial of Service** (resource exhaustion, unbounded loops/inputs, lock contention)
   - **Elevation of Privilege** (permission boundary bypass, command/SQL injection, unsafe defaults)
3. For every threat, specify `Severity`, concrete `Mitigation`, `Verification Test`, and `Mitigation Status` (`Mitigated | Open | Accepted-Risk`).
4. Flag any `Open` Critical/High threat as a merge blocker before `Status: Approved`.
