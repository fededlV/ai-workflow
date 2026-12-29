#!/usr/bin/env bash
# Spec 026 S26.5: `ai-workflow spec phase` transitions, refusals, usage errors and byte-exact handoff edits.
set -euo pipefail
export AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off PYTHONDONTWRITEBYTECODE=1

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
git add -A && git commit -qm init
SHA="$(git rev-parse HEAD)"
printf 'change\n' >> app.txt
D="$R/specs/demo"
STATE="$R/.git/ai-workflow/reviews/demo"

fixture() { # fixture <phase> <status> [tier] : a lint-clean spec with one open and one human-only task
    local by='<pending>' date='<pending>'
    [ "$2" = Draft ] || { by=human; date=2026-12-21; }
    rm -rf "$STATE"
    mkdir -p "$D"
    cat > "$D/spec.md" << SPEC
# Specification: \`demo\`

- **Change ID:** \`demo\`
- **Tier:** \`Tier ${3:-3}\`
- **Surfaces:** \`app.txt\`
- **Status:** \`$2\`
- **Approved By:** \`$by\`
- **Approval Date:** \`$date\`
- **Review Gate:** \`auto\`
- **Baseline Commit:** \`$SHA\`
- **Created:** \`2026-12-20\`

## 1. Objective
## 2. Assumptions
## 3. Acceptance Criteria

### \`S1\`: Group
- **\`S1.1\`:**
  - **Given:** a
  - **When:** b
  - **Then:** c

## 4. Non-Functional
## 5. Risks
## 6. Boundaries
SPEC
    cat > "$D/tasks.md" << 'TASKS'
# Tasks

### `T1`: Code
- **Covers Spec IDs:** `S1.1`
- **Route:** `inline`
- **Verification Command:** `true`
- **Status:** `[ ] pending`

### `T2`: Live
- **Covers Spec IDs:** `S1`
- **Route:** `human-only` (live)
- **Verification Command:** `true`
- **Status:** `[ ] pending`
TASKS
    # No final newline and a quoted Current Phase line in the body: both must survive.
    printf '# Handoff\n\n- **Current Phase:** `%s`\n- **Author Agent:** `claude`\n\n## 1. Status\n- **Current Phase:** `quoted`\nend' \
        "$1" > "$D/handoff.md"
    chmod 640 "$D/handoff.md"
}
tasks_done() { sed -i '7s/.*/- **Status:** `[x] done`/' "$D/tasks.md"; }
receipt() { # receipt <kind> <verdict> [reviewer] : bound to the current content
    python3 -B - "$REPO_ROOT" "$1" "$2" "${3:-gemini}" << 'PY'
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1] + "/bin/lib")
import review_runner as rr
kind, verdict, reviewer = sys.argv[2:]
spec = rr.Spec.load(rr.Repo.find(Path.cwd()), "demo")
rr.ensure_state(spec)
rr.write_receipt(spec, kind, rr.Receipt(verdict, rr.content_hash(spec, kind), 1, 0, reviewer), "p@v1")
PY
}
phase() {
    cp "$D/handoff.md" "$TMP/before"
    others="$(cat "$D/spec.md" "$D/tasks.md" | sha256sum)"
    RC=0; OUT="$("$AI_WF" spec phase "$@" 2>"$TMP/err")" || RC=$?; ERR="$(cat "$TMP/err")"
}
moved() { # moved <from> <to> : only line 3 changed
    [ "$RC" -eq 0 ] && [ "$OUT" = "PHASE demo: $1 -> $2" ] && [ -z "$ERR" ] \
        && sed "3s#.*#- **Current Phase:** \`$2\`#" "$TMP/before" | cmp -s - "$D/handoff.md" \
        && [ "$(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$D/handoff.md")" = 0o640 ] \
        && [ "$others" = "$(cat "$D/spec.md" "$D/tasks.md" | sha256sum)" ]
}
refused() { # refused <text> : exit 1, one PHASE_REFUSED line with the text, nothing written
    [ "$RC" -eq 1 ] && [ -z "$OUT" ] && [ "$(wc -l < "$TMP/err")" -eq 1 ] \
        && [[ "$ERR" == "PHASE_REFUSED: "* ]] && grep -Fq -- "$1" <<< "$ERR" && cmp -s "$TMP/before" "$D/handoff.md"
}
bad_usage() {
    [ "$RC" -eq 2 ] && [ -z "$OUT" ] && [ "$(wc -l < "$TMP/err")" -eq 1 ] && [[ "$ERR" == "ERROR: "* ]] \
        && cmp -s "$TMP/before" "$D/handoff.md"
}

# --- S26.5a allowed ---
fixture Align/Specify Draft; phase demo Challenge
check "S26.5a: Align/Specify -> Challenge" moved Align/Specify Challenge
fixture Challenge Draft; phase demo Align/Specify
check "S26.5a: Challenge -> Align/Specify" moved Challenge Align/Specify
for from in Align/Specify Challenge; do
    fixture "$from" Approved; receipt challenge READY; phase demo Build
    check "S26.5a: $from -> Build with a READY receipt" moved "$from" Build
done
fixture Challenge Approved 2; phase demo Build
check "S26.5a: Tier 2 needs no challenge receipt" moved Challenge Build
fixture Challenge Approved; sed -i 's/`claude`/`antigravity`/' "$D/handoff.md"; receipt challenge READY claude; phase demo Build
check "S26.5a: claude reviews an antigravity spec" moved Challenge Build
fixture Build Approved; tasks_done; phase demo Verify
check "S26.5a: Build -> Verify skips human-only tasks" moved Build Verify
fixture Verify Approved; phase demo Build
check "S26.5a: Verify -> Build" moved Verify Build
fixture Verify Approved; receipt audit PASS; phase demo Complete
check "S26.5a: Verify -> Complete with a PASS receipt" moved Verify Complete
fixture Build Draft; phase demo Build
check "S26.5a: the same phase is a no-op" \
    test "$RC:$OUT:$(cmp "$TMP/before" "$D/handoff.md" && echo same)" = "0:PHASE demo: Build (unchanged):same"

# --- S31.5: receipts from the author's own vendor ---
noted() { # noted <kind> <from> <to> : moved, with only the note on stderr
    [ "$ERR" = "NOTE: same-vendor $1" ] && ERR="" && moved "$2" "$3"
}
confirm_receipt() { jq '.same_vendor_confirmed = "2026-12-29T00:00:00Z"' "$STATE/audit.json" > "$TMP/c.json" && cp "$TMP/c.json" "$STATE/audit.json"; }
for pair in claude:claude antigravity:gemini; do # author:reviewer
    own() { fixture "$1" Approved "${3:-3}"; sed -i "s/\`claude\`/\`${pair%:*}\`/" "$D/handoff.md"; receipt $2 "${pair#*:}"; }
    own Challenge "challenge READY"; phase demo Build
    check "S31.5a: a same-vendor READY allows Build with a note (author ${pair%:*})" noted challenge Challenge Build
    own Verify "audit PASS" 2; phase demo Complete
    check "S31.5b: a same-vendor Tier 2 PASS allows Complete with a note (author ${pair%:*})" noted audit Verify Complete
    own Verify "audit PASS"; phase demo Complete
    check "S31.5b: an unconfirmed Tier 3 PASS is refused and names the command (author ${pair%:*})" \
        refused "ai-workflow review confirm demo --force-same-vendor"
    confirm_receipt; phase demo Complete
    check "S31.5b: a confirmed Tier 3 PASS allows Complete with a note (author ${pair%:*})" noted audit Verify Complete
    own Verify "audit PASS"; confirm_receipt; printf 'more\n' >> app.txt; phase demo Complete
    check "S31.5b: a confirmed but stale PASS is refused (author ${pair%:*})" refused "stale"
    own Verify "audit FAIL"; confirm_receipt; phase demo Complete
    check "S31.5b: FAIL is refused, confirmed or not (author ${pair%:*})" refused "FAIL"
done
fixture Verify Approved; receipt audit PASS claude; "$AI_WF" review confirm demo --force-same-vendor >/dev/null 2>&1 || true
phase demo Complete
check "S31.5b: the command in the refusal unblocks Complete" noted audit Verify Complete
fixture Challenge Approved; receipt challenge READY
jq 'del(.reviewer)' "$STATE/challenge.json" > "$TMP/c.json" && cp "$TMP/c.json" "$STATE/challenge.json"; phase demo Build
check "S31.5e: receipts without the newer fields stay valid" moved Challenge Build

# --- S26.5b refused ---
no() { check "S26.5b: $1" refused "$2"; }
fixture Align/Specify Draft; sed -i '/Then:/d' "$D/spec.md"; phase demo Challenge; no "lint findings block Challenge" "spec lint"
fixture Align/Specify Approved; phase demo Challenge; no "Challenge needs Draft" "Status: Draft"
for author in '<agent>' robot; do
    fixture Align/Specify Draft; sed -i "s/\`claude\`/\`$author\`/" "$D/handoff.md"; phase demo Challenge
    no "Author Agent $author blocks Challenge" "Author Agent"
done
fixture Challenge Approved; receipt challenge READY; sed -i '/When:/d' "$D/spec.md"; phase demo Build; no "lint findings block Build" "spec lint"
fixture Challenge Draft; receipt challenge READY; phase demo Build; no "Build needs Approved" "Status: Approved"
fixture Challenge Approved; phase demo Build; no "a missing challenge blocks Build" "no challenge receipt"
fixture Challenge Approved; receipt challenge READY; printf '\nedit\n' >> "$D/tasks.md"; phase demo Build
no "a stale challenge blocks Build" "stale"
fixture Challenge Approved; receipt challenge NOT_READY; phase demo Build; no "NOT_READY blocks Build" "NOT_READY"
fixture Build Approved; phase demo Verify; no "a pending task blocks Verify" "T1"
fixture Build Approved; sed -i '7s/.*/- **Status:** `[!] blocked`/' "$D/tasks.md"; phase demo Verify; no "a blocked task blocks Verify" "T1"
fixture Build Approved; tasks_done; printf '\n### `T3`: No status\n' >> "$D/tasks.md"; phase demo Verify
no "an unparsed task blocks Verify" "cannot be read"
fixture Build Approved; printf '# Tasks\n' > "$D/tasks.md"; phase demo Verify; no "no tasks blocks Verify" "no tasks"
fixture Build Draft; tasks_done; phase demo Verify; no "Verify needs Approved" "Status: Approved"
fixture Verify Approved; phase demo Complete; no "a missing audit blocks Complete" "no audit receipt"
fixture Verify Approved; receipt audit PASS; printf 'more\n' >> app.txt; phase demo Complete; no "a stale audit blocks Complete" "stale"
fixture Verify Approved; receipt audit FAIL; phase demo Complete; no "FAIL blocks Complete" "FAIL"
fixture Verify Draft; receipt audit PASS; phase demo Complete; no "Complete needs Approved" "Status: Approved"
fixture Verify Approved; receipt audit PASS; sed -i "s/\`$SHA\`/\`deadbeef\`/" "$D/spec.md"; phase demo Complete
no "an unresolvable baseline blocks Complete" "cannot compute the current audit content: "
for to in Align/Specify Challenge Build Verify; do fixture Complete Approved; phase demo "$to"; no "Complete -> $to" "not allowed"; done
for pair in "Build Complete" "Align/Specify Verify" "Challenge Complete" "Build Challenge" "Verify Challenge"; do
    fixture "${pair% *}" Approved; phase demo "${pair#* }"; no "${pair/ / -> }" "not allowed"
done

# --- S26.5c usage and help ---
fixture Build Approved
phase demo Shipping; check "S26.5c: an unknown phase exits 2" bad_usage
phase demo; check "S26.5c: a missing phase exits 2" bad_usage
phase ../demo Build; check "S26.5c: an invalid slug exits 2" bad_usage
fixture Building Approved; phase demo Verify; check "S26.5c: an unknown current phase exits 2" bad_usage
help="$("$AI_WF" help)"
check "S26.5c: help lists both commands" test "$(grep -cE '^    spec (lint|phase) ' <<< "$help")" -eq 2
check "S31.4a/S31.5c: help lists --reviewer auto and review confirm" \
    test "$(grep -c -- '--reviewer <auto|gemini|agy|claude>' <<< "$help"):$(grep -c 'review confirm <slug> --force-same-vendor' <<< "$help"):$(grep -c 'Run the cross-vendor' <<< "$help" || true)" = 2:1:0
for args in "" bogus; do
    # shellcheck disable=SC2086
    RC=0; OUT="$("$AI_WF" spec $args 2>"$TMP/err")" || RC=$?; ERR="$(cat "$TMP/err")"
    check "S26.5c: 'spec $args' prints usage and exits 1" test "$RC:$OUT:$(grep -c 'spec phase' "$TMP/err")" = "1::1"
done

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
