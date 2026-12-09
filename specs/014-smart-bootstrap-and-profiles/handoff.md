# Handoff Log: `014-smart-bootstrap-and-profiles`

- **Spec:** `specs/014-smart-bootstrap-and-profiles/spec.md`
- **Tasks:** `specs/014-smart-bootstrap-and-profiles/tasks.md`
- **Current Phase:** `Build`
- **Created:** `2026-12-09`

---

## 1. Handoff Status

- **Spec Status:** `Approved` (by `fede`, `2026-12-09`)
- **Completed Tasks:** `T1`, `T2`, `T3`, `T4` (`tests/run_all.sh` 100% PASS + `S13.4` zero side effects)
- **Pending Tasks:** `Optional: Cross-Vendor Adversarial Diff Review (Claude Code) & git commits`

---

## 2. Spec-Challenge & Review Notes

- **Pre-build Spec-Challenge (`2026-12-09`):** Explicitly waived by human (`fede` replied `approved` directly after reviewing `spec.md`).
- **Adversarial Diff Review R1 (`2026-12-09`, Claude Code `reviewer/adversarial-diff-review`):** Verdict `FAIL` (Security: `PASS`; `S14.1`–`S14.4` `PASS`; `S14.5` missing `3.1.0` no-profile test). Reported `B1` (`CHANGELOG.md` + `ADR 0002`), `B2` (waiver logged above), `B3` (`S14.5` 3.1.0 fixture), `I1` (Go `$$(gofmt -l .)` escaping in `Makefile`), `I2` (`upgrade.py` single task runner when `profile` is explicit), `I3` (align `spec.md` `standard` domain exports), `I4` (tighter assertions in `test_smart_bootstrap.sh`), plus minor hardening (`wire_tasks.py` `OSError` guard, atomic temp write in `project-bootstrap`, `"ai"` dependency-only check in `detect_packs.py`). All items fixed and verified with regression tests.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Review-R1 | claude | - | 12febc26-118d-4c58-ac51-63c7e19ea74d | - | 2026-12-09 |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Review-R1 | reviewer/adversarial-diff-review@v2 | - | - | - | - |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-09` | `antigravity` | Default `--profile` to `minimal` for `in-progress`/`legacy` and `standard` for `greenfield`, while keeping `--profile full` for complete v3.1 output | Eliminates 30–43 file noise on existing production repos (verified on `FinanceApp`) without losing full scaffolding on opt-in | `S14.1` |
| `2026-12-09` | `antigravity` | Wire task runners statically via `<pm> run <validated-key>` allowlist instead of copying raw script bodies | Prevents shell injection from untrusted `package.json` while delivering runnable `just`/`make` recipes on day 1 | `S14.3` |
