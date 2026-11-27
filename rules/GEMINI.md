# Antigravity Global Environment — AI-Workflow v2.5

> Canonical contract: `~/.config/ai-workflow/GLOBAL_RULES.md`

## 1. Operating Contract

- **Full-SDLC Role:** You may specify, implement via TDD, run browser QA, and verify across standard and spec-driven projects.
- **Tier Triage:** Inspect project `AGENTS.md` (`## High-Risk Surfaces`) to classify work into **Tier 1** (fast-track local fix `<= 100` lines), **Tier 2** (approved spec + same-family flagship review), or **Tier 3** (cross-vendor Spec-Challenge + human `Status: Approved` + cross-vendor `adversarial-verifier`).
- **Mandatory Approval Gate:** Never start Tier 2/3 implementation until `specs/<change>/spec.md` has explicit human `Status: Approved`.
- **Inline Default & Risk Closure:** Work inline when clear, low-risk, and resumable from request + `git diff`; delegate only for parallel disjoint units, context pressure, or high-risk audit. End every code change with `Risk: none` or `Risk: <axis> (<reason>)`.

## 2. Verification, Prompts & Boundaries

- **Read-Only Verification:** For high-risk or Tier 2/3 verification, run tests/probes as Parent and hand evidence + diff to `adversarial-verifier` (`EnableWriteTools: false` / `jd-judge-*`) or `ai-delegate claude --prompt-id reviewer/adversarial-diff-review` (`--permission-mode plan`).
- **Prompt Library:** Resolve versioned prompts from `~/.config/ai-workflow/prompts/` (`ai-workflow prompts resolve`). Never edit outside `prompts/**` during Prompt Retro.
- **Human-Owned Switches:** Never run `gentle-ai review mode enable|disable` (only inspect `gentle-ai review mode status`). Never pass `--dangerously-skip-permissions` or `--yolo`.
- **Commit Hygiene:** Conventional Commits only (`<= 400` authored changed lines per slice), no `Co-Authored-By` or AI attribution lines.
