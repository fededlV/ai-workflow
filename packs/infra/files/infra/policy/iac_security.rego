package main

import rego.v1

# OPA v1 / Conftest Policy-as-Code guardrails for OpenTofu plan JSON.
# Blocks: (1) public storage buckets, (2) wildcard IAM (*:*), (3) unencrypted volumes.

deny contains msg if {
	res := input.resource_changes[_]
	res.type == "aws_s3_bucket_acl"
	acl := lower(object.get(res.change.after, "acl", ""))
	acl in {"public-read", "public-read-write"}
	msg := sprintf("Public bucket ACL (%s) forbidden on %s", [acl, res.address])
}

deny contains msg if {
	res := input.resource_changes[_]
	res.type in {"aws_iam_policy", "aws_iam_role_policy"}
	raw_pol := object.get(res.change.after, "policy", "")
	raw_pol != ""
	doc := json.unmarshal(raw_pol)
	stmt := doc.Statement[_]
	stmt.Effect == "Allow"
	_has_wildcard(stmt.Action)
	_has_wildcard(stmt.Resource)
	msg := sprintf("Wildcard IAM (*:*) Allow policy forbidden on %s", [res.address])
}

deny contains msg if {
	res := input.resource_changes[_]
	res.type == "aws_ebs_volume"
	encrypted := object.get(res.change.after, "encrypted", false)
	encrypted != true
	msg := sprintf("Unencrypted volume forbidden on %s", [res.address])
}

_has_wildcard(val) if {
	val == "*"
}

_has_wildcard(val) if {
	is_array(val)
	"*" in val
}
