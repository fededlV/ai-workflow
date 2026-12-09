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

printf '\nResults: %d passed, %d failed, %d skipped\n' "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
