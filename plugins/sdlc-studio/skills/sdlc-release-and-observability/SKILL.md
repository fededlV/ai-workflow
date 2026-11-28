---
name: sdlc-release-and-observability
description: Guide production readiness, rollback hygiene, post-deploy verification, and metric-driven Prompt Retro evolution with deterministic 2-strike rollback and write-boundary checks.
---

# SDLC Release, Observability & Prompt Retro

Use this skill when closing a feature, preparing a production release, or running Prompt Retro over versioned prompts in `~/.config/ai-workflow/prompts/`.

## 1. Release & Rollback Readiness

1. Verify all `S#` acceptance criteria, full test suites, and high-risk independent reviews are green before proposing release or push.
2. Confirm explicit rollback steps (e.g. `scripts/restore-backup.sh` for environment configs, expand-and-contract migrations for databases) before touching production or shared state.
3. Keep delivery actions (`git push`, PR creation, production deploy) strictly human-authorized.
4. For projects enabling `api`/`web` packs, verify `docs/sre/*` (SLOs, runbook, incident playbook), `docs/health-logging-contract.md`, and run `reviewer/perf-sre-review` before scaling or touching high-traffic paths.

## 2. Deterministic Prompt Retro & 2-Strike Rollback

Track objective metrics per task in `specs/<change>/handoff.md` (`## Prompt Versions`):
- `rdd_findings_count`, `test_failures_before_green`, and `fixup_diff_lines` (`git diff --shortstat`).
- **Tie-breaker:** When `rdd_findings_count == 0` and `test_failures_before_green == 0`, a `fixup_diff_lines` delta `<= 15` lines is a tie, not a regression.
- **2-strike rollback:** If a newly promoted or `pending_review` prompt `v(n)` degrades metrics across two consecutive tasks compared to `v(n-1)`, mark `v(n)` as `reverted`, restore `current: v(n-1)`, and clear `pinned: null`.
- **Write boundary:** Before committing any Prompt Retro change, run `ai-workflow prompts check-boundary <base-ref>` to guarantee modifications stay strictly inside `prompts/**`.
