# Tasks: `006-devsecops-pipeline-and-supply-chain`

- **Spec:** `specs/006-devsecops-pipeline-and-supply-chain/spec.md` (`Status: Draft`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1a** (`scripts/run-devsecops-scan.sh` with `--no-docker`/`--use-docker`/`--ci` + `scripts/validate_security_exceptions.py` JSON validator) — *depends on `specs/001`*
  - **Commit:** `feat(devsecops): add Stage 1 scan runner and JSON expiring-exceptions validator`
  - **Verify:** `bash tests/test_devsecops.sh`
  - **Risk:** `Risk: security (must fail closed in --ci mode when required scanners are missing)`

- **T1b** (`scripts/check_severity_gate.py` with SARIF mapping, `--exceptions`, `--today` + `tests/test_devsecops.sh`) — *depends on T1a*
  - **Commit:** `feat(devsecops): add Critical+High SARIF severity gate with waiver verification`
  - **Verify:** `bash tests/test_devsecops.sh`
  - **Risk:** `Risk: security (must block unwaived or expired-waiver Critical+High findings)`

- **T2** (`scripts/check_dep_typosquat.py` + `prompts/reviewer/devsecops-audit.md` + `sdlc-security-and-adversarial-review` pointer + `templates-optional/{renovate,security-policy}.json` + register `tests/test_devsecops.sh` in `tests/run_all.sh`) — *depends on T1b*
  - **Commit:** `feat(security): add typosquat checker, devsecops-audit prompt, and opt-in security templates`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/run_all.sh` *(confirms zero >=50-char duplication vs GLOBAL_RULES.md)*
  - **Risk:** `Risk: none`
