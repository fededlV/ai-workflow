# Tasks: `008-devops-ci-containers-and-dev-env`

- **Spec:** `specs/008-devops-ci-containers-and-dev-env/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (Shared `.editorconfig` in `packs/core/files/` + strict JSON devcontainer sandboxes & linter configs in `packs/lang-python/` and `packs/lang-ts/` + `tests/test_devops_templates.sh` `S8.2` positive/negative checks) — *depends on `specs/007` T2a*
  - **Commit:** `feat(devops): add non-root devcontainer sandbox and linter templates`
  - **Verify:** `bash tests/test_devops_templates.sh && python3 tests/validate_schemas.py --packs`
  - **Risk:** `Risk: security (devcontainer must never mount host ~/.ssh, ~/.aws, $HOME, or docker.sock)`

- **T2** (4 hardened multi-stage `docker/<lang>.Dockerfile` + `docker/<lang>.dockerignore` across `lang-{python,ts,go,java}` + `prompts/reviewer/devops-container-review.md` + `S8.1`/`S8.4` checks) — *depends on T1, `specs/007` T3b*
  - **Commit:** `feat(containers): add hardened digest-pinned Dockerfile templates and review prompt`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_devops_templates.sh && bash tests/test_t2_ai_delegate.sh`
  - **Risk:** `Risk: security (enforce non-root user, 64-hex digest pinning, and zero secrets in layers)`

- **T3a** (GitHub Actions 9-stage `packs/core/files/.github/workflows/ci.yml` + `S8.3` GHA positive/negative checks) — *depends on T2, `specs/006` Stage 1*
  - **Commit:** `feat(ci): add SHA-pinned 9-stage GitHub Actions pipeline with manual prod gate`
  - **Verify:** `bash tests/test_devops_templates.sh`
  - **Risk:** `Risk: delivery/env (CI token least-privilege permissions and protected production environment)`

- **T3b** (GitLab CI 9-stage `packs/core/files/.gitlab-ci.yml` + `S8.3` GitLab checks) — *depends on T3a*
  - **Commit:** `feat(ci): add 9-stage GitLab CI pipeline with manual production promotion gate`
  - **Verify:** `bash tests/test_devops_templates.sh`
  - **Risk:** `Risk: delivery/env (manual allow_failure:false production gate)`

- **T3c** (`release-please` config in `packs/core/files/` + pack-scoped `packs/core/skills/sdlc-devops-and-ci/SKILL.md` + `GLOSSARY.md` + register `tests/test_devops_templates.sh` in `tests/run_all.sh`) — *depends on T3b*
  - **Commit:** `feat(devops): add release-please config, pack-scoped devops skill, and suite registration`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: none`
