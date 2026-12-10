# Tasks: `015-devops-cloud-k8s-guardrails`

- **Spec:** `specs/015-devops-cloud-k8s-guardrails/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `hooks/pre-tool-guard.py`, `bin/ai-workflow`)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1a** (`packs/infra/files/k8s/base/{deployment,service,networkpolicy,pdb,kustomization}.yaml`, `packs/infra/files/k8s/policy/k8s_security.rego`, `packs/infra/files/k8s/policy/fixtures/{pass,fail}.yaml`, initial `S15.2` K8s/Rego tests in `tests/test_devops_cloud_guardrails.sh`)
  - **Commit:** `feat(infra): add hardened k8s-gitops base manifests and OPA v1 policy`
  - **Verify:** `bash tests/test_devops_cloud_guardrails.sh && python3 -B tests/validate_schemas.py --packs`
  - **Risk:** `Risk: none`

- **T1b** (`packs/infra/files/infra/overlays/{aws,gcp}/*.tf.example`, `packs/infra/files/docs/sops-secrets-guide.md`, `packs/core/files/mise.toml`, `packs/infra/skills/sdlc-cloud-iac/SKILL.md` [keep `<= 40` lines; currently 21], `S15.2` overlay/mise/skill/budget tests in `tests/test_devops_cloud_guardrails.sh`) — *depends on T1a*
  - **Commit:** `feat(infra): add cloud OIDC overlays, SOPS guide, and pinned mise toolchain`
  - **Verify:** `bash tests/test_devops_cloud_guardrails.sh && python3 -B tests/validate_schemas.py --packs && python3 -B tests/verify_budgets.py && git diff --quiet -- GLOBAL_RULES.md rules/`
  - **Risk:** `Risk: none`

- **T2** (`bin/lib/add_module.py` + `bin/ai-workflow` help — register opt-in `k8s-gitops`, `cloud-aws`, `cloud-gcp`, `toolchain` modules without adding to `pack.json` `exports`, symlink `exit 6` boundary + `S15.3` tests including `--profile full` isolation) — *depends on T1b*
  - **Commit:** `feat(cli): support opt-in k8s-gitops, cloud-aws, cloud-gcp, and toolchain in ai-workflow add`
  - **Verify:** `bash tests/test_devops_cloud_guardrails.sh && bash tests/test_smart_bootstrap.sh`
  - **Risk:** `Risk: security (file-copying CLI with symlink/path-escape boundary)`

- **T3a** (`tests/test_devops_cloud_guardrails.sh` `S15.1` dual-agent tests with `AI_WORKFLOW_GUARD_PATH` override + `specs/015-devops-cloud-k8s-guardrails/hook.patch` with `a/`/`b/` headers generated via standalone script `/tmp/make_hook_patch.py`, validated in `/tmp/pre-tool-guard.candidate.py` via `py_compile` + `AI_WORKFLOW_GUARD_PATH=/tmp/pre-tool-guard.candidate.py bash tests/test_devops_cloud_guardrails.sh` before human `git apply`) — *depends on T1a (shared test file); independent of T2*
  - **Commit:** `test(hooks): add S15.1 cloud/k8s guardrail tests and pre-validated hook patch`
  - **Verify:** `python3 -m py_compile /tmp/pre-tool-guard.candidate.py && AI_WORKFLOW_GUARD_PATH=/tmp/pre-tool-guard.candidate.py bash tests/test_devops_cloud_guardrails.sh`
  - **Risk:** `Risk: security (PreToolUse mechanical guard patch prepared for human apply)`

- **T3b** (Human runs `git apply specs/015-devops-cloud-k8s-guardrails/hook.patch` on `hooks/pre-tool-guard.py`; immediately run `bash tests/run_all.sh` — which includes hardcoded-path `tests/test_hooks.sh` and `tests/test_infra_pack.sh` — with emergency rollback via `AI_WORKFLOW_ENFORCE=off` + human `git checkout -- hooks/pre-tool-guard.py` if any regression occurs; register `tests/test_devops_cloud_guardrails.sh` in `tests/run_all.sh` + update `CHANGELOG.md`) — *depends on T2, T3a*
  - **Commit:** `feat(hooks): enforce fail-closed read-only/dry-run guardrails for k8s, helm, ansible, and cloud CLIs`
  - **Verify:** `python3 -m py_compile hooks/pre-tool-guard.py && bash tests/run_all.sh`
  - **Risk:** `Risk: security (PreToolUse mechanical guard for live cluster, secret-read, and cloud CLI mutations)`
