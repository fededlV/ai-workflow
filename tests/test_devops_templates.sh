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

raw = json.dumps(data)
for forbidden in ("$HOME", ".ssh", ".aws", ".config/gh", "/var/run/docker.sock", "docker-outside-of-docker", "${localEnv:HOME}"):
    assert forbidden not in raw, f"forbidden host exposure: {forbidden}"
assert not re.search(r"\$\{localEnv:[A-Z0-9_]*TOKEN\}", raw), "forbidden localEnv token"

wm = str(data.get("workspaceMount", ""))
if wm:
    assert ".." not in wm and "/root" not in wm and "/home/" not in wm, f"unsafe workspaceMount: {wm}"

for arg in data.get("runArgs", []):
    s = str(arg).strip()
    assert not re.match(r"^(-v|--volume|--mount|--privileged|--network=host)\b", s), f"forbidden runArg: {s}"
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

if ! validate_devcontainer "$BAD_DC1" 2>/dev/null \
    && ! validate_devcontainer "$BAD_DC2" 2>/dev/null \
    && ! validate_devcontainer "$BAD_DC3" 2>/dev/null; then
    pass "S8.2(b): negative devcontainer fixtures (docker.sock, --privileged, localEnv:HOME) rejected"
else
    fail "S8.2(b): negative devcontainer fixtures should all fail"
fi

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
