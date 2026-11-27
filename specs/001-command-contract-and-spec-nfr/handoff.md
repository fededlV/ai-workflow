# Handoff: `001-command-contract-and-spec-nfr`

## Status
- **Spec Status:** `Draft` (Spec-Challenge Round 1 & Round 2 resolved — 0 remaining blockers; ready for human `Status: Approved`)
- **Active Slice:** None (not started)

## Spec-Challenge Findings & Resolution Log
- **Round 1 (Claude Opus, 2026-11-27 — 7 blockers across v2.6):** Upgraded `001` to `Tier 3` (T3 modifies `bin/ai-workflow`), renamed `test:diff`/`fmt:fix` to `test-diff`/`fmt-fix` for `just` compatibility, fixed `S1.1` to run `make doctor` expecting non-zero + `TODO:`, unified exit `2` for missing slug & invalid `--type`, defined `incident -> incident-hotfix.md` + global per-file fallback, moved variants to `templates-optional/spec-variants/`.
- **Round 2 (Claude Opus, 2026-11-27 — 0 blockers on `001`):** Confirmed exit `2` compatibility and bootstrap behavior.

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
