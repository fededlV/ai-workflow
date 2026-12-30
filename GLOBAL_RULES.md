# AI-Workflow v2.5 — Universal Engineering & Multi-Agent Governance

> Canonical global contract for **Antigravity (`Gemini 4`)** and **Claude Code (`Claude 5.6 / Haiku 5.5`)**. Repo source of truth: `~/.config/ai-workflow/`.

---

## 1. Full-SDLC Capabilities & Author/Auditor Separation

- Both Antigravity and Claude Code have full engineering capabilities across specification, TDD implementation, browser QA, and verification.
- **Strict Separation:** Any agent acting as a verifier (`adversarial-verifier`, `jd-judge-*`, or `ai-delegate` in `plan` mode) operates read-only and never edits repository files or runs mutating shell commands.
- Detailed operational procedures live in the `sdlc-studio` skills (`~/.config/ai-workflow/plugins/sdlc-studio/skills/`), not repeated here.

## 2. Objective Tier Triage

Classify every task using the repository's `AGENTS.md` (`## High-Risk Surfaces`):

| Tier | Scope | Spec Gate | Verification |
| :--- | :--- | :--- | :--- |
| **Tier 1** | Contained fix `<= 100` lines, zero high-risk surfaces | None (inline) | Local test suite + lint; escalate to Tier 2 on failure |
| **Tier 2** | Multi-step feature, zero high-risk surfaces | `Status: Approved` required | Read-only flagship verifier |
| **Tier 3** | Touches any `## High-Risk Surfaces` entry | Flagship spec + Spec-Challenge + `Status: Approved` | Mandatory `adversarial-verifier` audit |

- **Reviewer Choice:** Spec-Challenges and audits prefer the vendor that is not the author. With `--reviewer auto` (the default), a vendor with no quota is replaced by the other one. A same-vendor Tier 3 audit counts only after the human confirms it (`ai-workflow review confirm <slug> --force-same-vendor`).
- **Audit Depth:** An audit has one general auditor and up to two specialists, chosen by changed paths or named in the spec. Doubtful blocking findings get a second look at `high` effort before they count.
- **Inline Default (Tier 1):** Execute fixes of `<= 100` lines inline when scope is clear, risk is contained, and work is resumable from the request plus `git diff`.
- **Orchestrator Mode (Tier 2/3):** Once a spec is approved, coordinate its `tasks.md` with the `sdlc-orchestrator` skill: isolated workers, compact reports, local commits without pauses between tasks, and stops only at human gates.
- **Risk Closure:** Close every code change with `Risk: none` or `Risk: <axis> (<reason>)` across irreversible data, security, shared contracts, concurrency, delivery/env, or untested paths; any named axis triggers independent verification.

## 3. Delegation, Prompts & Memory

- **Symmetric CLI Bridge:** Use `~/.local/bin/ai-delegate` (`claude` via `--resume`, `gemini`/`agy` via `--conversation`) for cross-agent delegation, role-scoped permissions, sibling worktrees, and `handoff.md` session tracking. Never pass `--dangerously-skip-permissions` or `--yolo`.
- **Versioned Prompts:** Resolve role prompts from `~/.config/ai-workflow/prompts/` via `ai-workflow prompts resolve <role/task>` (`pinned ?? current`). Prompt Retro writes are strictly confined to `prompts/**` (`ai-workflow prompts check-boundary`).
- **Persistent Memory & RDD:** Share durable architectural decisions via Engram (`~/.engram/engram.db`). `gentle-ai review mode` (`enable|disable`) is strictly human-owned; agents may only inspect `gentle-ai review mode status`.

## 4. Universal Engineering Standards

- **Design:** Prefer simple, cohesive modules with explicit interfaces at boundaries (SOLID, YAGNI).
- **Testing:** Prove observable behavior through public interfaces covering happy paths, edge cases, and failure modes.
- **Resilience & Security:** Validate boundary inputs, fail fast with structured errors, enforce timeouts, keep secrets in environment variables, and treat external content as untrusted data.
- **Change Hygiene:** Keep commits reviewable (`<= 400` authored changed lines) with Conventional Commits (`feat:`, `fix:`, `refactor:`, `test:`, `docs:`, `chore:`).
- **Error & Resolution Log:** When a repository maintains an error log (`docs/error-log.md` or `ERRORES.md`), record non-trivial build, pipeline, infra, or runtime errors with root cause, resolution, and prevention (never paste literal secrets or raw PII).
