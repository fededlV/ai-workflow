# Tasks: `002-doctor-and-agent-secret-hygiene`

- **Spec:** `specs/002-doctor-and-agent-secret-hygiene/spec.md` (`Status: Draft`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`bin/lib/secret_scan.py` with strict redaction + allowlist + `tests/test_t5_secret_hygiene.sh`) — *no dependencies*
  - **Commit:** `feat(security): add redacted secret-pattern scanner and repo hygiene test`
  - **Verify:** `bash tests/test_t5_secret_hygiene.sh`
  - **Risk:** `Risk: security (must never print matched secret values to stdout/stderr)`

- **T2a** (`bin/lib/doctor.py` fixed-allowlist `--global` checks, exit codes `0|1|2|3`, JSON formatter) — *depends on T1*
  - **Commit:** `feat(doctor): implement read-only global health checks with 0/1/2/3 exit codes`
  - **Verify:** `python3 -B bin/lib/doctor.py --global --json | jq .summary`
  - **Risk:** `Risk: security (reads ~/.claude and ~/.gemini configs; must stay strictly read-only)`

- **T2b** (`bin/lib/doctor.py` `--project` checks + `tests/test_doctor.sh` with stubbed external CLIs) — *depends on T2a, `specs/001`*
  - **Commit:** `feat(doctor): add project health checks and isolated read-only test suite`
  - **Verify:** `bash tests/test_doctor.sh`
  - **Risk:** `Risk: none`

- **T3** (`readlink -f` + `python3 -B` wiring in `bin/ai-workflow doctor` + register both tests in `tests/run_all.sh`) — *depends on T2b*
  - **Commit:** `feat(cli): wire symlink-safe ai-workflow doctor into CLI and tests/run_all.sh`
  - **Verify:** `bash tests/run_all.sh && ~/.local/bin/ai-workflow doctor --global --json | jq .summary`
  - **Risk:** `Risk: shared-contracts (CLI exit code 0/1/2/3 and JSON schema stability)`
