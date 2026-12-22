# Handoff Log: `027-third-party-framework-resilience`

- **Spec:** `specs/027-third-party-framework-resilience/spec.md`
- **Tasks:** `specs/027-third-party-framework-resilience/tasks.md`
- **Current Phase:** `Complete`
- **Author Agent:** `claude`
- **Created:** `2026-12-21`

---

## 1. Handoff Status

- **Spec Status:** `Approved`
- **Completed Tasks:** `T1`–`T7`
- **Pending Tasks:** `None`

---

## 2. Spec-Challenge & Review Notes

- **Round 1 (`gemini`, `2026-12-21`): `NOT_READY`** (3 Blocking, 3 Important, 2 Minor; all checked against the tools and code, all addressed):
  - **B1** probes without recorded evidence, and `--scope` instead of the keys `review_runner.py` sends → re-probed (table "Contract strings" below); `S27.1b` now requires `--since`, `--depth`, `--format`.
  - **B2** an installed version equal to `min` was unclassified when `min` and `tested` differ in minor → `S27.3a`.
  - **B3** no limits for `--live`, and missing tools not handled → `180` s / `20` s with process-group kill (`S27.4`), skip rule (`S27.4c`).
  - **I1** Engram round trip underspecified → exact commands and failure steps (`S27.3c`, `A2`). **I2** `state.json`, dangling links, worktree and missing-file rules, and unstubbed host tools in fixtures → `S27.5b`, `R3`, `T4`. **I3** `T1`/`T2` split into `a`/`b`; the `CBM-HEALTH` fix is now `T3` and runs before the doctor checks (`T4`).
  - **Minors:** retired-token check on policies (`A9`) and ledger file names listed below; probe shape and type-strict JSON (`S27.1`), git identity and cleanup (`S27.4a`), all `list-projects` failures (`S27.4b`), stdout plus stderr (`S27.5d`).

- **Round 2 (`gemini`, `2026-12-21`): `READY`** (0 Blocking, 2 Important, 2 Minor). Carried as binding implementation notes; spec/tasks left unchanged so the READY receipt stays current:
  1. **`T5` (Important):** each agent's `delegate` probe gets its own temporary git repository and nonce, removed independently on every path.
  2. **`T4` (Important):** land as two commits: `T4a` (`TOOL-COMPAT` plus stubs for all five tools in the four doctor suites) and `T4b` (`OWNERSHIP` plus ledger and `state.json` fixtures).
  3. **`T1` (Minor):** the fixtures that copy single policy files are in `tests/test_telemetry_budgets.sh` and `tests/test_agent_security.sh`; `tests/test_model_routing.sh` already copies `policies/*.json`.
  4. **Minor:** in spec §2, `A6` is joined to the end of the `A5` line; formatting only.

- **Audit round 1 (`gemini`, `2026-12-22`): `PASS`** (0 Blocking, 2 NonBlocking; `S27.4d` is human-only). Both notes are follow-ups, left out so that the audited content does not change:
  1. `main_checkout()` in `bin/lib/doctor.py` does not anchor a relative `gitdir:` path to the repository root. With `worktree.useRelativePaths`, doctor run from a worktree could report `OWNERSHIP` drift for links to the main checkout.
  2. `json_state_drift()` compares objects without `sort_keys=True`, and `ledger_drift()` accepts `true` as version `1`.

### Parent Evidence (`2026-12-21`)

Reviewers must not read `.git/`; use this evidence instead.

- **Baseline Commit:** `git rev-parse HEAD` on `main` → `1d77268a1581221b337694db3f896d60aad861f4` (merge of Spec 026). The spec files are untracked drafts; no code has changed since.
- **Isolated probes** (`env -i HOME=<empty dir> PATH=/usr/bin:/bin <binary> <args>`; stdout/stderr in bytes):

| Command | Exit | ms | stdout / stderr | First stdout line |
| :--- | :--- | :--- | :--- | :--- |
| `claude --version` | 0 | 43 | 22 / 0 | `2.1.354 (Claude Code)` |
| `claude --help` | 0 | 67 | 22829 / 0 | `Usage: claude [options] [command] [prompt]` |
| `agy --version` | 0 | 1108 | 6 / 0 | `1.6.1` |
| `agy --help` | 0 | 243 | 0 / 4247 | (stderr only) |
| `engram --version` | 0 | 16 | 13 / 0 | `engram 3.7.2` |
| `engram --help` | 0 | 20 | 12078 / 0 | `engram v3.7.2 — Persistent memory for AI coding agents` |
| `gentle-ai --version` | 0 | 45 | 16 / 0 | `gentle-ai 4.5.0` |
| `gentle-ai review capabilities` | 0 | 170 | 7469 / 0 | `{` |
| `codebase-memory-mcp --version` | 0 | 14 | 27 / 0 | `codebase-memory-mcp 0.13.0` |
| `codebase-memory-mcp config list` | 1 | 11923 | 0 / 812 | (none) |
| `codebase-memory-mcp cli detect_changes --help` | 0 | 47 | 1657 / 0 | `Usage:` |

- **Contract strings** (same isolation; every command exits `0`; each string found with `grep -F` on the named stream):

| Command | Strings found | Stream |
| :--- | :--- | :--- |
| `gentle-ai review status --help` | `--contract`, `--agent`, `--next-transition` | stdout |
| `gentle-ai review stop-hook --help` | `--agent` | stderr |
| `engram --help` | `save <title> <msg>`, `search <query>`, `mcp [--tools=PROFILE]` | stdout |
| `codebase-memory-mcp config --help` | `ignore_worktrees` | stdout |
| `codebase-memory-mcp cli detect_changes --help` | `--project`, `--since`, `--depth`, `--format` | stdout |

- **Flags:** every `claude` and `agy` flag in `S27.1b` is present in the help output. `claude --help` spells the file variant as `--append-system-prompt[-file]`.
- **`gentle-ai review capabilities`:** `"contract":"gentle-ai.review-integration/v1"`, `"protocol":{"major":1,"minor":5}`.
- **`config list` error (`A4`):** `CBM could not start because the active account daemon uses a different cache directory …`. In the same session, the live doctor reported `CBM-HEALTH` `WARN` (`timed out after 3 seconds`). `config --help` in an empty `HOME` exits `0` and lists `ignore_worktrees           default=false`.
- **`cli list_projects '{"format":"json"}'` with the real `HOME`:** JSON with a `projects` list on stdout, plus the `A5` deprecation warning on stderr.
- **Engram round trip (throwaway `HOME` and git repository):** two `engram save "probe title" "probe body nonce743N" --type decision --topic compat/probe` calls both exit `0` and report `#1`. Searching for the second nonce finds one memory; searching for the first finds none; a search for the second nonce in the real store finds none. Total `1373` ms. Repeated without `--project`: `engram search <token>` exits `0` when found (body on stdout) and when absent (`No memories found for: "<token>"`), and exits `1` without a query. In a working directory that is not a git repository, `save` and `search` also exit `0`, and the project is the directory name.
- **Ledgers (`A3`):** 8 Claude files (`jd-fix-agent.md`, `jd-judge-a.md`, `jd-judge-b.md`, `review-readability.md`, `review-refuter.md`, `review-reliability.md`, `review-resilience.md`, `review-risk.md`) and 3 Antigravity files (`jd-fix-agent.md`, `jd-judge-a.md`, `jd-judge-b.md`); the `sha256sum` of every current file differs from its ledger entry, and the hash of each copy in the Spec 024 backup equals it.
- **Not run:** `--live` probes and any upgrade. Flags were checked in help output only; the structured-output behaviour comes from the Spec 026 probes (`claude 2.1.353`, `agy 1.6.1`).

### Build Evidence (`2026-12-21`)

- **`./bin/ai-workflow compat` with the installed tools** (exit `0`, about `1.5` s):

```text
[PASS] claude version: 2.1.354
[PASS] claude help: --help
[PASS] agy version: 1.6.1
[PASS] agy help: --help
[PASS] engram version: 3.7.2
[PASS] engram help: --help
[PASS] engram round-trip: save, replace by topic, search
[PASS] gentle-ai version: 4.5.0
[PASS] gentle-ai review-capabilities: review capabilities
[PASS] gentle-ai review-status-help: review status --help
[PASS] gentle-ai review-stop-hook-help: review stop-hook --help
[PASS] codebase-memory-mcp version: 0.13.0
[PASS] codebase-memory-mcp config-help: config --help
[PASS] codebase-memory-mcp detect-changes-help: cli detect_changes --help
```

- **`doctor --global` from the worktree, with the real `HOME` and running agent sessions:**

```text
[PASS] CBM-HEALTH: codebase-memory healthy (~/.local/bin/codebase-memory-mcp, v0.13.0, ignore_worktrees=true)
[PASS] TOOL-COMPAT: Tool versions: claude 2.1.354, agy 1.6.1, engram 3.7.2, gentle-ai 4.5.0, codebase-memory-mcp 0.13.0
[PASS] OWNERSHIP: Managed paths and vendor ledgers match ownership.json; 11 locally patched vendor file(s)
```

- **Upgrade commands in the playbook** were read from the help of each tool in an empty `HOME`. `gentle-ai upgrade`, `agy update`, `claude update` and `codebase-memory-mcp update` were not run.
- **Not run during the build:** `compat --live` with real tools. Live tests use mock agents behind the real `bin/ai-delegate`; the real run is below.

### Live Evidence (`T7`, run by the human on `2026-12-22`, `main` at `589bb42`)

- **`ai-workflow compat --live`:** exit `3`, 16 `PASS`, 1 `WARN`, no `FAIL`. `claude delegate` and `agy delegate` are `PASS` (`read a file and returned structured output`). The `WARN` is the expected `A5` deprecation from `codebase-memory-mcp list-projects`.
- **`ai-workflow doctor --global`:** 17 pass, 1 warn, 0 fail. `TOOL-COMPAT`, `OWNERSHIP` (11 locally patched vendor files) and `CBM-HEALTH` are `PASS`. The `WARN` is `P-06` (installed skills and MCPs), unrelated to this spec.

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | gemini | gemini-4-neon-high | 0c1bdae0-5a51-4b0b-b1ad-df0b3376466d | - | 2026-12-21 |
| challenge-r2 | gemini | gemini-4-neon-high | dd2896c6-b27a-413b-9957-c4b7a7edc5ea | - | 2026-12-21 |
| audit-r1 | gemini | gemini-4-neon-high | 8a00e47e-3999-4b97-a0d4-3da1bbac7c71 | - | 2026-12-22 |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| challenge-r1 | architect/spec-challenge@v4 | - | gemini-4-neon-high | - | NOT_READY |
| challenge-r2 | architect/spec-challenge@v4 | - | gemini-4-neon-high | - | READY |
| audit-r1 | reviewer/adversarial-diff-review@v5 | - | gemini-4-neon-high | - | PASS |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-12-21` | `claude` | Doctor warns on major/minor changes only | `claude` ships patches often; a permanent warning would be ignored | `R1`, `S27.5a` |
| `2026-12-21` | `claude` | Real model calls only behind `--live` | Keeps the default check free, isolated, and safe for tests | `S27.4` |
| `2026-12-21` | `claude` | Record local edits to vendor files instead of restoring them | The Spec 024 edits are intended; restoring would bring back `codegraph` | `A3`, `R4` |
| `2026-12-21` | `claude` | The policy validators are in `bin/lib/tool_compat.py`, and `tests/validate_schemas.py` calls them | `compat` and doctor must reject an invalid policy at runtime (`S27.3e`, `S27.5c`); two copies would drift | `T1` |
| `2026-12-21` | `claude` | `SIGTERM` and Ctrl-C kill the running probes | Each probe is in its own session, so an interrupted `--live` would otherwise keep spending tokens | `S27.4a` |
| `2026-12-21` | `claude` | `compat` looks for tools on `PATH` first, `ai-delegate` looks in `~/.local/bin` first | Both rules already existed (`S27.3`, `ai-delegate`); with two installations, the offline probes and `--live` can test different binaries | `S27.3`, `S27.4a` |
