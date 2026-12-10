# Handoff Log: `017-portability-and-e2e-validation`

- **Spec:** `specs/017-portability-and-e2e-validation/spec.md`
- **Tasks:** `specs/017-portability-and-e2e-validation/tasks.md`
- **Current Phase:** `Completed (Adversarial Diff Review APPROVED)`
- **Created:** `2026-12-09`

---

## 1. Handoff Status

- **Spec Status:** `Approved` (human approved 2026-12-09 after Spec-Challenge Round 3 `READY FOR APPROVAL`)
- **Completed Tasks:** `T1 (3d1a1a7)`, `T2a (04f99d5)`, `T2b (5d6b751)`, `T3a (96a175f)`, `T3b (e6aa352)`, `Spec/Handoff (b41aa22)`, `Adversarial Diff Review (APPROVE)`
- **Pending Tasks:** `None`
- **Global Context Budget (`verify_budgets.py`):** Baseline `8c2bc06` Antigravity `4666 B` / Claude `4823 B` → Post-T3b Antigravity `4666 B` / Claude `4823 B` (`+0 B`).

---

## 2. Spec-Challenge & Review Notes

- **2026-12-09 (`claude/opus`, `reviewer/adversarial-diff-review@v2`, Round 1):** Final Verdict **`APPROVE`** — `S17.1 PASS`, `S17.2 PASS`, `S17.3 PASS`, `S17.4 PASS`, `S17.5 PASS`, Bash 3.2 parseability `PASS`, Path-escape/symlink boundaries `PASS`, Documentation DoD `PASS`, Slice sizes `PASS` (`0 Blocking`, `6` non-blocking polish notes: independent `WITH_HOOKS` rollback hint, `GIT_CONFIG_GLOBAL=/dev/null` in `init_git_repo`, exact module-list match in `S17.1`, explicit `[SKIP]` assertion on `infra/main.tf`, `CDPATH=` in `resolve_repo_root`, and follow-up ticket for hardcoded `/home/fede/.local/bin/{claude,agy}` in `bin/ai-delegate:14-15`). Verified with `bash tests/run_all.sh` (`ALL SUITES PASSED T0–T5`, `S13.4` zero side effects) and `verify_budgets.py` (`+0 B` vs `8c2bc06`).

- **2026-12-09 (`claude/opus`, `architect/spec-challenge@v1`, Round 3):** Final Verdict **`READY FOR APPROVAL`** — `0 Blocking`, `0 Important`, `3 Minor` (`m3-1`: symlink backups saved as target-path text require `ln -s "$(cat <backup>/<name>)" <dst>`; `m3-2`: directory backups require `cp -RP`; `m3-3`: `--with-hooks` backup filenames are `antigravity-hooks.json` and `claude-settings.json` — all 3 to be folded into T2a/T2b).
- **2026-12-09 (`antigravity`):** Revised `spec.md` and `tasks.md` to resolve all Round 2 findings (`B-new-1`, `I-new-1`–`I-new-3`, `m-new-1`–`m-new-6`): updated Monorepo `add docker` expectation to `4 preserved` (including both `.dockerignore`); brought `bin/ai-delegate` line 9 (`readlink -f`) into scope; replaced `scripts/restore-backup.sh` references with manual `cp -P` restore from `<backup-dir>/<name>`; split `T2` into `T2a` (`install.sh` + `AGENTS.md` + `S17.2`) and `T2b` (`README.md` + `S17.1`) to stay `<= 400` lines; required Bash 3.2-parseable pre-check in `install.sh`, batched Python boundary check in `bin/project-bootstrap`, `--exclude=.git` + `HOME="$ISO_HOME"` in `S17.3`, `infra/main.tf` `[SKIP]` preservation in IaC fixture, T1 `run_all.sh` registration, and `AGENTS.md` "governance file" wording.
- **2026-12-09 (`claude/opus`, `architect/spec-challenge@v1`, Round 2):** Verdict **`NOT READY FOR APPROVAL`** — `1 Blocking` (`B-new-1`: Monorepo `add docker` preserves 4 files, not 2), `3 Important` (`I-new-1`: `bin/ai-delegate` line 9 `readlink -f`; `I-new-2`: `scripts/restore-backup.sh` incompatible with `sync-links --force-backup`; `I-new-3`: `T2` > 400 lines), `6 Minor` (`m-new-1`–`m-new-6`).

- **2026-12-09 (`antigravity`):** Revised `spec.md` and `tasks.md` to resolve all Round 1 findings (`B1`, `B2`, `I1`–`I7`, `M1`–`M6`): fixed `S17.4` IaC guard assertion to check `rc == 0` + JSON `hookSpecificOutput.permissionDecision` (`deny`/`allow`); brought `bin/project-bootstrap` `readlink -f`/`-m` replacement into scope + added `BASH_VERSINFO[0] >= 4` preflight in `install.sh` & macOS Bash >= 4 docs in `README.md`; relabeled IaC fixture `legacy` (`k8s/`); fixed Monorepo `add docker` assertion to verify `[SKIP]` idempotency; split tasks TDD-first into `T1`, `T2`, `T3a`, `T3b` (`<= 400` lines each); added shared `resolve_root()` covering `cmd_prompts` & removing unused `TEMPLATES_DIR`; specified pure-bash symlink-safe root resolution before `python3` in `install.sh` + `${SYNC_ARGS[@]+"${SYNC_ARGS[@]}"}`; added `install.sh` to `AGENTS.md` High-Risk Surfaces/lint/Boundaries; added `M1`–`M6` edge cases, shims, `SECONDS < 30`, and `scripts/restore-backup.sh` rollback guidance.
- **2026-12-09 (`claude/opus`, `architect/spec-challenge@v1`, Round 1):** Verdict **`NOT READY FOR APPROVAL`** — `2 Blocking` (`B1`: `pre-tool-guard.py` exits `0` with JSON `permissionDecision`; `B2`: `bin/project-bootstrap` uses `readlink -f/-m` and `declare -A`), `7 Important` (`I1`–`I7`), `6 Minor` (`M1`–`M6`).

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Spec-Challenge | claude | opus | 4d144411-88e1-4594-8f4b-5eb33386d014 | - | 2026-12-09 |
| Adversarial-Review | claude | opus | d51bbf25-6c05-4652-999f-629f6d9eae18 | - | 2026-12-09 |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Spec-Challenge | architect/spec-challenge@v1 | - | opus | - | - |
| Spec-Challenge | architect/spec-challenge@v1 | - | opus | - | - |
| Spec-Challenge | architect/spec-challenge@v1 | - | opus | - | - |
| Adversarial-Review | reviewer/adversarial-diff-review@v2 | - | opus | - | - |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-09` | `antigravity` | Keep `VERSION` at `3.1.0` in Block 4; replace GNU `readlink -f/-m` in both `bin/ai-workflow` and `bin/project-bootstrap` and require `Bash >= 4` on macOS (`brew install bash`) | Resolves macOS portability (`B2`) cleanly without rewriting `declare -A` loops, while keeping `VERSION` release bump separate | `§2`, `S17.2`, `S17.3` |
