# Tasks: `007-packs-and-profiles`

- **Spec:** `specs/007-packs-and-profiles/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`VERSION` + `packs/core/pack.json` + `--packs` validator & `AI_WORKFLOW_PACKS_DIR` in `tests/validate_schemas.py` + `tests/test_packs_upgrade.sh` `S7.1` positive/negative fixtures) — *depends on `specs/001`, `specs/004`*
  - **Commit:** `feat(packs): add VERSION, core pack manifest, and --packs schema validator`
  - **Verify:** `python3 tests/validate_schemas.py --packs && bash tests/test_packs_upgrade.sh`
  - **Risk:** `Risk: shared-contracts (pack.json and .ai-workflow.yml schemas must stay backward-compatible across v3.x)`

- **T2a** (Wave 1 packs: `packs/lang-python/`, `packs/lang-ts/`, `packs/api/`, `packs/web/` manifests + pack files) — *depends on T1*
  - **Commit:** `feat(packs): add Wave 1 Python, TypeScript, API, and Web pack manifests`
  - **Verify:** `python3 tests/validate_schemas.py --packs`
  - **Risk:** `Risk: none`

- **T2b** (`bin/lib/detect_packs.py` + `--packs`/`.ai-workflow.yml`/pack-skill copy in `bin/project-bootstrap` + `tests/test_packs_upgrade.sh` `S7.2`) — *depends on T2a*
  - **Commit:** `feat(bootstrap): add stack auto-detection, --packs composition, and .ai-workflow.yml`
  - **Verify:** `bash -n bin/project-bootstrap && bash tests/test_entry_modes.sh && bash tests/test_packs_upgrade.sh`
  - **Risk:** `Risk: shared-contracts (extends bin/project-bootstrap while preserving existing entry-mode behavior)`

- **T3a** (`bin/lib/upgrade.py` + `ai-workflow upgrade` wiring + `tests/test_packs_upgrade.sh` `S7.3`/`S7.4` & negative exit-code tests) — *depends on T2b*
  - **Commit:** `feat(cli): add non-destructive ai-workflow upgrade with SHA-256 merge detection`
  - **Verify:** `bash -n bin/ai-workflow && bash tests/test_packs_upgrade.sh`
  - **Risk:** `Risk: irreversible-data (upgrade must never overwrite customized user files or downgrade)`

- **T3b** (`CHANGELOG.md`, `GLOSSARY.md`, Wave 2 pack skeletons `lang-go`, `mobile`, `lang-java`, `data`, `ai-app` + register `tests/test_packs_upgrade.sh` in `tests/run_all.sh`) — *depends on T3a*
  - **Commit:** `feat(packs): add CHANGELOG, glossary terms, and Wave 2 pack skeletons`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: none`
