# Tasks: `012-api-data-docs-and-lifecycle`

- **Spec:** `specs/012-api-data-docs-and-lifecycle/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Conservative escalation for irreversible-data domain; cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`packs/api/files/ci/openapi-diff.yml`, extended `packs/api/files/docs/api-contract-checklist.md`, `packs/api/files/docs/api-versioning-sunset.md`, `packs/data/files/docs/{db-migration-plan,backup-restore-drill,data-privacy-matrix}.md`, `packs/{api,data}/pack.json` `exports`, `prompts/reviewer/data-migration-review.md`, `prompts/README.md`, initial `tests/test_lifecycle_templates.sh` + register in `tests/run_all.sh`) — *depends on `specs/007`, `specs/008`*
  - **Commit:** `feat(data-api): add OpenAPI breaking-change CI, zero-downtime migration, and PII templates`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_lifecycle_templates.sh`
  - **Risk:** `Risk: irreversible-data (migration templates must strictly enforce expand-and-contract)`

- **T2** (`packs/core/files/docs/{tutorials,how-to,reference,explanation}/index.md`, `packs/core/files/docs/{maintenance-cadence,decommission-checklist}.md`, `packs/core/pack.json` `exports`, `templates/README.md`, `prompts/reviewer/adversarial-diff-review.md` `v2` (`source: manual`, `Documentation DoD`), `GLOSSARY.md`, complete `tests/test_lifecycle_templates.sh`) — *depends on T1*
  - **Commit:** `feat(lifecycle): add Diataxis docs, maintenance cadence, decommission checklist, and docs DoD`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: none`
