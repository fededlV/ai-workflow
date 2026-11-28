#!/usr/bin/env bash
# Spec 008 offline verification suite: S8.1 (Dockerfiles), S8.2 (Devcontainers), S8.3 (CI & release-please).
# 100% offline static parsing via python3, jq, and PyYAML (zero Docker/network calls).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP_BASE="$(mktemp -d)"
trap 'rm -rf "$TMP_BASE"' EXIT

validate_devcontainer() {
    local dc_file="$1"
    jq empty "$dc_file" >/dev/null 2>&1 || return 1
    python3 -B - "$dc_file" << 'PYEOF'
import json, re, sys
from pathlib import Path

data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
assert isinstance(data, dict), "must be JSON object"
user = str(data.get("remoteUser", "")).strip()
assert user and user not in ("root", "0"), f"remoteUser must be non-root (got {user!r})"
img = str(data.get("image", ""))
assert re.search(r"@sha256:[0-9a-f]{64}$", img), f"image must be digest-pinned: {img}"
assert "initializeCommand" not in data, "initializeCommand forbidden"
assert data.get("privileged") is not True, "top-level privileged forbidden"
assert not data.get("capAdd"), "capAdd forbidden"
assert not data.get("securityOpt"), "securityOpt forbidden"

raw = json.dumps(data)
for forbidden in ("$HOME", ".ssh", ".aws", ".config/gh", "/var/run/docker.sock", "docker-outside-of-docker", "${localEnv:HOME}"):
    assert forbidden not in raw, f"forbidden host exposure: {forbidden}"
assert not re.search(r"\$\{localEnv:[A-Z0-9_]*TOKEN\}", raw), "forbidden localEnv token"

for m in data.get("mounts", []):
    ms = str(m)
    assert "/home/" not in ms and "/root" not in ms and ".." not in ms, f"unsafe mount: {ms}"

wm = str(data.get("workspaceMount", ""))
if wm:
    assert ".." not in wm and "/root" not in wm and "/home/" not in wm, f"unsafe workspaceMount: {wm}"

run_args = [str(a).strip() for a in data.get("runArgs", [])]
for idx, s in enumerate(run_args):
    assert not re.match(r"^(-v|--volume|--mount|--privileged|--network=host|--net=host|--pid=host)\b", s), f"forbidden runArg: {s}"
    if s in ("--network", "--net", "--pid") and idx + 1 < len(run_args) and run_args[idx + 1] == "host":
        raise AssertionError(f"forbidden host namespace arg: {s} host")
PYEOF
}

# S8.2(a): Positive devcontainer sandbox checks (>= 2 strict JSON devcontainers)
dc_count=0
dc_ok=1
while IFS= read -r -d '' dc; do
    dc_count=$((dc_count + 1))
    if ! validate_devcontainer "$dc"; then
        fail "S8.2(a): devcontainer failed sandbox invariants: $dc"
        dc_ok=0
    fi
done < <(find "$REPO_ROOT/packs" -name "devcontainer.json" -type f -print0 | sort -z)

if [ "$dc_count" -ge 2 ] && [ "$dc_ok" -eq 1 ]; then
    pass "S8.2(a): all $dc_count strict JSON devcontainers pass sandbox isolation invariants"
else
    fail "S8.2(a): expected >= 2 valid devcontainers (found $dc_count)"
fi

# S8.2(b): Negative devcontainer fixtures (docker.sock, --privileged, localEnv:HOME) must fail
BAD_DC1="$TMP_BASE/bad_sock.json"
printf '{"image":"img@sha256:%064d","remoteUser":"vscode","mounts":["source=/var/run/docker.sock,target=/var/run/docker.sock,type=bind"]}\n' 0 > "$BAD_DC1"
BAD_DC2="$TMP_BASE/bad_priv.json"
printf '{"image":"img@sha256:%064d","remoteUser":"vscode","runArgs":["--privileged"]}\n' 0 > "$BAD_DC2"
BAD_DC3="$TMP_BASE/bad_env.json"
printf '{"image":"img@sha256:%064d","remoteUser":"vscode","containerEnv":{"H":"${localEnv:HOME}"}}\n' 0 > "$BAD_DC3"
BAD_DC4="$TMP_BASE/bad_top_priv.json"
printf '{"image":"img@sha256:%064d","remoteUser":"vscode","privileged":true}\n' 0 > "$BAD_DC4"

if ! validate_devcontainer "$BAD_DC1" 2>/dev/null \
    && ! validate_devcontainer "$BAD_DC2" 2>/dev/null \
    && ! validate_devcontainer "$BAD_DC3" 2>/dev/null \
    && ! validate_devcontainer "$BAD_DC4" 2>/dev/null; then
    pass "S8.2(b): negative devcontainer fixtures (docker.sock, --privileged, localEnv:HOME, top-level privileged) rejected"
else
    fail "S8.2(b): negative devcontainer fixtures should all fail"
fi

validate_dockerfile() {
    local df="$1"
    local di="$2"
    python3 -B - "$df" "$di" << 'PYEOF'
import re, sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(encoding="utf-8")
lines = text.splitlines()
froms = [ln.strip() for ln in lines if re.match(r"^\s*FROM\s+", ln, re.I)]
assert len(froms) >= 2, f"must be multi-stage (>=2 FROM), got {len(froms)}"
assert any(re.search(r"\bAS\s+\S+", f, re.I) for f in froms), "missing multi-stage AS"
for f in froms:
    assert re.search(r"@sha256:[0-9a-f]{64}\b", f), f"unpinned FROM: {f}"

# Collapse line continuations for logical instruction parsing
logical_lines = []
buf = ""
for ln in lines:
    stripped = ln.strip()
    if not stripped or stripped.startswith("#"):
        continue
    if stripped.endswith("\\"):
        buf += stripped[:-1] + " "
    else:
        logical_lines.append((buf + stripped).strip())
        buf = ""
if buf:
    logical_lines.append(buf.strip())

# Check final runtime stage has non-root USER
last_from_idx = max(i for i, ln in enumerate(logical_lines) if re.match(r"^FROM\s+", ln, re.I))
runtime_lines = logical_lines[last_from_idx:]
users = [ln for ln in runtime_lines if re.match(r"^USER\s+", ln, re.I)]
assert users, "missing USER in final runtime stage"
last_user = users[-1].split(None, 1)[1].strip()
assert last_user not in ("root", "0", "0:0"), f"final USER must be non-root: {last_user}"

hc_lines = [ln for ln in runtime_lines if re.match(r"^HEALTHCHECK\b", ln, re.I)]
assert hc_lines, "missing HEALTHCHECK in runtime stage"
assert re.search(r'\bCMD\s+\[', hc_lines[-1]), f"HEALTHCHECK must use exec-form CMD [...]: {hc_lines[-1]}"
assert not re.search(r'\b(curl|wget)\b', hc_lines[-1], re.I), "HEALTHCHECK must not rely on curl/wget"
assert "org.opencontainers.image." in text, "missing OCI labels"

for ln in logical_lines:
    if re.match(r"^(ENV|ARG)\s+", ln, re.I):
        assert not re.search(r"(?<![A-Za-z])(PASSWORD|SECRET|TOKEN|API_KEY|PRIVATE_KEY)\b", ln, re.I), f"secret in ENV/ARG: {ln}"

di_path = Path(sys.argv[2])
assert di_path.is_file(), f"missing matching dockerignore: {di_path}"
di_text = di_path.read_text(encoding="utf-8")
for req in (".git", ".env", "*.pem", "*.key"):
    assert req in di_text, f"dockerignore missing {req}"
PYEOF
}

# S8.1(a): Positive Dockerfile + .dockerignore checks (>= 4 Dockerfiles)
df_count=0
df_ok=1
while IFS= read -r -d '' df; do
    df_count=$((df_count + 1))
    di="${df%.Dockerfile}.dockerignore"
    if ! validate_dockerfile "$df" "$di"; then
        fail "S8.1(a): Dockerfile failed hardening checks: $df"
        df_ok=0
    fi
done < <(find "$REPO_ROOT/packs" -name "*.Dockerfile" -type f -print0 | sort -z)

if [ "$df_count" -ge 4 ] && [ "$df_ok" -eq 1 ]; then
    pass "S8.1(a): all $df_count multi-stage Dockerfiles + .dockerignore pass hardening invariants"
else
    fail "S8.1(a): expected >= 4 hardened Dockerfiles (found $df_count)"
fi

# S8.1(b): Negative Dockerfile fixtures (unpinned :latest, missing USER) must fail
BAD_DF1="$TMP_BASE/bad_latest.Dockerfile"
printf 'FROM python:latest AS builder\nFROM python:latest AS runtime\nUSER 10001\nLABEL org.opencontainers.image.title="x"\nHEALTHCHECK CMD ["true"]\n' > "$BAD_DF1"
BAD_DF2="$TMP_BASE/bad_root.Dockerfile"
printf 'FROM python:3.12@sha256:%064d AS builder\nFROM python:3.12@sha256:%064d AS runtime\nLABEL org.opencontainers.image.title="x"\nHEALTHCHECK CMD ["true"]\n' 0 0 > "$BAD_DF2"
BAD_DF3="$TMP_BASE/bad_secret.Dockerfile"
printf 'FROM python:3.12@sha256:%064d AS builder\nARG NPM_TOKEN=abc\nFROM python:3.12@sha256:%064d AS runtime\nUSER 10001\nLABEL org.opencontainers.image.title="x"\nHEALTHCHECK CMD ["true"]\n' 0 0 > "$BAD_DF3"
BAD_DI="$TMP_BASE/good.dockerignore"
printf '.git\n.env\n*.pem\n*.key\n' > "$BAD_DI"

if ! validate_dockerfile "$BAD_DF1" "$BAD_DI" 2>/dev/null \
    && ! validate_dockerfile "$BAD_DF2" "$BAD_DI" 2>/dev/null \
    && ! validate_dockerfile "$BAD_DF3" "$BAD_DI" 2>/dev/null; then
    pass "S8.1(b): negative Dockerfile fixtures (unpinned :latest, missing non-root USER, ARG NPM_TOKEN) rejected"
else
    fail "S8.1(b): negative Dockerfile fixtures should all fail"
fi

validate_gha_ci() {
    local wf="$1"
    python3 -B - "$wf" << 'PYEOF'
import re, sys
from pathlib import Path
import yaml

class UniqueKeyLoader(yaml.SafeLoader):
    pass

def _construct_mapping(loader, node, deep=False):
    seen = set()
    for key_node, _ in node.value:
        key = loader.construct_object(key_node, deep=deep)
        if key in seen:
            raise ValueError(f"Duplicate YAML key: {key!r}")
        seen.add(key)
    return loader.construct_mapping(node, deep=deep)

UniqueKeyLoader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _construct_mapping)

data = yaml.load(Path(sys.argv[1]).read_text(encoding="utf-8"), Loader=UniqueKeyLoader)
assert isinstance(data, dict), "GHA must be YAML mapping"
on_block = data.get("on") if "on" in data else data.get(True)
assert isinstance(on_block, dict), "missing on: trigger mapping"
assert "pull_request_target" not in on_block, "pull_request_target forbidden"
assert data.get("permissions") == {"contents": "read"}, "top-level permissions must be contents: read"

jobs = data.get("jobs") or {}
ordered = ["lint", "test", "scan", "build", "sbom", "sign", "deploy-preview", "e2e", "promote"]
for idx, jname in enumerate(ordered):
    assert jname in jobs, f"missing job: {jname}"
    if idx > 0:
        needs = jobs[jname].get("needs")
        if isinstance(needs, str):
            needs = [needs]
        assert needs == [ordered[idx - 1]], f"job {jname} needs {needs} != [{ordered[idx - 1]}]"

assert jobs["sbom"].get("permissions", {}).get("attestations") == "write"
assert jobs["sbom"].get("permissions", {}).get("packages") == "write"
assert jobs["sign"].get("permissions", {}).get("id-token") == "write"
assert jobs["promote"].get("environment") == "production"

sbom_runs = [str(s.get("run", "")) for s in jobs["sbom"].get("steps") or []]
sign_runs = [str(s.get("run", "")) for s in jobs["sign"].get("steps") or []]
assert any("make sbom" in r for r in sbom_runs) and not any("echo " in r for r in sbom_runs), "sbom must run make sbom"
assert any("make sign" in r for r in sign_runs) and not any("echo " in r for r in sign_runs), "sign must run make sign"

for jname, jdef in jobs.items():
    for step in jdef.get("steps") or []:
        uses = step.get("uses")
        if uses:
            assert re.search(r"@[0-9a-f]{40}$", str(uses)), f"action not 40-hex SHA pinned in {jname}: {uses}"
PYEOF
}

GHA_CI="$REPO_ROOT/packs/core/files/.github/workflows/ci.yml"
if validate_gha_ci "$GHA_CI"; then
    pass "S8.3(a): GitHub Actions 9-stage DAG, SHA-pinned actions, least-privilege perms, and prod gate valid"
else
    fail "S8.3(a): GitHub Actions CI validation failed"
fi

BAD_GHA1="$TMP_BASE/bad_gha_tag.yml"
sed 's/@11bd71901bbe5b1630ceea73d27597364c9b6831/@v4/g' "$GHA_CI" > "$BAD_GHA1"
BAD_GHA2="$TMP_BASE/bad_gha_prt.yml"
sed 's/pull_request:/pull_request_target:/g' "$GHA_CI" > "$BAD_GHA2"
if ! validate_gha_ci "$BAD_GHA1" 2>/dev/null && ! validate_gha_ci "$BAD_GHA2" 2>/dev/null; then
    pass "S8.3(b): negative GitHub Actions fixtures (@v4 tag, pull_request_target) rejected"
else
    fail "S8.3(b): negative GitHub Actions fixtures should fail"
fi

GL_CI="$REPO_ROOT/packs/core/files/.gitlab-ci.yml"
if python3 -B - "$GL_CI" << 'PYEOF'
import sys
from pathlib import Path
import yaml

data = yaml.safe_load(Path(sys.argv[1]).read_text(encoding="utf-8"))
expected = ["lint", "test", "scan", "build", "sbom", "sign", "deploy-preview", "e2e", "promote"]
assert data.get("stages") == expected, f"stages mismatch: {data.get('stages')}"
for st in expected:
    assert st in data and data[st].get("stage") == st, f"missing/mismatched job {st}"
prom = data["promote"]
assert "when" not in prom, "promote must place when: manual inside rules[], not alongside rules[]"
rules = prom.get("rules") or []
assert rules and rules[0].get("when") == "manual", "promote rules[0] must be when: manual"
assert rules[0].get("allow_failure") is False, "promote rules[0] must set allow_failure: false"
assert prom.get("environment", {}).get("name") == "production"
PYEOF
then
    pass "S8.3(c): GitLab CI 9 ordered stages and manual allow_failure:false production gate valid"
else
    fail "S8.3(c): GitLab CI validation failed"
fi

# S8.3(d): release-please JSON configs + ci_provider filtering check
RP_CFG="$REPO_ROOT/packs/core/files/release-please-config.json"
RP_MAN="$REPO_ROOT/packs/core/files/.release-please-manifest.json"
if jq -e '.packages["."]["changelog-path"] == "CHANGELOG.md"' "$RP_CFG" >/dev/null 2>&1 \
    && jq -e '."." | test("^[0-9]+\\.[0-9]+\\.[0-9]+$")' "$RP_MAN" >/dev/null 2>&1; then
    pass "S8.3(d): release-please-config.json and .release-please-manifest.json valid"
else
    fail "S8.3(d): release-please JSON validation failed"
fi

# Verify ci_provider filtering in detect_packs.py
gha_only="$(python3 -B "$REPO_ROOT/bin/lib/detect_packs.py" "$TMP_BASE" --packs core --ci-provider github-actions --list-files)"
gl_only="$(python3 -B "$REPO_ROOT/bin/lib/detect_packs.py" "$TMP_BASE" --packs core --ci-provider gitlab-ci --list-files)"
if printf '%s' "$gha_only" | grep -Fq ".github/workflows/ci.yml" \
    && ! printf '%s' "$gha_only" | grep -Fq ".gitlab-ci.yml" \
    && printf '%s' "$gl_only" | grep -Fq ".gitlab-ci.yml" \
    && ! printf '%s' "$gl_only" | grep -Fq ".github/workflows/ci.yml"; then
    pass "S8.3(e): ci_provider filtering cleanly isolates GitHub Actions vs GitLab CI templates"
else
    fail "S8.3(e): ci_provider filtering failed"
fi

# S6.10: Duplicate-key rejection (on real GHA copy + GitLab UniqueKeyLoader), GitLab id_tokens + make sbom/sign, and core pack commands
BAD_DUP_YML="$TMP_BASE/dup_keys.yml"
cp "$GHA_CI" "$BAD_DUP_YML"
printf '\npermissions:\n  contents: read\n' >> "$BAD_DUP_YML"
set +e
dup_err="$(validate_gha_ci "$BAD_DUP_YML" 2>&1)"
dup_rc=$?
set -e
if [ "$dup_rc" -ne 0 ] && printf '%s' "$dup_err" | grep -Fq "Duplicate YAML key" \
    && jq -e '.commands.sbom and .commands.sign' "$REPO_ROOT/packs/core/pack.json" >/dev/null 2>&1 \
    && python3 -B - "$GL_CI" << 'PYEOF'
import sys, yaml
from pathlib import Path

class UniqueKeyLoader(yaml.SafeLoader):
    pass

def _cm(loader, node, deep=False):
    seen = set()
    for k, _ in node.value:
        key = loader.construct_object(k, deep=deep)
        if key in seen:
            raise ValueError(f"Duplicate YAML key: {key!r}")
        seen.add(key)
    return loader.construct_mapping(node, deep=deep)

UniqueKeyLoader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _cm)
d = yaml.load(Path(sys.argv[1]).read_text(encoding="utf-8"), Loader=UniqueKeyLoader)
assert "make sbom" in " ".join(d["sbom"]["script"])
assert "make sign" in " ".join(d["sign"]["script"])
assert "SIGSTORE_ID_TOKEN" in (d["sign"].get("id_tokens") or {})
PYEOF
then
    pass "S6.10: duplicate-key YAML rejected (GHA + GitLab), GitLab id_tokens + make sbom/sign wired, core pack commands registered"
else
    fail "S6.10: Stage 2/3 CI wiring or duplicate-key check failed (dup_rc=$dup_rc)"
fi

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
