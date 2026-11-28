---
name: sdlc-cloud-iac
description: Plan-only OpenTofu IaC, Policy-as-Code (Checkov/OPA), OIDC CI auth, and FinOps cost-diff workflow for projects enabling the infra pack.
---

# SDLC Cloud & IaC (`infra` pack)

Load this skill only when working on `infra/**`, `terraform/**`, `k8s/**`, or `helm/**`.

## 1. Hard Plan-Only Agent Boundary

- Allowed agent commands: `tofu fmt`, `tofu validate`, `tofu plan`, `checkov`, `conftest`, `infracost breakdown`.
- Strictly forbidden (mechanically blocked by `PreToolUse`): `apply`, `destroy`, `import`, `force-unlock`, `taint`, `untaint`, `state rm|mv|push|replace-provider`, `workspace delete`, `terragrunt apply|destroy`, `pulumi up|destroy`, `cdktf deploy|destroy`, and container-wrapped mutations.
- All live `apply` runs execute in protected CI environments with OIDC short-lived credentials and manual human approval.

## 2. Policy-as-Code & FinOps Checklist

1. Run `checkov -d infra --config-file infra/.checkov.yaml` and `conftest test` against `infra/policy/iac_security.rego`.
2. Verify zero public buckets, zero wildcard IAM (`*:*`), encrypted state/volumes, and zero static cloud keys.
3. Attach `Infracost` PR cost diff when cloud resources change, and review `docs/cloud-readiness-checklist.md` (`RPO`/`RTO`, WAF/egress, drift detection).
4. Invoke `ai-delegate <other-vendor> --prompt-id reviewer/cloud-iac-audit` (`claude` from Antigravity, `gemini` from Claude Code) before any Tier 3 IaC merge.
