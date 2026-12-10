#!/usr/bin/env bash
# Spec 015 verification suite: DevOps/Cloud/K8s guardrails, hardened K8s/Rego, OIDC overlays, mise.toml, and opt-in add modules.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INFRA_FILES="$REPO_ROOT/packs/infra/files"
CORE_FILES="$REPO_ROOT/packs/core/files"
GUARD="${AI_WORKFLOW_GUARD_PATH:-$REPO_ROOT/hooks/pre-tool-guard.py}"

PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }
skip() { printf 'SKIP: %s\n' "$1"; SKIP_COUNT=$((SKIP_COUNT + 1)); }

# S15.2 (T1a): Hardened K8s manifests + OPA v1 Rego + pass/fail fixtures
if python3 - "$INFRA_FILES" << 'PYEOF'
import sys
from pathlib import Path
import yaml

class UniqueKeyLoader(yaml.SafeLoader):
    pass

def _construct_mapping(loader, node, deep=False):
    mapping = {}
    for k_node, v_node in node.value:
        key = loader.construct_object(k_node, deep=deep)
        if key in mapping:
            raise yaml.constructor.ConstructorError(
                "while constructing a mapping", node.start_mark,
                f"duplicate key: {key!r}", k_node.start_mark,
            )
        mapping[key] = loader.construct_object(v_node, deep=deep)
    return mapping

UniqueKeyLoader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _construct_mapping)

files = Path(sys.argv[1])
k8s_base = files / "k8s" / "base"
for name in ("deployment.yaml", "service.yaml", "networkpolicy.yaml", "pdb.yaml", "kustomization.yaml"):
    p = k8s_base / name
    assert p.is_file(), f"Missing K8s base manifest: {name}"
    data = yaml.load(p.read_text(encoding="utf-8"), Loader=UniqueKeyLoader)
    assert isinstance(data, dict) and data, f"Empty K8s YAML: {name}"

dep = yaml.load((k8s_base / "deployment.yaml").read_text(encoding="utf-8"), Loader=UniqueKeyLoader)
pod_spec = dep["spec"]["template"]["spec"]
pod_sc = pod_spec["securityContext"]
assert pod_sc.get("runAsNonRoot") is True, "Pod securityContext.runAsNonRoot must be true"
assert pod_sc.get("seccompProfile", {}).get("type") == "RuntimeDefault", "Pod seccompProfile must be RuntimeDefault"
assert pod_spec.get("automountServiceAccountToken") is False, "automountServiceAccountToken must be false"

containers = pod_spec["containers"]
assert containers, "deployment.yaml must define containers"
for c in containers:
    img = c.get("image", "")
    assert img and not img.endswith(":latest"), f"Mutable :latest image forbidden: {img}"
    csc = c.get("securityContext", {})
    assert csc.get("runAsNonRoot") is True, "Container runAsNonRoot must be true"
    assert csc.get("readOnlyRootFilesystem") is True, "Container readOnlyRootFilesystem must be true"
    assert csc.get("allowPrivilegeEscalation") is False, "Container allowPrivilegeEscalation must be false"
    assert "ALL" in csc.get("capabilities", {}).get("drop", []), "Container must drop ALL capabilities"
    res = c.get("resources", {})
    assert res.get("requests", {}).get("cpu") and res.get("requests", {}).get("memory"), "Missing resource requests"
    assert res.get("limits", {}).get("cpu") and res.get("limits", {}).get("memory"), "Missing resource limits"
    assert c.get("livenessProbe", {}).get("httpGet", {}).get("path") == "/healthz", "Missing /healthz livenessProbe"
    assert c.get("readinessProbe", {}).get("httpGet", {}).get("path") == "/readyz", "Missing /readyz readinessProbe"

rego = (files / "k8s" / "policy" / "k8s_security.rego").read_text(encoding="utf-8")
for needle in ("import rego.v1", "deny contains msg if", "runAsNonRoot", "readOnlyRootFilesystem", "allowPrivilegeEscalation", ":latest"):
    assert needle in rego, f"k8s_security.rego missing expected OPA v1 token: {needle}"

for fx in ("pass.yaml", "fail.yaml"):
    fxp = files / "k8s" / "policy" / "fixtures" / fx
    assert fxp.is_file(), f"Missing fixture: {fx}"
    fx_data = yaml.load(fxp.read_text(encoding="utf-8"), Loader=UniqueKeyLoader)
    assert fx_data.get("kind") == "Deployment", f"Fixture {fx} must be a Deployment"
PYEOF
then
    pass "S15.2 (K8s/Rego): base manifests, pod+container securityContext, probes, limits, OPA v1 Rego, and fixtures valid"
else
    fail "S15.2 (K8s/Rego): validation failed"
fi

if command -v conftest >/dev/null 2>&1; then
    if conftest test -p "$INFRA_FILES/k8s/policy/k8s_security.rego" "$INFRA_FILES/k8s/policy/fixtures/pass.yaml" >/dev/null \
        && ! conftest test -p "$INFRA_FILES/k8s/policy/k8s_security.rego" "$INFRA_FILES/k8s/policy/fixtures/fail.yaml" >/dev/null 2>&1; then
        pass "S15.2 (conftest): pass fixture allowed and fail fixture denied by k8s_security.rego"
    else
        fail "S15.2 (conftest): fixture evaluation failed"
    fi
else
    skip "S15.2 (opa/conftest): conftest not installed — Rego policy execution skipped"
fi

# S15.2 (T1b): AWS/GCP OIDC overlays, SOPS guide, mise.toml, SKILL line cap, and +0 B global budget
if python3 - "$INFRA_FILES" "$CORE_FILES" "$REPO_ROOT" << 'PYEOF'
import re
import sys
import tomllib
from pathlib import Path

infra_files = Path(sys.argv[1])
core_files = Path(sys.argv[2])
repo = Path(sys.argv[3])

static_cred_rx = re.compile(
    r"(?:\b(?:AWS_ACCESS_KEY_ID|AWS_SECRET_ACCESS_KEY|GOOGLE_CREDENTIALS)\b|AKIA[0-9A-Z]{16}|\"private_key\")"
)
semver_rx = re.compile(r"^\d+\.\d+\.\d+$")

overlays = (
    infra_files / "infra" / "overlays" / "aws" / "backend.tf.example",
    infra_files / "infra" / "overlays" / "aws" / "oidc-provider.tf.example",
    infra_files / "infra" / "overlays" / "gcp" / "backend.tf.example",
)
for ov in overlays:
    assert ov.is_file(), f"Missing overlay: {ov}"
    txt = ov.read_text(encoding="utf-8")
    assert not static_cred_rx.search(txt), f"Static cloud credential found in {ov}"
assert "AssumeRoleWithWebIdentity" in overlays[1].read_text(encoding="utf-8"), "AWS OIDC overlay missing AssumeRoleWithWebIdentity"
assert "enforced = true" in overlays[0].read_text(encoding="utf-8"), "AWS backend missing enforced state encryption"
assert "enforced = true" in overlays[2].read_text(encoding="utf-8"), "GCP backend missing enforced state encryption"

sops_guide = infra_files / "docs" / "sops-secrets-guide.md"
assert sops_guide.is_file(), "Missing sops-secrets-guide.md"
sops_txt = sops_guide.read_text(encoding="utf-8")
for kw in ("SOPS", "External Secrets", "age", "KMS"):
    assert kw in sops_txt, f"sops-secrets-guide.md missing {kw}"

mise_path = core_files / "mise.toml"
assert mise_path.is_file(), "Missing packs/core/files/mise.toml"
mise_data = tomllib.loads(mise_path.read_text(encoding="utf-8"))
tools = mise_data.get("tools", {})
for tool in ("just", "opentofu", "kubectl", "helm", "trivy"):
    ver = tools.get(tool)
    assert isinstance(ver, str) and semver_rx.match(ver), f"mise.toml tool {tool!r} must be exact semver, got {ver!r}"

skill_lines = (repo / "packs" / "infra" / "skills" / "sdlc-cloud-iac" / "SKILL.md").read_text(encoding="utf-8").splitlines()
assert len(skill_lines) <= 40, f"sdlc-cloud-iac/SKILL.md exceeds 40 lines: {len(skill_lines)}"
PYEOF
then
    pass "S15.2 (overlays/SOPS/mise/SKILL): zero static keys, exact semver pins, SKILL <= 40 lines"
else
    fail "S15.2 (overlays/SOPS/mise/SKILL): validation failed"
fi

if python3 -B "$REPO_ROOT/tests/validate_schemas.py" --packs >/dev/null \
    && python3 -B "$REPO_ROOT/tests/verify_budgets.py" >/dev/null \
    && git -C "$REPO_ROOT" diff --quiet -- GLOBAL_RULES.md rules/; then
    pass "S15.2 (schemas/budgets): packs valid, budgets pass, +0 B in GLOBAL_RULES.md and rules/"
else
    fail "S15.2 (schemas/budgets): schema, budget, or +0 B global diff check failed"
fi

# S15.3 (T2): Strictly opt-in ai-workflow add k8s-gitops|cloud-aws|cloud-gcp|toolchain
TMP_S15_3="$(mktemp -d)"
trap 'rm -rf "$TMP_S15_3"' EXIT

REPO_FULL="$TMP_S15_3/repo-full"
REPO_MIN="$TMP_S15_3/repo-min"
REPO_SYM="$TMP_S15_3/repo-sym"
mkdir -p "$REPO_FULL" "$REPO_MIN" "$REPO_SYM"

AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" init "$REPO_FULL" --profile full --packs core,infra --yes >/dev/null
if [ ! -e "$REPO_FULL/mise.toml" ] && [ ! -e "$REPO_FULL/k8s" ]; then
    pass "S15.3 (--profile full isolation): init --profile full does not auto-install mise.toml or k8s/"
else
    fail "S15.3 (--profile full isolation): unexpected opt-in files created under --profile full"
fi

AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" init "$REPO_MIN" --profile minimal --yes >/dev/null
s15_3_ok=1
declare -A EXPECTED_FILES=(
    [k8s-gitops]="k8s/base/deployment.yaml k8s/base/kustomization.yaml k8s/policy/k8s_security.rego docs/sops-secrets-guide.md"
    [cloud-aws]="infra/overlays/aws/backend.tf.example infra/overlays/aws/oidc-provider.tf.example"
    [cloud-gcp]="infra/overlays/gcp/backend.tf.example"
    [toolchain]="mise.toml"
)

for mod in k8s-gitops cloud-aws cloud-gcp toolchain; do
    # Dry-run: exit 0, zero writes
    if ! AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" add "$mod" "$REPO_MIN" --dry-run >/dev/null; then
        fail "S15.3 ($mod): --dry-run failed"
        s15_3_ok=0
    fi
    for f in ${EXPECTED_FILES[$mod]}; do
        if [ -e "$REPO_MIN/$f" ]; then
            fail "S15.3 ($mod): --dry-run wrote $f"
            s15_3_ok=0
        fi
    done

    # Live add
    if ! AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" add "$mod" "$REPO_MIN" >/dev/null; then
        fail "S15.3 ($mod): live add failed"
        s15_3_ok=0
    fi
    for f in ${EXPECTED_FILES[$mod]}; do
        if [ ! -f "$REPO_MIN/$f" ]; then
            fail "S15.3 ($mod): live add did not create $f"
            s15_3_ok=0
        fi
    done

    # Idempotent second add
    out2="$(AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" add "$mod" "$REPO_MIN")"
    if [[ "$out2" != *"Done: 0 created, 0 overwritten"* ]]; then
        fail "S15.3 ($mod): second add not idempotent: $out2"
        s15_3_ok=0
    fi
done

# Symlink destination boundary (exit 6) for all 4 modules
mkdir -p "$TMP_S15_3/outside"
ln -s "$TMP_S15_3/outside" "$REPO_SYM/k8s"
ln -s "$TMP_S15_3/outside" "$REPO_SYM/infra"
ln -s "$TMP_S15_3/outside/mise.toml" "$REPO_SYM/mise.toml"
for mod in k8s-gitops cloud-aws cloud-gcp toolchain; do
    set +e
    err_out="$(AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" add "$mod" "$REPO_SYM" 2>&1)"
    rc=$?
    set -e
    if [ "$rc" -ne 6 ] || [[ "$err_out" != *"BOUNDARY_VIOLATION"* ]]; then
        fail "S15.3 ($mod symlink): expected exit 6 BOUNDARY_VIOLATION, got rc=$rc out=$err_out"
        s15_3_ok=0
    fi
done
[ "$s15_3_ok" -eq 1 ] && pass "S15.3 (opt-in add): dry-run, live add, idempotency, and symlink exit 6 verified for all 4 modules"

printf '\nResults: %d passed, %d failed, %d skipped\n' "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
