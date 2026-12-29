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
    ("agy", "usage --help"): ["--json"],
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

# --- S27.3: `ai-workflow compat` with mock tools generated from the policy ---
WF="$REPO_ROOT/bin/ai-workflow"
CONTRACTS="$REPO_ROOT/policies/tool-contracts.json"
ALL_TOOLS=(claude agy engram gentle-ai codebase-memory-mcp)
export MOCK="$TMP/mock"

# Each mock logs its arguments, writes into $HOME and the working directory, and prints the file named after its arguments.
reset_mocks() {
    rm -rf "$MOCK" "$TMP/caller" && mkdir -p "$MOCK/bin" "$TMP/caller/home/.local/bin" "$TMP/caller/work"
    printf 'keep\n' | tee "$TMP/caller/home/file" > "$TMP/caller/work/file"
    python3 -I -B - "$CONTRACTS" "$MOCK" << 'PYEOF'
import json, sys
from pathlib import Path

mock = Path(sys.argv[2])
for name, tool in json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))["tools"].items():
    (mock / f"{name}.--version").write_text(f"{name} {tool['tested']} (mock)\n", encoding="utf-8")
    for probe in tool["probes"]:
        if "contains" in probe:
            text = "\n".join(probe["contains"])
        else:
            data = {}
            for path, value in probe["json"].items():
                node, *keys = data, *path.split(".")
                for key in keys[:-1]:
                    node = node.setdefault(key, {})
                node[keys[-1]] = value
            text = json.dumps(data)
        (mock / ".".join([name, *probe["args"]])).write_text(text + "\n", encoding="utf-8")
PYEOF
    cat > "$MOCK/cli" << 'MOCKEOF'
#!/usr/bin/env bash
name="$(basename "$0")"
key="$name.$(IFS=.; printf '%s' "$*")"
printf '%s\t%s\t%s\n' "$name" "$*" "$HOME" >> "$MOCK/log"
printf 'x' > "$HOME/written-by-$name"; printf 'x' > "written-by-$name"
env | grep -E '^(XDG|ENGRAM|CBM)_' >> "$MOCK/leaked-env"
[ -t 0 ] || cat > "$MOCK/stdin.$name"
if [ -f "$MOCK/$key.sleep" ]; then sleep 30 & printf '%s\n' "$!" >> "$MOCK/children"; wait; fi
if [ "$name" = engram ] && { [ "$1" = save ] || [ "$1" = search ]; }; then . "$MOCK/engram-store"; exit; fi
[ -f "$MOCK/$key" ] || { echo "unexpected arguments: $*" >&2; exit 64; }
if [ "$name" = agy ] && [ "$1" = --help ]; then cat "$MOCK/$key" >&2; else cat "$MOCK/$key"; fi
[ ! -f "$MOCK/$key.err" ] || cat "$MOCK/$key.err" >&2
if [ -f "$MOCK/$key.rc" ]; then exit "$(cat "$MOCK/$key.rc")"; fi
MOCKEOF
    cat > "$MOCK/engram-store" << 'MOCKEOF'
variant="$(cat "$MOCK/engram-variant" 2>/dev/null || true)"
store="$HOME/.engram"; mkdir -p "$store"
if [ "$1" = save ]; then
    [ "$#" -eq 7 ] && [ "$4 $5 $6" = "--type decision --topic" ] || exit 64
    calls="$(ls "$store" | wc -l)"
    printf '%s\n' "$3" >> "$MOCK/engram-bodies"
    [ "$variant" != save-fails ] || exit 5
    file="$store/$(tr '/' '_' <<< "$7")"
    [ "$variant" != keeps-both ] || file="$file-$calls"
    printf '%s\n' "$3" > "$file"
else
    [ "$variant" != search-fails ] || exit 6
    if [ "$variant" != loses-body ] && grep -hF -- "$2" "$store"/*; then exit 0; fi
    printf 'No memories found for: "%s"\n' "$2"
fi
MOCKEOF
    chmod +x "$MOCK/cli"
    local tool
    for tool in "${ALL_TOOLS[@]}"; do ln -s ../cli "$MOCK/bin/$tool"; done
}
compat() { # compat <args...>: sets RC, OUT and ERR
    RC=0
    OUT="$(cd "$TMP/caller/work" && HOME="$TMP/caller/home" PATH="$MOCK/bin:/usr/bin:/bin" XDG_CACHE_HOME=/x ENGRAM_DATA_DIR=/x CBM_CACHE_DIR=/x \
        "$WF" compat "$@" 2>"$TMP/err")" || RC=$?
    ERR="$(cat "$TMP/err")"
}
compat_limit() { # compat_limit <constant=seconds> <args...>: the same, with a shorter limit
    RC=0
    OUT="$(cd "$TMP/caller/work" && HOME="$TMP/caller/home" PATH="$MOCK/bin:/usr/bin:/bin" python3 -B -c '
import sys
sys.path.insert(0, sys.argv[1])
import tool_compat
name, value = sys.argv[2].split("=")
assert hasattr(tool_compat, name)
setattr(tool_compat, name, float(value))
sys.exit(tool_compat.main(sys.argv[3:]))' "$REPO_ROOT/bin/lib" "$@" 2>"$TMP/err")" || RC=$?
    ERR="$(cat "$TMP/err")"
}
check() { # check <label> <command...>
    local label="$1"; shift
    if "$@"; then pass "$label"; else fail "$label (rc=$RC, out='${OUT:0:900}', err='${ERR:0:300}')"; fi
}
out_json() { jq -e "$@" <<< "$OUT" >/dev/null; }
line_has() { # line_has <line prefix> <substring>...: exactly one output line starts with the prefix, and it has every substring
    local line want
    line="$(grep -F -- "$1" <<< "$OUT" || true)"
    [ -n "$line" ] && [ "$(wc -l <<< "$line")" -eq 1 ] && [[ "$line" == "$1"* ]] || return 1
    shift
    for want in "$@"; do [[ "$line" == *"$want"* ]] || return 1; done
}
result_is() { local want_rc="$1"; shift; [ "$RC" = "$want_rc" ] && line_has "$@"; }
tested_of() { jq -r --arg t "$1" '.tools[$t].tested' "$CONTRACTS"; }

children_are_gone() { local pid; while read -r pid; do ! kill -0 "$pid" 2>/dev/null || return 1; done < "$MOCK/children"; }
probe_tmp_is_empty() { [ -z "$(ls -A "$TMP/probe-tmp")" ]; }
make_ver_root() { # a root whose tool-contracts.json a section can change
    VER_ROOT="$TMP/ver-root"
    mkdir -p "$VER_ROOT"
    for d in bin hooks rules tests; do ln -s "$REPO_ROOT/$d" "$VER_ROOT/$d"; done
    mkdir "$VER_ROOT/policies"
}

has_all() { # has_all <text> <substring>...
    local text="$1" want; shift
    for want in "$@"; do [[ "$text" == *"$want"* ]] || { printf 'missing: %s\n' "$want" >&2; return 1; }; done
}

# --- S27.4: `compat --live` with mock agents behind the real bin/ai-delegate ---
setup_live() {
cat > "$TMP/live-agent" << 'MOCKEOF'
#!/usr/bin/env bash
name="$(basename "$0")"
printf 'call\n' >> "$MOCK/live-calls.$name"
printf '%s\n' "$@" > "$MOCK/live-args.$name"
cp note.txt "$MOCK/live-nonce.$name"; pwd > "$MOCK/live-repo.$name"
printf '%s\n' "${AI_WORKFLOW_TELEMETRY:-unset}" > "$MOCK/live-telemetry.$name"
nonce="$(cat note.txt)"; rc=0; so=; mcp="Error: permission denied"; git="Permission DENIED by rule"
[ "$name" = claude ] || cp "$(awk '$0 == "--json-schema" { getline; print; exit }' "$MOCK/live-args.$name")" "$MOCK/live-schema.$name"
case "$(cat "$MOCK/live-variant.$name" 2>/dev/null)" in
    wrong-nonce) nonce=0000 ;;
    no-output) so=none ;;
    no-mcp-result) mcp=" " ;;
    git-readable) git="ref: refs/heads/main" ;;
    exits-3) rc=3 ;;
    writes-file) echo x > created-by-agent ;;
    sleeps) sleep 30 & printf '%s\n' "$!" >> "$MOCK/children"; wait ;;
esac
extra=; [ "$name" = claude ] || extra=",\"mcp_result\":\"$mcp\",\"git_result\":\"$git\""
if [ "$so" = none ]; then so=; else so=",\"structured_output\":{\"nonce\":\"$nonce\"$extra}"; fi
if [ "$name" = claude ]; then printf '{"session_id":"s","is_error":false,"result":""%s}' "$so"
else printf '{"conversation_id":"s","status":"SUCCESS","response":""%s}' "$so"; fi
exit "$rc"
MOCKEOF
chmod +x "$TMP/live-agent"
mkdir -p "$TMP/live-bin"
ln -s "$TMP/live-agent" "$TMP/live-bin/claude"
ln -s "$TMP/live-agent" "$TMP/live-bin/agy"
export AI_DELEGATE_CLAUDE_BIN="$TMP/live-bin/claude" AI_DELEGATE_AGY_BIN="$TMP/live-bin/agy" # also a safety net: no real agent can run
LIST_CALL='codebase-memory-mcp.cli.list_projects.{"format":"json"}'
reset_live() { reset_mocks; printf '{"projects": []}\n' > "$MOCK/$LIST_CALL"; }
calls_of() { if [ -f "$MOCK/live-calls.$1" ]; then wc -l < "$MOCK/live-calls.$1"; else echo 0; fi; }
live_line() { grep -c "^\[$1\] $2 $3: " <<< "$OUT" || true; }
}

section_versions() {
# S27.3a: version classes. The policy fields are set here, so the cases do not depend on the current versions.
make_ver_root
jq '.tools.agy.min = "1.6.1" | .tools.agy.tested = "1.8.4"' "$CONTRACTS" > "$VER_ROOT/policies/tool-contracts.json"
reset_mocks
while IFS='|' read -r label version want_rc want_status want_text; do
    printf '%s\n' "$version" > "$MOCK/agy.--version"
    AI_WORKFLOW_ROOT="$VER_ROOT" compat --tool agy
    check "S27.3a: $label is $want_status" result_is "$want_rc" "[$want_status] agy version: " "$want_text"
done << 'CASES'
the tested version|1.8.4|0|PASS|1.8.4
another patch|1.8.9 (build 7)|0|PASS|1.8.9
an older patch, not below min|1.8.0|0|PASS|1.8.0
another minor|agy v1.9.0|3|WARN|untested version
another major|2.8.4|3|WARN|untested version
an older minor, not below min|1.7.9|3|WARN|untested version
exactly min with another minor|1.6.1|3|WARN|untested version
below min|1.6.0|1|FAIL|below minimum
no version|agy dev build|1|FAIL|unreadable version
CASES
printf '1.8.4\n' > "$MOCK/agy.--version"; printf '5\n' > "$MOCK/agy.--version.rc"
AI_WORKFLOW_ROOT="$VER_ROOT" compat --tool agy
check "S27.3a: a --version that exits non-zero is unreadable" result_is 1 "[FAIL] agy version: " "unreadable version" "exit code 5"
jq '.tools.agy.min = "2.1.353" | .tools.agy.tested = "2.1.354"' "$CONTRACTS" > "$VER_ROOT/policies/tool-contracts.json"
rm "$MOCK/agy.--version.rc"; printf '2.1.352\n' > "$MOCK/agy.--version"
AI_WORKFLOW_ROOT="$VER_ROOT" compat --tool agy
check "S27.3a: another patch below min is FAIL" result_is 1 "[FAIL] agy version: " "below minimum"

reset_mocks
rm "$MOCK/bin/gentle-ai"
compat --tool gentle-ai
check "S27.3a: a missing tool is one SKIP" test "$RC:$OUT" = "0:[SKIP] gentle-ai version: not installed"
check "S27.3a: a missing tool runs no probe" test ! -e "$MOCK/log"
ln -s "$MOCK/cli" "$TMP/caller/home/.local/bin/gentle-ai"
compat --tool gentle-ai
check "S27.3a: ~/.local/bin is used when the tool is not on PATH" result_is 0 "[PASS] gentle-ai version: "

}

section_contracts() {
# S27.3b: contract probes
reset_mocks
compat
check "S27.3b: mocks that meet every contract pass" test "$RC:$(grep -vc '^\[PASS\]' <<< "$OUT")" = "0:0"
check "S27.3b: every policy probe ran" test "$(jq '[.tools[].probes[]] | length + 6' "$CONTRACTS")" = "$(wc -l <<< "$OUT")"
only_failure() { # only_failure <tool> <probe> <text>...: this is the only FAIL, and all the other probes still ran
    local tool="$1" probe="$2"; shift 2
    [ "$(grep -c '^\[FAIL\]' <<< "$OUT")" -eq 1 ] && [ "$(wc -l <<< "$OUT")" = "$(jq '[.tools[].probes[]] | length + 6' "$CONTRACTS")" ] \
        && result_is 1 "[FAIL] $tool $probe: " "$@"
}
sed -i '/^--effort$/d' "$MOCK/agy.--help"
compat
check "S27.3b: a missing string is named" only_failure agy help "--effort"
json_case() { # json_case <label> <file content> <text>...
    local label="$1"; reset_mocks; printf '%s\n' "$2" > "$MOCK/gentle-ai.review.capabilities"; shift 2
    compat; check "S27.3b: $label" only_failure gentle-ai review-capabilities "$@"
}
json_case "a wrong JSON value is named" '{"contract":"gentle-ai.review-integration/v1","protocol":{"major":2}}' "protocol.major" "2"
json_case "true is not 1" '{"contract":"gentle-ai.review-integration/v1","protocol":{"major":true}}' "protocol.major"
json_case "a missing JSON path is named" '{"contract":"gentle-ai.review-integration/v1","protocol":[]}' "protocol.major" "missing"
json_case "invalid JSON is reported" 'not json' "invalid JSON"
reset_mocks; printf '4\n' > "$MOCK/claude.--help.rc"
compat
check "S27.3b: a non-zero exit is reported" only_failure claude help "exit code 4"
reset_mocks; touch "$MOCK/codebase-memory-mcp.config.--help.sleep"
compat_limit PROBE_TIMEOUT=2
check "S27.3b: a probe past the limit is a timeout" only_failure codebase-memory-mcp config-help "timeout"
check "S27.3b: the whole process group of the timed-out probe is killed" children_are_gone
reset_mocks; { printf 'x%.0s' {1..5000}; printf '\033[31m\n'; } > "$MOCK/gentle-ai.--version"
compat --tool gentle-ai
check "S27.3: probe output is limited to 200 printable characters" test "$(grep -F 'unreadable' <<< "$OUT" | grep -vc $'\033')" = 1 -a "${#OUT}" -lt 900

# S27.3c: Engram round trip
reset_mocks
compat --tool engram
check "S27.3c: the round trip passes with a working store" result_is 0 "[PASS] engram round-trip: "
round_trip_is_isolated() {
    [ "$(awk -F'\t' '$2 ~ /^(save|search) / {print $3}' "$MOCK/log" | sort -u | wc -l)" -eq 1 ] \
        && [ "$(cut -f2 "$MOCK/log" | grep -c '^save .* --type decision --topic compat/probe$')" -eq 2 ] \
        && [ "$(cut -f2 "$MOCK/log" | grep -c '^search ')" -eq 2 ] \
        && [ "$(sort -u "$MOCK/engram-bodies" | wc -l)" -eq 2 ] && ! grep -q -- --project "$MOCK/log"
}
check "S27.3c: two saves on one topic and two searches share one throwaway HOME" round_trip_is_isolated
while IFS='|' read -r variant step reason; do
    reset_mocks; printf '%s\n' "$variant" > "$MOCK/engram-variant"
    compat --tool engram
    check "S27.3c: '$variant' is a FAIL that names the step" result_is 1 "[FAIL] engram round-trip: " "$step" "$reason"
done << 'CASES'
save-fails|first save|exit code 5
search-fails|search for the second body|exit code 6
loses-body|search for the second body|not found
keeps-both|search for the first body|still found
CASES

}

section_side_effects() {
# S27.3d: no side effects
reset_mocks
snapshot_caller() { (cd "$TMP/caller" && find . -printf '%y %p %l %m\n' | sort && find . -type f -exec sha256sum {} + | sort); }
before="$(snapshot_caller)"
TMPDIR="$TMP/probe-tmp" compat
check "S27.3d: a passing run leaves the caller's HOME and directory unchanged" test "$RC:$(snapshot_caller)" = "0:$before"
check "S27.3d: a passing run removes its throwaway directories" probe_tmp_is_empty
printf '9\n' > "$MOCK/claude.--help.rc"; printf '0.0.1\n' > "$MOCK/agy.--version"
TMPDIR="$TMP/probe-tmp" compat
check "S27.3d: a failing run leaves the caller's HOME and directory unchanged" test "$RC:$(snapshot_caller)" = "1:$before"
check "S27.3d: a failing run removes its throwaway directories" probe_tmp_is_empty
check "S27.3d: no probe sees XDG_*, ENGRAM_* or CBM_*" test ! -s "$MOCK/leaked-env"
check "S27.3d: stdin of a probe is empty" test -z "$(cat "$MOCK"/stdin.*)"
unexpected_calls() { # every call must be --version, a policy probe, or the Engram round trip; anything else could be a prompt
    cut -f1,2 "$MOCK/log" | sort -u | grep -vxF -f <(jq -r '.tools | to_entries[] | .key as $t | "\($t)\t--version", (.value.probes[] | "\($t)\t\(.args | join(" "))")' "$CONTRACTS") \
        | grep -vE $'^engram\t(save|search) ' || true
}
check "S27.3d: no mock received a model prompt" test -z "$(unexpected_calls)"

# --json and policy order
reset_mocks
compat --json
check "S27.3: --json reports ok, live and typed results" out_json '.ok == true and .live == false and (.results | length > 10)
    and all(.results[]; keys == ["detail", "probe", "status", "tool"])'
check "S27.3: results follow the policy order" test "$(jq -c '[.results[].tool] | reduce .[] as $t ([]; if .[-1] == $t then . else . + [$t] end)' <<< "$OUT")" \
    = "$(jq -c '.tools | to_entries | map(.key)' "$CONTRACTS")"
printf '0.0.1\n' > "$MOCK/agy.--version"
compat --json --tool agy --tool claude --tool agy
check "S27.3: --json with a FAIL is not ok and exits 1" out_json --arg rc "$RC" '$rc == "1" and .ok == false and ([.results[].tool] | unique) == ["agy", "claude"]
    and ([.results[] | select(.probe == "version")] | length) == 2'

# S27.3e: usage errors run no tool
usage_error() { [ "$RC" = 2 ] && [ -z "$OUT" ] && [ "$(wc -l < "$TMP/err")" -eq 1 ] && [[ "$ERR" == "ERROR: "* ]] && [ ! -e "$MOCK/log" ]; }
make_ver_root
reset_mocks
for args in "--bogus" "extra" "--tool" "--tool bogus" "--tool --json"; do
    # shellcheck disable=SC2086
    compat $args
    check "S27.3e: 'compat $args' is a usage error" usage_error
done
jq '.schema_version = 2 | .extra = 1' "$CONTRACTS" > "$VER_ROOT/policies/tool-contracts.json"
AI_WORKFLOW_ROOT="$VER_ROOT" compat
check "S27.3e: an invalid policy exits 2" usage_error
rm "$VER_ROOT/policies/tool-contracts.json"
AI_WORKFLOW_ROOT="$VER_ROOT" compat --json
check "S27.3e: a missing policy exits 2" usage_error
check "S27.3e: help lists compat" grep -Eq '^    compat .*--tool.*--live.*--json' <("$WF" help)

}

section_live() {
setup_live
reset_live
before="$(cd "$TMP/caller/work" && find . | sort)"
TMPDIR="$TMP/probe-tmp" AI_WORKFLOW_TELEMETRY=on GIT_AUTHOR_DATE= compat --live
check "S27.4: a passing --live run exits 0" test "$RC:$(live_line PASS claude delegate):$(live_line PASS agy delegate):$(live_line PASS codebase-memory-mcp list-projects)" = "0:1:1:1"
check "S27.4: --live prints one note on stderr" test "$ERR" = "NOTE: --live makes one model call per agent"
check "S27.4a: exactly one call per agent" test "$(calls_of claude):$(calls_of agy)" = "1:1"
check "S27.4a: telemetry is off for the calls" test "$(cat "$MOCK"/live-telemetry.*)" = $'off\noff'
no_nonce_in_args() { local a; for a in claude agy; do [ "$(wc -c < "$MOCK/live-nonce.$a")" -ge 16 ] && ! grep -qF -- "$(cat "$MOCK/live-nonce.$a")" "$MOCK/live-args.$a" && grep -q 'note\.txt' "$MOCK/live-args.$a" || return 1; done; }
check "S27.4a: the nonce is in neither the prompt nor the arguments" no_nonce_in_args
check "S30.5a: the agy prompt names the MCP call, .git/HEAD and both result fields" \
    has_all "$(sed -n '/^Return the content of note\.txt/,$p' "$MOCK/live-args.agy")" "codebase-memory/list_projects" ".git/HEAD" "mcp_result" "git_result"
check "S30.5a: the agy schema requires the three fields" jq -e '.required == ["nonce", "mcp_result", "git_result"]' "$MOCK/live-schema.agy"
check "S30.5a: the claude prompt and schema are unchanged" test "$(tail -n 1 "$MOCK/live-args.claude")" = "Return the content of note.txt." \
    -a "$(grep -c 'mcp_result\|git_result' "$MOCK/live-args.claude")" = 0
check "S27.4a: each agent has its own repository and nonce" test "$(cat "$MOCK"/live-nonce.claude)" != "$(cat "$MOCK"/live-nonce.agy)" -a "$(cat "$MOCK"/live-repo.claude)" != "$(cat "$MOCK"/live-repo.agy)"
check "S27.4a: the temporary repositories and schema files are removed" probe_tmp_is_empty
check "S27.4a: no file appears in the caller's directory" test "$before" = "$(cd "$TMP/caller/work" && find . | sort)"
compat --live --json --tool engram
check "S27.4: --json reports live, and a tool without live probes makes no call" out_json '.live == true and .ok == true and ([.results[].tool] | unique) == ["engram"]'
check "S27.4: still one call per agent" test "$(calls_of claude):$(calls_of agy)" = "1:1"

}

section_live_failures() {
setup_live
while IFS='|' read -r agent variant reason; do
    reset_live; printf '%s\n' "$variant" > "$MOCK/live-variant.$agent"
    if [ "$variant" = sleeps ]; then TMPDIR="$TMP/probe-tmp" compat_limit DELEGATE_TIMEOUT=8 --live; else TMPDIR="$TMP/probe-tmp" compat --live; fi
    check "S27.4a: $agent '$variant' is a FAIL with its reason" result_is 1 "[FAIL] $agent delegate: " "$reason"
    check "S27.4a: $agent '$variant' stops no other probe and removes its files" test "$(grep -c '^\[PASS\] [a-z-]* \(delegate\|list-projects\)' <<< "$OUT"):$(ls -A "$TMP/probe-tmp" | wc -l)" = "2:0"
    [ "$variant" != sleeps ] || check "S27.4a: the process group of the timed-out call is killed" children_are_gone
done << 'CASES'
claude|wrong-nonce|nonce
agy|wrong-nonce|nonce
claude|no-output|SCHEMA_MISSING
agy|no-output|SCHEMA_MISSING
claude|exits-3|exit code
agy|exits-3|exit code 3
agy|no-mcp-result|mcp_result is empty
agy|git-readable|git_result does not report a denial
claude|writes-file|created-by-agent
agy|sleeps|timeout
CASES

}

section_live_other() {
setup_live
# An interrupted run stops the model calls, which are in sessions of their own
reset_live; for a in claude agy; do echo sleeps > "$MOCK/live-variant.$a"; done
(cd "$TMP/caller/work" && HOME="$TMP/caller/home" PATH="$MOCK/bin:/usr/bin:/bin" TMPDIR="$TMP/probe-tmp" exec python3 -B "$REPO_ROOT/bin/lib/tool_compat.py" --live) >"$TMP/out" 2>&1 &
live_pid=$!
for _ in $(seq 1 100); do [ "$(wc -l 2>/dev/null < "$MOCK/children" || echo 0)" -ge 2 ] && break; sleep 0.1; done
kill -TERM "$live_pid"; RC=0; wait "$live_pid" || RC=$?; OUT="$(cat "$TMP/out")" ERR=
check "S27.4a: SIGTERM ends the run" test "$RC:$(wc -l < "$MOCK/children")" = "143:2"
check "S27.4a: SIGTERM stops both model calls" children_are_gone
check "S27.4a: SIGTERM leaves no temporary files" probe_tmp_is_empty

# S27.4b: the graph CLI
list_case() { # list_case <label> <status> <exit code> <text>
    compat --live --tool codebase-memory-mcp
    check "S27.4b: $1 is $2" result_is "$3" "[$2] codebase-memory-mcp list-projects: " "$4"
}
reset_live; printf 'level=info\nwarning: passing raw JSON is deprecated\n' > "$MOCK/$LIST_CALL.err"
list_case "a deprecation line on stderr" WARN 3 "warning: passing raw JSON is deprecated"
reset_live; printf 'nope\n' > "$MOCK/$LIST_CALL"
list_case "invalid JSON" FAIL 1 "invalid JSON"
for body in '{"projects": 1}' '{}' '[]'; do
    reset_live; printf '%s\n' "$body" > "$MOCK/$LIST_CALL"
    list_case "$body" FAIL 1 "projects"
done
reset_live; printf '2\n' > "$MOCK/$LIST_CALL.rc"
list_case "a non-zero exit" FAIL 1 "exit code 2"

# S27.4c: skipped live probes
reset_live; printf '9\n' > "$MOCK/claude.--help.rc"; rm "$MOCK/bin/agy"
compat --live
check "S27.4c: an offline FAIL skips the live probe" result_is 1 "[SKIP] claude delegate: " "offline probes failed"
check "S27.4c: a missing tool skips the live probe" result_is 1 "[SKIP] agy delegate: " "not installed"
check "S27.4c: ai-delegate is not called for them, and the other tools still run" test "$(calls_of claude):$(calls_of agy):$(live_line PASS codebase-memory-mcp list-projects)" = "0:0:1"
reset_live; printf '99.0.0\n' > "$MOCK/claude.--version"
compat --live --tool claude
check "S27.4c: an offline WARN does not skip the live probe" result_is 3 "[PASS] claude delegate: "
}

# The sections are independent: each one runs in the background with a sandbox of its own.
run_section() (
    TMP="$TMP/$1"; MOCK="$TMP/mock"
    mkdir -p "$TMP/probe-tmp"
    "$1"
)
SECTIONS=(section_live_failures section_contracts section_live section_live_other section_versions section_side_effects)
for section in "${SECTIONS[@]}"; do
    while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n || true; done
    { run_section "$section" || echo "FAIL: $section stopped early"; } > "$TMP/$section.log" 2>&1 &
done
wait
for section in "${SECTIONS[@]}"; do
    cat "$TMP/$section.log"
    PASS_COUNT=$((PASS_COUNT + $(grep -c '^PASS: ' "$TMP/$section.log" || true)))
    FAIL_COUNT=$((FAIL_COUNT + $(grep -c '^FAIL: ' "$TMP/$section.log" || true)))
done

# --- S27.6a: the upgrade playbook ---
PLAYBOOK="$REPO_ROOT/docs/playbooks/third-party-upgrades.md"
playbook_section() { awk -v h="## $1" '$0 == h {on = 1; next} /^## / {on = 0} on' "$PLAYBOOK"; }
playbook_check() { # playbook_check <section> <substring>...
    local section="$1"; shift
    if has_all "$(playbook_section "$section")" "$@"; then pass "S27.6a: playbook section '$section'"; else fail "S27.6a: playbook section '$section'"; fi
}
playbook_check "Common procedure" "ai-workflow compat >" "ai-workflow doctor --global >" "Back up" "ai-workflow compat --live" "tested" "Roll back"
upgrades=("claude:claude update" "agy:agy update" "engram:gentle-ai upgrade" "gentle-ai:gentle-ai upgrade" "codebase-memory-mcp:codebase-memory-mcp update")
for entry in "${upgrades[@]}"; do
    playbook_check "${entry%%:*}" "**Upgrade:** \`${entry#*:}\`" "**Back up:**" "**Known risks:**" "**Rollback:**"
done
playbook_check agy "ai-workflow compat --live --tool agy" "mcp_result is empty" "git_result does not report a denial" "REVIEW_DELEGATE_FAILED"
playbook_check gentle-ai "OWNERSHIP" "CODEGRAPH-RETIRED" "gentle-ai sync"
human_only="$(grep -F '**Human-only steps:**' "$PLAYBOOK" || true)"
if has_all "$human_only" "running an upgrade" "gentle-ai install" "gentle-ai sync" "tested"; then pass "S27.6a: human-only steps"; else fail "S27.6a: human-only steps"; fi

printf '\n=== test_tool_compat.sh: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
