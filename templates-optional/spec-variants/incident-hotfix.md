# Incident / Hotfix Specification: `<change-slug>`

- **Change ID:** `<change-slug>`
- **Type:** `incident-hotfix`
- **Tier:** `Tier 2 | Tier 3 (Expedited)`
- **Surfaces:** `<affected path globs>`
- **Status:** `Draft`
- **Approved By:** `<pending>`
- **Approval Date:** `<pending>`
- **Review Gate:** `auto`
- **Baseline Commit:** `<baseline-commit>`
- **Created:** `<date>`

---

## 1. Incident Summary & Root Cause

- **Severity:** `SEV1 | SEV2 | SEV3`
- **Symptom:** <Observed production failure / alert>
- **Root Cause:** <Verified root cause with evidence>

## 2. Minimal Containment Fix & Regression Test

- **Fix:** <Smallest reversible change restoring service>
- **Regression test:** <Failing test reproducing the exact incident before fix>

## 3. Acceptance Criteria (Deterministic & Falsifiable)

- **`S1.1`:**
  - **Given:** Reproduction test failing against baseline commit.
  - **When:** Minimal hotfix is applied and full test suite runs.
  - **Then:** Reproduction test passes, zero regressions occur, and diff stays `<= 100` lines where feasible.

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | <Restores SLO latency/error budget> |
| **Security** | <No bypassed auth or validation> |
| **Accessibility** | <N/A or unchanged> |
| **Privacy/PII** | <No PII leaked in incident logs> |
| **Availability** | <Immediate rollback command verified> |
| **Cost** | <No unapproved spend> |
| **Compatibility** | <Backward compatible hotfix> |

## 5. Follow-Up

- Schedule blameless postmortem and permanent hardening follow-up spec.
