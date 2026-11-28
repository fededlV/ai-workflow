# Cloud Security, Resilience & FinOps Readiness Checklist

Use this checklist before promoting any `infra/**`, `terraform/**`, `k8s/**`, or `helm/**` change to staging or production.

## 1. OIDC CI Authentication (Zero Static Keys)
- [ ] CI authenticates to cloud providers strictly via short-lived OIDC / Workload Identity tokens (`id-token: write` in GitHub Actions or `id_tokens:` in GitLab CI).
- [ ] Zero static access keys (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `ARM_CLIENT_SECRET`, `GOOGLE_CREDENTIALS`) stored in repo or CI variables.

## 2. IAM Least Privilege
- [ ] Every workload role/service account scopes actions and resources explicitly (zero `*:*` wildcards).
- [ ] Plan/drift CI roles are strictly read-only; apply roles require protected branch + manual human environment approval.

## 3. Secrets & State Encryption
- [ ] Runtime secrets live in Secrets Manager / KMS / Vault with rotation policies; never hardcoded in `.tf` or `.tfvars`.
- [ ] Remote OpenTofu state has encryption enforced at rest and in transit plus state locking enabled.

## 4. Networking, TLS & WAF
- [ ] TLS 1.2+ enforced on all public ingress; private subnets and egress controls isolate databases and internal services.
- [ ] WAF / rate limiting protects public endpoints; no storage buckets or databases exposed publicly.

## 5. High Availability, DR & RPO/RTO
- [ ] Target `RPO` (Recovery Point Objective) and `RTO` (Recovery Time Objective) declared and matched to backup/replication cadence.
- [ ] Multi-AZ / failover topology and restore drill procedure documented and verified.

## 6. FinOps & Drift Detection
- [ ] Budget alerts and cost-anomaly thresholds configured for the target account/project.
- [ ] PR cost diff (`Infracost` or equivalent) reviewed for material spend deltas.
- [ ] Scheduled read-only drift detection (`tofu plan -detailed-exitcode`) active with zero auto-apply.
