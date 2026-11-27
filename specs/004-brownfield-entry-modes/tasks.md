# Tasks: `004-brownfield-entry-modes`

- **Spec:** `specs/004-brownfield-entry-modes/spec.md` (`Status: Approved`)
- **Tier:** `Tier 3` | **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1a** (`bin/lib/detect_mode.py` + `tests/test_entry_modes.sh` detector cases `S4.1`) — *depends on `specs/001`*
  - **Commit:** `feat(bootstrap): add deterministic greenfield/in-progress/legacy mode detector`
  - **Verify:** `bash tests/test_entry_modes.sh`
  - **Risk:** `Risk: none`

- **T1b** (`bin/project-bootstrap` `AI_WORKFLOW_ROOT` resolution, flag parsing, `--dry-run`, `--mode`, `--yes`, `--force` backup, symlink/realpath guards + `tests/test_entry_modes.sh` cases `S4.2` for `project-bootstrap` and `S4.5`) — *depends on T1a*
  - **Commit:** `feat(bootstrap): add --dry-run, --mode, --force backup, and symlink boundary guards`
  - **Verify:** `bash -n bin/project-bootstrap && bash tests/test_entry_modes.sh`
  - **Risk:** `Risk: shared-contracts (must remain 100% non-destructive and reject symlink escapes)`

- **T2a** (`prompts/architect/reverse-spec.md`, `prompts/reviewer/health-audit.md`, `prompts/README.md` + `S4.3` assertions in `tests/test_t2_ai_delegate.sh`) — *depends on T1b*
  - **Commit:** `feat(prompts): add reverse-spec and onboarding health-audit prompts`
  - **Verify:** `python3 tests/validate_schemas.py && bash tests/test_t2_ai_delegate.sh`
  - **Risk:** `Risk: none`

- **T2b** (`templates-optional/entry-modes/{greenfield,in-progress,legacy}/**`, `GLOSSARY.md` + `S4.4` assertions in `tests/test_entry_modes.sh`) — *depends on T2a*
  - **Commit:** `feat(templates): add optional entry-mode templates and glossary terms`
  - **Verify:** `bash tests/test_entry_modes.sh`
  - **Risk:** `Risk: none`

- **T3** (Delegate `ai-workflow init` to `bin/project-bootstrap`, add `ai-workflow init --dry-run` `S4.2` test in `tests/test_entry_modes.sh`, add concise entry-mode pointer in `plugins/sdlc-studio/skills/sdlc-intake-and-spec/SKILL.md`, register `tests/test_entry_modes.sh` in `tests/run_all.sh`) — *depends on T2b*
  - **Commit:** `feat(cli): unify ai-workflow init with project-bootstrap entry-mode detection`
  - **Verify:** `bash -n bin/ai-workflow && bash tests/run_all.sh`
  - **Risk:** `Risk: shared-contracts (unifies ai-workflow init with project-bootstrap)`
