#!/usr/bin/env bash
# Spec 027 verification suite: tool contracts, ownership map, `ai-workflow compat` and the upgrade playbook (mock CLIs only).
set -euo pipefail
export AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off PYTHONDONTWRITEBYTECODE=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
PASS_COUNT=0
FAIL_COUNT=0
pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT

# rejects <file> <label> <jq filter> <expected substring>...: a defect copy exits 1 with a FAIL line that names the defect
rejects() {
    local file="$1" label="$2" filter="$3" rc=0 line want
    shift 3
    rm -rf "$TMP/pol" && mkdir -p "$TMP/pol" && cp "$REPO_ROOT"/policies/*.json "$TMP/pol/"
    if [ "$filter" = "MISSING" ]; then
        rm "$TMP/pol/$file"
    elif [ "$filter" = "BADJSON" ]; then
        printf '{bad' > "$TMP/pol/$file"
    else
        jq "$filter" "$REPO_ROOT/policies/$file" > "$TMP/pol/$file"
    fi
    AI_WORKFLOW_POLICIES_DIR="$TMP/pol" python3 -B "$REPO_ROOT/tests/validate_schemas.py" --policies >"$TMP/out" 2>&1 || rc=$?
    line="$(grep -F "FAIL: $file: " "$TMP/out" || true)"
    for want in "$@"; do
        [[ "$line" == *"$want"* ]] || rc="$rc, no '$want'"
    done
    if [ "$rc" = "1" ] && [ -n "$line" ]; then
        pass "$file rejects $label"
    else
        fail "$file rejects $label (rc=$rc, out='$(head -c 600 "$TMP/out")')"
    fi
}

# --- S27.1a: validation of policies/tool-contracts.json ---
if python3 -B "$REPO_ROOT/tests/validate_schemas.py" --policies >"$TMP/out" 2>&1; then
    pass "S27.1a: the real policies validate"
else
    fail "S27.1a: the real policies do not validate ($(cat "$TMP/out"))"
fi
TC=tool-contracts.json
rejects $TC "a missing file" MISSING "missing"
rejects $TC "invalid JSON" BADJSON "invalid JSON"
rejects $TC "a non-object root" '[]' "object"
rejects $TC "schema_version 2" '.schema_version = 2' "schema_version"
rejects $TC "schema_version true" '.schema_version = true' "schema_version"
rejects $TC "a missing tool" 'del(.tools.agy)' "missing tool" "agy"
rejects $TC "an unknown tool" '.tools.bogus = .tools.agy' "unknown tool" "bogus"
rejects $TC "min above tested" '.tools.claude.min = "999.0.0"' "claude" "min" "greater than tested"
rejects $TC "a malformed min" '.tools.claude.min = "2.1"' "claude" "min" "X.Y.Z"
rejects $TC "a malformed tested" '.tools.claude.tested = 2' "claude" "tested" "X.Y.Z"
rejects $TC "empty probes" '.tools.engram.probes = []' "engram" "probes"
rejects $TC "a duplicate probe id" '.tools.engram.probes += [.tools.engram.probes[0]]' "engram" "duplicate" "help"
rejects $TC "a used_by path that does not exist" '.tools.agy.used_by = ["bin/nope"]' "agy" "used_by" "bin/nope"
rejects $TC "a used_by path outside the repository" '.tools.agy.used_by = ["../"]' "agy" "used_by"
rejects $TC "an empty used_by" '.tools.agy.used_by = []' "agy" "used_by"
rejects $TC "an unknown root key" '.extra = 1' "unknown key" "extra"
rejects $TC "an unknown tool key" '.tools.agy.extra = 1' "agy" "unknown key" "extra"
rejects $TC "an unknown probe key" '.tools.agy.probes[0].extra = 1' "agy" "unknown key" "extra"
rejects $TC "a probe with contains and json" '.tools.agy.probes[0].json = {"a": 1}' "agy" "exactly one of"
rejects $TC "a probe without contains or json" 'del(.tools.agy.probes[0].contains)' "agy" "exactly one of"
rejects $TC "an empty contains" '.tools.agy.probes[0].contains = []' "agy" "contains"
rejects $TC "an empty json" '.tools."gentle-ai".probes |= map(if .json then .json = {} else . end)' "gentle-ai" "json"
rejects $TC "args that are not read-only" '.tools.engram.probes[0].args = ["save", "t", "b"]' "engram" "args" "read-only"
rejects $TC "--help that is not the last argument" '.tools.engram.probes[0].args = ["--help", "save"]' "engram" "read-only"

# --- S27.1b: recorded contracts ---
if python3 -I -B - "$REPO_ROOT" >"$TMP/out" 2>&1 << 'PYEOF'
import json, sys
from pathlib import Path

root = Path(sys.argv[1])
sys.path.insert(0, str(root / "bin/lib"))
import codebase_memory_migrate as cbm

tools = json.loads((root / "policies/tool-contracts.json").read_text(encoding="utf-8"))["tools"]
mins = {name: t["min"] for name, t in tools.items()}
assert mins == {
    "claude": "2.1.353", "agy": "1.6.1", "engram": "3.7.2", "gentle-ai": "4.5.0", "codebase-memory-mcp": "0.12.1",
}, mins
assert mins["codebase-memory-mcp"] == ".".join(map(str, cbm.MIN_CBM_VERSION))
required = {
    ("claude", "--help"): ["--output-format", "--model", "--effort", "--permission-mode", "--resume",
                           "--append-system-prompt[-file]", "--tools", "--strict-mcp-config", "--json-schema"],
    ("agy", "--help"): ["--output-format", "--model", "--effort", "--mode", "--settings", "--json-schema", "--conversation"],
    ("engram", "--help"): ["save <title> <msg>", "search <query>", "mcp [--tools=PROFILE]"],
    ("gentle-ai", "review status --help"): ["--contract", "--agent", "--next-transition"],
    ("gentle-ai", "review stop-hook --help"): ["--agent"],
    ("codebase-memory-mcp", "config --help"): ["ignore_worktrees"],
    ("codebase-memory-mcp", "cli detect_changes --help"): ["--project", "--since", "--depth", "--format"],
}
probes = {(name, " ".join(p["args"])): p for name, t in tools.items() for p in t["probes"]}
for key, wanted in required.items():
    missing = set(wanted) - set(probes[key]["contains"])
    assert not missing, (key, missing)
caps = probes[("gentle-ai", "review capabilities")]["json"]
assert caps["contract"] == "gentle-ai.review-integration/v1" and caps["protocol.major"] == 1, caps
PYEOF
then
    pass "S27.1b: recorded minimum versions and probes"
else
    fail "S27.1b: recorded contracts ($(cat "$TMP/out"))"
fi

printf '\n=== test_tool_compat.sh: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
