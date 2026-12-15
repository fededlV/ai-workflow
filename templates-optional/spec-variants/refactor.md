# Refactor Specification: `<change-slug>`

- **Change ID:** `<change-slug>`
- **Type:** `refactor`
- **Tier:** `Tier 2 | Tier 3`
- **Surfaces:** `<target path globs>`
- **Status:** `Draft`
- **Approved By:** `<pending>`
- **Approval Date:** `<pending>`
- **Review Gate:** `auto`
- **Baseline Commit:** `<baseline-commit>`
- **Created:** `<date>`

---

## 1. Objective & Invariants to Preserve

- **Target module(s):** `<paths>`
- **Behavioral invariants:** <Observable behavior that MUST NOT change>

## 2. Characterization Tests First

- **Slice T0 (Mandatory for legacy code):** Lock existing observable behavior via characterization tests before editing production logic.

## 3. Acceptance Criteria (Deterministic & Falsifiable)

- **`S1.1`:**
  - **Given:** Characterization suite green on baseline commit.
  - **When:** Refactored module runs full test + diff-coverage suite.
  - **Then:** All characterization tests pass with zero public contract regression.

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | <No regression vs baseline> |
| **Security** | <No weakened boundary checks> |
| **Accessibility** | <N/A or unchanged> |
| **Privacy/PII** | <N/A or unchanged> |
| **Availability** | <No downtime> |
| **Cost** | <No increase> |
| **Compatibility** | <100% backward compatible> |

## 5. Rollback Plan

- Revert individual `<= 400`-line refactor slice commits cleanly.
