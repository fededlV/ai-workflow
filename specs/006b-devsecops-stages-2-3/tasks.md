# Tasks: `006b-devsecops-stages-2-3`

- **Spec:** `specs/006b-devsecops-stages-2-3/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`scripts/validate_sbom.py` CycloneDX offline validator + `S6.9` positive/negative tests in `tests/test_devsecops.sh`) — *depends on `specs/006` (v2.6)*
  - **Commit:** `feat(devsecops): add offline CycloneDX SBOM schema validator`
  - **Verify:** `bash tests/test_devsecops.sh`
  - **Risk:** `Risk: none`

- **T2** (`scripts/run-devsecops-scan.sh` Stage 2 & Stage 3 support, `--image` digest-only guard, `--preview-url` guard, missing-output `SCANNER_FAILED` check + `S6.7`/`S6.8`/`S6.11` in `tests/test_devsecops.sh`) — *depends on T1*
  - **Commit:** `feat(devsecops): add Stage 2/3 scan support (Trivy, Syft, Cosign, ZAP baseline)`
  - **Verify:** `bash -n scripts/run-devsecops-scan.sh && bash tests/test_devsecops.sh`
  - **Risk:** `Risk: security (must fail closed in --ci and reject mutable tags or non-preview URLs)`

- **T3** (Fix duplicate `with:` keys in `packs/core/files/.github/workflows/ci.yml`, wire `make sbom`/`make sign` + `id_tokens:` into `ci.yml`/`.gitlab-ci.yml` & `packs/core/pack.json`, add duplicate-key-rejecting YAML loader & `S6.10` in `tests/test_devops_templates.sh`) — *depends on T2, `specs/008`*
  - **Commit:** `feat(ci): wire DevSecOps Stage 2/3 SBOM and OIDC Cosign via command contract`
  - **Verify:** `bash tests/test_devops_templates.sh && bash tests/run_all.sh`
  - **Risk:** `Risk: delivery/env (CI YAML must have zero duplicate keys and strict OIDC digest signing)`
