package main

# OPA / Conftest Policy-as-Code guardrails for OpenTofu plan JSON.
# Blocks: (1) public storage buckets, (2) wildcard IAM (*:*), (3) unencrypted volumes.

deny[msg] {
  res := input.resource_changes[_]
  res.type == "aws_s3_bucket_acl"
  acl := lower(object.get(res.change.after, "acl", ""))
  acl == "public-read"
  msg := sprintf("Public bucket ACL forbidden on %s", [res.address])
}

deny[msg] {
  res := input.resource_changes[_]
  res.type == "aws_s3_bucket_acl"
  acl := lower(object.get(res.change.after, "acl", ""))
  acl == "public-read-write"
  msg := sprintf("Public read-write bucket ACL forbidden on %s", [res.address])
}

deny[msg] {
  res := input.resource_changes[_]
  res.type == "aws_iam_policy"
  pol := object.get(res.change.after, "policy", "")
  contains(pol, "\"Action\":\"*\"")
  contains(pol, "\"Resource\":\"*\"")
  msg := sprintf("Wildcard IAM (*:*) policy forbidden on %s", [res.address])
}

deny[msg] {
  res := input.resource_changes[_]
  res.type == "aws_ebs_volume"
  encrypted := object.get(res.change.after, "encrypted", false)
  encrypted != true
  msg := sprintf("Unencrypted volume forbidden on %s", [res.address])
}
