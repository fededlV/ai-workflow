# Tasks: `019-serverless-doctor-and-guardrails`

- **Spec:** `specs/019-serverless-doctor-and-guardrails/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `rules/GEMINI.md`, `rules/claude-workflow-block.md`, `bin/project-bootstrap`)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1a** (`rules/GEMINI.md`, `rules/claude-workflow-block.md`)
  - Remove stale ` v2.5` from headers of `rules/GEMINI.md` and `rules/claude-workflow-block.md`; verify `bin/ai-workflow sync-links --dry-run` shows `UPDATE_BLOCK: .../.claude/CLAUDE.md` as its only non-`NOOP` entry, then run `bin/ai-workflow sync-links` (no `--with-hooks`).
  - **Commit:** `docs(rules): remove stale hardcoded v2.5 version labels from global rule headers`
  - **Verify:** `python3 -B tests/verify_budgets.py && ! grep -Fq "v2.5" rules/GEMINI.md rules/claude-workflow-block.md`
  - **Risk:** `Risk: security (High-Risk Surfaces rules/GEMINI.md and rules/claude-workflow-block.md header-only edit; -5 B each)`

- **T1b** (`templates/AGENTS.md`, `templates/CLAUDE.md`, `templates/GEMINI.md`, `templates/GLOSSARY.md`, `bin/lib/detect_packs.py`, `bin/lib/wire_tasks.py`, `tests/test_smart_bootstrap.sh`) — *depends on T1a*
  - Expand `templates/AGENTS.md` `High-Risk Surfaces` with `**/`-prefixed serverless & SQL/schema globs, remove stale `v2.6`/`v2.5` labels from project templates, add `wrangler.json` to `SERVERLESS_FILES` and raw SQL/D1 `data` pack detection in `detect_packs.py` (`_scan_dir_signals`), add local-only Wrangler `--dry-run --outdir .wrangler/dry-run` `build` wiring in `wire_tasks.py`, and add `S19.1`/`S19.2` tests (Fixtures A, B, C + `glob_match`) in `tests/test_smart_bootstrap.sh`.
  - **Commit:** `feat(bootstrap): add serverless/SQL high-risk surfaces, D1 data detection, and wrangler dry-run build wiring`
  - **Verify:** `bash tests/test_smart_bootstrap.sh && bash tests/test_t3_templates.sh && python3 -B tests/verify_budgets.py`
  - **Risk:** `Risk: compatibility (base template change triggers [MANUAL-MERGE] on existing projects' next ai-workflow upgrade)`

- **T2** (`bin/lib/doctor.py`, `tests/test_doctor.sh`, `VERSION`, `bin/project-bootstrap`, `bin/lib/upgrade.py`, `CHANGELOG.md`) — *depends on T1b*
  - Add bounded non-symlink `PROJ-RUNNER` and `PROJ-STUBS` checks in `bin/lib/doctor.py` (filtering stubs to `REQUIRED_VERBS`), update `S2.1` fixture in `tests/test_doctor.sh` + add `S19.3` tests (with `NO_JUST_BIN` PATH), bump `VERSION` and fallbacks in `bin/project-bootstrap` and `bin/lib/upgrade.py` to `3.3.0`, and add `## [3.3.0] - 2026-12-10` in `CHANGELOG.md` (with `### Changed` note for `doctor --project` exit `3`).
  - **Commit:** `feat(doctor): warn on missing task runner and TODO stubs and prepare v3.3.0`
  - **Verify:** `bin/ai-workflow version | grep -Fx "ai-workflow 3.3.0" && bash tests/test_doctor.sh && bash tests/run_all.sh && python3 -B tests/verify_budgets.py`
  - **Risk:** `Risk: compatibility (doctor --project now exits 3 WARN instead of 0 on freshly bootstrapped repos with unwired TODO stubs or missing runner binary)`
