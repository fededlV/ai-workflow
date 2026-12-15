# Audit Specification: `<change-slug>`

- **Change ID:** `<change-slug>`
- **Type:** `audit` (Read-Only Analysis)
- **Tier:** `Tier 2 | Tier 3`
- **Surfaces:** `<audited path globs>`
- **Status:** `Draft`
- **Approved By:** `<pending>`
- **Approval Date:** `<pending>`
- **Review Gate:** `auto`
- **Baseline Commit:** `<baseline-commit>`
- **Created:** `<date>`

---

## 1. Audit Scope & Axes

- **Target:** `<repository / subsystem>`
- **Axes:** Architecture, Tech Debt, Security/AppSec, Dependencies, Infrastructure, Observability, Tests, Documentation.

## 2. Read-Only Boundary

- Zero production source edits during audit; output is a prioritized remediation backlog (Impact x Effort x Risk).

## 3. Acceptance Criteria (Deterministic & Falsifiable)

- **`S1.1`:**
  - **Given:** Target repository at baseline commit.
  - **When:** Read-only audit executes across all declared axes.
  - **Then:** Every finding includes `file:line`, severity (`Critical|High|Medium|Low`), evidence, and concrete remediation; `git status` shows zero source mutations.

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | <N/A: read-only audit> |
| **Security** | <Never echo secret values in report> |
| **Accessibility** | <Checked if UI in scope> |
| **Privacy/PII** | <No real PII copied into report> |
| **Availability** | <Zero runtime impact on production> |
| **Cost** | <N/A> |
| **Compatibility** | <N/A> |
