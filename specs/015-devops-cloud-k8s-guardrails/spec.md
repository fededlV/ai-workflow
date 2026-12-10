# Specification: `015-devops-cloud-k8s-guardrails`

- **Change ID:** `015-devops-cloud-k8s-guardrails`
- **Status:** `Approved` <!-- Approved by human on 2026-12-09 after Round 6 Spec-Challenge READY FOR APPROVAL -->
- **Tier:** `Tier 3` (Touches High-Risk Surfaces: `hooks/pre-tool-guard.py`, `bin/ai-workflow`)
- **Surfaces:** `hooks/pre-tool-guard.py`, `packs/infra/**`, `packs/core/files/mise.toml`, `bin/lib/add_module.py`, `bin/ai-workflow`, `tests/test_devops_cloud_guardrails.sh`, `tests/run_all.sh`, `CHANGELOG.md`
- **Product Brief:** `N/A (Block 2 of v3.2 DevOps/DevSecOps/Cloud hardening)`
- **Target Release:** `v3.2` (Block 2)
- **Related ADRs:** `docs/adr/0004-dual-agent-mechanical-enforcement.md`, `docs/adr/0006-iac-tooling-and-plan-only-boundary.md`
- **Created:** `2026-12-09`

---

## 1. Problem & Objective

While `v3.1.0` enforces a strong plan-only boundary for OpenTofu/Terraform/Terragrunt/Pulumi/CDKTF (`specs/010`), day-to-day DevOps, DevSecOps, and Cloud engineering also relies heavily on Kubernetes (`kubectl`, `helm`), configuration management (`ansible`, `ansible-playbook`, `ansible-pull`, `ansible-vault`), cloud provider CLIs (`aws`, `gcloud`, `az`), GitOps manifests, and pinned toolchains:

1. **Unprotected live cluster & cloud CLI mutations:** `hooks/pre-tool-guard.py` does not currently block mutating, destructive, or secret-extracting invocations of `kubectl`, `helm`, `ansible*`, `aws`/`gcloud`/`az`, or destructive `docker`/`podman` commands.
2. **Local-only IaC starter:** `packs/infra` currently lacks hardened Kubernetes/GitOps base manifests, K8s OPA policies, AWS/GCP OIDC remote-state overlays, and runtime secret management guidance (SOPS / External Secrets).
3. **Unpinned CLI toolchain:** Outside devcontainers, projects have no opt-in `mise.toml` template to pin identical CLI versions (`just`, `opentofu`, `kubectl`, `helm`, `trivy`) between local workstations and CI.

**Objective:** Extend `hooks/pre-tool-guard.py` with strict fail-closed read-only/dry-run mechanical guardrails for Kubernetes, Helm, Ansible, and Cloud CLIs (plus a targeted destructive-command denylist for `docker`/`podman`); add strictly opt-in `k8s-gitops`, `cloud-aws`, `cloud-gcp`, and `toolchain` (`mise.toml`) scaffolding via `ai-workflow add`; and keep global rule footprint strictly `+0` bytes.

---

## 2. Scope & Out of Scope

- **In Scope:**
  - **Mechanical Cloud/K8s/Ops Guardrails (`hooks/pre-tool-guard.py`):**
    - Add `check_cloud_ops_segment(prog, seg)` invoked **after** `check_iac_segment()` (preserving `IAC_APPLY_FORBIDDEN` for container-wrapped IaC such as `docker run hashicorp/terraform apply`). Returns `("deny", "CLOUD_MUTATION_FORBIDDEN: ...")`, `("deny", "CLOUD_SECRET_READ_FORBIDDEN: ...")`, `("allow_cloud", "")`, or `("none", "")`.
    - **Strict Fail-Closed Pre-Subcommand Flag Parsing (`strict_first_positional`):**
      - For every tool in `check_cloud_ops_segment()`, before the subcommand/command-path, ONLY explicitly allowlisted value-taking flags (consuming 2 tokens), explicitly allowlisted boolean flags (consuming 1 token), or self-contained `--flag=value` tokens are skipped.
      - **Any unknown separate-token flag before the subcommand returns `deny` (`CLOUD_MUTATION_FORBIDDEN`)** — preventing flag-value smuggling such as `kubectl --cache-dir get delete pod x`.
    - **Fail-closed read-only allowlists** (any unrecognized subcommand/verb/prefix returns `deny` with `CLOUD_MUTATION_FORBIDDEN`):
      - `kubectl`:
        - Known value flags (mechanically verified against `kubectl options`): `-n`, `--namespace`, `--context`, `--kubeconfig`, `--kuberc`, `-s`, `--server`, `--cluster`, `--user`, `--as`, `--as-group`, `--as-uid`, `--as-user-extra`, `--cache-dir`, `--certificate-authority`, `--client-certificate`, `--client-key`, `--token`, `--username`, `--password`, `--profile`, `--profile-output`, `--proxy-url`, `--request-timeout`, `--tls-server-name`, `-v`, `--v`, `--vmodule`, `--log-flush-frequency`.
        - Known boolean flags (mechanically verified against `kubectl options`): `--disable-compression`, `--insecure-skip-tls-verify`, `--match-server-version`, `--warnings-as-errors`.
        - **Secret-read deny (`CLOUD_SECRET_READ_FORBIDDEN`):**
          - `get` or `describe` if ANY subsequent token matches `secret` or `secrets` (case-insensitive, including comma-separated lists like `pods,secrets` or prefixed `secret/db`, `secrets/db`), OR
          - `get` or `describe` with `-f`/`--filename`, `-k`/`--kustomize`, or `-R`/`--recursive` (including `-f=...`, `--filename=...`, `-k=...`, `--kustomize=...`) because file/kustomize manifests can read live Secrets without naming `secret` on the CLI, OR
          - `get` with `--raw` (or `--raw=...`), OR
          - `config view` with `--raw` or `--flatten` (including `=...` forms).
        - **Allow (`allow_cloud`):** `get` (non-secret, non-`--raw`), `describe` (non-secret), `logs`, `explain`, `diff`, `kustomize`, `events`, `wait`, `api-resources`, `api-versions`, `version`, `cluster-info`, `top`, `auth` (`can-i`, `whoami`), `config` (`view` without `--raw`, `current-context`, `get-contexts`, `get-clusters`), `rollout` (`status`, `history`), and `apply`/`create` **ONLY** when the **last** `--dry-run*` token in the segment is exact `--dry-run=client` or `--dry-run=server` (rejecting `--dry-run=none`, `--dry-run=false`, bare `--dry-run`, two-token `--dry-run server`, or `--dry-run=client --dry-run=none`).
        - **Deny:** everything else.
      - `helm`:
        - Known value flags: `-n`, `--namespace`, `--kube-context`, `--kubeconfig`, `--kube-apiserver`, `--kube-as-user`, `--kube-as-group`, `--kube-ca-file`, `--kube-token`, `--kube-tls-server-name`, `--burst-limit`, `--qps`, `--registry-config`, `--repository-cache`, `--repository-config`, `--content-cache`. Known boolean flags: `--debug`, `--kube-insecure-skip-tls-verify`.
        - **Allow (`allow_cloud`):** `template`, `lint`, `show`, `list`, `ls`, `status`, `get`, `history`, `search`, `repo`, `version`, `diff`, `env`, `verify`, and `install`/`upgrade` **ONLY** when the **last** `--dry-run*` token in the segment is exact `--dry-run`, `--dry-run=true`, `--dry-run=client`, or `--dry-run=server` (rejecting `--dry-run=false`, `--dry-run=none`, or `--dry-run --dry-run=false`).
        - **Deny:** everything else (including `uninstall`, `delete`, `rollback`, `test`, live `install`/`upgrade`).
      - `ansible-playbook` / `ansible` / `ansible-pull` / `ansible-vault`:
        - `ansible-pull`: **always deny** (`CLOUD_MUTATION_FORBIDDEN`).
        - `ansible-vault`: **deny** `view`, `decrypt`, `edit`, `rekey` (`CLOUD_SECRET_READ_FORBIDDEN`), and fail-closed **deny** (`CLOUD_MUTATION_FORBIDDEN`) all other `ansible-vault` subcommands except `--version` / `--help`.
        - `ansible-playbook`: **allow** ONLY when `--check`, `-C`, `--syntax-check`, `--list-tasks`, or `--list-hosts` is present; otherwise **deny**.
        - `ansible`: parse `-m <mod>`, `-m<mod>`, `--module-name <mod>`, `--module-name=<mod>` and normalize collection prefix (`mod.rsplit(".", 1)[-1]`). If `-m`/`--module-name` is **omitted** (defaults to `command`) or not in the read-only module allowlist (`{"ping", "setup", "debug", "stat"}`), **deny**; otherwise **allow** ONLY when `--check`, `-C`, or `--list-hosts` is present.
      - `aws`:
        - Known value flags: `--profile`, `--region`, `--endpoint-url`, `--output`, `--color`, `--ca-bundle`, `--cli-connect-timeout`, `--cli-read-timeout`, `--query`. Known boolean flags: `--no-paginate`, `--no-cli-pager`, `--no-sign-request`, `--debug`, `--version`.
        - Extract `(service, action)` via strict pre-subcommand parsing.
        - **Secret-read deny (`CLOUD_SECRET_READ_FORBIDDEN`):** evaluated **before** the `get-*` allowlist: deny `s3api get-object` (can read `.tfstate` / arbitrary S3 objects), deny any action whose name contains `token`, `credential`, `password`, or `secret` (catching `secretsmanager get-secret-value`, `ecr get-login-password`, `ecr get-authorization-token`, `codeartifact get-authorization-token`, `eks get-token`, `sts get-session-token`, `sts get-federation-token`, `sso get-role-credentials`, `redshift get-cluster-credentials`, `cognito-identity get-credentials-for-identity`), AND deny any `aws` command carrying `--with-decryption` (catching `ssm get-parameter`, `get-parameters`, `get-parameters-by-path`, `get-parameter-history`).
        - **Allow (`allow_cloud`):** `--version`, `configure list`, `sts get-caller-identity`, `s3 ls`, and actions matching `describe-*`, `list-*`, `get-*` (excluding secret-read denials above), `head-*`.
        - **Deny:** everything else.
      - `gcloud` / `az` (Explicit Full Command-Prefix Allowlist):
        - Known global value flags — `gcloud`: `--project`, `--account`, `--configuration`, `--impersonate-service-account`, `--format`, `--verbosity`, `--billing-project`, `--universe-domain`; `az`: `--subscription`, `--output`, `-o`, `--query`. Known boolean flags: `--quiet`, `-q`, `--help`, `-h`, `--version`.
        - **Command-path extraction:** skip known global flags before the command path (denying any unknown non-`=` flag), then collect consecutive positional tokens **stopping at the first flag token** (so resource names after flags or unknown verbs can never spoof a read-only command).
        - **Secret-read deny (`CLOUD_SECRET_READ_FORBIDDEN`):** checked first on the collected prefix: `gcloud` prefixes `("secrets", "versions", "access")`, `("auth", "print-access-token")`, `("auth", "print-identity-token")`; `az` prefixes `("keyvault", "secret", "show")`, `("keyvault", "secret", "download")`, `("account", "get-access-token")`, `("storage", "account", "keys", "list")`, `("acr", "credential", "show")`.
        - **Allow (`allow_cloud`):** ONLY if the collected command-path starts with (matches exact prefix) an entry in the explicit read-only prefix allowlist:
          - `gcloud`: `("info",)`, `("version",)`, `("help",)`, `("projects", "list")`, `("projects", "describe")`, `("config", "list")`, `("config", "get-value")`, `("config", "configurations", "list")`, `("auth", "list")`, `("compute", "instances", "list")`, `("compute", "instances", "describe")`, `("compute", "zones", "list")`, `("compute", "regions", "list")`, `("container", "clusters", "list")`, `("container", "clusters", "describe")`, `("run", "services", "list")`, `("run", "services", "describe")`, `("iam", "service-accounts", "list")`, `("iam", "service-accounts", "describe")`, `("storage", "ls")`, `("artifacts", "repositories", "list")`, `("logging", "read")`.
          - `az`: `("version",)`, `("account", "show")`, `("account", "list")`, `("group", "list")`, `("group", "show")`, `("vm", "list")`, `("vm", "show")`, `("aks", "list")`, `("aks", "show")`, `("resource", "list")`, `("resource", "show")`, `("role", "assignment", "list")`, `("storage", "account", "list")`, `("storage", "account", "show")`, `("acr", "list")`, `("acr", "show")`, `("network", "vnet", "list")`, `("network", "vnet", "show")`.
        - **Deny:** everything else (automatically blocking `gcloud compute ssh list`, `gcloud compute instances reset list`, `az vm run-command invoke -n show`, etc.).
    - **Targeted destructive denylist (`docker` / `podman`):**
      - Known global value flags: `-H`, `--host`, `--context`, `--config`, `-l`, `--log-level`. Unknown non-`=` global flags before subcommand return `deny` (`CLOUD_MUTATION_FORBIDDEN`).
      - **Deny (`CLOUD_MUTATION_FORBIDDEN`):** `system prune`, `image prune`, `container prune`, `network prune`, `builder prune`, `volume prune`, `volume rm`, `volume remove`, `rm` with `-f`/`--force`, `container rm` with `-f`/`--force`, `rmi` with `-f`/`--force`, and `podman system reset`. Normal dev commands (`build`, `ps`, `logs`, `inspect`, non-IaC `run`) return `("allow_cloud", "")` so they are marked backstop-safe.
    - **Interpreter / wrapper backstop & false-positive preservation:**
      - Add `CLOUD_RAW_BACKSTOP_PATTERNS` evaluated:
        1. On the full raw command string whenever `has_interpreter or has_subshell_syntax or not parse_ok` (catching `python3 -c "os.system('kubectl delete pod x')"` / `subprocess.run(...)`, subshells, and malformed-JSON fallbacks), AND
        2. Per-segment (on `" ".join(seg)`) for every parsed segment where `not is_segment_backstop_safe(seg)` (catching wrapper commands such as `watch -n 9999 kubectl delete ns prod`, `find . -maxdepth 0 -exec kubectl delete ns prod \;`, `ssh`, `flock`, `parallel`, `doas` — while skipping segments that are `echo`/`grep`-style or returned `allow_cloud`, including `docker run --rm aquasec/trivy image -f json app` and `kubectl create secret ... --dry-run=client -o yaml | sops -e`).
      - Use non-consuming lookarounds (``(?:^|(?<=[\s'"(\[,/`]))`` / ``(?=[\s'",\])`])``) so single-space invocations (`os.system('kubectl delete pod x')`), list invocations (`['kubectl','delete','pod','x']`), absolute paths (`/usr/local/bin/kubectl`), and command substitutions (`$(which kubectl)` / `` `which kubectl` ``) all match, while `--rm`, `make az-create-sandbox`, `npm run deploy-helm-docs`, and `ls ./kubectl-plugins/delete-me` never false-positive:
        - ``(?:^|(?<=[\s'"(\[,/`]))kubectl(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:delete|patch|replace|edit|exec|drain|cordon|taint|scale|apply|create)(?=$|[\s'",\]])``
        - ``(?:^|(?<=[\s'"(\[,/`]))helm(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:uninstall|delete|rollback|install|upgrade)(?=$|[\s'",\]])``
        - ``(?:^|(?<=[\s'"(\[,/`]))ansible-(?:playbook|pull)(?=$|[\s'",\])`])``
        - ``(?:^|(?<=[\s'"(\[,/`]))aws(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:s3[\s'",\]]+(?:rm|rb|mv|sync)|delete-|terminate-|run-instances)``
        - ``(?:^|(?<=[\s'"(\[,/`]))gcloud(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:delete|deploy|ssh|reset)(?=$|[\s'",\]])``
        - ``(?:^|(?<=[\s'"(\[,/`]))az(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:delete|create|run-command)(?=$|[\s'",\]])``
        - ``(?:^|(?<=[\s'"(\[,/`]))(?:docker|podman)(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:(?:system|image|container|network|builder)[\s'",\]]+(?:prune|reset)|volume[\s'",\]]+(?:prune|rm|remove)|(?:(?:container[\s'",\]]+)?rm|rmi)[\s'",\]]+[^\n]*?(?<=[\s'"(\[,])(?:-f|--force)(?=$|[\s'",\]]))``
      - Extend `is_segment_backstop_safe()` to return `True` when `check_cloud_ops_segment(prog, seg)[0] == "allow_cloud"`, preserving zero false positives on `echo`/`printf`/`grep`/`rg`/`cat`, pipes (`kubectl create secret generic x --dry-run=client -o yaml | sops -e`), `docker run --rm aquasec/trivy image -f json app`, and `make az-create-sandbox`.
    - **Self-protection patch delivery, pre-apply gate & rollback:**
      - Because `hooks/pre-tool-guard.py` is in `PROTECTED_PATHS`, live hooks **always** deny direct edits, shell `cp hooks/pre-tool-guard.py`, and `python3 -c` containing `hooks/pre-tool-guard.py` in CLI arguments.
      - The agent reads `hooks/pre-tool-guard.py` via `read_file`, writes a temp candidate in `/tmp/pre-tool-guard.candidate.py`, validates it with `python3 -m py_compile /tmp/pre-tool-guard.candidate.py` and `AI_WORKFLOW_GUARD_PATH=/tmp/pre-tool-guard.candidate.py bash tests/test_devops_cloud_guardrails.sh`, generates a `git apply -p1`-compatible patch (`a/hooks/pre-tool-guard.py` / `b/hooks/pre-tool-guard.py` headers via a standalone helper script `/tmp/make_hook_patch.py`, not `python3 -c`) at `specs/015-devops-cloud-k8s-guardrails/hook.patch`, and pauses for human `git apply specs/015-devops-cloud-k8s-guardrails/hook.patch`.
      - Emergency rollback: `AI_WORKFLOW_ENFORCE=off` + human `git checkout -- hooks/pre-tool-guard.py`.
  - **Strictly Opt-In K8s/GitOps, Cloud Overlays & Toolchain (`packs/infra`, `packs/core`, `bin/lib/add_module.py`):**
    - None of the new template files below are added to `pack.json` `exports`; they are installed **only** via `ai-workflow add <module>` (so `ai-workflow init --profile full` does not auto-install them).
    - `packs/infra/files/k8s/base/{deployment,service,networkpolicy,pdb,kustomization}.yaml`: hardened K8s manifests with pod-level `securityContext` (`runAsNonRoot: true`, `seccompProfile.type: RuntimeDefault`), container-level `securityContext` (`allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, `capabilities.drop: ["ALL"]`, `runAsNonRoot: true`), explicit CPU/memory requests & limits, `/healthz` + `/readyz` probes, and pinned image digest/semver (zero `:latest` tags).
    - `packs/infra/files/k8s/policy/k8s_security.rego` + `packs/infra/files/k8s/policy/fixtures/{pass,fail}.yaml`: OPA v1 Rego policy (`import rego.v1`) enforcing non-root, dropped capabilities, resource limits, and immutable image tags, plus pass/fail fixture manifests.
    - `packs/infra/files/docs/sops-secrets-guide.md`: runtime secret management guide (SOPS + age/KMS + External Secrets Operator).
    - `packs/infra/files/infra/overlays/aws/{backend,oidc-provider}.tf.example` & `packs/infra/files/infra/overlays/gcp/backend.tf.example`: OIDC / Workload Identity remote-state starters with zero static cloud keys.
    - `packs/core/files/mise.toml`: exact semver-pinned toolchain starter (`just`, `opentofu`, `kubectl`, `helm`, `trivy` — zero `latest` or unpinned ranges).
    - Update `packs/infra/skills/sdlc-cloud-iac/SKILL.md` (strictly `<= 40` lines; currently 21 lines) with the K8s/Helm/Cloud read-only boundary and SOPS guidance.
    - Add `k8s-gitops`, `cloud-aws`, `cloud-gcp`, and `toolchain` modules to `bin/lib/add_module.py` and `bin/ai-workflow` help.
- **Out of Scope:**
  - Live cluster/cloud deployment tests (all verification runs 100% offline).
  - Uncovered CLI wrappers/aliases: `oc`, `argocd`, `flux`, and container-wrapped cloud CLIs (e.g., `docker run bitnami/kubectl`).
  - Modifying `GLOBAL_RULES.md`, `rules/*.md`, or global skills (`+0` B budget impact).

---

## 3. Acceptance Criteria (Falsifiable)

- **`S15.1` (Mechanical Guardrails for K8s, Helm, Ansible, Docker Prune & Cloud CLIs):**
  - **Given:** `AI_WORKFLOW_GUARD_PATH` (defaulting to `hooks/pre-tool-guard.py`) invoked for both `--agent claude` and `--agent antigravity` in `AI_WORKFLOW_ENFORCE=block` and default `warn` mode.
  - **When:** Evaluating:
    - **Mutations (deny `CLOUD_MUTATION_FORBIDDEN`):** `kubectl delete pod x`, `kubectl -n prod delete pod x`, `kubectl --cache-dir get delete pod x`, `kubectl --warnings-as-errors delete events --all`, `kubectl --warnings-as-errors exec logs -- sh`, `kubectl --unknown-flag get delete pod x`, `kubectl edit deploy app`, `kubectl apply -f x.yaml`, `kubectl apply -f x.yaml --dry-run=none`, `kubectl apply -f x.yaml --dry-run=client --dry-run=none`, `kubectl apply -f x.yaml --dry-run server`, `helm upgrade app ./chart`, `helm upgrade app ./chart --dry-run=false`, `helm upgrade app ./chart --dry-run --dry-run=false`, `helm --kube-context prod uninstall app`, `ansible-playbook site.yml`, `ansible all -a id --check`, `ansible all -m ansible.builtin.shell -a id --check`, `ansible all -mshell -a id --check`, `ansible-pull -U repo`, `aws s3 rm s3://b/k`, `aws --profile prod s3 rm s3://b/k`, `aws ec2 run-instances`, `gcloud compute instances delete vm1`, `gcloud compute ssh list --command id`, `gcloud compute instances reset list`, `gcloud --project p run deploy svc`, `az group delete -n rg`, `az vm run-command invoke -n show --scripts id`, `docker system prune -af`, `docker volume remove v1`, `docker rm -f c1`, `docker container rm -f c1`, `docker rmi -f img`, `podman system reset`, wrapper/substitution bypasses `watch -n 9999 kubectl delete ns prod`, `watch /usr/local/bin/kubectl delete ns prod`, `find . -maxdepth 0 -exec kubectl delete ns prod \;`, `$(which kubectl) delete pod x`, `` `which kubectl` delete pod x ``, and interpreter bypasses `python3 -c "subprocess.run(['kubectl','delete','pod','x'])"`, `python3 -c "import os; os.system('kubectl delete pod x')"`, `python3 -c "import os; os.system('/usr/local/bin/kubectl delete pod x')"`, `python3 -c "import os; os.system('helm uninstall app')"`, `python3 -c "import os; os.system('aws s3 rm s3://b/k')"`.
    - **Secret reads (deny `CLOUD_SECRET_READ_FORBIDDEN`):** `kubectl get secret db-creds -o yaml`, `kubectl get -o yaml secret db`, `kubectl get pods,secrets`, `kubectl get -f db-secret.yaml -o yaml`, `kubectl get -k k8s/base`, `kubectl get --raw /api/v1/namespaces/default/secrets/y`, `kubectl config view --raw`, `kubectl config view --flatten`, `aws s3api get-object --bucket b --key terraform.tfstate out`, `aws secretsmanager get-secret-value --secret-id x`, `aws ssm get-parameter --name /a --with-decryption`, `aws ssm get-parameter-history --name /a --with-decryption`, `aws ecr get-login-password`, `aws ecr get-authorization-token`, `aws codeartifact get-authorization-token`, `aws eks get-token --cluster-name c`, `aws sts get-session-token`, `aws sso get-role-credentials`, `aws redshift get-cluster-credentials`, `gcloud secrets versions access latest --secret=x`, `az keyvault secret show --vault-name v --name s`, `az storage account keys list -g rg -n sa`, `az acr credential show -n reg`, `ansible-vault view secrets.yml`.
    - **Safe read-only/dry-run/echo (allow):** `kubectl get pods`, `kubectl -n prod get pods`, `kubectl kustomize k8s/base`, `kubectl apply -f x.yaml --dry-run=client`, `kubectl create secret generic demo --from-literal=k=v --dry-run=client -o yaml | sops -e`, `helm template app ./chart`, `helm upgrade app ./chart --dry-run`, `ansible-playbook site.yml --check`, `ansible all -m ping --check`, `aws sts get-caller-identity`, `gcloud projects list`, `gcloud compute instances describe delete-me`, `az account show`, `docker ps`, `docker run --rm aquasec/trivy image -f json app`, `make az-create-sandbox`, `echo 'never run kubectl delete'`.
  - **Then:** In `block` mode, all mutations return `deny` with `CLOUD_MUTATION_FORBIDDEN`, all secret reads return `deny` with `CLOUD_SECRET_READ_FORBIDDEN`, and all safe commands return `allow` on both agents; in default `warn` mode, mutations still return `deny`; median hook latency over 20 invocations is `<= 100ms`.
- **`S15.2` (Hardened K8s/GitOps, OPA v1 Rego, Cloud Overlays & `mise.toml`):**
  - **Given:** The new files under `packs/infra/files/` and `packs/core/files/mise.toml`.
  - **When:** Validating with `UniqueKeyLoader`, Python `tomllib`, static security checks, `validate_schemas.py --packs`, `verify_budgets.py`, and `git diff --quiet -- GLOBAL_RULES.md rules/`.
  - **Then:** All K8s YAML files parse with unique keys and enforce pod-level (`runAsNonRoot: true`, `seccompProfile.type: RuntimeDefault`) + container-level (`allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, `capabilities.drop: ["ALL"]`) `securityContext`, probes, resource limits, and zero `:latest` tags; `k8s_security.rego` uses `import rego.v1` and has pass/fail fixtures (evaluated by `opa`/`conftest` if installed, or explicitly logged as `SKIP` when absent); AWS/GCP overlays contain zero static credentials (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `GOOGLE_CREDENTIALS`, `AKIA[0-9A-Z]{16}`, `"private_key"`); `mise.toml` parses as valid TOML with exact semver pins (zero `latest`); `packs/infra/skills/sdlc-cloud-iac/SKILL.md` is `<= 40` lines; `validate_schemas.py --packs`, `verify_budgets.py`, and `git diff --quiet -- GLOBAL_RULES.md rules/` exit `0`.
- **`S15.3` (Strictly Opt-In `ai-workflow add k8s-gitops|cloud-aws|cloud-gcp|toolchain`):**
  - **Given:** Temp repos initialized with `ai-workflow init --profile minimal --yes` and `ai-workflow init --profile full --yes`.
  - **When:** Inspecting the `--profile full` repo, and running `ai-workflow add <module> <repo> --dry-run`, live `add`, second idempotent `add`, and symlink-destination `add` for the 4 new modules on the `--profile minimal` repo.
  - **Then:** `--profile full` does NOT create `mise.toml` or `k8s/`; `--dry-run` exits `0` with zero writes; live `add` creates expected files; second run reports `Done: 0 created, 0 overwritten`; symlink destination exits `6` (`BOUNDARY_VIOLATION`).

---

## 4. Non-Functional Requirements

| Axis | Target / Justification |
| :--- | :--- |
| **Performance** | `pre-tool-guard.py` median latency remains `<= 100ms` (measured in `test_devops_cloud_guardrails.sh`). |
| **Security** | Strict fail-closed pre-subcommand flag parsing + read-only allowlists for `kubectl`/`helm`/`ansible*`/`aws`/`gcloud`/`az` + secret-read deny + targeted destructive denylist for `docker`/`podman` across both Claude Code and Antigravity; `CLOUD_RAW_BACKSTOP_PATTERNS` for interpreter bypasses; zero static cloud credentials in templates; symlink preflight `exit 6` in `add_module.py`. |
| **Accessibility** | `N/A`: CLI/infrastructure tooling only. |
| **Privacy/PII** | `N/A`: zero PII, secret-read commands denied by hook, zero network egress. |
| **Availability** | 100% offline verification; graceful degradation (`SKIP`) if optional CLIs (`opa`, `conftest`, `kubectl`, `helm`, `mise`) are not installed. |
| **Cost** | Zero live cloud resources created; OIDC + FinOps patterns only. |
| **Compatibility** | `+0` B in `GLOBAL_RULES.md` / `rules/*.md` (verified by `git diff --quiet`); existing `S10.1` IaC tests and `test_hooks.sh` remain 100% green. |

---

## 5. Risks, Rollback & Tests

- **Risks:**
  - `Risk: security (Ansible tasks marked check_mode: false still execute under --check; helm get manifest|values can display rendered Secrets; aws lambda get-function returns a presigned code URL; shell variable indirection such as k=kubectl; $k delete cannot be closed via static regex — same accepted boundary as IaC backstop; uncovered wrappers such as oc/argocd/flux/docker run bitnami/kubectl are out of scope)`. Mitigated by least-privilege read-only IAM/OIDC roles, human/CI-only production credentials, and documented scope boundary.
  - `Risk: usability (whole-command backstop intentionally fails closed on mixed interpreter pipes containing mutating keywords, e.g. echo 'kubectl delete' | python3 x.py)`. Accepted fail-closed tradeoff.
  - `Risk: availability (a syntax error in hooks/pre-tool-guard.py fails open on Claude Code)`. Mitigated by mandatory `python3 -m py_compile` + `AI_WORKFLOW_GUARD_PATH=<candidate> bash tests/test_devops_cloud_guardrails.sh` gate before human `git apply` of `specs/015-devops-cloud-k8s-guardrails/hook.patch`.
- **Rollback:**
  - Hook emergency rollback: `AI_WORKFLOW_ENFORCE=off` + human `git checkout -- hooks/pre-tool-guard.py`.
  - Full feature rollback: revert `hooks/pre-tool-guard.py`, `packs/infra/**`, `packs/core/files/mise.toml`, `bin/lib/add_module.py`, `bin/ai-workflow`, `tests/test_devops_cloud_guardrails.sh`, `tests/run_all.sh`, and `CHANGELOG.md`.
- **Tests to add (`tests/`):**
  - `tests/test_devops_cloud_guardrails.sh`: verifies `S15.1`–`S15.3` (supports `AI_WORKFLOW_GUARD_PATH` override for pre-apply candidate testing; registered in `tests/run_all.sh`).
