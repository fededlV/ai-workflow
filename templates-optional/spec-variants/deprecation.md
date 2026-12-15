# Deprecation Specification: `<change-slug>`

- **Change ID:** `<change-slug>`
- **Type:** `deprecation`
- **Tier:** `Tier 2 | Tier 3`
- **Surfaces:** `<deprecated path globs>`
- **Status:** `Draft`
- **Approved By:** `<pending>`
- **Approval Date:** `<pending>`
- **Review Gate:** `auto`
- **Baseline Commit:** `<baseline-commit>`
- **Created:** `<date>`

---

## 1. Target & Replacement

- **Deprecated capability / API:** `<name and paths>`
- **Replacement path:** `<migration guide or replacement endpoint>`
- **Sunset date:** `<YYYY-MM-DD>`

## 2. Deprecation & Decommission Steps

1. Emit deprecation warnings / `Sunset` + `Deprecation` headers.
2. Verify zero active callers via telemetry/logs before removal.
3. Remove code, tests, docs, secrets, DNS, and monitors cleanly; record ADR.

## 3. Acceptance Criteria (Deterministic & Falsifiable)

- **`S1.1`:**
  - **Given:** Callers invoking the deprecated surface before sunset.
  - **When:** Requests execute or removal slice lands after sunset.
  - **Then:** Deprecation notice is emitted cleanly before sunset; after removal, zero dead references remain and full test suite passes.

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | <Reduced surface / no regression> |
| **Security** | <Revoke unused credentials & permissions> |
| **Accessibility** | <N/A or unchanged> |
| **Privacy/PII** | <Purge/archive retired data per retention> |
| **Availability** | <Graceful sunset window communicated> |
| **Cost** | <Decommission unused infra resources> |
| **Compatibility** | <Follows SemVer breaking-change policy> |
