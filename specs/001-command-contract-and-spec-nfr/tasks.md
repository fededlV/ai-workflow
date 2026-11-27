# Tasks: `001-command-contract-and-spec-nfr`

- **Spec:** `specs/001-command-contract-and-spec-nfr/spec.md` (`Status: Draft`)
- **Tier:** `Tier 3` (T3 modifies `bin/ai-workflow`; requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`templates/` Command Contract: `AGENTS.md` with fenced `globs`, `justfile`, `Makefile` with `test-diff`/`fmt-fix` failing stubs) — *no dependencies*
  - **Commit:** `feat(templates): add 10-verb command contract with justfile and Makefile stubs`
  - **Verify:** `bash tests/test_t3_templates.sh && python3 tests/verify_budgets.py`
  - **Risk:** `Risk: shared-contracts (template contract shapes all future project bootstraps)`

- **T2** (`templates/specs/_template/spec.md` NFR table + `Surfaces:` + 5 variants under `templates-optional/spec-variants/`) — *depends on T1*
  - **Commit:** `feat(templates): add mandatory NFR section and 5 brownfield spec variants`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_t3_templates.sh`
  - **Risk:** `Risk: none`

- **T3** (`bin/ai-workflow new-spec --type` with per-file global fallback + exit `2` on usage errors + regression tests) — *depends on T2*
  - **Commit:** `feat(cli): support --type variants and unified exit code 2 in ai-workflow new-spec`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: shared-contracts (CLI flag and exit code contract in bin/ai-workflow)`
