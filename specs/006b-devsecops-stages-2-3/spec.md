# Specification: `006b-devsecops-stages-2-3`

- **Change ID:** `006b-devsecops-stages-2-3`
- **Status:** `Approved` (by `fede`, `2026-11-28`)
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: DevSecOps scan scripts, SBOM/severity security gates, and CI supply-chain templates)
- **Surfaces:** `scripts/run-devsecops-scan.sh`, `scripts/validate_sbom.py`, `scripts/check_severity_gate.py`, `packs/core/pack.json`, `packs/core/files/.github/workflows/ci.yml`, `packs/core/files/.gitlab-ci.yml`, `tests/test_devsecops.sh`, `tests/test_devops_templates.sh`
- **IDs Covered:** `C-05` (Stages 2–3: Trivy image/IaC, Syft CycloneDX SBOM, Cosign digest signing, ZAP baseline preview DAST)
- **Target Release:** `v3.0` (Wave 2)
- **Related ADRs:** `docs/adr/0003-unified-command-contract-task-runner.md` (`Accepted`), `docs/adr/0004-dual-agent-mechanical-enforcement.md` (`Accepted`)

---

## 1. Problem & Objective

`specs/006` delivered Stage 1 DevSecOps (`gitleaks`, `semgrep`, `osv-scanner`, SARIF severity gate, expiring waivers, anti-slopsquatting) in `v2.6`, while `specs/008` scaffolded placeholder `echo` steps in `sbom` and `sign` CI jobs. Currently `scripts/run-devsecops-scan.sh` rejects `--stage 2` and `--stage 3` (exit `2`), no offline CycloneDX SBOM validator exists, and `packs/core/files/.github/workflows/ci.yml` has duplicate `with:` keys under `actions/checkout` in `sbom`/`sign`.

**Objective:** Add a pure-stdlib CycloneDX SBOM validator (`scripts/validate_sbom.py`), extend `scripts/run-devsecops-scan.sh` with Stages 2 and 3 (strict evaluation order, digest-only `--image` guard, preview-only `--preview-url` guard, offline-testable without external CLIs), fix duplicate YAML keys in `ci.yml`, and wire ADR-0003 contract commands (`make sbom` / `make sign` + `packs/core/pack.json` `commands`) into GitHub Actions and GitLab CI templates so consumer repos never call missing scripts.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **CycloneDX SBOM Validator (`scripts/validate_sbom.py`, stdlib-only):**
    - Validates CycloneDX JSON (`bomFormat == "CycloneDX"`, non-empty `specVersion` string, non-empty `components[]` list where each component has `name` and `version`). Exits `0` on valid SBOM; exits `1` with `SBOM_INVALID` on stderr for missing/invalid fields or malformed JSON.
  - **Stage 2 & 3 Runner (`scripts/run-devsecops-scan.sh`):**
    - Deterministic argument evaluation order:
      1. Validate `--stage` (`1|2|3`, else exit `2` `USAGE_ERROR`).
      2. If `--image <ref>` is provided, validate `@sha256:[0-9a-f]{64}$` (mutable/tag-only refs exit `2` `MUTABLE_REF`).
      3. If `--preview-url <url>` (or `PREVIEW_URL` env) is provided, validate against `PREVIEW_URL_PATTERN` (default `^https://([a-z0-9-]+\.)*preview\.[a-z0-9.-]+(/.*)?$`; non-matching URLs exit `2` `INVALID_PREVIEW_URL`).
      4. Check local tool availability (`--no-docker`: missing tools emit `SKIP` and exit `0` locally, or exit `1` `TOOL_MISSING` in `--ci`).
    - `--stage 2`: `trivy` (SARIF → `check_severity_gate.py`) + `syft` (CycloneDX JSON → `validate_sbom.py`). If a tool exits `0` without producing its expected output file in `--ci`, fail closed with exit `1` (`SCANNER_FAILED`).
    - `--stage 3`: `cosign` (keyless OIDC signing strictly by `@sha256:` digest) + `zap-baseline.py` (passive baseline DAST strictly against validated preview URL; never executed in `tests/run_all.sh`).
  - **Trivy SARIF Compatibility (`scripts/check_severity_gate.py`):**
    - Verify Trivy SARIF 2.1.0 fixture (`level: "error"` + `properties.security-severity: "9.8"`) exits `1` with `SEVERITY_BLOCK` on stderr.
  - **CI Pipeline Wiring & Duplicate-Key Fix (`packs/core/pack.json`, `packs/core/files/.github/workflows/ci.yml`, `packs/core/files/.gitlab-ci.yml`):**
    - Fix duplicate `with:` keys in `ci.yml` and enforce a duplicate-key-rejecting PyYAML loader in `tests/test_devops_templates.sh`.
    - Register `sbom` and `sign` verbs in `packs/core/pack.json` `commands` and wire `make sbom` / `make sign` (with `@sha256:` digest signing guidance, GitHub `id-token: write`, and GitLab `id_tokens:`) in `ci.yml` and `.gitlab-ci.yml` — zero `echo` placeholders and zero references to scripts absent in consumer repos.
- **Out of Scope:**
  - Installing `trivy`, `syft`, `cosign`, or `zap` on the host machine or running live network scans during `tests/run_all.sh`.

---

## 3. Acceptance Criteria (Falsifiable)

- **`S6.7` (Stage 2/3 Runner Offline & Fail-Closed `--ci`):**
  - **Given:** Isolated `PATH` without `trivy`, `syft`, `cosign`, or `zap-baseline.py`.
  - **When:** `scripts/run-devsecops-scan.sh --stage 2 --no-docker`, `--stage 2 --no-docker --ci`, `--stage 3 --no-docker`, `--stage 3 --no-docker --ci`, and `--stage 4 --no-docker` run.
  - **Then:** Local Stage 2 & 3 exit `0` with `SKIP` per missing tool; Stage 2 `--ci` and Stage 3 `--ci` both exit `1` with `TOOL_MISSING` on stderr; Stage 4 exits `2` with `USAGE_ERROR`.
- **`S6.8` (Trivy SARIF Severity Gate):**
  - **Given:** A synthetic Trivy SARIF 2.1.0 fixture containing 1 `CRITICAL` (`security-severity: "9.8"`) finding.
  - **When:** `python3 -B scripts/check_severity_gate.py --today 2026-11-27 <fixture>` runs.
  - **Then:** Exits `1` with `SEVERITY_BLOCK` on stderr.
- **`S6.9` (Offline CycloneDX SBOM Validator):**
  - **Given:** Valid CycloneDX 1.5 JSON fixture and invalid fixtures (missing `bomFormat`, empty `components[]`, malformed JSON).
  - **When:** `python3 -B scripts/validate_sbom.py <fixture>` runs.
  - **Then:** Valid fixture exits `0`; each invalid fixture exits `1` with `SBOM_INVALID` on stderr.
- **`S6.10` (CI Templates Wired via Command Contract & Duplicate-Key Free):**
  - **Given:** `packs/core/pack.json`, `packs/core/files/.github/workflows/ci.yml`, and `packs/core/files/.gitlab-ci.yml`.
  - **When:** Parsed with a duplicate-key-rejecting PyYAML loader in `tests/test_devops_templates.sh`.
  - **Then:** Zero duplicate YAML keys (negative fixture with duplicate keys fails loader); `sbom` and `sign` jobs invoke `make sbom` / `make sign` (zero `echo` placeholders); `packs/core/pack.json` declares `sbom` and `sign` commands; GitHub `sign` has `id-token: write` and GitLab `sign` has `id_tokens:`.
- **`S6.11` (Stage 3 Digest-Only Cosign & Preview-Only ZAP Guards):**
  - **Given:** `scripts/run-devsecops-scan.sh --stage 3 --no-docker`.
  - **When:** Invoked with `--image myimg:latest` vs `--image myimg@sha256:<64-hex>`, and with `--preview-url https://prod.example.com` vs `--preview-url https://pr-42.preview.example.com`.
  - **Then:** Mutable tag exits `2` (`MUTABLE_REF`); non-preview URL exits `2` (`INVALID_PREVIEW_URL`); valid digest + valid preview URL pass guards cleanly without running live network scans.

---

## 4. NFRs, Risks & Rollback

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules.
- **Risk:** `Risk: security (duplicate CI YAML keys or mutable-tag signing weakens supply-chain integrity)`. Mitigated by duplicate-key-rejecting YAML loader and strict exit-code + stderr-token tests.
- **Rollback:** Revert `006b` commits; Stage 1 scanning (`--stage 1`) remains intact.
