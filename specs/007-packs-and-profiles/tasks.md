# Tasks: `007-packs-and-profiles`

- **Spec:** `specs/007-packs-and-profiles/spec.md` (`Status: Draft`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`packs/` schema validator in `tests/validate_schemas.py` + `packs/core/pack.json` + `.ai-workflow.yml` schema) — *depends on `specs/001`, `specs/004`*
  - **Commit:** `feat(packs): define pack.json and .ai-workflow.yml schemas with core pack`
  - **Verify:** `python3 tests/validate_schemas.py --packs`
  - **Risk:** `Risk: shared-contracts (manifest schema must stay backward-compatible across v3.x)`

- **T2** (Wave 1 packs: `lang-python`, `lang-ts`, `api`, `web` + auto-detection in `bin/project-bootstrap`) — *depends on T1*
  - **Commit:** `feat(packs): add Wave 1 Python/TS/API/Web packs and stack auto-detection`
  - **Verify:** `bash tests/test_packs_upgrade.sh`
  - **Risk:** `Risk: none`

- **T3** (`ai-workflow upgrade --dry-run` + `CHANGELOG.md` + Wave 2 pack skeletons `lang-go`, `mobile`, `lang-java`, `data`, `ai-app`) — *depends on T2*
  - **Commit:** `feat(cli): add non-destructive ai-workflow upgrade, CHANGELOG, and Wave 2 packs`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: irreversible-data (upgrade must never overwrite modified user files)`
