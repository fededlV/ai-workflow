# Tasks: `012-api-data-docs-and-lifecycle`

- **Spec:** `specs/012-api-data-docs-and-lifecycle/spec.md` (`Status: Draft`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (API breaking-change `oasdiff` CI snippet + `db-migration-plan.md` + `data-privacy-matrix.md` + `prompts/reviewer/data-migration-review.md`) — *depends on `specs/007`, `specs/008`*
  - **Commit:** `feat(data-api): add OpenAPI breaking-change CI, zero-downtime migration, and PII templates`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_lifecycle_templates.sh`
  - **Risk:** `Risk: irreversible-data (migration templates must strictly enforce expand-and-contract)`

- **T2** (Diátaxis docs skeleton + `templates/README.md` + `maintenance-cadence.md` + `decommission-checklist.md` + tests) — *depends on T1*
  - **Commit:** `feat(lifecycle): add Diataxis docs, maintenance cadence, and decommission checklist`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: none`
