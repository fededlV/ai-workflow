# Handoff: `003-mechanical-enforcement-and-hooks`

## Status
- **Spec Status:** `Draft` (Spec-Challenge Round 1 & Round 2 findings resolved; ready for human `Status: Approved`)
- **Active Slice:** None (not started)

## Spec-Challenge Findings & Resolution Log
- **Round 1 (Claude Opus, 2026-11-27 — 7 blockers across v2.6):** Fixed Claude deny protocol, fail-safe semantics, Antigravity named-set `hooks.json` format, OQ-5/7 embedding, `shlex` evasion checks, `git push` ask, self-protection, surface-scoped spec gate, `commit-guard.sh` exemptions, and `run_all.sh` registration.
- **Round 2 (Claude Opus, 2026-11-27 — 1 blocker `B1`):** Fixed Antigravity `PreToolUse` native protocol (`toolCall` stdin + exit `0` `{"decision": "deny"|"ask"|"allow"}` stdout per `agy-customizations/docs/hooks.md:183-219`), unified Claude Code exit `0` JSON deny, matcher `"*"` in Antigravity `hooks.json`, `S3.6` for `ci-spec-gate.py`, inline `AI_WORKFLOW_ENFORCE=off` evasion test, Bash `sed -i` self-protection, `hooks/**` in `AGENTS.md`, and split `T1` into `T1a`/`T1b`.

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
