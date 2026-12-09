# Tasks: `014-smart-bootstrap-and-profiles`

- **Spec:** `specs/014-smart-bootstrap-and-profiles/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/project-bootstrap`, `bin/ai-workflow`)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`bin/lib/detect_packs.py` — fix `mobile -> web` false positive, add `serverless`/`monorepo`/`existing-eslint` traits, expand `api`/`data`/`infra`/`ai-app` detection, bounded monorepo scan, auto-detect `--ci-provider auto`, profile-aware filtering `--profile minimal|standard|full`, conflict-aware skipping + initial `tests/test_smart_bootstrap.sh` for `S14.1`–`S14.2` + register in `tests/run_all.sh`)
  - **Commit:** `feat(packs): add trait, monorepo, and profile-aware pack detection`
  - **Verify:** `bash tests/test_smart_bootstrap.sh && bash tests/test_packs_upgrade.sh`
  - **Risk:** `Risk: shared contracts (detect_packs.py JSON output adds 'traits' and 'ci_provider' keys while preserving 'packs' and 'signals')`

- **T2** (`bin/lib/wire_tasks.py` — safe static auto-wiring for `justfile` and `Makefile` from `package.json`/lockfiles, `pyproject.toml`, `go.mod`, and `infra/*.tf` with strict script-key allowlist + `S14.3` unit & injection regression tests in `tests/test_smart_bootstrap.sh`) — *depends on T1*
  - **Commit:** `feat(bootstrap): add safe task runner auto-wiring for justfile and Makefile`
  - **Verify:** `bash tests/test_smart_bootstrap.sh`
  - **Risk:** `Risk: security (parses untrusted repo manifests; strictly validates script keys against ^[A-Za-z0-9:_-]+$ and never embeds raw script bodies)`

- **T3** (`bin/project-bootstrap` + `bin/lib/upgrade.py` — wire `--profile minimal|standard|full` with mode-aware defaults, emit single task runner matching `--task-runner`, wire `--ci-provider auto`, call `wire_tasks.py` on generated `justfile`/`Makefile`, persist `profile` in `.ai-workflow.yml`, keep `upgrade.py` backward-compatible for `3.0.x`/`3.1.x` manifests + update affected existing tests if needed + `S14.1`/`S14.5` tests) — *depends on T1, T2*
  - **Commit:** `feat(bootstrap): support minimal/standard/full profiles and single task runner`
  - **Verify:** `bash tests/test_smart_bootstrap.sh && bash tests/test_entry_modes.sh && bash tests/test_packs_upgrade.sh && bash tests/test_devops_templates.sh`
  - **Risk:** `Risk: shared contracts (changes default bootstrap profile for in-progress/legacy repos to minimal and default ci-provider to auto)`

- **T4** (`bin/lib/add_module.py` + `ai-workflow add <module>` in `bin/ai-workflow` + update `cmd_help` + `S14.4` tests including symlink/path-escape `exit 6` and unknown module `exit 2`) — *depends on T3*
  - **Commit:** `feat(cli): add on-demand scaffolding via ai-workflow add <module>`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: security (file-copying CLI with symlink and path-escape boundary enforcement)`
