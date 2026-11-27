# Handoff Log: `007-packs-and-profiles`

- **Spec:** `specs/007-packs-and-profiles/spec.md`
- **Tasks:** `specs/007-packs-and-profiles/tasks.md`
- **Current Phase:** `Build`
- **Created:** `2026-11-27`

---

## 1. Handoff Status

- **Spec Status:** `Approved` (by `fede`, `2026-11-27`)
- **Completed Tasks:** `T1`, `T2a`, `T2b`, `T3a`, `T3b`, `Adversarial Diff Review (I-1..I-3 hardened)`
- **Pending Tasks:** `None (Release v3.0 Wave 1 Complete)`

---

## 2. Spec-Challenge & Review Notes

- **Round 1 (`2026-11-27`, Claude Code `architect/spec-challenge`):** Verdict `NOT READY FOR APPROVAL` on initial draft.
  - Addressed all Blocking (`B1`, `B2`, `B3`, `B4`, `B5`), Important (`I1`, `I2`, `I3`, `I4`), and Minor (`M3`, `M4`, `M5`, `M7`, `M8`) findings:
    - Added `**Surfaces:**` glob list (`B1`) and created `handoff.md` (`B2`).
    - Resolved pack-file collision model (`B3`): language packs namespace container/devcontainer files (`docker/<lang>.Dockerfile`, `.devcontainer/<lang>/devcontainer.json`) so multi-language repos compose with zero collisions, enforced by negative test in `validate_schemas.py --packs`.
    - Defined `VERSION` file (`3.0.0`), `2.x-legacy` baseline, SHA-256 `[MANUAL-MERGE]` detection, non-dry-run upgrade writes, and downgrade refusal (`exit 9`) (`B4`).
    - Split `T2` → `T2a`/`T2b` and `T3` → `T3a`/`T3b` (`B5`).
    - Baked in resolved `OQ-1`/`OQ-3`/`OQ-4`, noted `infra` owned by `010`, defined CLI exit codes (`0|1|2|3|4|6|9`), switched pack skills to portable copy (no `$HOME` symlinks), defined deterministic topological+alphabetical pack ordering, scoped duplication check to `.md` prose, and declared PyYAML dependency.
- **Round 2 (`2026-11-27`, Claude Code `architect/spec-challenge`):** Verdict `NOT READY FOR APPROVAL` (1 blocker `R2-B1`, 5 important `R2-I1`..`R2-I5`).
  - Addressed all Round 2 findings: switched pack order to `kind` precedence (`core < lang < domain`) then alphabetical (`R2-B1`); listed required `pack.json` keys + collision vs `templates/` (`R2-I1`); defined `task_runner`/`ci_provider` behavior (`R2-I2`); documented v3.0 hash-comparison limitation (`R2-I4`); moved `S7.1` negative fixtures into `T1` (`R2-I5`); specified `STATUS: OK (0 changes)`, additive `--packs` merge, and non-SemVer exit `4`. Note on `M2`: repo `AGENTS.md` ` ```globs ` block is out of `007` scope (tracked separately).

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
| `Spec-Challenge R1` | `architect/spec-challenge@v1` | `-` | `claude` | `-` | `5B / 9I / 8M (combined 007+008)` |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-11-27` | `antigravity` | Namespace language-pack container & devcontainer destinations (`docker/<lang>.Dockerfile`, `.devcontainer/<lang>/devcontainer.json`) | Allows multi-language repos (`lang-python` + `lang-ts`) to compose cleanly without relaxing zero-collision schema checks | `B3` |
| `2026-11-27` | `antigravity` | Copy pack-scoped skills into project `.agents/skills/` and `.claude/skills/` instead of symlinking `~/.config` | Keeps repos portable across machines/CI and consistent with bootstrap's no-symlink rule | `I4` |
