# Specification: `<change-slug>`

- **Change ID:** `<change-slug>`
- **Tier:** `Tier 2 (Feature) | Tier 3 (Critical — specify High-Risk Surface)`
- **Surfaces:** `<comma-separated path globs covered by this spec>`
- **Product Brief:** `<docs/product-brief.md or N/A>`
- **Status:** `Draft` <!-- Change to `Approved` ONLY after explicit human sign-off -->
- **Approved By:** `<pending>`
- **Approval Date:** `<pending>`
- **Review Gate:** `auto`
- **Baseline Commit:** `<baseline-commit>`
- **Created:** `<date>`

---

## 1. Objective

<Concise statement of the problem and desired outcome.>

## 2. Assumptions & Preconditions

- `A1`: <Verified assumption or constraint>

## 3. Acceptance Criteria (Deterministic & Falsifiable)

### `S1`: <Capability Name>
- **`S1.1`:**
  - **Given:** <Precondition>
  - **When:** <Observable action>
  - **Then:** <Exact verifiable outcome, exit code, or persisted state>

## 4. Non-Functional Requirements

Every axis must specify a measurable target or `N/A` with justification:

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | <e.g., p95 <= 200ms, memory <= 128MB, or N/A: reason> |
| **Security** | <e.g., input validation, least privilege, secret hygiene> |
| **Accessibility** | <e.g., WCAG 2.2 AA, or N/A: backend-only> |
| **Privacy/PII** | <e.g., no PII in logs, retention policy, or N/A: no PII> |
| **Availability** | <e.g., graceful degradation, timeout budget> |
| **Cost** | <e.g., zero new paid infra, or estimated delta> |
| **Compatibility** | <e.g., backward compatible with vX.Y contracts> |

## 5. Risks, Edge Cases & Failure Modes

- **Risk 1:** <Failure mode and mitigation>

## 6. Boundaries & Out of Scope

- **In Scope:** <Exact boundaries>
- **Out of Scope:** <Explicit non-goals>
