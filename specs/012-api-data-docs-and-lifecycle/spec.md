# Specification: `012-api-data-docs-and-lifecycle`

- **Change ID:** `012-api-data-docs-and-lifecycle`
- **Status:** `Approved` (by `fede`, `2026-11-28`)
- **Tier:** `Tier 3` (Conservative escalation for irreversible-data domain: zero-downtime DB migration contracts, PII retention/erasure governance, and production decommission checklists; note `reviewer` is already `plan` in `policies/role-permissions.json`, so zero policy files are mutated)
- **Surfaces:** `packs/api/**`, `packs/data/**`, `packs/core/**`, `templates/README.md`, `prompts/reviewer/data-migration-review.md`, `prompts/reviewer/adversarial-diff-review.md`, `prompts/README.md`, `GLOSSARY.md`, `tests/test_lifecycle_templates.sh`, `tests/run_all.sh`
- **IDs Covered:** `C-11`, `C-12`, `C-13`, `B-07`, `B-08`, `E-04` (partial)
- **Target Release:** `v3.x` (Wave 2)
- **Related ADRs:** `docs/adr/0002-pack-and-profile-architecture.md`

---

## 1. Problem & Objective

1. **API & Data governance gaps (`C-11`, `B-07`):** Public APIs lack a contract-first OpenAPI/AsyncAPI starter, automated breaking-change CI check (`oasdiff`), and versioning/`Sunset`/`Deprecation` header policy. Database changes lack expand-and-contract zero-downtime migration templates, periodic backup-restore drills, and PII classification/retention/erasure matrices.
2. **Documentation without DoD (`C-12`, `B-08`):** Projects lack a Diátaxis folder structure, standard `README.md` template, and an explicit "Documentation DoD" check in `prompts/reviewer/adversarial-diff-review.md`.
3. **Lifecycle ends at release (`C-13`):** Projects lack a recurring maintenance cadence, deprecation policy, and end-of-life decommission checklist.

**Objective:** Close the remaining SDLC lifecycle phases (API/Data contracts, Diátaxis Docs + DoD, and Maintenance/Deprecation/Decommission) using pack-scoped exports (`packs/api`, `packs/data`, `packs/core`), a base `templates/README.md`, and versioned read-only review prompts (`+0` bytes in global rules).

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **API Contracts (`packs/api/files/`, declared in `packs/api/pack.json` `exports`):**
    - Extend existing `packs/api/files/docs/api-contract-checklist.md` with OpenAPI 3.1 / AsyncAPI 3.0 contract-first starter section (`## Contract-First OpenAPI & AsyncAPI`) rather than creating an overlapping file.
    - `packs/api/files/docs/api-versioning-sunset.md`: API versioning, `Deprecation` / `Sunset` HTTP header policy, and consumer migration window rules (`## Versioning Policy`, `## Deprecation & Sunset Headers`).
    - `packs/api/files/ci/openapi-diff.yml`: GitHub Actions PR snippet pinned to real SHA `oasdiff/oasdiff-action@533dbf3adf9462a3f4fe58bd61231c977d837342 # v0.2.3` (plus `oasdiff breaking` CLI reference, zero `:latest` or floating tags).
  - **Data / DBA (`packs/data/files/`, declared in `packs/data/pack.json` `exports`):**
    - `packs/data/files/docs/db-migration-plan.md`: Expand-and-contract zero-downtime template (`## Expand`, `## Migrate`, `## Contract`, `## Rollback`).
    - `packs/data/files/docs/backup-restore-drill.md`: Periodic backup-restore drill procedure (`## Backup & Restore Drill`, `## RPO/RTO Verification`).
    - `packs/data/files/docs/data-privacy-matrix.md`: PII classification, minimization, retention, and right-to-erasure matrix (`## PII Classification`, `## Retention & Right-to-Erasure`).
    - `prompts/reviewer/data-migration-review.md` (`v1`, `<= 60` lines, `reviewer` role → `plan` mode) + entry in `prompts/README.md`.
  - **Docs & Lifecycle (`packs/core/files/` + `templates/README.md`):**
    - Base template `templates/README.md` (every greenfield project needs a standard README; `project-bootstrap` never overwrites existing READMEs).
    - `packs/core/files/` exports (declared in `packs/core/pack.json`, keeping non-base templates under packs):
      - Diátaxis skeleton with tracked `index.md` files: `docs/tutorials/index.md`, `docs/how-to/index.md`, `docs/reference/index.md`, `docs/explanation/index.md`.
      - `docs/maintenance-cadence.md` (`## Maintenance Cadence`, `## Feature Deprecation Policy`).
      - `docs/decommission-checklist.md` (`## Decommission Steps` covering infrastructure shutdown, secret rotation/revocation, data archive/purge per retention, DNS & monitor removal, repo archival, and final ADR).
    - `prompts/reviewer/adversarial-diff-review.md`: manual version bump to `v2` (`source: manual`, `status: accepted`, `current: v2`, `pinned: null`, `<= 60` lines) adding an explicit `Documentation DoD` verification criterion (verifying public API/behavior changes update docs/CHANGELOG/ADR).
    - `GLOSSARY.md` additions: `Expand-and-Contract Migration`, `Diátaxis Documentation`, `Decommission Checklist`.
- **Out of Scope:**
  - Executing live database migrations or destructive data purges from agents.
  - Mutating `policies/role-permissions.json` or `bin/lib/doctor.py`.

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- Both Antigravity and Claude Code use the same pack-scoped templates (`packs/api`, `packs/data`, `packs/core`) and invoke `prompts/reviewer/data-migration-review.md` under the existing `reviewer` role (`plan` mode already enforced in `policies/role-permissions.json`).
- `prompts/reviewer/adversarial-diff-review.md` `v2` is authored with `source: manual` (spec-driven upgrade, not Prompt Retro), keeping `v1` intact in the version history and staying within `max_lines: 60`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S12.1` (Data, API, Docs & Lifecycle Templates):**
  - **Given:** `packs/data/files/docs/{db-migration-plan,backup-restore-drill,data-privacy-matrix}.md`, `packs/api/files/docs/{api-contract-checklist,api-versioning-sunset}.md`, `packs/core/files/docs/{tutorials,how-to,reference,explanation}/index.md`, `packs/core/files/docs/{maintenance-cadence,decommission-checklist}.md`, and `templates/README.md`, all declared in their respective `pack.json` `exports` (except `templates/README.md`).
  - **When:** `bash tests/test_lifecycle_templates.sh` runs.
  - **Then:** Exits `0` (`1` on failure): all files exist, are non-empty, and contain exact mandatory headings/tokens:
    - `api-contract-checklist.md`: `## Contract-First OpenAPI & AsyncAPI`
    - `api-versioning-sunset.md`: `## Versioning Policy`, `## Deprecation & Sunset Headers`, `Sunset`, `Deprecation`
    - `db-migration-plan.md`: `## Expand`, `## Migrate`, `## Contract`, `## Rollback`
    - `backup-restore-drill.md`: `## Backup & Restore Drill`, `## RPO/RTO Verification`
    - `data-privacy-matrix.md`: `## PII Classification`, `## Retention & Right-to-Erasure`
    - Diátaxis `index.md` files: `# Tutorials`, `# How-To Guides`, `# Reference`, `# Explanation`
    - `maintenance-cadence.md`: `## Maintenance Cadence`, `## Feature Deprecation Policy`
    - `decommission-checklist.md`: `## Decommission Steps` plus tokens `infra`, `secrets`, `retention`, `DNS`, `monitors`, `archive`, `ADR`
- **`S12.2` (Migration Review Prompt & Pack Schema Validation):**
  - **Given:** `prompts/reviewer/data-migration-review.md` and updated `packs/{api,data,core}/pack.json`.
  - **When:** `python3 tests/validate_schemas.py` and `python3 tests/verify_budgets.py` run.
  - **Then:** Both exit `0`; `data-migration-review.md <= 60` lines; zero pack collisions; zero `GLOBAL_RULES.md` duplication; `+0` bytes in global rules.
- **`S12.3` (Pinned API Breaking-Change CI Snippet):**
  - **Given:** `packs/api/files/ci/openapi-diff.yml`.
  - **When:** Parsed offline by `UniqueKeyLoader` PyYAML in `tests/test_lifecycle_templates.sh` (if `oasdiff` CLI is installed locally, runs `oasdiff --version`; if absent, emits deterministic `SKIP: oasdiff not installed`).
  - **Then:** Valid YAML with unique keys, pins `oasdiff/oasdiff-action@533dbf3adf9462a3f4fe58bd61231c977d837342`, references `oasdiff breaking` on PR diffs, and contains zero `:latest` or floating `@main` tags.
- **`S12.4` (Adversarial Diff Review `v2` Documentation DoD):**
  - **Given:** `prompts/reviewer/adversarial-diff-review.md`.
  - **When:** Validated by `python3 tests/validate_schemas.py --prompts` and `tests/test_lifecycle_templates.sh`.
  - **Then:** `current: v2`, `source: manual`, `## v2` section `<= 60` lines, and `ai-workflow prompts resolve reviewer/adversarial-diff-review` contains `Documentation DoD`.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules; `+0` global skills.
- **Privacy/Compliance:** Explicit PII classification, minimization, retention, and right-to-erasure checklist built into `packs/data/files/docs/data-privacy-matrix.md`.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: irreversible-data (schema migrations and decommission steps can cause irreversible data loss if executed out of order)`. Mitigated by mandatory Tier 3 review, expand-and-contract phases, and human-executed decommission.
- **Rollback:** Revert pack template and prompt commits; `adversarial-diff-review.md` retains `## v1` for instant rollback.
- **Tests to add (`tests/`):**
  - `tests/test_lifecycle_templates.sh`: verifies `S12.1`–`S12.4` (created in `T1` and registered in `tests/run_all.sh`).

---

## 7. Open Questions

- None blocking.
