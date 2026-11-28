# Handoff Log: `011-observability-sre-and-performance`

- **Spec:** `specs/011-observability-sre-and-performance/spec.md`
- **Tasks:** `specs/011-observability-sre-and-performance/tasks.md`
- **Current Phase:** `Build`
- **Created:** `2026-11-28`

---

## 1. Handoff Status

- **Spec Status:** `Approved` (by `fede`, `2026-11-28`)
- **Completed Tasks:** `T1`, `T2`, `Adversarial Diff Review (S11.1–S11.3 PASS)`
- **Pending Tasks:** `None (Release v3.x Wave 1 Complete)`

---

## 2. Spec-Challenge & Review Notes

- **Round 1 (`2026-11-28`, Claude Code `architect/spec-challenge`):** Verdict `NOT READY FOR APPROVAL` on initial draft (`5B / 7I / 4M` combined with `010`). All `B1`, `B2`, `B5`, `I1`, `I4`, `I5`, `I7`, `M2`–`M4` addressed.
- **Round 2 (`2026-11-28`, Claude Code `architect/spec-challenge`):** Confirmed all Round 1 items closed; caught `R2-B2` (`node --input-type=module --check <file>` fails on Node v22 with `ERR_INPUT_TYPE_NOT_ALLOWED`; must use stdin redirection `< packs/api/files/perf/smoke-load.js`) and `M-R2-2` (explicit unit conversion `2.5s == 2500ms` and inclusive `<=` bound alignment with `web-quality-checklist.md`). Both resolved in `spec.md`.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Spec-Challenge R1` | `claude` | `claude-opus` | `-` | `main (read-only)` | `2026-11-28` |
| `Spec-Challenge R2` | `claude` | `claude-opus` | `-` | `main (read-only)` | `2026-11-28` |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Spec-Challenge R1` | `architect/spec-challenge@v1` | `-` | `claude` | `-` | `5B / 7I / 4M (combined 010+011)` |
| `Spec-Challenge R2` | `architect/spec-challenge@v1` | `-` | `claude` | `-` | `2B / 4I / 3M (combined 010+011)` |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-11-28` | `antigravity` | Assert `total-blocking-time <= 200ms` in `lighthouserc.json` as lab proxy for field `INP` | Lighthouse CI navigation runs cannot measure field INP; TBT is the standard lab correlate | `B5` |
| `2026-11-28` | `antigravity` | Scope all SRE/OTel/Perf templates into `packs/{api,web,lang-*}/files/` instead of base `templates/` | Prevents unnecessary files on projects that do not enable those packs and leverages `validate_schemas.py --packs` | `I1` |
| `2026-11-28` | `antigravity` | Validate `smoke-load.js` via `node --input-type=module --check < file` (stdin redirection) | Node v22 rejects `--input-type=module` with a filename argument (`ERR_INPUT_TYPE_NOT_ALLOWED`) | `R2-B2` |
