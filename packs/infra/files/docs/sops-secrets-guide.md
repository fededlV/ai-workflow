# Runtime Secret Management Guide (SOPS + External Secrets)

Never commit plaintext secrets or static cloud credentials to Git. Choose one of the two patterns below depending on your cluster maturity.

## 1. GitOps Encrypted Secrets with SOPS + `age` / Cloud KMS

1. Generate an `age` keypair (local/dev) or provision a Cloud KMS key (staging/prod).
2. Add a `.sops.yaml` rule matching `*.sops.yaml` with `encrypted_regex: '^(data|stringData)$'`.
3. Render manifests offline with dry-run and encrypt before committing:
   ```bash
   kubectl create secret generic app-env --from-literal=API_KEY=changeme \
     --dry-run=client -o yaml | sops -e --input-type yaml --output-type yaml /dev/stdin > k8s/base/secret.sops.yaml
   ```
4. Decrypt only inside CI or the GitOps controller (Flux `decryption.provider: sops` or Argo CD `ksops`).

## 2. Dynamic Sync with External Secrets Operator (ESO)

For production clusters, store secrets in AWS Secrets Manager, GCP Secret Manager, or Azure Key Vault and sync them via ESO using **Workload Identity / IRSA** (zero static keys):
- Define a `ClusterSecretStore` bound to the workload's OIDC ServiceAccount.
- Reference keys via `ExternalSecret` (`refreshInterval: 1h`) and rotate secrets at the cloud vault without touching Git.

## 3. Agent Boundary

- AI agents must **never** read live cluster Secrets (`kubectl get secret`), decrypt vault values (`ansible-vault decrypt`, `aws ssm get-parameter --with-decryption`), or handle plaintext production keys.
