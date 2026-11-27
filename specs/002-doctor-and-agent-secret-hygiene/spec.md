# Specification: `002-doctor-and-agent-secret-hygiene`

- **Change ID:** `002-doctor-and-agent-secret-hygiene`
- **Status:** `Approved` (by `fede`, `2026-11-27`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `bin/ai-workflow`, read-only inspection of `~/.gemini/config/mcp_config.json`, `~/.claude/settings.json`, `~/.claude.json`, `~/.gentle-ai/state.json`)
- **Surfaces:** `bin/ai-workflow`, `bin/lib/doctor.py`, `bin/lib/secret_scan.py`, `tests/test_doctor.sh`, `tests/test_t5_secret_hygiene.sh`, `tests/run_all.sh`
- **IDs Covered:** `A-05`, `D-03`, `P-01`, `P-03`, `P-06`, `E-04` (partial)
- **Target Release:** `v2.6`
- **Related ADRs:** `docs/adr/0004-dual-agent-mechanical-enforcement.md` (`Accepted`)

---

## 1. Problem & Objective

1. **Manual, unrepeatable audits (`A-05`):** Environment health checks (conflicting routers, duplicate MCPs, dead symlinks, rule drift, context footprint) cannot be verified continuously.
2. **Secret hygiene regression risk (`D-03`):** `tests/` has no automated secret-pattern check on tracked `ai-workflow` files, and agent config files are not scanned for accidental hardcoded credentials.
3. **Phase 0 verification findings (resolved 2026-11-27):**
   - `P-01`: `~/.gemini/config/mcp_config.json` has no secrets; the `API_KEY` hit in `~/.gemini/config/projects/cc2f36fa-8645-4f83-91ab-bf8e107dc0d0.json` was verified to be a saved command permission snippet (`GOOGLE_API_KEY=...`), not an API credential.
   - `P-03`: Verified complementary — `engram@engram` plugin provides lifecycle hooks + `memory` skill (no `.mcp.json`), while `~/.claude.json` `mcpServers.engram` provides the MCP server. Both stay intact; `doctor` only flags **true** duplicate MCP servers (two `.mcp.json` / `mcpServers` definitions registering the same server name).
   - `P-06`: Antigravity discovers 105 skills with semantic overlaps; `doctor` reports footprint count and overlaps as `WARN`.

**Objective:** Implement read-only `ai-workflow doctor [--global | --project [path]] [--json]` with deterministic exit codes (`0` pass, `1` fail, `3` warn-only), fixed config-file allowlist scanning (never traversing 249 MB of `~/.claude/` transcripts), symlink-safe `readlink -f` helper resolution, and a tracked-repo secret-pattern guard in `tests/`.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - `bin/lib/doctor.py` resolved via `readlink -f` from `bin/ai-workflow` so `~/.local/bin/ai-workflow doctor` works cleanly via symlink.
  - `ai-workflow doctor --global [--json]`: scans ONLY a **fixed allowlist of config files** (`~/.gemini/config/mcp_config.json`, `~/.gemini/config/hooks.json`, `~/.claude/settings.json`, `~/.claude.json`, `~/.gentle-ai/state.json`, `~/.config/ai-workflow/rules/*.md`, `GLOBAL_RULES.md`) — never transcripts or caches. Checks: conflicting routers (`superpowers`, `mattpocock-skills`), true duplicate MCP definitions, literal secret values (strictly redacted — reports `file:key` only), rule budgets & drift vs `rules/`, dead symlinks under `~/.gemini/config/` and `~/.claude/skills/`, git global config (`init.defaultBranch`, `core.excludesfile`), and skill/MCP count footprint.
  - `ai-workflow doctor --project [path] [--json]`: checks `AGENTS.md` (`## Commands`, `## High-Risk Surfaces`), Command Contract verbs, `GLOSSARY.md`, `specs/` validity, `.gitignore` secret entries (`.env*`, `*.pem`, `*.key`), and active spec status.
  - `tests/test_t5_secret_hygiene.sh`: scans git-tracked `ai-workflow` files for secret patterns with explicit allowlist (`tests/fixtures/**` and inline marker `# secret-scan: allow-fixture`).
  - Register `tests/test_doctor.sh` and `tests/test_t5_secret_hygiene.sh` in `tests/run_all.sh`.
- **Out of Scope:**
  - Auto-fixing or mutating any user config file (`doctor` is strictly read-only).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- **Deterministic Exit Codes & Single Status per Check:**
  - Every check emits exactly one status: `PASS`, `WARN`, or `FAIL`.
  - Overall CLI exit code: **`0`** (all `PASS`), **`3`** (`WARN` present, zero `FAIL`), **`1`** (any `FAIL`), **`2`** (CLI usage error / invalid flag).
  - Exact status assignment:
    - Literal secret in allowlisted config (`D-03`): `FAIL`
    - Malformed JSON in an allowlisted config file: `FAIL`
    - Missing optional agent config file (e.g., `~/.gemini/config/hooks.json` not yet created): `WARN`
    - Rule budget breach or drift vs `rules/`: `FAIL`
    - Dead symlink under skills/plugins: `FAIL`
    - Conflicting router enabled (`P-02`): `FAIL`
    - True duplicate MCP server definition: `WARN`
    - Skill footprint `> 25` or semantic overlap (`P-06`): `WARN`
    - Missing git `init.defaultBranch` / `core.excludesfile`: `WARN`
    - `--project`: missing `AGENTS.md` or missing `## High-Risk Surfaces` / `## Commands`: `FAIL`; missing Command Contract verb, missing `GLOSSARY.md`, or missing `.gitignore` secret entries: `WARN`.
- **Symlink-Safe & Bytecode-Free Resolution:** `bin/ai-workflow` resolves `SCRIPT_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"` and invokes `python3 -B "$SCRIPT_DIR/lib/doctor.py"` (`-B` prevents `bin/lib/__pycache__` writes so `S2.1` zero-files-changed holds strictly).

**Proposed `GLOSSARY.md` additions:** `Workflow Doctor`, `Secret Hygiene Gate`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S2.1` (Read-Only Guarantee with Stubbed External Binaries):**
  - **Given:** An isolated `$HOME` fixture with stubbed `gentle-ai`, `claude`, and `agy` on `$PATH` (so external CLIs cannot write state files).
  - **When:** `~/.local/bin/ai-workflow doctor --global` and `~/.local/bin/ai-workflow doctor --project <tmp>` run via the installed symlink.
  - **Then:** Zero files are created, modified, or deleted in `$HOME` or `<tmp>` (SHA-256 manifest identical before/after), and `bin/lib/doctor.py` resolves cleanly through the symlink.
- **`S2.2` (Secret Redaction & Detection):**
  - **Given:** A fixture `~/.gemini/config/mcp_config.json` containing a synthetic literal key (`FIGMA_API_KEY` set to a fake test token marked as fixture).
  - **When:** `ai-workflow doctor --global --json` runs.
  - **Then:** Exit code is **`1`**; JSON output reports `status: "FAIL"`, `id: "D-03"`, file path and key name, and the literal token value **does NOT appear anywhere** in stdout or stderr.
- **`S2.3` (Deterministic `FAIL` vs `WARN` Exit Codes):**
  - **Given:** (a) A fixture with a dangling symlink under `~/.gemini/config/skills/` (causes `FAIL`), and (b) a clean fixture whose only issue is 30 skills (`> 25` soft threshold, causes `WARN`).
  - **When:** `ai-workflow doctor --global --json` runs on (a) and (b).
  - **Then:** (a) exits **`1`** with `status: "FAIL"` on the dead-symlink check; (b) exits **`3`** with `status: "WARN"` and `summary.fail == 0`.
- **`S2.4` (Clean Pass & Tracked-Repo Secret Guard):**
  - **Given:** A clean fixture `$HOME`, a valid bootstrapped project, and `tests/test_t5_secret_hygiene.sh` run on `~/.config/ai-workflow`.
  - **When:** `ai-workflow doctor --global --json`, `ai-workflow doctor --project <tmp> --json`, and `bash tests/test_t5_secret_hygiene.sh` run.
  - **Then:** All three exit **`0`**; JSON outputs parse via `jq` with `summary.{pass,warn,fail}` and `checks[]`; `test_t5_secret_hygiene.sh` fails (exit `1`) when a synthetic un-allowlisted secret is injected into a temp tracked copy.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** (hard rule) in global rules.
- **Security:** Strict secret redaction; scans only fixed config allowlist (never transcripts).
- **Performance:** Full `--global` scan completes in `< 1s` (fixed config list, zero large directory walks).

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: security (doctor reads sensitive config paths; a bug could echo a secret value)`. Mitigated by redaction test (`S2.2`) and Tier 3 cross-vendor adversarial review.
- **Rollback:** Revert `bin/lib/doctor.py`, `bin/lib/secret_scan.py`, and `doctor` wiring in `bin/ai-workflow`.
- **Tests to add & register in `tests/run_all.sh`:**
  - `tests/test_doctor.sh` (`S2.1`–`S2.4`)
  - `tests/test_t5_secret_hygiene.sh` (`S2.4`)

---

## 7. Resolved Decisions

- **OQ-9 (Resolved 2026-11-27 by `fede`):** Permission granted for Phase 0; `P-01` verified as harmless permissionGrant snippet and `P-03` verified as complementary plugin+MCP (no destructive removal needed).
