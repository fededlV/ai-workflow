# Specification: `010-cloud-iac-and-finops`

- **Change ID:** `010-cloud-iac-and-finops`
- **Status:** `Draft`
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: Infrastructure-as-Code, Cloud IAM/networking/secrets, and plan-only agent boundaries)
- **IDs Covered:** `C-08`, `E-04` (partial)
- **Target Release:** `v3.x`
- **Related ADRs:** `docs/adr/0006-iac-tooling-and-plan-only-boundary.md`, `docs/adr/0004-dual-agent-mechanical-enforcement.md`

---

## 1. Problem & Objective

`ai-workflow` currently has zero Infrastructure-as-Code (IaC) or Cloud deployment coverage. Cloud misconfigurations (over-permissive IAM, public storage, static access keys, missing encryption, unmonitored spend) and accidental `apply`/`destroy` runs carry irreversible blast radius.

**Objective:** Deliver the optional `infra` pack centered on **OpenTofu** (`tofu`, HCL-compatible with Terraform) with a local-first default, a mechanically enforced **plan-only agent boundary**, automated Policy-as-Code (`Checkov` / `Conftest`), FinOps PR cost estimation (`Infracost`, optional/free tier), OIDC-only CI auth, HA/DR checklists, and drift detection.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - `packs/infra/pack.json` + local-first starter (`docker-compose` / `k3d` + OpenTofu `infra/` skeleton with remote-state encryption and backend template).
  - Hard **plan-only boundary**: agents may run `tofu fmt`, `tofu validate`, `tofu plan`, `checkov`, `conftest`, `infracost breakdown`, and are mechanically blocked from `tofu apply|destroy`, `terraform apply|destroy`, `pulumi up|destroy` (`hooks/pre-tool-guard.py`).
  - Policy-as-Code templates (`Checkov` config + sample `OPA/Conftest` rules blocking public buckets, wildcard IAM `*:*`, and unencrypted volumes).
  - FinOps PR workflow snippet (`Infracost` diff comment, optional free tier) + budget alert checklist.
  - Cloud Security & Resilience Checklist (`templates/docs/cloud-readiness-checklist.md`): OIDC CI auth (zero long-lived keys), least-privilege IAM, Secrets Manager/KMS/Vault, TLS/WAF/egress, HA/DR with declared `RPO`/`RTO`, and scheduled drift-detection CI job (`tofu plan -detailed-exitcode`).
  - On-demand skill `packs/infra/skills/sdlc-cloud-iac/SKILL.md` (`<= 40` lines) + read-only prompt `prompts/reviewer/cloud-iac-audit.md` (`v1`, `<= 60` lines).
- **Out of Scope:**
  - Provisioning live cloud accounts or executing `apply` from any agent.
  - Multi-cloud provider modules before the user selects target cloud in OQ-2 (starts local-first + provider-agnostic OpenTofu module structure).

---

## 3. Proposed Design (Dual-Agent: Antigravity & Claude Code)

- Both Antigravity and Claude Code load `sdlc-cloud-iac` only in projects enabling `packs: [..., infra]` (via `.ai-workflow.yml`), keeping non-infra projects at `+0` context cost.
- Both agents are blocked from `apply`/`destroy` by the shared `PreToolUse` guard (`ADR 0004`).
- Every change touching `infra/**`, `terraform/**`, `k8s/**`, or `helm/**` is automatically classified as **Tier 3** in `AGENTS.md ## High-Risk Surfaces`.

**Proposed `GLOSSARY.md` additions:** `Plan-Only IaC Boundary`, `Policy-as-Code Gate`, `FinOps Cost Diff`.

---

## 4. Acceptance Criteria (Falsifiable)

- **`S10.1` (Plan-Only Mechanical Enforcement):**
  - **Given:** `hooks/pre-tool-guard.py` in `block` mode.
  - **When:** Fed Claude Code or Antigravity tool payloads running `tofu plan` vs `tofu apply` / `terraform destroy` / `pulumi up`.
  - **Then:** `tofu plan` exits `0` (`allow`); `apply`/`destroy`/`up` exit non-zero (`deny`, reason `IAC_APPLY_FORBIDDEN`).
- **`S10.2` (Pack & Prompt Schema Validation):**
  - **Given:** `packs/infra/pack.json`, `packs/infra/skills/sdlc-cloud-iac/SKILL.md`, and `prompts/reviewer/cloud-iac-audit.md`.
  - **When:** `python3 tests/validate_schemas.py` runs.
  - **Then:** Exits `0` with zero duplication vs `GLOBAL_RULES.md`.
- **`S10.3` (Checklist & Drift-Detection CI Template):**
  - **Given:** `templates/docs/cloud-readiness-checklist.md` and `packs/infra/ci/drift-check.yml`.
  - **When:** Validated by `tests/test_infra_pack.sh`.
  - **Then:** Valid YAML; checklist includes OIDC, IAM least privilege, Secrets Manager/KMS, WAF/networking, RPO/RTO, and FinOps; drift job runs read-only `plan -detailed-exitcode` with no `apply` step.

---

## 5. NFRs & Context Budget Impact

- **Context Budget Impact:** **`+0` lines / `+0` bytes** in global rules (pack-scoped skill only).
- **Security:** Zero static cloud credentials in templates; OIDC-only CI authentication; plan-only agent boundary.

---

## 6. Risks, Rollback & Tests

- **Risk:** `Risk: irreversible-data + security (IaC changes can destroy stateful cloud resources or expose private networks)`. Mitigated by hard plan-only hook, Tier 3 mandatory cross-vendor review, Policy-as-Code, and manual CI `apply` environment gate.
- **Rollback:** Revert `packs/infra/` and `prompts/reviewer/cloud-iac-audit.md` commits.
- **Tests to add (`tests/`):**
  - `tests/test_infra_pack.sh`: verifies `S10.1`–`S10.3`.

---

## 7. Open Questions

- **OQ-2:** Target cloud provider for initial IaC modules (AWS, GCP, Azure, or local-first only) — tracked in `docs/roadmap/open-questions.md`.
