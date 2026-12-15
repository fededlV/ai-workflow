# Tasks: `021-automated-review-gates-and-engram-sync`

- **Spec:** [spec.md](./spec.md) (`Status` must be `Approved` before T1)
- **Delivery:** TDD, `<= 400` authored changed lines per commit. Every slice includes its tests and is registered in `tests/run_all.sh`. A slice that would exceed the limit is split before commit. Test secrets are assembled at runtime so they never appear literally in a diff.

| Task | Scope | Covers | Depends on | Verification |
| :--- | :--- | :--- | :--- | :--- |
| T0 | Cross-vendor Spec-Challenge with Gemini, then human approval | Gate | - | `READY FOR APPROVAL` and human `Status: Approved` |
| T1 | `bin/ai-delegate`: empty-response and read-denied failures, `--allow-read`, `AI_WORKFLOW_DELEGATED` | S21.2 | T0 | `bash tests/test_t2_ai_delegate.sh` |
| T2 | Prompt versions with `REVIEW_VERDICT`; `Review Gate` and `Baseline Commit` in the template, variants, and `new-spec`; update the variant byte comparison in `test_t3_templates.sh` | S21.1, S21.5 | T0 | `bash tests/test_t1_prompts.sh`, `bash tests/test_t3_templates.sh`, `python3 -B tests/validate_schemas.py` |
| T3 | `bin/lib/engram_sync.py`; export `AI_WORKFLOW_ENGRAM=off` in `tests/run_all.sh` | S21.8 | T0 | `bash tests/test_engram_sync.sh` (isolated `ENGRAM_DATA_DIR`) |
| T4a | `bin/lib/review_runner.py`: spec parsing, hashes, receipts, lock, `review status`, `bin/ai-workflow` command and help | S21.3, S21.6 | T1, T2, T3 | `bash tests/test_review_runner.sh` |
| T4b | `review challenge`: secret scan of spec files, delegation, verdict, rounds, Engram save | S21.3, S21.4a, S21.5, S21.8 | T4a | `bash tests/test_review_runner.sh` |
| T5 | `review audit`: temporary-index diff, evidence, per-file diff secret scan with a column-0 assignment case | S21.4, S21.6 | T4b | `bash tests/test_review_runner.sh` |
| T6a | `bin/lib/review_gate.py`: review gate, closure save, 50-spec timing test | S21.7, S21.8 | T5 | `bash tests/test_review_gate.sh` |
| T6b | Engram reminder from the session transcript | S21.9 | T6a | `bash tests/test_review_gate.sh` |
| T7 | `hooks/sync_hooks.py` `Stop` merge, `PROTECTED_PATHS` entries, `AGENTS.md` surfaces. The agent prepares a patch and tests it on a copy; the **human applies it** | S21.10 | T6b | `bash tests/test_hooks.sh` |
| T8 | Skills, `README.md`, `docs/enforcement-matrix.md`, `install.sh` help, `GLOSSARY.md`, `CHANGELOG.md`, ADR 0007 (next free number), live proof | S21.11 | T7 | `bash tests/run_all.sh`, `python3 -B tests/verify_budgets.py` |
| T9 | Gemini adversarial audit of the full diff; fix and re-verify findings. The human applies any fix to `hooks/**` or the protected `bin/lib` modules | All | T8 | Audit `PASS` |
| T10 | **Human** runs `ai-workflow sync-links --with-hooks` on the real `$HOME` | S21.10 | T9 | Second run reports 0 changes |
