# Specification: `012-api-data-docs-and-lifecycle`

- **Change ID:** `012-api-data-docs-and-lifecycle`
- **Status:** `Draft`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: zero-downtime DB migration contracts, PII/data retention governance, and public API breaking-change gates)
- **IDs Covered:** `C-11`, `C-12`, `C-13`, `B-07`, `B-08`, `E-04` (partial)
- **Target Release:** `v3.x`
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md`

---

## 1. Problem & Objective

1. **API & Data governance gaps (`C-11`, `B-07`):** Public APIs lack automated breaking-change detection (`oasdiff`), versioning/deprecation policies, zero-downtime (*expand-and-contract*) migration templates, periodic backup-restore testing, and PII classification/retention/deletion policies.
2. **Documentation without DoD (`C-12`, `B-08`):** Projects lack a Diátaxis structure, standard `README.md` template, and a "docs updated" review gate.
3. **Lifecycle ends at release (`C-13`):** There is no recurring maintenance cadence (dependency updates, debt review, periodic Health Audit re-runs), feature deprecation workflow, or end-of-life decommission checklist.

**Objective:** Close the remaining SDLC lifecycle phases (API/Data contracts, Diátaxis Docs + DoD, and Maintenance/Deprecation/Decommission) via pack-scoped templates, checklists, and read-only review prompts.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **API Contracts (`C-11`):** OpenAPI/AsyncAPI contract-first template, CI breaking-change check (`oasdiff` snippet in `packs/api`), API versioning & sunset header (`Sunset` / `Deprecation`) policy.
  - **Data / DBA (`C-11`, `B-07`):** Expand-and-contract zero-downtime migration template (`templates/docs/db-migration-plan.md`), periodic backup-restore drill checklist, and PII classification/retention/deletion matrix (`templates/docs/data-privacy-matrix.md`), plus read-only prompt `prompts/reviewer/data-migration-review.md` (`v1`, `<= 60` lines).
  - **Tech Writer / Docs (`C-12`, `B-08`):** Diátaxis folder skeleton (`docs/{tutorials,how-to,reference,explanation}/`), standard project `templates/README.md`, and "docs updated" verification criterion added to `prompts/reviewer/adversarial-diff-review.md` (via Prompt Retro / version bump when approved).
  - **Maintenance & End-of-Life (`C-13`):** Maintenance cadence schedule (`templates/docs/maintenance-cadence.md`: Renovate review, debt triage, quarterly Health Audit), deprecation policy, and full **Decommission Checklist** (`templates/docs/decommission-checklist.md`: shut down infra, rotate/revoke secrets, archive/purge data per retention, remove DNS & monitors, archive repo, record ADR).
- **Out of Scope:**
  - Executing live database migrations or destructive data purges from agents.

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- Both Antigravity and Claude Code use the same templates and invoke `prompts/reviewer/data-migration-review.md` in read-only `plan` mode whenever a Tier 3 change touches database schemas or migrations.
- `packs/api` wires `oasdiff` into CI; `packs/data` wires migration & PII checklists into `doctor --project`.

**Proposed `GLOSSARY.md` additions:** `Expand-and-Contract Migration`, `Diátaxis Documentation`, `Decommission Checklist`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S12.1` (Data, Docs & Lifecycle Templates):**
  - **Given:** `templates/docs/{db-migration-plan,data-privacy-matrix,maintenance-cadence,decommission-checklist}.md` and `templates/README.md`.
  - **When:** `tests/test_lifecycle_templates.sh` runs.
  - **Then:** All files exist, are non-empty, and contain mandatory sections (Expand/Migrate/Contract phases, Backup Restore verification, PII retention/deletion, Decommission steps covering infra/secrets/data/DNS/monitors/repo/ADR).
- **`S12.2` (Migration Review Prompt Schema):**
  - **Given:** `prompts/reviewer/data-migration-review.md`.
  - **When:** `python3 tests/validate_schemas.py` runs.
  - **Then:** Exits `0`, `<= 60` lines, read-only `plan` mode via `policies/role-permissions.json`.
- **`S12.3` (API Breaking-Change CI Snippet):**
  - **Given:** `packs/api/ci/openapi-diff.yml`.
  - **When:** Parsed by Python YAML validator in `tests/test_lifecycle_templates.sh`.
  - **Then:** Valid YAML referencing `oasdiff breaking` on PR diffs.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules.
- **Privacy/Compliance:** Explicit PII classification, minimization, retention, and right-to-erasure checklist built into `data-privacy-matrix.md`.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: irreversible-data (schema migrations and decommission steps can cause irreversible data loss if executed out of order)`. Mitigated by mandatory Tier 3 review, expand-and-contract phases, and human-executed decommission.
- **Rollback:** Revert template and prompt commits; zero live data touched.
- **Tests to add (`tests/`):**
  - `tests/test_lifecycle_templates.sh`: verifies `S12.1`–`S12.3`.

---

## 7. Open Questions

- None blocking.
