variable "project_name" {
  description = "Lowercase slug identifying this workload."
  type        = string
  default     = "example-service"

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.project_name))
    error_message = "project_name must contain only lowercase letters, digits, and hyphens."
  }
}

variable "environment" {
  description = "Deployment environment name."
  type        = string
  default     = "local"

  validation {
    condition     = contains(["local", "dev", "staging", "prod"], var.environment)
    error_message = "environment must be one of: local, dev, staging, prod."
  }
}

variable "state_passphrase" {
  description = "Passphrase supplied via TF_VAR_state_passphrase when backend.tf.example encryption is enabled."
  type        = string
  sensitive   = true
  default     = ""
}
