# ADR 0006: IaC Tooling Selection & Strict Plan-Only Agent Boundary

- **Date:** `2026-11-27`
- **Status:** `Accepted` (by `fede`, `2026-11-27`)
- **Related IDs:** `C-08`, `A-04`
- **Related Specs:** `specs/010-cloud-iac-and-finops/spec.md`

---

## Context

`ai-workflow` currently has no Infrastructure-as-Code (IaC) or Cloud deployment layer. Cloud misconfigurations (overly broad IAM, public buckets, missing encryption, runaway costs) and destructive `apply`/`destroy` actions are high-impact and often irreversible.

Design constraints (`SOURCE-PROMPT.md` §5): prefer open-source, free-by-default tools; enforce human authorization for all production mutations; classify all IaC changes as **Tier 3**.

## Decision

1. **Primary IaC Tool: OpenTofu (`tofu`)** (MPL-2.0 open-source fork of Terraform, Linux Foundation / CNCF-aligned, HCL-compatible with Terraform providers and state).
   - **Supported alternatives:** Terraform (drop-in HCL compatibility when a team mandates it) and Pulumi (optional for teams standardizing on TypeScript/Python IaC).
   - **Local-first default:** Before any cloud provider module is required, the `infra` pack supports local-first validation (`docker-compose` / `k3d` + `tofu validate` + `checkov`).
2. **Hard Plan-Only Agent Boundary (Non-Negotiable):**
   - Agents may run `tofu fmt`, `tofu validate`, `tofu plan`, `checkov`, `conftest`/`opa`, and `infracost breakdown`.
   - Agents may **NEVER** execute `tofu apply`, `terraform apply`, `tofu destroy`, `terraform destroy`, `pulumi up`, or `pulumi destroy`.
   - This boundary is enforced mechanically by the shared `PreToolUse` guard (`ADR 0004`) AND in CI (where `apply` runs only on protected main branches with manual human environment approval + OIDC short-lived credentials, never static cloud access keys).
3. **Mandatory IaC PR Gates:**
   - Every IaC change is **Tier 3** (requires Spec + cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review).
   - Automated policy-as-code (`Checkov` / `Trivy config`) + FinOps cost diff (`Infracost`, optional/free tier) + drift-detection schedule.

## Alternatives Considered

| Tool | License | Pros | Cons |
| :--- | :--- | :--- | :--- |
| **OpenTofu** (Recommended) | Open Source (MPL-2.0) | Truly open-source, state encryption built-in, 100% HCL/provider ecosystem compatibility. | Slightly newer brand than Terraform; absent on host (installable or containerized). |
| **Terraform** | BSL 1.1 (source-available) | Industry standard, massive docs. | Non-OSS BSL license conflicts with our open-source-first constraint. |
| **Pulumi** | Open Source (Apache 2.0) | Uses real languages (TS/Python/Go). | State backend defaults to SaaS (self-hosted S3/GCS requires extra setup); smaller copy-paste module ecosystem. |

## Consequences

- **Positive:** Zero risk of an agent mutating or destroying live cloud infrastructure; open-source license compliance; FinOps and security policy checks run automatically before human `apply`.
- **Negative / Tradeoffs:** Cloud target (AWS/GCP/Azure vs local-first) remains an open human decision (`docs/roadmap/open-questions.md` #2); `tofu`, `checkov`, and `infracost` must be installed or run via containers.
