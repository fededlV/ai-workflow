# Handoff Log: `004-brownfield-entry-modes`

- **Spec:** `specs/004-brownfield-entry-modes/spec.md`
- **Tasks:** `specs/004-brownfield-entry-modes/tasks.md`
- **Current Phase:** `Build`
- **Created:** `2026-11-27`

---

## 1. Handoff Status

- **Spec Status:** `Approved` (by `fede`, `2026-11-27`)
- **Completed Tasks:** `T1a`, `T1b`, `T2a`, `T2b`, `T3`, `Adversarial Diff Review (0 Blocking, I5/I6 hardened)`
- **Pending Tasks:** `None (Release v2.7 Complete)`

---

## 2. Spec-Challenge & Review Notes

- **Round 1 (`2026-11-27`, Claude Code `architect/spec-challenge`):** Verdict `NOT READY FOR APPROVAL` on initial draft.
  - Addressed all Blocking (`B1`, `B2`, `B3`, `B6`, `B7`), Important (`I1`, `I2`, `I3`, `I8`, `I9`, `I10`, `I11`), and Minor findings:
    - Elevated to `Tier 3` and added `**Surfaces:**` glob list.
    - Created `handoff.md`.
    - Added zero-write `--dry-run`, symlink/dangling-symlink/realpath boundary guards (`S4.5`, exit `6`), and `--force` backup.
    - Unified `ai-workflow init` onto `bin/project-bootstrap` and moved mode-specific templates to `templates-optional/entry-modes/`.
    - Removed unfinished `009` (`product/brief`) dependency from v2.7 scope and noted `.ai-workflow.yml` ownership by `007`.
    - Defined ordered detection precedence table, edge cases, CLI exit codes, and split `T1` into `T1a`/`T1b`.
- **Round 2 (`2026-11-27`, Claude Code `architect/spec-challenge`):** Verdict `NOT READY FOR APPROVAL` (1 blocker `B-R2-1`, 1 important `I-R2-1`, minor notes).
  - Addressed all Round 2 findings: moved `ai-workflow init --dry-run` verification from `T1b` to `T3` (`B-R2-1`); specified `AI_WORKFLOW_ROOT` + `readlink -f` resolution (`I-R2-1`); added nested git subdir guard, `.yaml` workflow glob, exit `1`/`ABORTED` docs, and split `T2` into `T2a`/`T2b`.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Spec-Challenge R1` | `claude` | `claude-opus` | `-` | `main (read-only)` | `2026-11-27` |
| `Spec-Challenge R2` | `claude` | `claude-opus` | `-` | `main (read-only)` | `2026-11-27` |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Spec-Challenge R1` | `architect/spec-challenge@v1` | `-` | `claude` | `-` | `7B / 11I / 6M (combined 004+005)` |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-11-27` | `antigravity` | Unify `ai-workflow init` onto `bin/project-bootstrap` | Eliminates duplicate template-copying code and guarantees `--dry-run`, `--mode`, and symlink guards across both CLIs | `I1` |
| `2026-11-27` | `antigravity` | Place mode-specific templates in `templates-optional/entry-modes/` | Prevents greenfield repos from receiving legacy/in-progress reports | `I2` |
