# Tasks: `010-cloud-iac-and-finops`

- **Spec:** `specs/010-cloud-iac-and-finops/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1a** (Hardened plan-only IaC boundary in `hooks/pre-tool-guard.py` + `S10.1` table-driven false-positive, pipe-to-shell, malformed-input, & bypass regression tests in `tests/test_hooks.sh`) — *depends on `specs/003`*
  - **Human Gate Note (`I-R2-4`):** `hooks/pre-tool-guard.py` is on the live hook's self-protected path list (`hooks/pre-tool-guard.py:20`). When executing `T1a`, either the human applies the patch directly OR the human explicitly authorizes a scoped `AI_WORKFLOW_ENFORCE=off` override for `T1a` (logged in `handoff.md`).
  - **Commit:** `fix(hooks): harden plan-only IaC guard against bypasses and plan false positives`
  - **Verify:** `bash tests/test_hooks.sh`
  - **Risk:** `Risk: security (must block state-mutating/wrapped/piped IaC commands without breaking read-only plan or commit messages)`

- **T1b** (`packs/infra/pack.json` + local-first OpenTofu skeleton under `packs/infra/files/infra/` + `Checkov`/`OPA` policy templates + initial `tests/test_infra_pack.sh`) — *depends on T1a, `specs/007`*
  - **Commit:** `feat(infra): add opt-in OpenTofu infra pack with Checkov and OPA policy templates`
  - **Verify:** `python3 tests/validate_schemas.py --packs && bash tests/test_infra_pack.sh`
  - **Risk:** `Risk: security (enforce OIDC-only CI auth and zero static cloud keys)`

- **T2** (`packs/infra/skills/sdlc-cloud-iac/SKILL.md` + `prompts/reviewer/cloud-iac-audit.md` + `prompts/README.md` + `packs/infra/files/docs/cloud-readiness-checklist.md` + `templates/AGENTS.md` `helm/**` + `GLOSSARY.md`) — *depends on T1b*
  - **Commit:** `feat(infra): add sdlc-cloud-iac skill, cloud-iac-audit prompt, and readiness checklist`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_infra_pack.sh`
  - **Risk:** `Risk: none`

- **T3** (Dual-provider CI drift-detection `packs/infra/files/.github/workflows/drift-check.yml`, `packs/infra/files/ci/gitlab-infra-drift.yml`, FinOps `packs/infra/files/.github/workflows/infracost.yml` + complete `tests/test_infra_pack.sh` + register in `tests/run_all.sh`) — *depends on T2, `specs/008`*
  - **Commit:** `feat(infra): add dual-CI drift-detection and FinOps Infracost templates with tests`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: irreversible-data (drift CI must run plan-only with -detailed-exitcode and never auto-apply)`
