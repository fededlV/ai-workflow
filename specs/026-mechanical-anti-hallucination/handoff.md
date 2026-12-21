# Handoff Log: `026-mechanical-anti-hallucination`

- **Spec:** `specs/026-mechanical-anti-hallucination/spec.md`
- **Tasks:** `specs/026-mechanical-anti-hallucination/tasks.md`
- **Current Phase:** `Complete`
- **Author Agent:** `claude`
- **Created:** `2026-12-20`

---

## 1. Handoff Status

- **Spec Status:** `Approved`
- **Completed Tasks:** `T1`–`T7`
- **Pending Tasks:** `None`
- **Patch A (`T4`, for `T6`):** `/tmp/tmp.fPbLQ7OZD8.patch` (sha256 `889477077002bd3e…`)
- **Patch B (`T5`, after patch A):** `/tmp/tmp.JugOWLiQ2V.patch` (sha256 `dce70be570f2c494…`)

---

## 2. Spec-Challenge & Review Notes

- **Round 1 (`gemini`, `2026-12-20`): `NOT_READY`** (6 Blocking, 4 Important, 3 Minor; all verified against the code and addressed):
  - **B1** leaf regex rejected labelled leaves (`S26.1a (header)`), so the dogfood would fail → exact grammar for groups, labelled leaves, tasks, header fields (`S26.1`).
  - **B2** `tests/test_review_gate.sh` mocks/fixtures break under patch A → migrated in `T4`; `S26.6a` reworded.
  - **B3** `tests/test_t1_prompts.sh` and `tests/test_review_runner.sh` hard-code prompt versions → added to Surfaces, `T3a`, `T4`.
  - **B4** `ai-delegate` `EMPTY_RESPONSE` and status precedence with a schema; probes did not use the real invocation shapes → `S26.3b` now defines validation timing, precedence, and the `EMPTY_RESPONSE` exemption; re-probed with the exact shapes (below), `A1` updated.
  - **B5** `--run-verify` cannot pass in a sibling worktree here and `run_all.sh` fails in a throwaway `HOME` → new `A9`, `R3`; the Verify exit criterion uses `--evidence`; `S26.7a` uses the exact `T7` command.
  - **B6** lint before Tier/Status/Baseline checks would flip existing exit-`2` assertions to `8` → explicit preflight order in `S26.2`; fixture approval fields fixed in `T4`.
  - **I1** `templates/AGENTS.md` uses a verb table → `S26.4a` parses it (`just` if `justfile` at baseline, else `make` if `Makefile`). **I2** process-group kill on timeout (`S26.4c`). **I3** §3 must have a leaf (`SL06`); runner re-checks schema shape (`S26.3d`). **I4** cross-vendor receipt check, `Author Agent` values, `Status: Approved` for `Build → Verify` via `review_gate.parse_tasks`, hash-error exit `1` (`S26.5`).
  - **Minors:** empty header → `SL01`; `SL08` covers group/leaf collisions; range ordering and gaps (`S26.1d`); invalid receipt `evidence` → corrupt (`S26.4d`); `T1`/`T3` split into `a`/`b`; `sys.path` insert for `spec_tools.py` imports (`T2`).

- **Round 2 (`gemini`, `2026-12-20`): `READY`** (0 Blocking, 1 Important, 3 Minor). Carried as binding implementation notes; spec/tasks left unchanged so the READY receipt stays current:
  1. **`T3b` (Important):** with `--json-schema`, an `agy` output that is not a single JSON object, or lacks `status: "SUCCESS"` or an object `structured_output`, exits `7` (`DELEGATE_STATUS_ERROR: status=INVALID_JSON` or `SCHEMA_MISSING`) with empty stdout; raw non-JSON is never echoed on stdout in schema mode.
  2. **`T3b`:** place Claude's `--json-schema` exactly where the probe did (after `--tools Read,Grep,Glob --strict-mcp-config`, before `--`, in plan mode; before the prompt in edit mode), the verified shape; the "before `--tools`" wording in `S26.3b` is read as "before `--`". Add `--json-schema <file>` to `ai-delegate` usage help.
  3. **`T4`:** the `specs/loop/tasks.md` fixture rewritten around line 515 of `tests/test_review_gate.sh` (`task 'T1: a'`) is part of the lint-clean migration.
  4. **`T1b`:** `SL07` matches the bullet markers `- **Given:**`, `- **When:**`, `- **Then:**` (line start after indentation), not bare substrings, so quoted markers in prose do not count. **`T5`:** unset or empty `AI_WORKFLOW_VERIFY_TIMEOUT` means `1800`; an empty diff after the commands (`build_diff` raising) is reported as `REVIEW_ERROR: verification commands changed the tree`.

- **Audit round 1 (`gemini`, `2026-12-21`): `PASS`** (24 of 24 criteria met, 0 Blocking, 1 NonBlocking). Evidence: the exact `T7` command, exit `0`, 737 passing checks. Open follow-up, not fixed here so that the receipt stays current:
  - `bin/ai-delegate` resolves `--json-schema` with a plain `cd`. An exported `CDPATH` or a directory starting with `-` breaks a relative path; use `CDPATH= cd -- …`. The runner always passes an absolute path.

### Parent Evidence (`2026-12-20`)

- **Baseline Commit:** `8d1ef7af3dd2000694bdc02956339f2d0aa8d13a` (`main`, after the Spec 025 merge).
- **Versions:** Claude Code `2.1.353`, `agy 1.6.1`.
- **Structured-output probe** (throwaway cwd, schema `{"type":"object","properties":{"verdict":{"type":"string","enum":["PASS","FAIL"]}},"required":["verdict"],"additionalProperties":false}`):
  - `claude -p --output-format json --model haiku --tools "" --json-schema '<schema>' "Return verdict PASS."` → `structured_output: {"verdict":"PASS"}`, `result: "{\"verdict\":\"PASS\"}"`, `is_error: false`.
  - `agy --output-format json --mode plan --json-schema '<schema>' -p "Return verdict PASS. Do not use tools."` → `status: SUCCESS`, `structured_output: {"verdict":"PASS"}`, `response: "{\"verdict\":\"PASS\"}\n"`, `json_schema` echoed.
- **Exact-shape probe (after round 1)**, schema file with `verdict` enum plus `findings` array of objects (`severity` enum, `title`), all `required`, `additionalProperties: false`; a `note.txt` containing `probe file`:
  - `claude -p --output-format json --model haiku --permission-mode plan --append-system-prompt-file sys.txt --tools Read,Grep,Glob --strict-mcp-config --json-schema "$(jq -c . schema.json)" -- "Read note.txt with the Read tool, then return verdict PASS with one Minor finding titled with the file's text."` → `is_error: false`, `num_turns: 3`, `permission_denials: []`, `structured_output: {"verdict":"PASS","findings":[{"severity":"Minor","title":"probe file"}]}`, `result` = the same JSON as text.
  - `agy --output-format json --mode plan --settings '{"permissions":{"allow":["read_file(*)"],"deny":["command(*)"]}}' --json-schema <absolute path>/schema.json -p "You are a reviewer. Read note.txt, then return …"` → `status: SUCCESS`, `error: null`, `denied_actions: null`, `structured_output: {"findings":[{"severity":"Minor","title":"probe file"}],"verdict":"PASS"}`, `response` = the same JSON as text.
- **Guard probe:** `hooks/pre-tool-guard.py --agent claude` with `{"tool_name":"Bash","tool_input":{"command":"bash tests/run_all.sh"}}` → `{"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "allow"}}`, exit `0`.
- **Protected paths:** `PROTECTED_PATHS` in `hooks/pre-tool-guard.py` lists `bin/lib/review_gate.py`, `bin/lib/review_runner.py`, `bin/lib/engram_sync.py`, `bin/lib/secret_scan.py`.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | gemini | gemini-4-neon-high | 8a4cb8df-ef75-4dc1-b8ab-8e53177ea93a | - | 2026-12-20 |
| challenge-r2 | gemini | gemini-4-neon-high | 8fa1e1d7-b4c0-45a7-8673-d8c089aae1e5 | - | 2026-12-20 |
| audit-r1 | gemini | gemini-4-neon-high | fa82c2c0-1f14-4e43-84e8-4a7e372ce42c | - | 2026-12-21 |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | architect/spec-challenge@v3 | - | gemini-4-neon-high | - | NOT_READY |
| challenge-r2 | architect/spec-challenge@v3 | - | gemini-4-neon-high | - | READY |
| audit-r1 | reviewer/adversarial-diff-review@v5 | - | gemini-4-neon-high | - | PASS |

---

## 5. Decisions Log

| Date | Agent | Decision | Rationale | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-20` | `claude` | Verification commands come from `AGENTS.md` at the Baseline Commit, not the working tree or `tasks.md` | The change under audit cannot rewrite what verifies it; `AGENTS.md` is human-owned | `S26.4a` |
| `2026-12-20` | `claude` | No text-verdict fallback when `structured_output` is missing | A fallback would reopen the prose path this spec closes; failure is loud (exit `7`) and Spec 027 owns compat checks | `S26.3b`, `R1` |
| `2026-12-20` | `claude` | The runner calls the linter as a subprocess | Keeps `spec_tools.py` out of the protected Stop-gate import graph | `A7` |
| `2026-12-20` | `claude` | `spec phase` is sanctioned, not enforced | Enforcing would need `hooks/**` changes; deferred | `R6` |
| `2026-12-21` | `claude` | `tests/test_lifecycle_templates.sh` changed although it is not in Surfaces | It pins `adversarial-diff-review@v4`; `S26.3e` moves the prompt to `v5` | `S26.3e`, `S26.7a` |
| `2026-12-21` | `claude` | `T1`–`T5` were built inline by the parent instead of by workers | The host does not start subagents unless the user asks | `tasks.md` |
