#!/usr/bin/env bash
# Spec 026 S26.3b: `ai-delegate --json-schema` validation, argv, extraction and status precedence (mock CLIs only).
set -euo pipefail
export AI_WORKFLOW_TELEMETRY=on PYTHONDONTWRITEBYTECODE=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DELEGATE="$REPO_ROOT/bin/ai-delegate"
PASS_COUNT=0
FAIL_COUNT=0
pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }
check() { # check <description> <command...>
    local label="$1"; shift
    if "$@"; then pass "$label"; else fail "$label (rc=${RC:-} out='${OUT:-}' err='${ERR:-}' argv='$(tr '\0' '|' < "$MOCK_ARGV" 2>/dev/null | cut -c1-900)')"; fi
}

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" AI_WORKFLOW_SPECS_DIR="$TMP/specs"
mkdir -p "$HOME" "$TMP/specs/demo" "$TMP/work"
cd "$TMP/work"
HANDOFF="$TMP/specs/demo/handoff.md"
printf '# Handoff\n\n## 3. Delegation Sessions\n\n| Task | Agent |\n| :--- | :--- |\n\n## 4. Prompt Versions\n\n| Task | Prompt |\n| :--- | :--- |\n' > "$HANDOFF"

cat > "$TMP/cli" << 'MOCK'
#!/usr/bin/env bash
printf '%s\0' "$@" > "$MOCK_ARGV"
printf '%s' "$MOCK_OUT"
exit "${MOCK_RC:-0}"
MOCK
chmod +x "$TMP/cli"
export AI_DELEGATE_CLAUDE_BIN="$TMP/cli" AI_DELEGATE_AGY_BIN="$TMP/cli" MOCK_ARGV="$TMP/argv" MOCK_OUT=""
printf '{\n  "type": "object",\n  "properties": {"verdict": {"type": "string"}}\n}\n' > schema.json
COMPACT='{"type":"object","properties":{"verdict":{"type":"string"}}}'

run() { # run <delegate args...>
    rm -f "$MOCK_ARGV"
    RC=0; OUT="$("$DELEGATE" "$@" 2>"$TMP/err")" || RC=$?; ERR="$(cat "$TMP/err")"
}
review() { run "$1" --prompt-id architect/spec-challenge --json-schema schema.json -- "The prompt"; }
argv_has() { tr '\0' '\036' < "$MOCK_ARGV" | grep -Fc -- "$(printf '%s\036' "$@")" >/dev/null; }

# --- argv ---
SO='{"verdict":"READY","n":[1,2]}'
MOCK_OUT="{\"session_id\":\"s\",\"is_error\":false,\"result\":\"text\",\"structured_output\":$SO}" review claude
check "S26.3b: claude gets the compact schema between --strict-mcp-config and --" \
    argv_has --tools Read,Grep,Glob --strict-mcp-config --json-schema "$COMPACT" -- "The prompt"
check "S26.3b: claude success prints exactly structured_output" test "$RC:$OUT" = "0:$SO"
MOCK_OUT="{\"conversation_id\":\"s\",\"status\":\"SUCCESS\",\"response\":\"text\",\"structured_output\":$SO}" review gemini
check "S26.3b: agy gets the absolute schema path before -p" argv_has --json-schema "$TMP/work/schema.json" -p
check "S26.3b: agy success prints exactly structured_output" test "$RC:$OUT" = "0:$SO"
MOCK_OUT="{\"session_id\":\"s\",\"result\":\"\",\"structured_output\":$SO}" \
    run claude --prompt-id builder/tdd-slice --json-schema schema.json "The prompt"
check "S26.3b: claude edit mode gets the schema before the prompt" argv_has --json-schema "$COMPACT" "The prompt"
check "S26.3b: claude edit mode prints structured_output" test "$RC:$OUT" = "0:$SO"

# --- empty text is fine when structured_output is an object ---
MOCK_OUT="{\"session_id\":\"s\",\"result\":\"\",\"structured_output\":$SO}" review claude
check "S26.3b: claude with an empty result succeeds" test "$RC:$OUT" = "0:$SO"
MOCK_OUT="{\"conversation_id\":\"s\",\"status\":\"SUCCESS\",\"response\":\"\",\"structured_output\":$SO}" review gemini
check "S26.3b: agy with an empty response succeeds" test "$RC:$OUT" = "0:$SO"

# --- failures ---
rejects() { # rejects <agent> <status> <envelope> [cli rc]
    MOCK_OUT="$3" MOCK_RC="${4:-0}" review "$1"
    check "S26.3b: $1 ${3:0:70} (cli=${4:-0}) is $2" \
        test "$RC:$OUT:$(grep -c "^DELEGATE_STATUS_ERROR: status=$2 " "$TMP/err")" = "7::1"
}
for so in '' ',"structured_output":null' ',"structured_output":"READY"' ',"structured_output":[1]'; do
    rejects claude SCHEMA_MISSING "{\"session_id\":\"s\",\"result\":\"REVIEW_VERDICT: READY\"$so}"
    rejects gemini SCHEMA_MISSING "{\"conversation_id\":\"s\",\"status\":\"SUCCESS\",\"response\":\"REVIEW_VERDICT: READY\"$so}"
done
rejects claude SCHEMA_MISSING '{"session_id":"s","result":""}'
rejects gemini SCHEMA_MISSING '{"conversation_id":"s","status":"SUCCESS","response":""}'
rejects gemini SCHEMA_MISSING "{\"conversation_id\":\"s\",\"response\":\"x\",\"structured_output\":$SO}"
for agent in claude gemini; do
    rejects "$agent" INVALID_JSON 'raw text'
    rejects "$agent" INVALID_JSON ''
    rejects "$agent" INVALID_JSON 'raw text' 3
    rejects "$agent" INVALID_JSON "{\"status\":\"SUCCESS\",\"structured_output\":$SO}{\"status\":\"SUCCESS\",\"structured_output\":$SO}"
done
rejects claude CLAUDE_ERROR "{\"session_id\":\"s\",\"is_error\":true,\"result\":\"x\",\"structured_output\":$SO}"
rejects claude CLAUDE_ERROR '{"session_id":"s","is_error":true,"result":"x"}'
rejects claude READ_DENIED "{\"session_id\":\"s\",\"result\":\"x\",\"permission_denials\":[{\"tool_name\":\"Read\"}],\"structured_output\":$SO}"
rejects gemini READ_DENIED "{\"conversation_id\":\"s\",\"status\":\"SUCCESS\",\"response\":\"\",\"denied_actions\":[{\"action\":\"read_file\"}],\"structured_output\":$SO}"
rejects gemini ERROR "{\"conversation_id\":\"s\",\"status\":\"ERROR\",\"response\":\"x\",\"structured_output\":$SO}"
rejects gemini CANCELLED '{"conversation_id":"s","status":"CANCELLED","response":"x"}'

# --- S31.2: a used-up quota takes precedence over the schema checks ---
quota() { # quota <agent> <envelope>
    MOCK_OUT="$2" MOCK_RC=3 review "$1"
    check "S31.2: $1 without quota exits 6 with --json-schema" \
        test "$RC:$OUT:$(grep -c "^DELEGATE_QUOTA_EXHAUSTED: agent=$1 " "$TMP/err"):$(grep -c "^DELEGATE_STATUS_ERROR" "$TMP/err")" = "6::1:0"
    check "S31.2: telemetry records exit code 6 for $1" \
        test "$(tail -n 1 "$HOME/.local/state/ai-workflow/telemetry.jsonl" | jq -r .exit_code)" = 6
}
quota gemini "{\"conversation_id\":\"s\",\"status\":\"ERROR\",\"error\":\"Individual quota reached.\",\"structured_output\":$SO}"
quota claude '{"session_id":"s","is_error":true,"api_error_status":429,"result":"x"}'
MOCK_OUT='{"conversation_id":"s","status":"SUCCESS","response":"x","structured_output":{"summary":"quota reached"}}' review gemini
check "S31.2c: a structured verdict about quotas succeeds" test "$RC:$OUT" = '0:{"summary":"quota reached"}'

# --- schema file validation happens before any side effect ---
printf '{bad' > bad.json
printf '[{"type":"object"}]' > array.json
printf '{"type":"array"}' > wrong-type.json
printf '{"type":"object"}{"type":"object"}' > two.json
: > empty.json
before="$(cat "$HANDOFF")"
git init -q . 2>/dev/null
for file in missing.json . bad.json array.json wrong-type.json two.json empty.json; do
    run gemini --prompt-id architect/spec-challenge --spec demo --task T1 --worktree wt-x --json-schema "$file" -- "P"
    invalid() {
        [ "$RC" -eq 2 ] && [ -z "$OUT" ] && [[ "$ERR" == "ERROR: invalid --json-schema"* ]] && [ "$(wc -l < "$TMP/err")" -eq 1 ] \
            && [ ! -e "$MOCK_ARGV" ] && [ "$(cat "$HANDOFF")" = "$before" ] && [ ! -e "$TMP/work-worktrees" ] \
            && [ "$(cat "$HOME/.local/state/ai-workflow/telemetry.jsonl" 2>/dev/null | wc -l)" = "$tel" ]
    }
    tel="$(cat "$HOME/.local/state/ai-workflow/telemetry.jsonl" 2>/dev/null | wc -l)"
    check "S26.3b: schema file '$file' exits 2 without side effects" invalid
done
run claude --prompt-id architect/spec-challenge --json-schema
check "S26.3b: a missing value exits 2" test "$RC" -eq 2

# --- without the flag nothing changes ---
MOCK_OUT='{"session_id":"s","result":"Plain","structured_output":{"a":1}}' run claude --prompt-id architect/spec-challenge "P"
check "S26.3b: without the flag stdout is the text and argv has no schema" \
    test "$RC:$OUT:$(tr '\0' '\n' < "$MOCK_ARGV" | grep -c json-schema || true)" = "0:Plain:0"
check "S26.3b: --help documents the flag" grep -Fq -- "--json-schema <file>" <<< "$("$DELEGATE" --help)"

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
