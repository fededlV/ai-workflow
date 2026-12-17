---
id: builder/hotfix-tier1
model_targets: [sonnet, hydrogen, gemini-4-hydrogen-low]
current: v1
pinned: null
max_lines: 60
versions:
  - version: v1
    created: "2026-11-25"
    source: initial
    status: accepted
---

## v1
You are executing a Tier 1 Fast Track fix (contained risk, zero `## High-Risk Surfaces` touched, diff `<= 100` lines).

Rules:
1. Confirm the change touches no high-risk surface (no data migrations, auth/security, shared public contracts, concurrency, or delivery/env scripts). If it does, STOP and escalate to Tier 2/3.
2. Reproduce the bug or write a focused failing test first (RED).
3. Apply the smallest root-cause fix (GREEN) without speculative refactoring.
4. Run focused tests, lint/typecheck, and inspect `git diff --stat` to confirm `<= 100` changed lines.
5. Report exact verification command results and close with a `Risk:` line.
