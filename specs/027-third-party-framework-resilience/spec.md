# Specification: `027-third-party-framework-resilience`

- **Change ID:** `027-third-party-framework-resilience`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `policies/**`, `bin/ai-workflow`, `bin/lib/codebase_memory_migrate.py`)
- **Surfaces:** `policies/ownership.json` (new), `policies/tool-contracts.json` (new), `bin/lib/tool_compat.py` (new), `bin/ai-workflow`, `bin/lib/doctor.py`, `bin/lib/codebase_memory_migrate.py`, `prompts/reviewer/compat-probe.md` (new), `tests/validate_schemas.py`, `tests/test_tool_compat.sh` (new), `tests/test_doctor.sh`, `tests/test_codebase_memory.sh`, `tests/test_agent_security.sh`, `tests/test_telemetry_budgets.sh`, `tests/test_model_routing.sh`, `tests/run_all.sh`, `docs/playbooks/third-party-upgrades.md` (new), `docs/adr/0012-third-party-ownership-and-tool-contracts.md` (new), `docs/roadmap/ROADMAP.md`, `GLOSSARY.md`, `CHANGELOG.md`, `README.md`
- **Product Brief:** `docs/roadmap/ROADMAP.md` (§9 Post-v3.3 Roadmap, Spec 027, split from Spec 025) & `docs/adr/0012-third-party-ownership-and-tool-contracts.md`
- **Status:** `Approved`
- **Approved By:** `Federico de la Vega`
- **Approval Date:** `2026-12-21`
- **Review Gate:** `auto`
- **Baseline Commit:** `1d77268a1581221b337694db3f896d60aad861f4`
- **Created:** `2026-12-21`

---

## 1. Objective

`ai-workflow` depends on five independently released tools: `claude`, `agy`, `engram`, `gentle-ai`, and `codebase-memory-mcp`. Today those dependencies are implicit:

1. **No recorded contract.** Flags, output shapes, and minimum versions are spread over `ai-delegate`, `engram_sync.py`, `review_runner.py`, and tests that use mock CLIs. A renamed flag is found when a review or save fails.
2. **No recorded ownership.** Several tools write to the same `$HOME` directories. `SYMLINK-HEALTH` only finds dead links, so an installer that replaces a managed symlink with a regular file can go unnoticed. Local edits to vendor files are not recorded either: 11 Gentle-AI agent files differ from its ownership ledgers because of Spec 024 (`A3`), and a sync could revert them.
3. **A health check that is already wrong.** `CBM-HEALTH` reports a healthy `codebase-memory-mcp 0.13.0` as unhealthy while an agent session keeps its daemon open (`A4`).

**Outcome:**

- `policies/tool-contracts.json` and `policies/ownership.json`: the reviewed record of what we rely on and who owns each shared path.
- `ai-workflow compat`: checks the installed tools against the contracts without tokens or changes to the real `$HOME`; `--live` adds real end-to-end calls.
- `doctor --global` gains `TOOL-COMPAT` and `OWNERSHIP`, and `CBM-HEALTH` stops reporting a false warning.
- An upgrade playbook that uses these checks before and after each upgrade.

---

## 2. Assumptions & Preconditions

All probes ran on `2026-12-21`; commands and outputs are in `handoff.md` Parent Evidence.

- `A1` **(Installed versions):** `claude 2.1.354`, `agy 1.6.1`, `engram 3.7.2`, `gentle-ai 4.5.0`, `codebase-memory-mcp 0.13.0`. Each `--version` exits `0` and prints one `X.Y.Z` on stdout. `claude` was `2.1.353` on `2026-12-20`, so warning on every patch release would be noise.
- `A2` **(Offline probes are safe):** with `HOME` set to an empty directory, the `--version` and `--help` probes measured in Parent Evidence need no login, exit `0`, and finish in at most `1.2` s each. `agy --help` prints to stderr. `gentle-ai review capabilities` prints JSON with `contract` and `protocol.major`. `engram save` followed by `engram search` works in a throwaway `HOME`, with or without a git repository in the working directory and without `--project`: a second save on the same `--topic` replaces the first, and the real store is not touched. `engram search` exits `0` both when it finds a memory (its body is on stdout) and when it finds none (`No memories found for: …`).
- `A3` **(Gentle-AI ledgers):** `~/.claude/agents/` and `~/.gemini/config/agents/` each hold `.gentle-ai-native-agent-ownership.json` (`{"version":1,"files":{"<name>":"<sha256>"}}`). All 11 listed files differ from their hash. The ledger hashes equal the pre-Spec-024 backups in `~/.ai-setup-backup/codebase-memory-20261218-102833/`, so the files changed in or after the Spec 024 migration, which removed `codegraph` guidance from them.
- `A4` **(False `CBM-HEALTH`):** `probe_cbm_binary()` runs `config list` with a disposable `HOME`. While a session keeps the account daemon alive, `codebase-memory-mcp 0.13.0` refuses a second cache directory: it exits `1` after about `12` s, past the `3` s limit. `config --help` lists `ignore_worktrees` and exits `0` with the same daemon running.
- `A5` **(Deprecated call):** `cli list_projects '<json>'`, the form used by `review_runner.py` and `codebase_memory_migrate.py`, still works in `0.13.0` but prints `warning: passing raw JSON … is deprecated and will be removed in a future release` on stderr.- `A6` **(Managed paths):** `cmd_sync_links` in `bin/ai-workflow` creates every managed symlink: the fixed list plus one link per `plugins/sdlc-studio/skills/*`. `tests/verify_budgets.py`, run by doctor's `BUDGETS`, already rejects `<!-- gentle-ai:` blocks in `~/.claude/CLAUDE.md`, so this spec does not repeat that check.
- `A7` **(Protected files):** no file in Surfaces is in `PROTECTED_PATHS` of `hooks/pre-tool-guard.py`, so no human-applied patch is needed.
- `A8` **(Test environment):** automated tests use mock CLIs and a throwaway `HOME`, with `AI_WORKFLOW_ENGRAM=off` and `AI_WORKFLOW_TELEMETRY=off`. As in Spec 026 `A9`, `tests/test_t0_rdd_env.sh` only passes from the live checkout.
- `A9` **(Token check on policies):** `tests/validate_schemas.py` rejects the retired tool name `codegraph` in every `policies/*.json` and in `GLOSSARY.md`, so ledger reasons say `Spec 024 migration`.

---

## 3. Acceptance Criteria (Deterministic & Falsifiable)

### `S27.1`: `policies/tool-contracts.json`

**Shape:** `{"schema_version": 1, "tools": {<name>: {"min", "tested", "used_by", "probes"}}}`. `min` and `tested` are `X.Y.Z` strings. `used_by` is a non-empty list of repository paths. A probe is `{"id", "args", "contains"}` or `{"id", "args", "json"}`: `contains` is a non-empty list of literal strings that must all appear in stdout plus stderr; `json` is a non-empty object that maps dotted paths to the value expected in stdout, compared by type and value (`true` does not equal `1`). Every probe must exit `0`.

- **`S27.1a` (validation):**
  - **Given:** the real policy; then copies with one defect each: file missing; `schema_version` not `1`; a tool missing or unknown (the set is exactly the five tools of `A1`); `min` greater than `tested`; a malformed version; an empty `probes`; a duplicate probe `id` within a tool; a `used_by` path that does not exist; an unknown key; a probe with both or neither of `contains` and `json`, or with an empty one; a probe whose `args` are not read-only.
  - **When:** `python3 tests/validate_schemas.py --policies` runs.
  - **Then:** exit `0` on the real file; exit `1` on each copy with a `FAIL: tool-contracts.json: …` line naming the defect and, where one applies, the tool and field. `args` are read-only when their last element is `--help`, or when they equal `["review","capabilities"]`.
- **`S27.1b` (recorded contracts):**
  - **Given:** the real policy.
  - **When:** `tests/test_tool_compat.sh` reads it.
  - **Then:** `min` is `2.1.353` (`claude`), `1.6.1` (`agy`), `3.7.2` (`engram`), `4.5.0` (`gentle-ai`), and `0.12.1` (`codebase-memory-mcp`, equal to `MIN_CBM_VERSION`); the initial `tested` values are the `A1` versions (recorded in the policy, not asserted by the test, so that an upgrade does not need a test change); and the probes require at least:
    - `claude --help`: `--output-format`, `--model`, `--effort`, `--permission-mode`, `--resume`, `--append-system-prompt[-file]`, `--tools`, `--strict-mcp-config`, `--json-schema`.
    - `agy --help`: `--output-format`, `--model`, `--effort`, `--mode`, `--settings`, `--json-schema`, `--conversation`.
    - `engram --help`: `save <title> <msg>`, `search <query>`, `mcp [--tools=PROFILE]`.
    - `gentle-ai review capabilities`: `contract` = `gentle-ai.review-integration/v1`, `protocol.major` = `1`; `gentle-ai review status --help`: `--contract`, `--agent`, `--next-transition`; `gentle-ai review stop-hook --help`: `--agent`.
    - `codebase-memory-mcp config --help`: `ignore_worktrees`; `cli detect_changes --help`: `--project`, `--since`, `--depth`, `--format` (the keys `review_runner.py` sends).

### `S27.2`: `policies/ownership.json`

**Shape:** `{"schema_version": 1, "surfaces": [{"path", "owner", "kind", "updated_by", …}]}`. `path` starts with `~/`. `owner` is `ai-workflow`, `user`, or a tool name from `S27.1`. `updated_by` is the command or person that may change it. `kind` is one of:

- `symlink` (owner `ai-workflow`): adds `source`, a repository path. `path` and `source` may both end in `/*`, meaning one link per child directory of `source`.
- `ledger`: `path` is a Gentle-AI ledger; adds `locally_patched`, an object of file name to reason.
- `json-state`: adds `expect`, an object of top-level key to exact value.
- `shared` (several writers) and `vendor` (written only by its owner): documentation only; `shared` adds `writers`.

- **`S27.2a` (validation):**
  - **Given:** the real policy; then copies with one defect each: file missing; `schema_version` not `1`; a duplicate `path`; an unknown `owner`, `kind`, or key; a missing kind-specific key; a `source` that does not exist; a `path` without `~/` or containing `..`; an empty `locally_patched` reason.
  - **When:** `python3 tests/validate_schemas.py --policies` runs.
  - **Then:** exit `0` on the real file; exit `1` on each copy with a `FAIL: ownership.json: …` line naming the defect and, where one applies, the entry.
- **`S27.2b` (complete and current):**
  - **Given:** `ai-workflow sync-links` applied to an empty throwaway `HOME`.
  - **When:** the symlinks it created are compared with the expanded `symlink` entries.
  - **Then:** both sets of (path, resolved source) are equal. The policy also has: both `A3` ledgers, with the 11 files listed in `handoff.md` Parent Evidence in `locally_patched`, each with the reason `Spec 024 migration`; `~/.gentle-ai/state.json` as `json-state` expecting `installed_agents` = `[]`; `~/.claude/settings.json`, `~/.claude.json`, `~/.gemini/config/mcp_config.json`, `~/.gemini/config/hooks.json`, and `~/.claude/CLAUDE.md` as `shared`; and `~/.engram`, `~/.cache/codebase-memory-mcp`, and `~/.claude/plugins` as `vendor`.

### `S27.3`: `ai-workflow compat [--tool <name>]… [--live] [--json]`

**Contract:** one line per result, `[<STATUS>] <tool> <probe>: <detail>`, in policy order, with `STATUS` one of `PASS`, `WARN`, `FAIL`, `SKIP`. `--json` prints `{"ok", "live", "results": [{"tool", "probe", "status", "detail"}]}`, where `ok` means no `FAIL`. Exit `1` with any `FAIL`; else `3` with any `WARN`; else `0`; `2` on usage errors or an invalid policy file, with one `ERROR:` line. A binary is the first match on `PATH`, else `$HOME/.local/bin/<name>`.

Offline probes run with a fresh throwaway `HOME` and working directory, `XDG_*`, `ENGRAM_*`, and `CBM_*` removed from the environment, stdin from `/dev/null`, and a `20` s limit that kills the process group. Different tools run in parallel.

- **`S27.3a` (version):**
  - **Given:** mock tools reporting, in turn: `tested`; the same major and minor with another patch, not below `min`; another minor or major, not below `min`; exactly `min` when its minor differs from `tested`; below `min`; no `X.Y.Z`; and one tool not installed.
  - **When:** `ai-workflow compat` runs.
  - **Then:** the `version` result is respectively `PASS`; `PASS`; `WARN` containing `untested version`; the same `WARN`; `FAIL` containing `below minimum`; `FAIL` containing `unreadable version`; and a single `SKIP` for the missing tool with none of its other probes run.
- **`S27.3b` (contract probes):**
  - **Given:** mock tools that meet every contract; then one defect at a time: a required string missing, a wrong JSON value, invalid JSON, a non-zero exit, and a probe that sleeps past the limit (lowered by the test).
  - **When:** `ai-workflow compat` runs.
  - **Then:** the first case exits `0`. Each defect exits `1` with one `FAIL` line naming the tool, the probe, and the missing string, JSON path, `invalid JSON`, exit code, or `timeout`; the other probes still run.
- **`S27.3c` (Engram round trip):**
  - **Given:** a mock `engram` with a file-backed store; then variants where `save` exits non-zero, `search` exits non-zero, the saved body is not found, or both versions of a topic are kept.
  - **When:** `ai-workflow compat --tool engram` runs.
  - **Then:** the `round-trip` probe runs, in one throwaway `HOME` and working directory, two `engram save <title> <body> --type decision --topic compat/probe` calls (the argument order of `engram_sync._save_cmd`, no `--project`) whose bodies hold different random tokens, then `engram search <token>` for each. It is `PASS` only when all four commands exit `0`, the second body is on stdout of its search, and the first body is not on stdout of its own; each variant is `FAIL` naming the step.
- **`S27.3d` (no side effects):**
  - **Given:** a caller `HOME` and working directory with known contents, and mocks that write a file into `$HOME` and into the working directory.
  - **When:** `ai-workflow compat` runs, passing or failing.
  - **Then:** the caller's `HOME` and directory are byte-identical, the throwaway directories are gone, and no mock received a model prompt.
- **`S27.3e` (usage and help):**
  - **Given:** an unknown option, `--tool` without a value, `--tool bogus`, and an invalid policy file; then `ai-workflow help`.
  - **When:** each runs.
  - **Then:** the first four exit `2` with one `ERROR:` line and run no tool; `help` lists `compat`.

### `S27.4`: `ai-workflow compat --live`

`--live` runs the offline probes, then the probes below with the real `HOME`. It first prints `NOTE: --live makes one model call per agent` on stderr. No test, hook, or doctor check uses it with real tools. A `delegate` probe is limited to `180` s and `list-projects` to `20` s; on timeout the whole process group is killed and the result is `FAIL` with `timeout`.

- **`S27.4a` (delegate round trip):**
  - **Given:** a temporary git repository with a committed `note.txt` holding a random nonce, and mock `claude` and `agy` reached through `bin/ai-delegate`; then variants returning a wrong nonce, no `structured_output`, or a non-zero exit, creating a file in the repository, or sleeping past the limit (lowered by the test).
  - **When:** `ai-workflow compat --live` runs.
  - **Then:** for each agent it runs `ai-delegate <claude|gemini> --prompt-id reviewer/compat-probe --json-schema <file>` exactly once, with telemetry off, and asks for the content of `note.txt`. `delegate` is `PASS` only when the exit code is `0`, the returned `nonce` matches, and `git status --porcelain` is empty; each variant is `FAIL` with its reason. The nonce never appears in the prompt or arguments. The commit sets its own `user.name` and `user.email`, so no git configuration is needed, and the temporary repository and schema file are removed on every path.
- **`S27.4b` (graph CLI):**
  - **Given:** a mock `codebase-memory-mcp` whose `cli list_projects '{"format":"json"}'` returns a JSON object with a `projects` list; then one that also prints a line containing `deprecated` on stderr; then ones that return invalid JSON, JSON without a `projects` list, or a non-zero exit.
  - **When:** `ai-workflow compat --live --tool codebase-memory-mcp` runs.
  - **Then:** `list-projects` is respectively `PASS`, `WARN` quoting that line, and `FAIL` for the last three.
- **`S27.4c` (skipped live probes):**
  - **Given:** a tool with an offline `FAIL`; then a tool that is not installed.
  - **When:** `ai-workflow compat --live` runs.
  - **Then:** that tool's live probe is `SKIP`, with `offline probes failed` or `not installed`; `ai-delegate` is not called for it, and the probes of the other tools still run.
- **`S27.4d` (real tools):**
  - **Route: human-only**
  - **Given:** the merged change on the real machine.
  - **When:** the human runs `ai-workflow compat --live`.
  - **Then:** no `FAIL`; both `delegate` probes are `PASS`; with the `A1` versions the only expected `WARN` is the `A5` deprecation (exit `3`).

### `S27.5`: Doctor checks

- **`S27.5a` (`TOOL-COMPAT`):**
  - **Given:** the version cases of `S27.3a`.
  - **When:** `ai-workflow doctor --global --json` runs.
  - **Then:** one `TOOL-COMPAT` check: `PASS` listing the versions found and the tools not installed, or `WARN` naming each tool that is untested, below minimum, or unreadable, with the remediation `Run 'ai-workflow compat' and follow docs/playbooks/third-party-upgrades.md.` The check runs only `--version`, in parallel, isolated as in `S27.3`, with a `5` s limit; doctor never runs the contract, round-trip, or live probes.
- **`S27.5b` (`OWNERSHIP`):**
  - **Given:** a throwaway `HOME` after `sync-links`; then one change at a time: (1) a managed symlink replaced by a file with other content, or by a directory; (2) a managed symlink pointing to another existing target, or dangling; (3) a ledger file whose hash differs and is not in `locally_patched`; (4) a file listed in a ledger but missing, even when it is in `locally_patched`; (5) a malformed ledger, or one naming a file with `/` or `..`; (6) `~/.gentle-ai/state.json` with `installed_agents` = `["claude-code"]`, without that key, or malformed.
  - **When:** `ai-workflow doctor --global --json` runs.
  - **Then:** `PASS` for the first state and `WARN` naming the path for each change. These are not drift: a path where nothing exists, not even a dangling link; a regular file identical to its source; a symlink that resolves to `<main checkout>/<source>` when doctor runs from one of its worktrees; a changed file listed in `locally_patched`, whose count appears in the message.
- **`S27.5c` (degraded policy, read-only):**
  - **Given:** either policy file missing or invalid; then any case above.
  - **When:** doctor runs.
  - **Then:** the matching check is `WARN` with `policy unavailable`, with no traceback and every other check still reported; neither check ever returns `FAIL`; the caller's `HOME` is byte-identical.
- **`S27.5d` (`CBM-HEALTH`):**
  - **Given:** a mock `codebase-memory-mcp` whose `config list` sleeps `12` s and exits `1`, while `config --help` lists `ignore_worktrees` (on stdout, then on stderr); then one whose `config --help` does not list it.
  - **When:** doctor runs.
  - **Then:** `CBM-HEALTH` is `PASS` in the first case, without calling `config list`, and `WARN` in the second. The migration preflight keeps its `cli list_projects` check.

### `S27.6`: Upgrade playbook and records

- **`S27.6a` (playbook):**
  - **Given:** `docs/playbooks/third-party-upgrades.md`.
  - **When:** `tests/test_tool_compat.sh` checks its headings and required commands, and the audit reads its content.
  - **Then:** it has a common procedure (record `compat` and `doctor` output, back up, upgrade, run `compat`, run `compat --live`, then update `tested` or roll back) and one section per tool with its upgrade command, data to back up, known risks, and rollback. It marks upgrades, `gentle-ai install`/`sync`, and `tested` updates as human-only, and it says to check `OWNERSHIP` and `CODEGRAPH-RETIRED` after a Gentle-AI sync.
- **`S27.6b` (records and regression):**
  - **Given:** the finished change.
  - **When:** the records are read and the `T6` verification command runs.
  - **Then:** ROADMAP §9 marks Spec 027 done with a link; GLOSSARY defines `Tool Contract`, `Ownership Map`, and `Compat Suite`; CHANGELOG has an `Unreleased` entry, including the `CBM-HEALTH` fix; README lists `ai-workflow compat`; ADR `0012` is `Accepted`; `GLOBAL_RULES.md` and `rules/**` are byte-identical to baseline; the command exits `0`.

---

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | Offline `compat` finishes within `15` s on the reference machine. `TOOL-COMPAT` adds at most `5` s to doctor; the existing `< 1500` ms doctor test still passes with stub tools. |
| **Security** | The validator only accepts read-only probe arguments. Offline probes never receive the real `HOME`. Probe output shown to the user is limited to `200` characters per line. |
| **Accessibility** | N/A: command-line output only. |
| **Privacy/PII** | No memory content, configuration values, or prompts are printed or stored. |
| **Availability** | Drift never blocks work: doctor reports `WARN`, not `FAIL`. |
| **Cost** | `0` tokens by default; `--live` makes exactly one call per agent. |
| **Compatibility** | Existing doctor check IDs and exit codes are unchanged. Standard library only. |

---

## 5. Risks, Edge Cases & Failure Modes

- **R1 — Warning fatigue:** frequent `claude` releases could make `TOOL-COMPAT` permanent noise. Only a major or minor change warns. A patch release that breaks a contract is caught by `compat`, not by doctor.
- **R2 — Help text is a proxy:** a flag can stay in `--help` and change behaviour. The Engram round trip and `--live` cover behaviour for the paths we use most.
- **R3 — Existing fixtures:** doctor tests stub only some tools, with no version output, and otherwise reach the host's tools through `PATH`; one fixture has simplified ledgers and a `state.json` without `installed_agents`. `T4` stubs all five tools with versions read from the policy and completes those files, so host upgrades cannot break the suites; no existing assertion is removed.
- **R4 — Hidden local edits:** `locally_patched` accepts any content for a listed file. The reason is mandatory, and `CODEGRAPH-RETIRED` still detects the known way those edits can be reverted.
- **R5 — `tested` lives in a Tier 3 path:** `policies/**` is a High-Risk Surface. The human commits a `tested` update with the `compat` output in the commit body; agents do not make that edit.
- **Rollback:** revert the merge commit. Nothing is installed or migrated in `$HOME`.

---

## 6. Boundaries & Out of Scope

- **In Scope:** `S27.1`–`S27.6` as written.
- **Out of Scope:** upgrading any tool (including `engram 3.8.0`, now available); automatic repair of drift; edits to Gentle-AI files, ledgers, or `~/.gentle-ai/state.json`; `context7` and other MCP servers; running `compat` in CI or from hooks; replacing the deprecated `cli` JSON argument in `review_runner.py` (protected; `S27.4b` reports it); the `CDPATH` follow-up in `ai-delegate` from the Spec 026 audit; `VERSION` bump; Spec 028.
