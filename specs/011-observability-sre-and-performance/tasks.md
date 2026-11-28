# Tasks: `011-observability-sre-and-performance`

- **Spec:** `specs/011-observability-sre-and-performance/spec.md` (`Status: Approved`)
- **Tier:** `Tier 2` (Zero High-Risk Surfaces mutated) | **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`packs/api/files/docs/sre/{slo-spec,runbook,postmortem-blameless,incident-response}.md`, `packs/api/files/docs/health-logging-contract.md`, `packs/lang-{python,ts,go,java}/files/docs/otel-{python,ts,go,java}.md`, `pack.json` `exports` updates for `api` & `lang-*`, and initial `tests/test_sre_perf.sh`) — *depends on `specs/007`*
  - **Commit:** `feat(sre): add pack-scoped SLI/SLO, runbook, incident, postmortem, and OTel templates`
  - **Verify:** `python3 tests/validate_schemas.py --packs && bash tests/test_sre_perf.sh`
  - **Risk:** `Risk: none`

- **T2** (`packs/api/files/perf/smoke-load.js`, `packs/web/files/perf/lighthouserc.json`, `packs/api/pack.json` & `packs/web/pack.json` `exports`, `prompts/reviewer/perf-sre-review.md`, `prompts/README.md`, `plugins/sdlc-studio/skills/sdlc-release-and-observability/SKILL.md` pointer, `GLOSSARY.md`, complete `tests/test_sre_perf.sh` + register in `tests/run_all.sh`) — *depends on T1*
  - **Commit:** `feat(perf): add k6, Lighthouse CI, perf-sre-review prompt, and regression tests`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: none`
