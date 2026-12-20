# Implementation Tasks: `025-engram-auto-mode-memory-adapter`

- **Spec Reference:** `specs/025-engram-auto-mode-memory-adapter/spec.md` (`Status` must be `Approved` before execution)
- **Delivery Strategy:** Bottom-up TDD (`Red -> Green -> Refactor`), reviewable slices (`<= 400` authored changed lines per commit). Upon human approval, mark `docs/adr/0010-engram-auto-mode-memory-adapter.md` `Status: Accepted`, commit the approved spec and ADR onto branch `feat/025-engram-auto-mode-memory-adapter`, then build inside sibling worktree `../ai-workflow-worktrees/spec-025`. Protected files (`bin/lib/engram_sync.py`, `bin/lib/review_gate.py`, spec `A6`) change only through the reviewed patch in `T1` applied by the human in `T2`. `T5` is `Route: human-only` after merge.
- **Verify Phase Exit Criterion (outside `tasks.md`):** After `T1`–`T4` are `[x] done` and committed, set `Current Phase: Verify`, capture `T4` verification output to `mktemp`, and run `./bin/ai-workflow review audit 025-engram-auto-mode-memory-adapter --reviewer gemini --evidence <file>` from the worktree root until `REVIEW_VERDICT: PASS`. Set `Current Phase: Complete` only after `PASS`.

---

## Task Breakdown

### `T1`: Tests plus reviewed patch for protected `engram_sync.py` and `review_gate.py`
- **Covers Spec IDs:** `S25.1c`–`S25.1h` (engine), `S25.2a`, `S25.3a`, `S25.3b`
- **Dependencies:** `None`
- **Route:** `worker` *(protected paths: writes tests in the worktree and a patch file; never edits the protected files)*
- **Risk Tier:** `high (High-Risk Surface: bin/lib/engram_sync.py, bin/lib/review_gate.py)`
- **Target Modules / Files:**
  - `tests/test_engram_sync.sh` (new RED cases, committed)
  - `tests/test_review_gate.sh` (new RED cases, committed)
  - Patch file `$(mktemp --suffix=.patch)` for `bin/lib/engram_sync.py` and `bin/lib/review_gate.py` (path recorded in `handoff.md` §1)
- **Acceptance Criteria:**
  - [ ] RED cases in `tests/test_engram_sync.sh` drive `python3 -B bin/lib/engram_sync.py memory-save …` for `S25.1c`–`S25.1h`: evaluation order, `--opt value` and `--opt=value` forms (dash-leading values consumed verbatim), `-h`/`--help`, type/topic/title/project/cwd/content validation, one-line `ERROR:`, secret refusal over all four fields, mock fail/hang/missing-interpreter shebang and not-found (`PATH=/usr/bin:/bin`, empty `HOME`) → exit `4` reasons, `AI_WORKFLOW_ENGRAM=off` → `5`, leading-space rule; plus `save()` leading-dash fix and `OSError` fail-open.
  - [ ] RED cases in `tests/test_review_gate.sh`: commit then `ai-workflow memory save` → silent; commit only → reminder; reminder still contains `mem_save` and `do not retry` and names `ai-workflow memory save`.
  - [ ] Patch implements `save_strict(...)` + `memory-save` subcommand (explicit argv parser in the style of `review_gate.parse_agent`: known options only, verbatim value tokens, one `ERROR:` line and exit `2` on misuse), `OSError` handling in `_run()`, the shared leading-space rule, `ENGRAM_SAVE_RE = \b(?:engram\s+save|ai-workflow\s+memory\s+save)\b`, and the new `memory_reminder` text. Patch `<= 400` changed lines; `git apply --check` succeeds on the worktree.
  - [ ] Parent applies the patch in a disposable copy of the worktree (`cp -a` into `mktemp -d`) and detaches it from the worktree's git metadata (`rm -f "$COPY/.git" && git -C "$COPY" init -q`), and runs the verification command there: GREEN; the real worktree stays RED until `T2`.
- **Verification Command (in the disposable copy):** `git apply "$PATCH" && python3 -B -m py_compile bin/lib/engram_sync.py bin/lib/review_gate.py && bash tests/test_engram_sync.sh && bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T2`: Apply the reviewed `T1` patch
- **Covers Spec IDs:** `S25.1c`–`S25.1h`, `S25.2a`, `S25.3a`, `S25.3b`
- **Dependencies:** `T1`
- **Route:** `human-only` (`hooks/pre-tool-guard.py` self-protection)
- **Risk Tier:** `high (High-Risk Surface: bin/lib/engram_sync.py, bin/lib/review_gate.py)`
- **Acceptance Criteria:**
  - [ ] Human runs `git apply "$PATCH"` in `../ai-workflow-worktrees/spec-025`, runs the verification command, and commits (`feat(memory): add strict engram save engine and gate recognition`).
- **Verification Command:** `python3 -B -m py_compile bin/lib/engram_sync.py bin/lib/review_gate.py && bash tests/test_engram_sync.sh && bash tests/test_review_gate.sh`
- **Status:** `[ ] pending`

### `T3`: `ai-workflow memory save` dispatch and rule line
- **Covers Spec IDs:** `S25.1a`, `S25.1b`, `S25.1i`, `S25.4a`
- **Dependencies:** `T2`
- **Route:** `worker`
- **Risk Tier:** `high (High-Risk Surface: bin/ai-workflow, rules/claude-workflow-block.md)`
- **Target Modules / Files:**
  - `bin/ai-workflow`
  - `rules/claude-workflow-block.md`
  - `tests/test_memory_save.sh` (new; starts with `unset AI_WORKFLOW_ENGRAM ENGRAM_PROJECT`) and `tests/run_all.sh`
- **Acceptance Criteria:**
  - [ ] RED `tests/test_memory_save.sh` drives `bin/ai-workflow memory save` end to end with the mock `engram` from a cwd outside the repository (argv, cwd, stdout line, `--project`/`--cwd`, help listing, incomplete-subcommand exits `1`, exit codes passed through).
  - [ ] Add `cmd_memory` (`memory save` → `python3 -B "$script_dir/lib/engram_sync.py" memory-save "$@"` with `script_dir="$(resolve_script_dir)"`, stdin and exit code passed through) and the help line.
  - [ ] Add the one-line fallback rule to `rules/claude-workflow-block.md`.
  - [ ] Register the suite in `tests/run_all.sh`; it passes both standalone and under `run_all.sh`.
- **Verification Command:** `bash -n bin/ai-workflow && bash tests/test_memory_save.sh && python3 -B tests/validate_schemas.py --no-duplication && ( TMP_H="$(mktemp -d)" && trap 'rm -rf "$TMP_H"' EXIT && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" python3 -B tests/verify_budgets.py )`
- **Status:** `[ ] pending`

### `T4`: Records and full regression
- **Covers Spec IDs:** `S25.5a`, `S25.5b`
- **Dependencies:** `T3`
- **Route:** `worker`
- **Risk Tier:** `low (docs only) + regression run`
- **Target Modules / Files:**
  - `docs/roadmap/ROADMAP.md`, `GLOSSARY.md`, `CHANGELOG.md`
- **Acceptance Criteria:**
  - [ ] ROADMAP §9 heading `Specs 023–027`, 025 adapter row, 026 unchanged, new 027 resilience row; §2 `P-03` resolved with `A4` evidence.
  - [ ] `GLOSSARY.md` `Memory Adapter` entry; `CHANGELOG.md` `Unreleased` entry.
  - [ ] Full offline regression passes in a throwaway `HOME` (the live-`$HOME` `tests/run_all.sh` cannot pass in a sibling worktree: `test_t0_rdd_env.sh` checks live `~/.local/bin` symlinks and `verify_budgets.py` diffs the unsynced live `CLAUDE.md`; it runs unmodified in `T5`).
- **Verification Command:** `bash -n install.sh && bash -n bin/ai-workflow && python3 -B tests/validate_schemas.py && ( TMP_H="$(mktemp -d)" && trap 'rm -rf "$TMP_H"' EXIT && HOME="$TMP_H" ./bin/ai-workflow sync-links >/dev/null && HOME="$TMP_H" python3 -B tests/verify_budgets.py && for t in tests/test_*.sh; do [ "$t" = tests/test_t0_rdd_env.sh ] || HOME="$TMP_H" AI_WORKFLOW_ENGRAM=off bash "$t" || exit 1; done )`
- **Status:** `[ ] pending`

### `T5`: Live sync and `permissions.allow` probe
- **Covers Spec IDs:** `S25.4b`, `S25.6a`
- **Dependencies:** Verify `PASS` and merge to `main`
- **Route:** `human-only` (live `$HOME`; `~/.claude/settings.json` is Ask First / High-Risk)
- **Risk Tier:** `high (High-Risk Surface: ~/.claude/CLAUDE.md, ~/.claude/settings.json)`
- **Acceptance Criteria:**
  - [ ] Human runs `ai-workflow sync-links --dry-run`, `ai-workflow sync-links`, and `bash tests/run_all.sh` on live `$HOME`; all exit `0`.
  - [ ] Human adds `"mcp__engram__mem_save"` to `permissions.allow`, opens a new auto-mode session, and asks the agent for one probe `mem_save`.
  - [ ] Outcomes and keep/remove decision recorded in `handoff.md` §5. Rollback per spec §5.
- **Verification Command:** `bash tests/run_all.sh && grep -c 'ai-workflow memory save' ~/.claude/CLAUDE.md && jq '(.permissions.allow // []) | index("mcp__engram__mem_save")' ~/.claude/settings.json`
- **Status:** `[ ] pending`
