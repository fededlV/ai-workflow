#!/usr/bin/env bash
# Spec 021 S21.3–S21.6: review runner, receipts, diff construction and secret gate (mock Gemini only).
set -euo pipefail
export AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off PYTHONDONTWRITEBYTECODE=1
unset AI_WORKFLOW_SPECS_DIR AI_WORKFLOW_PROMPTS_DIR AI_WORKFLOW_ROOT

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AI_WF="$REPO_ROOT/bin/ai-workflow"
PASS_COUNT=0
FAIL_COUNT=0
pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }
check() { # check <description> <command...>
    local label="$1"; shift
    if "$@"; then pass "$label"; else fail "$label (rc=${RC:-} out='${OUT:-}' err='${ERR:-}')"; fi
}

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"
git config --global user.email t@example.com
git config --global user.name T
git config --global init.defaultBranch main

R="$TMP/repo"
git init -q "$R"
cd "$R"
printf 'base\n' > app.txt
printf 'ignored/\n' > .gitignore
git add -A && git commit -qm init
"$AI_WF" new-spec demo >/dev/null
SPEC="$R/specs/demo/spec.md"
HANDOFF="$R/specs/demo/handoff.md"
STATE="$R/.git/ai-workflow/reviews/demo"

run() { # run <review args...>
    RC=0
    OUT="$("$AI_WF" review "$@" 2>"$TMP/err")" || RC=$?
    ERR="$(cat "$TMP/err")"
}
set_field() { # set_field <file> <name> <value>
    sed -i "s|^- \*\*$2:\*\*.*|- **$2:** \`$3\`|" "$1"
}

# --- S21.6: status and receipts ---
run status demo
check "S21.6: status reports missing receipts" test "$RC:$OUT" = "0:challenge: missing verdict=- round=- failed_rounds=0
audit: missing verdict=- round=- failed_rounds=0"
bad_ok=1
for slug in nope ../demo Demo -x ""; do
    run status -- "$slug"
    [ "$RC" -eq 2 ] || { bad_ok=0; echo "slug '$slug' rc=$RC" >&2; }
done
check "S21.6: unknown and unsafe slugs exit 2" test "$bad_ok" -eq 1

hash_of() {
    python3 -B - "$REPO_ROOT" "$1" << 'PY'
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1] + "/bin/lib")
import review_runner as rr
print(rr.content_hash(rr.Spec.load(rr.Repo.find(Path.cwd()), "demo"), sys.argv[2]))
PY
}
mkdir -p "$STATE"
receipt() { # receipt <kind> <hash> <verdict> <failed_rounds>
    printf '{"schema_version":1,"slug":"demo","kind":"%s","content_sha256":"%s","verdict":"%s","round":2,"failed_rounds":%s,"prompt":"p","created":"c"}' \
        "$1" "$2" "$3" "$4" > "$STATE/$1.json"
}
receipt challenge "$(hash_of challenge)" READY 0
set_field "$SPEC" Status Approved
set_field "$SPEC" "Approved By" human
set_field "$SPEC" "Approval Date" 2026-12-15
run status demo
check "S21.6: approving a spec keeps its challenge receipt current" grep -Fxq "challenge: current verdict=READY round=2 failed_rounds=0" <<< "$OUT"
printf '\nThe line\n- **Status:** text\n' >> "$R/specs/demo/tasks.md"
run status demo
check "S21.6: editing tasks.md makes the receipt stale" grep -Fxq "challenge: stale verdict=READY round=2 failed_rounds=0" <<< "$OUT"
printf '{"schema_version":1' > "$STATE/challenge.json"
run status demo
check "S21.6: a corrupt receipt is invalid" grep -Fxq "challenge: invalid verdict=- round=- failed_rounds=0" <<< "$OUT"
rm -f "$STATE/challenge.json"

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
