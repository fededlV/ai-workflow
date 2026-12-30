---
name: sdlc-intake-and-spec
description: Triage incoming requests into Tier 1, Tier 2, or Tier 3 using AGENTS.md High-Risk Surfaces and author falsifiable specs, tasks, and ADRs with mandatory human approval gates.
---

# SDLC Intake & Specification

Use this skill at the start of any non-trivial feature, architectural change, or high-risk modification.

## 1. Objective Tier Triage

Inspect the repository's `AGENTS.md` (`## High-Risk Surfaces`) and classify the request deterministically:
- **Tier 1 (Fast Track):** Contained local fix (`<= 100` changed lines), zero high-risk surfaces touched, and resumable from the diff alone. Proceed inline with local test/lint verification.
- **Tier 2 (Feature):** Multi-step behavior change not touching high-risk surfaces. Author `specs/<change>/{spec.md,tasks.md,handoff.md}` (`Status: Draft`) and obtain explicit human `Status: Approved` before building.
- **Tier 3 (Critical):** Touches any path or domain in `## High-Risk Surfaces`. Require flagship specification, a **Spec-Challenge** (`architect/spec-challenge`) prior to human approval, and mandatory adversarial verification post-build.

## 2. Specification Authoring Rules

1. Resolve product ambiguity with focused questions (one at a time) before drafting `spec.md`.
2. Express every acceptance criterion (`S#`) as falsifiable `Given / When / Then` assertions with exact exit codes, outputs, or persisted state.
3. Slice `tasks.md` bottom-up into reviewable vertical commits (`<= 400` authored changed lines each) with explicit verification commands and risk tiers.
4. Record architectural tradeoffs in `docs/adr/NNNN-<slug>.md` using `architect/adr-draft`.
5. **Spec-Challenge (Tier 3):** Set `Author Agent` in `handoff.md` to the agent that writes the spec (`claude` or `antigravity`). When the draft is complete, run `ai-workflow spec lint <slug>` until it prints `LINT_OK`, move the phase with `ai-workflow spec phase <slug> Challenge`, and run `ai-workflow review challenge <slug> --reviewer auto`. Address the findings and re-run it in the same turn until `READY`; after 3 failed rounds, ask the human.
6. **Review Depth (optional header lines of `spec.md`):** Set `Review Effort: high` for a new architecture, authentication or permissions, an irreversible data migration, a breaking public contract, concurrency, money, or the root cause of a serious incident. Name one or two IDs in `Review Specialists` when the paths do not show the domain.
7. **Approval Stop Gate:** Leave `Status: Draft` until the human explicitly approves; never self-approve a specification. After approval, run `ai-workflow spec phase <slug> Build` and build with `sdlc-orchestrator`.

## 3. Brownfield Entry-Mode Routing

- Run `ai-workflow init --dry-run` on unfamiliar repos to classify `greenfield | in-progress | legacy`.
- Route `in-progress` repos through read-only `architect/reverse-spec` and `legacy` repos through `reviewer/health-audit` before drafting change specs.
