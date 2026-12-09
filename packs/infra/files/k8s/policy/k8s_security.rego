package k8s.security

import rego.v1

containers contains c if {
	input.kind == "Deployment"
	some c in input.spec.template.spec.containers
}

deny contains msg if {
	input.kind == "Deployment"
	not input.spec.template.spec.securityContext.runAsNonRoot
	msg := "Pod securityContext.runAsNonRoot must be true"
}

deny contains msg if {
	input.kind == "Deployment"
	input.spec.template.spec.securityContext.seccompProfile.type != "RuntimeDefault"
	msg := "Pod securityContext.seccompProfile.type must be RuntimeDefault"
}

deny contains msg if {
	some c in containers
	not c.securityContext.readOnlyRootFilesystem
	msg := sprintf("Container '%s' must set readOnlyRootFilesystem: true", [c.name])
}

deny contains msg if {
	some c in containers
	c.securityContext.allowPrivilegeEscalation != false
	msg := sprintf("Container '%s' must set allowPrivilegeEscalation: false", [c.name])
}

deny contains msg if {
	some c in containers
	not "ALL" in c.securityContext.capabilities.drop
	msg := sprintf("Container '%s' must drop ALL Linux capabilities", [c.name])
}

deny contains msg if {
	some c in containers
	not c.resources.limits.cpu
	msg := sprintf("Container '%s' must define resources.limits.cpu", [c.name])
}

deny contains msg if {
	some c in containers
	not c.resources.limits.memory
	msg := sprintf("Container '%s' must define resources.limits.memory", [c.name])
}

deny contains msg if {
	some c in containers
	endswith(c.image, ":latest")
	msg := sprintf("Container '%s' must not use mutable ':latest' image tag", [c.name])
}
