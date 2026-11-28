# Handoff Log: `009-expanded-sdlc-roles`

- **Spec:** `specs/009-expanded-sdlc-roles/spec.md`
- **Tasks:** `specs/009-expanded-sdlc-roles/tasks.md`
- **Current Phase:** `Build`
- **Created:** `2026-11-27`

---

## 1. Handoff Status

- **Spec Status:** `Approved` (by `fede`, `2026-11-28`)
- **Completed Tasks:** `T1`, `T2a`, `T2b`, `T3`, `Adversarial Diff Review (B2, B3, I2, M4, M5 hardened)`
- **Pending Tasks:** `None (Release v3.0 Complete)`

---

## 2. Spec-Challenge & Review Notes

- **Round 1 (`2026-11-27`, Claude Code `architect/spec-challenge`):** Verdict `NOT READY FOR APPROVAL` on initial draft.
  - Addressed all Blocking (`B3`, `B4`, `B5`), Important (`I1`, `I2`, `I3`, `I5`, `I6`), and Minor (`M1`, `M2`, `M3`, `M4`) findings:
    - Renamed `qa/ux-a11y-audit` → `prompts/ux/a11y-audit.md` (role `ux` → `plan`, keeping `qa` edit-capable) (`B3`).
    - Created `handoff.md`, added `**Surfaces:**`, and scheduled `policies/**` registration in `AGENTS.md` (`B4`).
    - Pinned exact `<untrusted_data source="…">…</untrusted_data>` delimiter + `UNTRUSTED_DELIMITER_INJECTION` exit `2` + exact skill sentence (`B5`).
    - Defined `policies/role-permissions.json` schema + `validate_schemas.py --policies` + fail-closed `plan` fallback (`I1`, `I6`).
    - Defined exact MCP sources scanned, per-agent allowlists, `WARN` exit `3` semantics, and version-pinning rules (`I2`, `I3`).
    - Split `T2` → `T2a`/`T2b` (`I5`) and marked `T3` independent (`M4`).
- **Round 2 (`2026-11-28`, Claude Code `architect/spec-challenge`):** Identified `B3` (immutable `reviewer`/`architect` `plan` floor + schema-invalid runtime fallback), `I3` (T3 depends on T2a), `I4` (`ai-delegate` ignores `AI_WORKFLOW_POLICIES_DIR`), `I5` (concrete `D-01-PIN` regex, `known_local_clis`, URL servers), `I6` (case-insensitive delimiter regex, `source` sanitization, missing file exit `2`, zero MCP `env` echo), and `M1`–`M5`.
  - Resolved all Round 2 findings in `spec.md` and `tasks.md`.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Spec-Challenge R1` | `claude` | `claude-opus` | `-` | `main (read-only)` | `2026-11-27` |
| `Spec-Challenge R2` | `claude` | `claude-opus` | `-` | `main (read-only)` | `2026-11-28` |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Spec-Challenge R1` | `architect/spec-challenge@v1` | `-` | `claude` | `-` | `5B / 6I / 5M (combined 006+009)` |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-11-27` | `antigravity` | Use role prefix `ux` (`prompts/ux/a11y-audit.md`) instead of `qa/` | Preserves `qa` edit capability while guaranteeing `ux` audits stay strictly read-only (`plan`) | `B3` |
| `2026-11-27` | `antigravity` | Fail closed to `plan` for all non-builder roles when `role-permissions.json` is missing/invalid | Prevents accidental privilege escalation on config corruption (explicitly demotes `qa` from edit to `plan` only when policy is missing/corrupt) | `I1`, `I6`, `M5` |
| `2026-11-28` | `antigravity` | Hardcode immutable `plan` floor for `reviewer`/`architect` in `ai-delegate` and ignore `AI_WORKFLOW_POLICIES_DIR` at runtime | Enforces `AGENTS.md` `Never` rule even against a tampered policy file or hostile environment variable | `B3`, `I4` |
