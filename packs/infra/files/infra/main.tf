# Local-first, provider-agnostic OpenTofu starter (OQ-2).
# Agents may run fmt/validate/plan only; apply/destroy are strictly human-only (ADR 0006).

terraform {
  required_version = ">= 1.8.0"
}

locals {
  common_tags = {
    project     = var.project_name
    environment = var.environment
    managed_by  = "opentofu"
  }
}

output "stack_summary" {
  description = "Summary metadata for local-first validation without live cloud resources."
  value       = local.common_tags
}
