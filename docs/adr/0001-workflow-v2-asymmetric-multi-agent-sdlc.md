# ADR 0001: AI-Workflow v2.5 — Conversational Multi-Agent SDLC, Asymmetric Model Ladder & Self-Optimizing Prompts

- **Date:** `2026-11-14`
- **Status:** `Accepted`
- **Deciders:** Human (`fede`), Antigravity (`Gemini 4 Argon`), Claude Code (`Claude Opus 5.5` / `Sonnet 5.5`)

## Context

The v1 workflow enforced a rigid wall where Antigravity (Gemini) could only write documentation/specs (`Docs Only`) and Claude Code could only write implementation code after manual CLI spec creation (`ai-workflow new-spec`). In practice:
1. It underutilized Antigravity's full-stack coding, native `browser` E2E subagent, and `swarm` capabilities.
2. It imposed heavy spec bureaucracy on trivial fixes while lacking formal structure for E2E browser QA, AppSec, DB migrations, and post-deploy observability.
3. It required manual prompt crafting by the human and lacked a mechanism to route tasks to the most cost-effective builder model followed by a higher-capability verifier model.
4. Many workflow artifacts (`~/.local/bin/ai-workflow`, `~/.gemini/GEMINI.md`, `~/.claude/CLAUDE.md`, plugins) lived outside a single Git repository, preventing atomic commit tracking and rollback.
5. Legacy `@google/gemini-cli` (`~/.nvm/versions/node/v20.19.6/bin/gemini`) is deprecated by Google (`IneligibleTierError: UNSUPPORTED_CLIENT`), whereas `/home/fede/.local/bin/agy` (Antigravity CLI) is active and supports `-p`, `--model`, `--effort`, `--mode`, and `--conversation <id>`.

## Decision

We adopt **AI-Workflow v2.5** with six architectural pillars:
1. **Single Git Source of Truth (`~/.config/ai-workflow`):** All scripts (`bin/`), prompt templates (`prompts/`), project templates (`templates/`), the custom plugin (`plugins/sdlc-studio/`), and global rule sources (`rules/`) reside inside `~/.config/ai-workflow` and are linked into `~/.local/bin/`, `~/.gemini/`, and `~/.claude/` via verified symlinks/markers.
2. **Unconstrained Capabilities + Mandatory Author/Auditor Separation:** Both Antigravity and Claude Code may specify, implement, test, and verify. No reviewer/verifier may ever edit code (`adversarial-verifier` enforces `disallowedTools: [Write, Edit, MultiEdit, Bash]`).
3. **Objective Tier Triage & Asymmetric Model Ladder:**
   - **Tier 1 (Fast Track):** Zero-hop prompt synthesis in the active lightweight model (`3.8 Flash` / `Hydrogen` / `Sonnet 5.5 --effort low`); verified locally via test suite + lint + diff bounds (`<= 100` lines), with zero flagship verification overhead unless checks fail (escalating to Tier 2).
   - **Tier 2 (Feature):** Intermediate builder (`Hydrogen` / `Sonnet 5.5`), verified by the same-family flagship (`Argon` / `Opus 5.5`) inside RDD/Verifier Gate, crossing vendors only if `risk` findings appear.
   - **Tier 3 (Critical — touches `## High-Risk Surfaces`):** Flagship spec + cross-vendor **Spec-Challenge prior to human approval**, followed by mandatory cross-vendor flagship adversarial review.
4. **Symmetric CLI Delegation (`~/.local/bin/ai-delegate`) using `claude` and `agy`:**
   - `ai-delegate claude` wraps `/home/fede/.local/bin/claude` (`--resume <session_id>`, `--permission-mode plan|acceptEdits`).
   - `ai-delegate gemini` (alias `agy`) wraps `/home/fede/.local/bin/agy` (`--conversation <session_id>`, `--mode plan|accept-edits`).
   - Both persist session IDs per `(<agent>, <task>)` in `specs/<slug>/handoff.md` (`## Delegation Sessions`) and log resolved prompt versions under `## Prompt Versions`.
5. **Custom `sdlc-studio` Suite (`agentskills/agentskills`):** Replace noisy third-party skills and the 4 removed generic subagents with 6 focused SDLC skills (`sdlc-intake-and-spec`, `sdlc-model-router`, `sdlc-tdd-builder`, `sdlc-qa-and-browser`, `sdlc-security-and-adversarial-review`, `sdlc-release-and-observability`) and 1 read-only `adversarial-verifier` subagent, shared via symlinks across Antigravity and Claude Code. Enforce zero prose duplication (`>= 50` chars) against `GLOBAL_RULES.md`.
6. **Versioned & Self-Optimizing Prompt Library (`~/.config/ai-workflow/prompts/`):** Prompts are resolved dynamically (`pinned ?? current`), logged as `id@version` per `T#` in `handoff.md`, and auto-incremented (`status: pending_review`, `max_lines: 60`) only when RDD receipts show the same finding category recurring `>= 2` times on the same version, with automatic 2-strike rollback (`status: reverted`) and strict write-boundary enforcement (`ai-workflow prompts check-boundary`).

## Consequences

- **Positive:** Zero manual CLI spec creation; zero manual prompt engineering; full Git history and rollback for every script, skill, prompt, and rule; symmetric `--resume` / `--conversation` session persistence across `claude` and `agy`.
- **Negative / Tradeoffs:** In `~/.claude/CLAUDE.md`, Gentle-AI manages `~618` lines of `<!-- gentle-ai:... -->` blocks, so the `<= 200` lines / `<= 24,000` bytes budget is enforced specifically on the `<!-- ai-workflow:start -->` ... `<!-- ai-workflow:end -->` human-owned block (and in full on `GLOBAL_RULES.md` and `~/.gemini/GEMINI.md`).
