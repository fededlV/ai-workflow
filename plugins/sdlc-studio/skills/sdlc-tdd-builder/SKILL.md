---
name: sdlc-tdd-builder
description: Execute approved vertical task slices under strict Red-Green-Refactor TDD, preserving repository invariants, characterization tests for legacy code, and reviewable commit bounds.
---

# SDLC TDD Builder

Use this skill when implementing an approved task (`T#`) from `specs/<change>/tasks.md` or a Tier 1 fast-track fix.

## 1. Execution Protocol

1. **Confirm Authorization:** For Tier 2/3, verify `specs/<change>/spec.md` has `Status: Approved` before writing source files, then set `Current Phase: Build` and `Author Agent` (the agent that writes the code) in `handoff.md`.
2. **Observe RED First:** Write behavioral tests covering happy paths, edge cases, and failure modes through public interfaces. Run the focused test and observe it failing before implementing.
3. **Brownfield / Legacy Safety:** When refactoring existing production modules that lack reliable test coverage, dedicate the first slice exclusively to **characterization tests** locking current behavior before altering production logic.
4. **Implement Minimal GREEN:** Reuse existing helpers and preserve shared invariants (ordering, uniqueness, normalization, validation). Avoid speculative abstractions.
5. **Refactor & Bound:** Clean up only after tests pass. Keep each work-unit commit reviewable (`<= 400` authored changed lines) with Conventional Commits. Mark the task done and continue with the next one without pausing.
6. **Evidence Hand-Off:** Run the task's exact verification command and pass observed outputs alongside `git diff` to `adversarial-verifier` for high-risk tasks. Keep full logs in files created with `mktemp`, and report only the exit code and a short summary. When all slices are done, commit the final `tasks.md` first, then set `Current Phase: Verify` and run `ai-workflow review audit <slug> --evidence <file> --reviewer <other vendor>`. Set `Complete` only after `PASS`.
7. **Defect Journaling:** If the project tracks `docs/error-log.md` or `ERRORES.md`, note any tricky bug or environment failure hit during implementation along with its root cause and fix (redacting all credentials).
