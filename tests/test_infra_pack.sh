#!/usr/bin/env bash
# Spec 010 verification suite: infra pack, plan-only boundary, Policy-as-Code, checklist, and dual-CI drift templates.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACK_DIR="$REPO_ROOT/packs/infra"
GUARD="$REPO_ROOT/hooks/pre-tool-guard.py"

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }
skip() { printf 'SKIP: %s\n' "$1"; }

# S10.1: Spot-check hardened plan-only hook behavior
s10_1_ok=1
for cmd in 'tofu plan -destroy' 'tofu plan -out=apply.tfplan' "echo 'never run tofu apply'" 'docker run --rm ghcr.io/opentofu/opentofu:latest plan'; do
    dec="$(printf '%s' "$(jq -nc --arg c "$cmd" '{tool_name:"Bash", tool_input:{command:$c}}')" | AI_WORKFLOW_ENFORCE=block python3 -B "$GUARD" --agent claude | jq -r '.hookSpecificOutput.permissionDecision')"
    [ "$dec" = "allow" ] || { fail "S10.1 expected allow for [$cmd], got $dec"; s10_1_ok=0; }
done
for cmd in 'tofu state rm aws_s3_bucket.x' 'terragrunt run --all destroy' 'cdktf deploy' 'podman run hashicorp/terraform:1.9 destroy' "echo 'tofu apply' | sh"; do
    out="$(printf '%s' "$(jq -nc --arg c "$cmd" '{tool_name:"Bash", tool_input:{command:$c}}')" | AI_WORKFLOW_ENFORCE=block python3 -B "$GUARD" --agent claude)"
    dec="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision')"
    rsn="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""')"
    if [ "$dec" != "deny" ] || [[ "$rsn" != *"IAC_APPLY_FORBIDDEN"* ]]; then
        fail "S10.1 expected deny(IAC_APPLY_FORBIDDEN) for [$cmd], got dec=$dec reason=$rsn"
        s10_1_ok=0
    fi
done
[ "$s10_1_ok" -eq 1 ] && pass "S10.1: plan-only IaC boundary allows read-only plans and denies mutations/wrappers/pipes"

# S10.2: Pack manifest & schema validation
if jq -e '.name == "infra" and .kind == "domain" and (.requires | index("core") != null)' "$PACK_DIR/pack.json" >/dev/null \
    && python3 "$REPO_ROOT/tests/validate_schemas.py" --packs >/dev/null; then
    pass "S10.2: packs/infra/pack.json valid and passes validate_schemas.py --packs"
else
    fail "S10.2: packs/infra/pack.json schema validation failed"
fi

# S10.3: OpenTofu skeleton, Checkov/Compose/CI YAML (UniqueKeyLoader), OPA Rego, Checklist, and AGENTS.md helm/**
python3 - "$PACK_DIR" "$REPO_ROOT" << 'PYEOF'
import re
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

pack = Path(sys.argv[1])
repo = Path(sys.argv[2])
files = pack / "files"

yaml_files = (
    "infra/docker-compose.local.yml",
    "infra/.checkov.yaml",
    ".github/workflows/drift-check.yml",
    ".github/workflows/infracost.yml",
    "ci/gitlab-infra-drift.yml",
)
for yrel in yaml_files:
    ypath = files / yrel
    assert ypath.is_file(), f"Missing YAML: {yrel}"
    data = yaml.load(ypath.read_text(encoding="utf-8"), Loader=UniqueKeyLoader)
    assert isinstance(data, dict) and data, f"Empty YAML: {yrel}"

# Drift CI assertions: OIDC, schedule, setup-opentofu, remote init, -detailed-exitcode, zero apply/destroy, zero static keys
static_key_rx = re.compile(r"\b(?:AWS_ACCESS_KEY_ID|AWS_SECRET_ACCESS_KEY|ARM_CLIENT_SECRET|GOOGLE_CREDENTIALS)\b")
mutating_rx = re.compile(r"\b(?:tofu|terraform|terragrunt)\b[^\n]*\b(?:apply|destroy)\b")

gha_drift = (files / ".github/workflows/drift-check.yml").read_text(encoding="utf-8")
assert "schedule:" in gha_drift, "drift-check.yml missing schedule:"
assert "id-token: write" in gha_drift, "drift-check.yml missing OIDC id-token: write"
assert "opentofu/setup-opentofu@" in gha_drift, "drift-check.yml missing SHA-pinned setup-opentofu"
assert "tofu init -input=false" in gha_drift and "-backend=false" not in gha_drift, "drift-check.yml must init real backend"
assert "plan -detailed-exitcode" in gha_drift, "drift-check.yml missing plan -detailed-exitcode"
assert "exit 1" in gha_drift, "drift-check.yml must fail (exit 1) if tofu is missing"
assert not mutating_rx.search(gha_drift), "drift-check.yml must not run apply/destroy"
assert not static_key_rx.search(gha_drift), "drift-check.yml must not reference static cloud keys"

gl_drift = (files / "ci/gitlab-infra-drift.yml").read_text(encoding="utf-8")
assert "id_tokens:" in gl_drift, "gitlab-infra-drift.yml missing id_tokens:"
assert 'entrypoint: [""]' in gl_drift, "gitlab-infra-drift.yml missing image entrypoint: [\"\"]"
assert "tofu init -input=false" in gl_drift and "-backend=false" not in gl_drift, "gitlab-infra-drift.yml must init real backend"
assert "plan -detailed-exitcode" in gl_drift, "gitlab-infra-drift.yml missing plan -detailed-exitcode"
assert not mutating_rx.search(gl_drift), "gitlab-infra-drift.yml must not run apply/destroy"
assert not static_key_rx.search(gl_drift), "gitlab-infra-drift.yml must not reference static cloud keys"

checklist = (files / "docs/cloud-readiness-checklist.md").read_text(encoding="utf-8")
for heading in ("OIDC", "IAM", "Secrets", "Networking", "RPO", "RTO", "FinOps"):
    assert heading in checklist, f"cloud-readiness-checklist.md missing required topic: {heading}"

agents_tpl = (repo / "templates/AGENTS.md").read_text(encoding="utf-8")
assert "helm/**" in agents_tpl, "templates/AGENTS.md missing helm/** glob"

main_tf = (files / "infra/main.tf").read_text(encoding="utf-8")
assert "required_version" in main_tf, "main.tf missing required_version"
vars_tf = (files / "infra/variables.tf").read_text(encoding="utf-8")
assert 'variable "state_passphrase"' in vars_tf, "variables.tf missing state_passphrase for backend.tf.example"
backend_tf = (files / "infra/backend.tf.example").read_text(encoding="utf-8")
assert "encryption" in backend_tf and "enforced = true" in backend_tf, "backend.tf.example missing state encryption"
rego = (files / "infra/policy/iac_security.rego").read_text(encoding="utf-8")
for needle in ("import rego.v1", "deny contains msg if", "public-read", "json.unmarshal", "encrypted != true"):
    assert needle in rego, f"iac_security.rego missing OPA v1 rule token: {needle}"
PYEOF
pass "S10.3: OpenTofu skeleton, dual-CI OIDC drift/Infracost YAML, OPA Rego, checklist, and helm/** verified offline"

# Optional external CLIs: deterministic SKIP when absent
for tool in tofu checkov conftest infracost; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        skip "$tool not installed (offline static checks passed)"
    fi
done

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
