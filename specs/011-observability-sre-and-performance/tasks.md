# Tasks: `011-observability-sre-and-performance`

- **Spec:** `specs/011-observability-sre-and-performance/spec.md` (`Status: Draft`)
- **Tier:** `Tier 2` | **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`templates/docs/sre/{slo-spec,runbook,postmortem-blameless,incident-response}.md` + `/healthz`/`/readyz` & OTel starter snippets) — *depends on `specs/007`*
  - **Commit:** `feat(sre): add SLI/SLO, runbook, incident, postmortem, and OTel starter templates`
  - **Verify:** `bash tests/test_sre_perf.sh`
  - **Risk:** `Risk: none`

- **T2** (`k6` & `Lighthouse CI` templates + `prompts/reviewer/perf-sre-review.md` + profiling references + `tests/test_sre_perf.sh`) — *depends on T1*
  - **Commit:** `feat(perf): add k6, Lighthouse CI, profiling guides, and perf-sre-review prompt`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: none`
