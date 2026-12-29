#!/usr/bin/env bash
# Spec 031 S31.3: `bin/lib/quota.py` reads the remaining quota without a model call (mock agy only).
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
QUOTA="$REPO_ROOT/bin/lib/quota.py"
PASS_COUNT=0
FAIL_COUNT=0
pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" MOCK_LOG="$TMP/log" MOCK_OUT="" MOCK_RC=0
unset AI_DELEGATE_AGY_BIN
mkdir -p "$HOME/.local/bin" "$TMP/path" "$TMP/override"
make_mock() { # make_mock <path>: logs its own path and arguments
    cat > "$1" << 'MOCK'
#!/usr/bin/env bash
printf '%s %s\n' "$0" "$*" >> "$MOCK_LOG"
if [ -n "${MOCK_SLEEP:-}" ]; then sleep 30 & printf '%s\n' "$!" > "$MOCK_LOG.child"; wait; fi
printf '%s\n' "$MOCK_OUT"
exit "$MOCK_RC"
MOCK
    chmod +x "$1"
}
make_mock "$TMP/override/agy"
export AI_DELEGATE_AGY_BIN="$TMP/override/agy"

check() { # check <label> <want json: agent, state, fraction, reset> <args...>
    local label="$1" want="$2" rc=0 out; shift 2
    rm -f "$MOCK_LOG"
    out="$(python3 -I -B "$QUOTA" "$@" 2>"$TMP/err")" || rc=$?
    if [ "$rc" -eq 0 ] && [ "$(wc -l <<< "$out")" -eq 1 ] \
        && [ "$(jq -c '[.agent,.state,.remaining_fraction,.reset_time]' <<< "$out" 2>/dev/null)" = "$want" ] \
        && [ "$(jq -c 'keys' <<< "$out")" = '["agent","remaining_fraction","reset_time","state"]' ]; then
        pass "$label"
    else
        fail "$label (rc=$rc out='$out' want='$want' err='$(cat "$TMP/err")')"
    fi
}
usage_json() { printf '{"command":{"data":{"groups":[{"buckets":[%s]},{"buckets":[{"id":"3p-5h","remaining_fraction":0}]}]}}}' "$1"; }
bucket() { printf '{"id":"%s","remaining_fraction":%s%s}' "$1" "$2" "${3:+,\"reset_time\":$3}"; }
UNKNOWN='["gemini","unknown",null,null]'
T1='"2026-12-29T16:22:33Z"' T2='"2027-01-03T22:29:07Z"'

# --- S31.3a ---
MOCK_OUT="$(usage_json "$(bucket gemini-weekly 0.65 "$T2"),$(bucket gemini-5h 0.0499 "$T1")")" \
    check "S31.3a: a 5-hour bucket below 0.05 is exhausted" "[\"gemini\",\"exhausted\",0.0499,$T1]" gemini
if [ "$(cat "$MOCK_LOG")" = "$TMP/override/agy usage --json" ]; then
    pass "S31.3a: one 'agy usage --json' call"
else
    fail "S31.3a: calls were '$(cat "$MOCK_LOG")'"
fi
MOCK_OUT="$(usage_json "$(bucket gemini-weekly 0.01 "$T2"),$(bucket gemini-5h 0.9 "$T1")")" \
    check "S31.3a: a weekly bucket below 0.05 is exhausted" "[\"gemini\",\"exhausted\",0.01,$T2]" gemini
MOCK_OUT="$(usage_json "$(bucket gemini-weekly 0.65 "$T2"),$(bucket gemini-5h 0.05 "$T1")")" \
    check "S31.3a: exactly 0.05 is available, and other buckets do not count" "[\"gemini\",\"available\",0.05,$T1]" gemini
MOCK_OUT="$(usage_json "$(bucket gemini-5h 0)")" \
    check "S31.3a: a missing reset_time is null" '["gemini","exhausted",0,null]' gemini
MOCK_OUT="$(usage_json "$(bucket gemini-weekly 1),$(bucket gemini-5h '"0"'),$(bucket gemini-x true),7")" \
    check "S31.3a: invalid buckets do not count" '["gemini","available",1,null]' gemini

# --- S31.3b ---
MOCK_OUT="$(usage_json "$(bucket gemini-5h 0)")"
MOCK_RC=3 check "S31.3b: a non-zero exit is unknown" "$UNKNOWN" gemini
for out in '' 'not json' '[]' '{}' '{"command":{"data":{"groups":{}}}}' "$(usage_json "$(bucket 3p-weekly 0)")" \
    "$(usage_json '{"id":"gemini-5h"}')" "$(usage_json "$(bucket gemini-5h -1)")" "$(usage_json "$(bucket gemini-5h NaN)")"; do
    MOCK_OUT="$out" check "S31.3b: output '${out:0:90}' is unknown" "$UNKNOWN" gemini
done
AI_DELEGATE_AGY_BIN="$TMP/none" check "S31.3b: a missing agy is unknown" "$UNKNOWN" gemini
check "S31.3b: claude is unknown" '["claude","unknown",null,null]' claude
if [ ! -e "$MOCK_LOG" ]; then pass "S31.3b: claude starts no call"; else fail "S31.3b: claude called $(cat "$MOCK_LOG")"; fi

rm -f "$MOCK_LOG"
slow="$(MOCK_SLEEP=1 python3 -I -B - "$REPO_ROOT/bin/lib" << 'PY'
import sys
sys.path.insert(0, sys.argv[1])
import quota
assert quota.TIMEOUT_SECONDS == 15
quota.TIMEOUT_SECONDS = 1
sys.exit(quota.main(["gemini"]))
PY
)" || slow="rc=$?"
if [ "$(jq -r .state <<< "$slow" 2>/dev/null)" = unknown ] && ! kill -0 "$(cat "$MOCK_LOG.child")" 2>/dev/null; then
    pass "S31.3b: a call past the 15 s limit is unknown, and its process group is killed"
else
    fail "S31.3b: timeout (out='$slow')"
fi
rc=0; python3 -I -B "$QUOTA" gpt >/dev/null 2>&1 || rc=$?
if [ "$rc" -eq 2 ]; then pass "S31.3: an unknown agent is a usage error"; else fail "S31.3: unknown agent rc=$rc"; fi

# --- agy is found in the same order as in ai-delegate ---
make_mock "$HOME/.local/bin/agy"
make_mock "$TMP/path/agy"
finds() { # finds <label> <want path>: quota.py and ai-delegate use the same agy
    rm -f "$MOCK_LOG"
    PATH="$TMP/path:$PATH" python3 -I -B "$QUOTA" gemini >/dev/null 2>&1 || true
    local got delegate
    got="$(cut -d' ' -f1 "$MOCK_LOG" 2>/dev/null || true)"
    delegate="$(PATH="$TMP/path:$PATH" "$REPO_ROOT/bin/ai-delegate" gemini --prompt-id architect/spec-challenge --dry-run P 2>/dev/null | cut -d' ' -f1)"
    if [ "$got" = "$2" ] && [ "$delegate" = "$2" ]; then pass "$1"; else fail "$1 (quota='$got' delegate='$delegate' want='$2')"; fi
}
finds "S31.3: AI_DELEGATE_AGY_BIN comes first" "$TMP/override/agy"
unset AI_DELEGATE_AGY_BIN
finds "S31.3: then ~/.local/bin/agy" "$HOME/.local/bin/agy"
rm "$HOME/.local/bin/agy"
finds "S31.3: then agy on PATH" "$TMP/path/agy"

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
