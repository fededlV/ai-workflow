# Handoff: `002-doctor-and-agent-secret-hygiene`

## Status
- **Spec Status:** `Draft` (Spec-Challenge Round 1 & Round 2 resolved — 0 remaining blockers; ready for human `Status: Approved`)
- **Active Slice:** None (not started)

## Spec-Challenge Findings & Resolution Log
- **Round 1 (Claude Opus, 2026-11-27):** Scoped `--global` scan to fixed config allowlist, stubbed external CLIs in tests, standardized exit codes `0|1|3`, added `readlink -f` symlink resolution, allowlisted fixtures in `test_t5_secret_hygiene.sh`, embedded OQ-9 & Phase 0 findings.
- **Round 2 (Claude Opus, 2026-11-27 — 0 blockers on `002`):** Added `python3 -B` to prevent `__pycache__` writes breaking `S2.1`, mapped `--project`/missing/malformed/usage exit codes (`0|1|2|3`), split `T2` into `T2a`/`T2b`.

## Delegation Sessions
| Task | Agent | Model | Session ID | Updated |
| :--- | :--- | :--- | :--- | :--- |
| Spec-Challenge R1 | claude | opus | *(pre-approval)* | 2026-11-27 |
| Spec-Challenge R2 | claude | opus | *(pre-approval)* | 2026-11-27 |

## Prompt Versions
| Task | Prompt ID | Version | `rdd_findings_count` | `test_failures_before_green` | `fixup_diff_lines` |
| :--- | :--- | :--- | ---: | ---: | ---: |
| Spec-Challenge R1 | `architect/spec-challenge` | `v1` | 7 | 0 | 0 |
| Spec-Challenge R2 | `architect/spec-challenge` | `v1` | 1 | 0 | 0 |
