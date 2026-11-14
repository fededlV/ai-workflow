# ADR 0001: AI-Workflow v2.5 — Conversational Multi-Agent SDLC, Asymmetric Model Ladder & Self-Optimizing Prompts

- **Date:** `2026-11-13`
- **Status:** `Accepted`
- **Deciders:** Human (`fede`), Antigravity (`Gemini 4 Argon`), Claude Code (`Claude Opus 5.5` / `Sonnet 5.5`)

## Context

The v1 workflow enforced a rigid wall where Antigravity (Gemini) could only write documentation/specs (`Docs Only`) and Claude Code could only write implementation code after manual CLI spec creation (`ai-workflow new-spec`). In practice:
1. It underutilized Antigravity's full-stack coding, native `browser` E2E subagent, and `swarm` capabilities.
2. It imposed heavy spec bureaucracy on trivial fixes while lacking formal structure for E2E browser QA, AppSec, DB migrations, and post-deploy observability.
3. It required manual prompt crafting by the human and lacked a mechanism to route tasks to the most cost-effective builder model followed by a higher-capability verifier model.
4. Only `claude-code` was registered in `~/.gentle-ai/state.json` (with `rdd_mode: off`), preventing Gemini reviews from producing RDD receipts.

## Decision

We adopt **AI-Workflow v2.5** with five architectural pillars:
1. **Unconstrained Capabilities + Mandatory Author/Auditor Separation:** Both Antigravity and Claude Code may specify, implement, test, and verify. No reviewer/verifier may ever edit code.
2. **Objective Tier Triage & Asymmetric Model Ladder:**
   - **Tier 1 (Fast Track):** Zero-hop prompt synthesis in the active lightweight model (`3.8 Flash` / `Hydrogen` / `Sonnet 5.5 --effort low`); verified locally via test suite + lint + diff bounds (`<= 100` lines), with zero flagship verification overhead unless checks fail (escalating to Tier 2).
   - **Tier 2 (Feature):** Intermediate builder (`Hydrogen` / `Sonnet 5.5`), verified by the same-family flagship (`Argon` / `Opus 5.5`) inside RDD, crossing vendors only if `risk` findings appear.
   - **Tier 3 (Critical — touches `## High-Risk Surfaces`):** Flagship spec + cross-vendor **Spec-Challenge prior to human approval**, followed by mandatory cross-vendor flagship adversarial review in RDD.
3. **Symmetric CLI Delegation (`~/.local/bin/ai-delegate`) + `gemini-cli` RDD Registration:** Register `gemini-cli` (not `antigravity`, preserving `~/.gemini/GEMINI.md` via immediate backup/restore in `T0`) so all cross-family reviews flow through a single CLI entrypoint with persistent `--resume` session IDs stored in `handoff.md`.
4. **Custom `sdlc-studio` Suite (`agentskills/agentskills`):** Replace noisy third-party skills and the 4 removed generic subagents with 6 focused SDLC skills (`sdlc-intake-and-spec`, `sdlc-model-router`, `sdlc-tdd-builder`, `sdlc-qa-and-browser`, `sdlc-security-and-adversarial-review`, `sdlc-release-and-observability`) and 1 read-only `adversarial-verifier` subagent, shared via symlinks across Antigravity and Claude Code. Enforce zero prose duplication against `GLOBAL_RULES.md`.
5. **Versioned & Self-Optimizing Prompt Library (`~/.config/ai-workflow/prompts/`):** Prompts are resolved dynamically (`pinned ?? current`), logged as `id@version` per `T#` in `handoff.md`, and auto-incremented (`status: pending_review`, `max_lines: 60`) only when RDD receipts show the same finding category recurring `>= 2` times on the same version, with automatic 2-strike rollback (`status: reverted`).

## Consequences

- **Positive:** Zero manual CLI spec creation; zero manual prompt engineering; optimal subscription quota usage on both Google and Anthropic; deterministic quality gates across the full SDLC.
- **Negative / Tradeoffs:** Requires initializing `~/.config/ai-workflow` as a Git repository, maintaining the `ai-delegate` wrapper, and keeping `GEMINI.md` / `GLOBAL_RULES.md` under strict byte/line budgets (`<= 200` lines, `<= 24000` bytes).
