# Tasks: `008-devops-ci-containers-and-dev-env`

- **Spec:** `specs/008-devops-ci-containers-and-dev-env/spec.md` (`Status: Draft`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (Devcontainer sandbox templates + `.editorconfig` + linter configs per Wave 1 pack) — *depends on `specs/007`*
  - **Commit:** `feat(devops): add non-root devcontainer sandbox and linter templates`
  - **Verify:** `bash tests/test_devops_templates.sh`
  - **Risk:** `Risk: security (devcontainer must never mount host ~/.ssh, ~/.aws, or $HOME)`

- **T2** (Hardened multi-stage `Dockerfile` + `.dockerignore` templates per pack + `prompts/reviewer/devops-container-review.md`) — *depends on T1*
  - **Commit:** `feat(containers): add hardened digest-pinned Dockerfile templates and review prompt`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_devops_templates.sh`
  - **Risk:** `Risk: security (enforce non-root user, digest pinning, and no secrets in layers)`

- **T3** (Reusable GitHub Actions + GitLab CI templates + SemVer/release-please template + `sdlc-devops-and-ci` skill) — *depends on T2, `specs/006`*
  - **Commit:** `feat(ci): add GitHub Actions and GitLab CI DevSecOps pipelines with manual prod gate`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: delivery/env (CI token permissions and manual production approval gate)`
