# Tasks: `010-cloud-iac-and-finops`

- **Spec:** `specs/010-cloud-iac-and-finops/spec.md` (`Status: Draft`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`packs/infra/pack.json` + local-first OpenTofu skeleton + `Checkov`/`OPA` policy templates) — *depends on `specs/003`, `specs/007`*
  - **Commit:** `feat(infra): add OpenTofu infra pack with Checkov and OPA policy-as-code templates`
  - **Verify:** `python3 tests/validate_schemas.py --packs && bash tests/test_infra_pack.sh`
  - **Risk:** `Risk: security (enforce OIDC-only CI auth and zero static cloud keys)`

- **T2** (`packs/infra/skills/sdlc-cloud-iac/SKILL.md` + `prompts/reviewer/cloud-iac-audit.md` + `cloud-readiness-checklist.md`) — *depends on T1*
  - **Commit:** `feat(infra): add sdlc-cloud-iac skill, cloud-iac-audit prompt, and HA/DR/FinOps checklist`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_infra_pack.sh`
  - **Risk:** `Risk: none`

- **T3** (CI drift-detection + Infracost PR workflow snippets + `tests/test_infra_pack.sh` in `run_all.sh`) — *depends on T2, `specs/008`*
  - **Commit:** `feat(infra): add drift-detection and FinOps Infracost CI templates with tests`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: irreversible-data (drift CI must run plan-only and never auto-apply)`
