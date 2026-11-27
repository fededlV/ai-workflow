# Specification: `006-devsecops-pipeline-and-supply-chain`

- **Change ID:** `006-devsecops-pipeline-and-supply-chain`
- **Status:** `Approved` (by `fede`, `2026-11-27`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: security audit workflows, CI security gates, supply-chain and dependency trust boundaries)
- **Surfaces:** `scripts/run-devsecops-scan.sh`, `scripts/validate_security_exceptions.py`, `scripts/check_severity_gate.py`, `scripts/check_dep_typosquat.py`, `prompts/reviewer/devsecops-audit.md`, `plugins/sdlc-studio/skills/sdlc-security-and-adversarial-review/SKILL.md`, `templates-optional/renovate.json`, `templates-optional/security-policy.json`, `tests/test_devsecops.sh`, `tests/run_all.sh`
- **IDs Covered:** `C-05` (Stage 1), `C-03`, `B-10`, `E-04` (partial)
- **Target Release:** `v2.6` *(Note: `C-05` Stages 2–3 — Trivy image/IaC, Syft SBOM, Cosign, ZAP — are tracked separately in `specs/008` for `v3.0` so `006` closes cleanly in `v2.6`.)*
- **Related ADRs:** `docs/adr/0003-unified-command-contract-task-runner.md` (`Accepted`), `docs/adr/0004-dual-agent-mechanical-enforcement.md` (`Accepted`)

---

## 1. Problem & Objective

1. **Manual-only AppSec (`C-05`, `B-10`):** `reviewer/security-audit` inspects code manually, with no automated Stage 1 DevSecOps scanning (`gitleaks`, `semgrep`, `osv-scanner`), no deterministic severity-blocking gate, and no expiring-exceptions validator.
2. **Unchecked dependency supply chain (`C-03`):** Agents can add hallucinated or typosquatted packages (*slopsquatting*) without deterministic verification, lockfile rules, or Renovate templates.

**Objective:** Deliver Stage 1 open-source DevSecOps scanning (`scripts/run-devsecops-scan.sh`), a zero-external-dependency JSON `.security-exceptions.json` validator, a Critical+High severity gate (**OQ-8 Resolved**), a deterministic anti-slopsquatting checker, opt-in Renovate/security-policy templates under `templates-optional/`, and a versioned `prompts/reviewer/devsecops-audit.md` prompt.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Stage 1 Scan Runner (`scripts/run-devsecops-scan.sh`):** runs `gitleaks`, `semgrep`, `osv-scanner`.
    - Flags: `--ci` (fail-closed exit `1` if any Stage 1 tool is missing), `--no-docker` (never invoke Docker; used in tests), `--use-docker` (explicit opt-in to run digest-pinned open-source scanner images `image@sha256:...` when local binaries are absent; default is local-binary-only → explicit `SKIP` summary when absent).
  - **Expiring Security Exceptions Validator (`scripts/validate_security_exceptions.py`):** pure Python stdlib reading **JSON** (`.security-exceptions.json`, zero PyYAML dependency in CI) with `--today YYYY-MM-DD` for deterministic testing. Validates required fields (`id`, `tool`, `rule`, `justification`, `owner`, `expires_on`), ISO date format, duplicate IDs, empty file, and expiry (`expires_on <= today` fails with `EXPIRED_EXCEPTION`).
  - **Severity Gate (`scripts/check_severity_gate.py`):** parses SARIF 2.1.0 or normalized JSON scanner output with `--exceptions <file>` and `--today YYYY-MM-DD`. Deterministic SARIF level mapping: `error` with `properties.security-severity >= 9.0` → `Critical`; `error` with `>= 7.0` or no numeric score → `High`; `warning` → `Medium`; `note` → `Low`. Blocks (**exit `1`**, `SEVERITY_BLOCK`) on any unwaived **`Critical` or `High`** finding (**OQ-8 Resolved**); `Medium`, `Low`, and findings matched by a valid non-expired (`expires_on > today`) exception exit **`0`**.
  - **Anti-Slopsquatting Checker (`scripts/check_dep_typosquat.py`):** deterministic offline Levenshtein edit-distance (`<= 2` against curated popular PyPI/npm/Go package list) + optional `--check-registry` HTTP check (fails on 404).
  - **Opt-In Templates (outside `templates/`):** `templates-optional/renovate.json` (automerge strictly for `patch` updates with passing tests) and `templates-optional/security-policy.json` (default blocking thresholds + SPDX license allowlist).
  - **Prompt & Skill Integration:** `prompts/reviewer/devsecops-audit.md` (`v1`, `<= 60` lines) + concise pointer in `sdlc-security-and-adversarial-review/SKILL.md` (verified zero duplication vs `GLOBAL_RULES.md`).
  - Register `tests/test_devsecops.sh` in `tests/run_all.sh`.
- **Out of Scope:**
  - `C-05` Stages 2–3 (container/IaC scan, SBOM, cosign, ZAP — owned by `specs/008` in v3.0).
  - Paid SaaS scanners.

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- Both Antigravity and Claude Code run `<runner> scan` (invoking `scripts/run-devsecops-scan.sh`) as Parent and hand scanner outputs + `git diff` to read-only `adversarial-verifier` (`reviewer/devsecops-audit` in `plan` mode).
- Because `templates-optional/` is outside `templates/`, `project-bootstrap` does not copy `renovate.json` or `security-policy.json` unless explicitly requested.

**Proposed `GLOSSARY.md` additions:** `Anti-Slopsquatting Check`, `Expiring Security Exception`, `Stage 1 DevSecOps Gate`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S6.1` (JSON Expiring Exceptions Validator Edge Cases):**
  - **Given:** Synthetic `.security-exceptions.json` fixtures tested with `--today 2026-11-27`: (a) valid future (`2027-01-01`), (b) expires exactly today (`2026-11-27`), (c) already expired (`2026-01-01`), (d) missing required field, (e) invalid date (`2026-99-99`), (f) duplicate `id`, (g) empty file.
  - **When:** `python3 scripts/validate_security_exceptions.py --today 2026-11-27 <fixture>` runs.
  - **Then:** (a) exits **`0`**; (b)–(g) each exit **`1`** with distinct error codes (`EXPIRED_EXCEPTION`, `MISSING_FIELD`, `INVALID_DATE`, `DUPLICATE_ID`, `INVALID_JSON`).
- **`S6.2` (Prompt & Skill Schema + Zero Duplication):**
  - **Given:** `prompts/reviewer/devsecops-audit.md` (`v1`) and updated `sdlc-security-and-adversarial-review/SKILL.md`.
  - **When:** `python3 tests/validate_schemas.py` and `ai-workflow prompts resolve reviewer/devsecops-audit` run.
  - **Then:** Both exit **`0`**, prompt is `<= 60` lines, and zero `>= 50`-char duplication exists vs `GLOBAL_RULES.md`.
- **`S6.3` (Deterministic Local vs CI Scan Runner):**
  - **Given:** An isolated `$PATH` where `gitleaks`, `semgrep`, and `osv-scanner` are absent.
  - **When:** `scripts/run-devsecops-scan.sh --stage 1 --no-docker` runs vs `scripts/run-devsecops-scan.sh --stage 1 --no-docker --ci`.
  - **Then:** Local `--no-docker` exits **`0`** with explicit `SKIP` per missing tool (never invokes Docker); `--ci` exits **`1`** (`TOOL_MISSING`). Any Docker image references in the script are pinned with `@sha256:`.
- **`S6.4` (Opt-In Templates Validation):**
  - **Given:** `templates-optional/renovate.json` and `templates-optional/security-policy.json`.
  - **When:** Validated by `jq` and `tests/test_devsecops.sh`.
  - **Then:** Valid JSON; Renovate enables automerge strictly for `patch` updates with passing tests; `security-policy.json` declares `block_severities: ["Critical", "High"]`.
- **`S6.5` (Critical + High Severity Gate with `--exceptions` & `--today` — OQ-8):**
  - **Given:** Sample SARIF 2.1.0 fixtures: (a) 1 `error` (`security-severity: 8.0` → `High`), (b) 1 `error` (`security-severity: 9.8` → `Critical`), (c) 2 `warning` (`Medium`) + 1 `note` (`Low`), (d) 1 `High` finding waived by `.security-exceptions.json` with `expires_on: 2027-01-01` vs `expires_on: 2026-11-27`.
  - **When:** `python3 -B scripts/check_severity_gate.py --today 2026-11-27 [--exceptions <file>] <fixture>` runs.
  - **Then:** (a), (b), and (d) with expired/today waiver exit **`1`** (`SEVERITY_BLOCK`); (c) and (d) with valid future waiver exit **`0`**.
- **`S6.6` (Deterministic Anti-Slopsquatting Check — `C-03`):**
  - **Given:** `python3 scripts/check_dep_typosquat.py --ecosystem pypi reqeusts` vs `requests`.
  - **When:** Executed offline.
  - **Then:** `reqeusts` (edit distance 2 from `requests`) exits **`1`** (`TYPOSQUAT_SUSPECT: close to 'requests'`); exact match `requests` exits **`0`**.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** (hard rule) in global rules.
- **Dependencies:** Pure Python stdlib + bash + `jq` (zero PyYAML requirement in CI).

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: security + delivery/env (false positives in SAST/typosquat checks or overly broad exceptions)`. Mitigated by expiring `.security-exceptions.json` and offline deterministic tests.
- **Rollback:** Revert scripts, prompt, and `templates-optional/` commits; zero host packages installed.
- **Tests to add & register in `tests/run_all.sh`:** `tests/test_devsecops.sh` (`S6.1`–`S6.6`).

---

## 7. Resolved Decisions

- **OQ-8 (Resolved 2026-11-27 by `fede`):** Block merges on `Critical + High` findings (with `.security-exceptions.json` expiring-waiver escape hatch); `Medium` opens a ticket; `Low` is advisory.
