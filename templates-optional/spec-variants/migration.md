# Migration Specification: `<change-slug>`

- **Change ID:** `<change-slug>`
- **Type:** `migration`
- **Tier:** `Tier 3 (Critical — Data / Schema / Infrastructure Migration)`
- **Surfaces:** `<migration path globs>`
- **Status:** `Draft`
- **Approved By:** `<pending>`
- **Approval Date:** `<pending>`
- **Review Gate:** `auto`
- **Baseline Commit:** `<baseline-commit>`
- **Created:** `<date>`

---

## 1. Migration Objective & Blast Radius

- **Source -> Target:** `<old schema/framework/infra -> new>`
- **Data / State impact:** `<tables, volumes, or API contracts affected>`

## 2. Expand-and-Contract Rollback Plan

1. **Expand:** Add new schema/contract alongside old (backward compatible).
2. **Backfill & Dual-Write:** Migrate data idempotently; verify checksums/counts.
3. **Switch Reads:** Cut over with feature flag / canary verification.
4. **Contract:** Remove legacy fields only after soak window & verified backup.
5. **Rollback:** Document exact pre-contract restore command and verified backup location.

## 3. Acceptance Criteria (Deterministic & Falsifiable)

- **`S1.1`:**
  - **Given:** Pre-migration backup verified and expand migration applied in staging.
  - **When:** Both old and new application versions run against the expanded schema.
  - **Then:** Zero data loss, zero downtime, and rollback restores baseline cleanly.

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | <Migration lock time <= threshold> |
| **Security** | <Least-privilege migration credentials> |
| **Accessibility** | <N/A or unchanged> |
| **Privacy/PII** | <PII encryption & retention preserved> |
| **Availability** | <Zero-downtime expand-and-contract> |
| **Cost** | <Temporary dual-storage cost bounded> |
| **Compatibility** | <N-1 app version compatible during expand> |
