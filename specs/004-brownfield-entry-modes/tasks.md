# Tasks: `004-brownfield-entry-modes`

- **Spec:** `specs/004-brownfield-entry-modes/spec.md` (`Status: Draft`)
- **Tier:** `Tier 2` | **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1** (`bin/lib/detect_mode.py` + `--dry-run`/`--mode` in `bin/project-bootstrap` + `tests/test_entry_modes.sh`) — *depends on `specs/001`*
  - **Commit:** `feat(bootstrap): add greenfield/in-progress/legacy mode detection and --dry-run`
  - **Verify:** `bash tests/test_entry_modes.sh`
  - **Risk:** `Risk: shared-contracts (must remain 100% non-destructive on existing repos)`

- **T2** (`prompts/architect/reverse-spec.md`, `prompts/reviewer/health-audit.md`, `templates/docs/health-audit-report.md`) — *depends on T1*
  - **Commit:** `feat(prompts): add reverse-spec and onboarding health-audit prompts and report template`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_entry_modes.sh`
  - **Risk:** `Risk: none`

- **T3** (Wire entry-mode routing in `ai-workflow init` and concise pointer in `sdlc-intake-and-spec`) — *depends on T2*
  - **Commit:** `feat(cli): integrate entry-mode detection into ai-workflow init`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: none`
