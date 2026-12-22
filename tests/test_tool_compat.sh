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

# rejects <file> <label> <jq filter> <expected substring>...: a defect copy exits 1 with a FAIL line that names the defect.
# The cases are independent, so they run in the background; collect_rejects prints their results in order.
REJECT_COUNT=0
rejects() {
    REJECT_COUNT=$((REJECT_COUNT + 1))
    while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n || true; done
    run_reject "$TMP/reject-$REJECT_COUNT" "$@" &
}
run_reject() {
    local dir="$1" file="$2" label="$3" filter="$4" rc=0 line want
    shift 4
    mkdir -p "$dir/pol" && cp "$REPO_ROOT"/policies/*.json "$dir/pol/"
    if [ "$filter" = "MISSING" ]; then
        rm "$dir/pol/$file"
    elif [ "$filter" = "BADJSON" ]; then
        printf '{bad' > "$dir/pol/$file"
    else
        jq "$filter" "$REPO_ROOT/policies/$file" > "$dir/pol/$file"
    fi
    AI_WORKFLOW_POLICIES_DIR="$dir/pol" python3 -B "$REPO_ROOT/tests/validate_schemas.py" --policies >"$dir/out" 2>&1 || rc=$?
    line="$(grep -F "FAIL: $file: " "$dir/out" || true)"
    for want in "$@"; do
        [[ "$line" == *"$want"* ]] || rc="$rc, no '$want'"
    done
    if [ "$rc" = "1" ] && [ -n "$line" ]; then
        printf 'ok %s rejects %s\n' "$file" "$label" > "$dir/result"
    else
        printf 'no %s rejects %s (rc=%s, out=%s)\n' "$file" "$label" "$rc" "$(head -c 600 "$dir/out")" > "$dir/result"
    fi
}
collect_rejects() {
    local i result
    wait
    for i in $(seq 1 "$REJECT_COUNT"); do
        result="$(cat "$TMP/reject-$i/result" 2>&1 || true)"
        if [ "${result%% *}" = "ok" ]; then pass "${result#ok }"; else fail "$result"; fi
    done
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

# --- S27.2a: validation of policies/ownership.json ---
OW=ownership.json
link='(.surfaces[] | select(.path == "~/.gemini/GEMINI.md"))'
first_of() { printf '(first(.surfaces[] | select(.kind == "%s")))' "$1"; }
rejects $OW "a missing file" MISSING "missing"
rejects $OW "invalid JSON" BADJSON "invalid JSON"
rejects $OW "schema_version 2" '.schema_version = 2' "schema_version"
rejects $OW "an unknown root key" '.extra = 1' "unknown key" "extra"
rejects $OW "empty surfaces" '.surfaces = []' "surfaces"
rejects $OW "a surface that is not an object" '.surfaces += [1]' "object"
rejects $OW "a duplicate path" '.surfaces += [.surfaces[0]]' "duplicate path" "~/.local/bin/ai-workflow"
rejects $OW "an unknown owner" "$link.owner = \"bogus\"" "~/.gemini/GEMINI.md" "owner" "bogus"
rejects $OW "a symlink owned by a vendor" "$link.owner = \"claude\"" "~/.gemini/GEMINI.md" "owner"
rejects $OW "an unknown kind" "$link.kind = \"bogus\"" "~/.gemini/GEMINI.md" "kind" "bogus"
rejects $OW "an unknown key" "$link.extra = 1" "~/.gemini/GEMINI.md" "unknown key" "extra"
rejects $OW "a key of another kind" "$link.expect = {\"a\": 1}" "~/.gemini/GEMINI.md" "unknown key" "expect"
rejects $OW "an empty updated_by" "$link.updated_by = \"\"" "~/.gemini/GEMINI.md" "updated_by"
rejects $OW "a source that does not exist" "$link.source = \"rules/nope.md\"" "~/.gemini/GEMINI.md" "source" "rules/nope.md"
rejects $OW "a source outside the repository" "$link.source = \"../ai-workflow\"" "~/.gemini/GEMINI.md" "source"
rejects $OW "a glob source with a plain path" "$link.source = \"plugins/sdlc-studio/skills/*\"" "~/.gemini/GEMINI.md" "/*"
rejects $OW "a path without ~/" "$link.path = \"/etc/passwd\"" "/etc/passwd" "~/"
rejects $OW "a path with .." "$link.path = \"~/../x\"" "~/../x" "'..'"
for pair in symlink:source ledger:locally_patched json-state:expect shared:writers; do
    kind="${pair%%:*}" key="${pair#*:}"
    rejects $OW "a $kind entry without $key" "$(first_of "$kind") |= del(.$key)" "missing key '$key'"
done
rejects $OW "an empty locally_patched reason" "$(first_of ledger).locally_patched[\"jd-judge-a.md\"] = \" \"" "locally_patched" "jd-judge-a.md"
rejects $OW "an empty expect" "$(first_of json-state).expect = {}" "~/.gentle-ai/state.json" "expect"
rejects $OW "an unknown writer" "$(first_of shared).writers = [\"bogus\"]" "writers"
collect_rejects

# --- S27.2b: the map matches what sync-links creates, and records the known shared and vendor paths ---
mkdir -p "$TMP/sync"
HOME="$TMP/sync" "$REPO_ROOT/bin/ai-workflow" sync-links >"$TMP/out" 2>&1 || cat "$TMP/out" >&2
if python3 -I -B - "$REPO_ROOT" "$TMP/sync" >"$TMP/out" 2>&1 << 'PYEOF'
import json, os, sys
from pathlib import Path

root, home = Path(sys.argv[1]), Path(sys.argv[2])
surfaces = {s["path"]: s for s in json.loads((root / "policies/ownership.json").read_text(encoding="utf-8"))["surfaces"]}

created = {
    (str(p.relative_to(home)), os.path.realpath(p))
    for d, dirs, files in os.walk(home) for p in (Path(d) / n for n in dirs + files) if p.is_symlink()
}
mapped = set()
for s in (s for s in surfaces.values() if s["kind"] == "symlink"):
    if s["path"].endswith("/*"):
        children = [c for c in (root / s["source"][:-2]).iterdir() if c.is_dir()]
        mapped |= {(f"{s['path'][2:-2]}/{c.name}", str(c.resolve())) for c in children}
    else:
        mapped.add((s["path"][2:], str((root / s["source"]).resolve())))
assert created and created == mapped, sorted(created ^ mapped)

jd = ["jd-fix-agent.md", "jd-judge-a.md", "jd-judge-b.md"]
review = [f"review-{n}.md" for n in ("readability", "refuter", "reliability", "resilience", "risk")]
for path, names in (("~/.claude/agents", jd + review), ("~/.gemini/config/agents", jd)):
    ledger = surfaces[f"{path}/.gentle-ai-native-agent-ownership.json"]
    assert ledger["kind"] == "ledger" and ledger["owner"] == "gentle-ai", ledger
    assert ledger["locally_patched"] == dict.fromkeys(names, "Spec 024 migration"), ledger
state = surfaces["~/.gentle-ai/state.json"]
assert state["kind"] == "json-state" and state["expect"] == {"installed_agents": []}, state
kinds = {
    "shared": ["~/.claude/settings.json", "~/.claude.json", "~/.gemini/config/mcp_config.json",
               "~/.gemini/config/hooks.json", "~/.claude/CLAUDE.md"],
    "vendor": ["~/.engram", "~/.cache/codebase-memory-mcp", "~/.claude/plugins"],
}
for kind, paths in kinds.items():
    assert all(surfaces[p]["kind"] == kind for p in paths), kind
PYEOF
then
    pass "S27.2b: the ownership map equals the sync-links result and records ledgers, shared and vendor paths"
else
    fail "S27.2b: ownership map ($(cat "$TMP/out"))"
fi

printf '\n=== test_tool_compat.sh: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
