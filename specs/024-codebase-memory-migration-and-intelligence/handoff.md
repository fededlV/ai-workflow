# Handoff Log: `024-codebase-memory-migration-and-intelligence`

- **Spec:** `specs/024-codebase-memory-migration-and-intelligence/spec.md`
- **Tasks:** `specs/024-codebase-memory-migration-and-intelligence/tasks.md`
- **Current Phase:** `Complete`
- **Author Agent:** `antigravity`
- **Created:** `2026-12-17`

---

## 1. Handoff Status

- **Spec Status:** `Approved`
- **Completed Tasks:** `T1`, `T2`, `T3a`, `T3b`, `T4a`, `T4b`, `T4c`, `T5a-1`, `T5a-2`, `T5b`, `T5c`, `T5d`, `T5e`, `T6`, `T7`
- **Pending Tasks:** `T8` (`Route: human-only`)
- **Prepared `T4a` Patch (applied in `T4b` `bc01482`):** `/tmp/spec-024-t4-review-runner.tKuMTm.patch`
- **`T7` Regression Evidence (`2026-12-18`):** Exit `0` (`=== T7 ALL PASSED ===`; `bash -n`, `py_compile`, `validate_schemas.py`, all offline `tests/test_*.sh`, throwaway-`HOME` `sync-links` + `verify_budgets.py` + `--strict-footprint` + `test_t4_skills.sh` + `test_doctor.sh` 39/39, `test_codebase_memory.sh` 45/45, `test_review_runner.sh` 40/40, `test_review_gate.sh` 102/102). Full log: `/tmp/spec-024-t7-evidence.zP3bYd.log`.

---

## 2. Parent Evidence (2026-12-17)

- **Baseline Commit:** `8cc2ebb1bf1b57e20b75fd9054d4f1c4505a4447` (`main`, post-Spec 023 `T7`).
- **Live `codebase-memory-mcp` CLI stdout, cache layout, & SQLite forensic findings (empirically verified on `0.8.1`):**
  - Binary: `/home/fede/.nvm/versions/node/v20.19.6/bin/codebase-memory-mcp` (`267 MB` ELF 64-bit native binary, `0.8.1`).
  - Cache dir (`ls -lh ~/.cache/codebase-memory-mcp/`): `_config.db` (`12 KB`) and `home-fede-Proyectos-SaaSStockDepositControl-backend.db` (`6.2 MB`, confirming `{entry_name}.db` naming).
  - Exact `cli list_projects '{}'` stdout (`2>/dev/null`): `{"projects":[{"name":"home-fede-Proyectos-SaaSStockDepositControl-backend","root_path":"/home/fede/Proyectos/SaaSStockDepositControl/backend","nodes":1470,"edges":5665,"size_bytes":6422528}]}`.
  - Exact `cli detect_changes` stdout schema (`since="HEAD~1"`, `depth=1`): keys `['changed_count', 'changed_files', 'depth', 'impacted_symbols']` (`changed_count: 84`, `len(changed_files): 84`, `len(impacted_symbols): 20`, `depth: 1`).
  - Live `file_hashes` rows (`SELECT rel_path, length(sha256), mtime_ns, size FROM file_hashes LIMIT 5`): `[('pyproject.toml', 0, 1792980532974858099, 210), ('docker-entrypoint.sh', 0, 1793037154378166832, 1568), ...]` — `length(sha256) == 0` with populated `(mtime_ns, size)`.
  - Write-side-effect & WAL behavior: `--version` creates `0` files in an empty `HOME`; `config list` creates `_config.db` (`PRAGMA journal_mode = WAL`). `read_sqlite_snapshot()` copies `<db>` + `-wal`/`-shm` into a `0o700` disposable `TemporaryDirectory`, reading uncheckpointed WAL frames with zero `$HOME` writes.
  - Upstream `DeusData/codebase-memory-mcp` CVE & config verification: `CVE-2026-114496` fixed in `0.9.0`; `CVE-2026-114499` fixed in `0.10.0`; `CVE-2026-114494`/`CVE-2026-114495` fixed in `0.9.0` and refined in `0.12.1` (Oct 2026); `ignore_worktrees` documented upstream (`config set ignore_worktrees true`). Minimum version floor: `>= 0.12.1`.
- **Empirically observed Antigravity `run_command` PTY & env markers (`r4 I2` verified):**
  - Inside Antigravity `run_command`: `sys.stdin.isatty() == True` (PTY!), with env keys `ANTIGRAVITY_AGENT`, `ANTIGRAVITY_CONVERSATION_ID`, `ANTIGRAVITY_TRAJECTORY_ID`, `ANTIGRAVITY_LS_ADDRESS`, `ANTIGRAVITY_PROJECT_ID`, `ANTIGRAVITY_ROOT_CONVERSATION_ID` (plus Claude Code's `CLAUDECODE` / `CLAUDE_CODE_*` and repo's `AI_WORKFLOW_DELEGATED`). Gate 1 matches prefixes `ANTIGRAVITY_` / `CLAUDE_CODE_` and exact `CLAUDECODE` / `AI_WORKFLOW_DELEGATED` unconditionally, even on a PTY and even with `--confirm-live-home`.
- **Complete `codegraph`, Gentle-AI Markdown, & Ownership Ledger inventory:**
  - **12** Markdown files carry `<!-- gentle-ai:codegraph-guidance -->`: `3` Claude `jd-*` (`tools:` has `mcp__codegraph__codegraph_explore`), `5` Claude `review-*` (`tools: []`), `3` symlinked-dir Antigravity `jd-*` (no `tools:`), and `1` `~/.gemini/config/gentle-ai/guidance.md` (`:604-634`).
  - Both `~/.claude/agents/.gentle-ai-native-agent-ownership.json` (`8` entries) and `~/.gemini/config/agents/.gentle-ai-native-agent-ownership.json` (`3` entries) exist (`version: 1`) and are intentionally preserved untouched.
  - `~/.gemini/config/mcp_config.json` `mcpServers["codebase-memory"]` carries `env.NODE_ENV`, preserved without printing values.
- **Current budget & duplication baseline:** Antigravity global = `4,604 B`, Claude `CLAUDE.md` = `4,776 B` / `55` lines, `sdlc-studio` skills = `8` skills / `16,558 B`, `0` `>= 50`-char duplications across all 4 `rules/*.md`.

---

## 3. Spec-Challenge & Review Notes

- **Round 1 (Claude `opus`, `challenge-r1`): `NOT_READY` (2 Blocking, 12 Important, 6 Minor).** All 20 findings resolved.
- **Round 2 (Claude `opus`, `challenge-r2`): `NOT_READY` (3 Blocking, 5 Important, 6 Minor).** All 14 findings resolved.
- **Round 3 (Claude `opus`, `challenge-r3`): `NOT_READY` (1 Blocking, 5 Important, 4 Minor).** All 10 findings resolved.
- **Round 4 (Claude `opus`, `challenge-r4 --force-round`): `NOT_READY` (1 Blocking, 5 Important, 6 Minor).** All 12 findings verified empirically and resolved on disk:
  - `B1`: Recorded real `cli list_projects '{}'`, `cli detect_changes`, and `~/.cache/codebase-memory-mcp/` `{entry_name}.db` evidence in §2/`A1`; required strict JSON structure validation (`data["projects"]` list of dicts with string `name`/`root_path`; `impacted_symbols` list; `changed_files` list of strings; `changed_count` int or derived `len(changed_files)`; unparseable `--version` -> `unsupported_binary`); widened fail-open catch to `except Exception` in both `collect_blast_radius` and `doctor.py` helpers with RED wrong-shape & garbage-version tests.
  - `I1`: Scoped `< 150ms` timing test directly to in-process `collect_blast_radius` (`T4c`) while asserting `0` spawns in full `review audit` tests.
  - `I2`: Probed live Antigravity `run_command` (`stdin.isatty() == True`, `ANTIGRAVITY_*` env vars) and updated Gate 1 to match prefixes `ANTIGRAVITY_` and `CLAUDE_CODE_` plus `CLAUDECODE` and `AI_WORKFLOW_DELEGATED`.
  - `I3`, `I4`: Split `T4` into `T4a` (`worker`: patch prep), `T4b` (`human-only`: applies protected `bin/lib/review_runner.py` patch cleanly via `sdlc-orchestrator` §4 stop gate), and `T4c` (`worker`: `tests/test_review_runner.sh` suite), and split `T5a` into `T5a-1` (`CODEGRAPH-RETIRED`) and `T5a-2` (`CBM-HEALTH` + WAL zero-write test) so every slice stays well under `400` lines.
  - `I5`: Aligned `AGENTS.md` `Never` wording with `T5b` refusal tests (`--binary <nonexistent>` + temp `--backup-dir`, guard executing before any target read).
  - `M1`–`M6`: Moved `AGENTS.md` High-Risk/Never updates into `T1` and narrowed `T2` Risk Tier label (`M1`); specified `Path(binary).absolute()` to preserve symlinked binaries across upgrades (`M2`); used `os.path.isabs` in `CBM-HEALTH` (`M3`); added `spec.repo.top` path containment check on `changed_files` before disk reads (`M4`); aligned `ADR 0009` Decision 1 with `review_runner.py` `HOME` usage (`M5`); documented `read_sqlite_snapshot` DB copy cost and torn-snapshot `sqlite3.DatabaseError` handling (`M6`).
- **Round 5 (Claude `opus`, `challenge-r5 --force-round`): `READY FOR APPROVAL` (0 Blocking, 4 Important implementation notes, 6 Minor notes).**
  - Accepted non-blocking implementation notes to apply cleanly during Build (`T4a`–`T8`) without altering spec intent or invalidating the `READY` receipt:
    1. Keep `Verify` cross-vendor by running the opposite vendor of whichever agent executes Build (defaulting to `--reviewer claude` when Antigravity builds `T1`–`T7`).
    2. Run `refuse_secrets(scan_text(impact_text, "impact"))` inside `prepare_audit` (outside `collect_blast_radius`'s `except Exception` fail-open block) so detected secrets reliably raise `ReviewError` (`exit 2`).
    3. In `T5b` live-guard tests, avoid flaky `~/.claude.json` host-hash comparison during active sessions by verifying "no target read before guard" in-process (patching `open`/`Path.read_bytes`) alongside `--binary <nonexistent>` subprocess refusal checks.
    4. Strip/override `XDG_CACHE_HOME` and `XDG_CONFIG_HOME` in disposable-`HOME` binary probes and `config set` calls (tested in `T5a-2` with `XDG_CACHE_HOME` set).
    5. Minor build notes: use `git show HEAD:bin/lib/review_runner.py > "$T/rr.py"` + `py_compile` in `T4a`; use `home = Path.home()` in `S24.4a`; use in-process `unittest.mock.patch` for `T5e` failure-injection/TOCTOU tests; keep `T6` throwaway-`HOME` active MCPs `<= 5` for `--strict-footprint`; include offending env var name in Gate 1 error hint; prefer `npm uninstall -g codebase-memory-mcp` under Node `v20.19.6` in `T8` step 6 if installed via npm.
- **Audit Round 1 (Claude `opus`, `audit-r1`, `reviewer/adversarial-diff-review@v4`): `REVIEW_VERDICT: PASS` (0 Blocking, 11 non-blocking observations).** All automated criteria `S24.1a`–`S24.6b` verified `PASS`; `S24.6c` (`T8`, `Route: human-only`) awaits human execution on live `$HOME`.

---

## 4. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | claude | opus | bc793900-28af-4a9d-9e69-d91283456a49 | - | 2026-12-17 |
| challenge-r2 | claude | opus | a82ddc39-db2a-4540-b704-3b1c388a97cb | - | 2026-12-17 |
| challenge-r3 | claude | opus | 2a89aa97-c6b2-430b-bbc8-575ec8a83fb6 | - | 2026-12-17 |
| challenge-r4 | claude | opus | b85448a9-9576-4306-b764-8e8233488b16 | - | 2026-12-17 |
| challenge-r5 | claude | opus | 42aa116d-3bfa-4dde-97de-18d2a5637d33 | - | 2026-12-18 |
| audit-r1 | claude | opus | 5195130e-68ca-4c74-900d-ab326a6be40e | - | 2026-12-18 |

---

## 5. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | architect/spec-challenge@v3 | - | opus | - | NOT_READY |
| challenge-r2 | architect/spec-challenge@v3 | - | opus | - | NOT_READY |
| challenge-r3 | architect/spec-challenge@v3 | - | opus | - | NOT_READY |
| challenge-r4 | architect/spec-challenge@v3 | - | opus | - | NOT_READY |
| challenge-r5 | architect/spec-challenge@v3 | - | opus | - | READY |
| audit-r1 | reviewer/adversarial-diff-review@v4 | - | opus | - | PASS |

---

## 6. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-17` | `human + antigravity` | Option A: Keep `bin/ai-delegate` headless `plan` mode zero-MCP (`S22.1b`), inject `detect_changes` via `review_runner.py`, and grant 10 read-only tools in Claude `adversarial-verifier.md` (keeping Antigravity `enabledTools` zero-MCP) | Preserves 100% mechanical read-only verifier enforcement across both vendors (no generic `call_mcp_tool` dispatcher) and avoids cold-start MCP spawns in headless reviews while delivering blast-radius data via `audit-r<N>.impact`. | `ADR 0009`, `S24.3b`, `S24.4` |
| `2026-12-17` | `human + antigravity` | Replace `mcp__codegraph__*` with the 10 read-only `mcp__codebase-memory__*` tools in Gentle-AI's Claude `jd-*` subagents while preserving `tools: []` on detached `review-*` lenses and stripping `codegraph-guidance` across all 12 Gentle-AI Markdown files | Gives Judgment Day judges/fixers live read-only graph intelligence after `codegraph` removal without breaking Gentle-AI RDD's zero-tool detached lens contract or leaving stale guidance in `~/.gemini/config/gentle-ai/guidance.md`. | `ADR 0009`, `S24.5b` |
| `2026-12-17` | `antigravity` | Require `codebase-memory-mcp >= 0.12.1`, read WAL DBs via disposable-dir `read_sqlite_snapshot`, compare `file_hashes` via `sha256` when non-empty else `(mtime_ns, size)`, and catch `Exception` fail-open | `0.12.1` includes the refined fix for `CVE-2026-114494`/`114495`; `read_sqlite_snapshot` sees uncheckpointed WAL writes with zero `$HOME` side effects; live `file_hashes` leaves `sha256` empty; broad `Exception` catch prevents malformed JSON from crashing audits with exit `1`. | `S24.4`, `S24.5` |
