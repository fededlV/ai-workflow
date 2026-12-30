#!/usr/bin/env bash
# Spec 021 S21.7–S21.9 and Spec 022 S22.2–S22.3: Stop gate for both agents, closure save and Engram reminder.
set -euo pipefail
export AI_WORKFLOW_TELEMETRY=off PYTHONDONTWRITEBYTECODE=1
unset AI_WORKFLOW_REVIEWER AI_WORKFLOW_HOST_AGENT AI_WORKFLOW_ENGRAM AI_WORKFLOW_REVIEW_GATE AI_WORKFLOW_DELEGATED AI_WORKFLOW_SPECS_DIR AI_WORKFLOW_PROMPTS_DIR AI_WORKFLOW_ROOT

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATE="$REPO_ROOT/bin/lib/review_gate.py"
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
mkdir -p "$HOME" "$TMP/bin"
git config --global user.email t@example.com
git config --global user.name T
cat > "$TMP/bin/engram" << 'MOCK'
#!/usr/bin/env bash
[ -n "${MOCK_HANG:-}" ] && sleep 30
printf '%s\n' "$@" >> "$ENGRAM_CALLS"
MOCK
cat > "$TMP/bin/verdict" << 'MOCK'
#!/usr/bin/env bash
# Print the structured verdict for MOCK_VERDICT (none when it is empty), with MOCK_CRITERIA for audits.
criteria='[{"id":"S1.1","status":"met","evidence":"app.txt:1"}]'
jq -cn --arg v "${MOCK_VERDICT:-}" --arg s "${MOCK_SUMMARY:-Looks fine}" --argjson c "${MOCK_CRITERIA:-$criteria}" '
    (if $v == "NOT_READY" or $v == "FAIL" then [{severity:"Blocking",title:"Broken",detail:"It\n  fails",refs:["app.txt:1"]}] else [] end) as $f
    | if $v == "" then null
      elif $v == "READY" or $v == "NOT_READY" then {verdict:$v,summary:$s,findings:$f}
      else {verdict:$v,summary:$s,criteria:$c,findings:[$f[] + {certainty:"confirmed"}]} end'
MOCK
cat > "$TMP/bin/agy" << 'MOCK'
#!/usr/bin/env bash
jq -cn --argjson v "$("${0%/*}/verdict")" '{conversation_id:"c",status:"SUCCESS",response:"",structured_output:$v}'
MOCK
cat > "$TMP/bin/mock-claude" << 'MOCK'
#!/usr/bin/env bash
jq -cn --argjson v "$("${0%/*}/verdict")" '{session_id:"c",result:"",structured_output:$v}'
MOCK
chmod +x "$TMP/bin/"*
export AI_DELEGATE_CLAUDE_BIN="$TMP/bin/mock-claude"
export PATH="$TMP/bin:$PATH" ENGRAM_CALLS="$TMP/engram-calls" AI_DELEGATE_AGY_BIN="$TMP/bin/agy" MOCK_VERDICT=""
: > "$ENGRAM_CALLS"

R="$TMP/repo"
git init -q "$R"
cd "$R"
printf 'base\n' > app.txt
git add -A && git commit -qm init
printf 'run ok\n' > "$TMP/ev"

set_field() { sed -i "s#^- \*\*$2:\*\*.*#- **$2:** \`$3\`#" "$1"; }
mk_spec() { # mk_spec <slug> <tier> <status> <phase> ; lint-clean, so that reviews can run
    "$AI_WF" new-spec "$1" >/dev/null
    set_field "specs/$1/spec.md" Tier "$2"
    set_field "specs/$1/spec.md" Status "$3"
    set_field "specs/$1/spec.md" "Approved By" human
    set_field "specs/$1/spec.md" "Approval Date" 2026-12-15
    set_field "specs/$1/handoff.md" "Current Phase" "$4"
    set_field "specs/$1/handoff.md" "Author Agent" claude
}
gate() { # gate [extra payload JSON] ; runs outside the repository so cwd must come from the payload
    local extra="${1:-}"
    [ -n "$extra" ] || extra='{}'
    RC=0
    OUT="$(cd "$TMP" && jq -cn --arg cwd "$R" --argjson x "$extra" '{hook_event_name:"Stop",cwd:$cwd,stop_hook_active:false} + $x' \
        | python3 -B "$GATE" 2>"$TMP/err")" || RC=$?
    ERR="$(cat "$TMP/err")"
}
blocks() { [ "$RC" -eq 0 ] && jq -e --arg s "$1" '.decision == "block" and (.reason | contains($s))' <<< "$OUT" >/dev/null 2>&1; }
gate_ag() { # gate_ag [extra payload JSON] ; the same stop, as Antigravity reports it
    local extra="${1:-}"
    [ -n "$extra" ] || extra='{}'
    RC=0
    OUT="$(cd "$TMP" && jq -cn --arg cwd "$R" --argjson x "$extra" \
        '{cwd:$cwd,continuationActive:false,terminationReason:"NO_TOOL_CALL",fullyIdle:true} + $x' \
        | python3 -B "$GATE" --agent antigravity 2>"$TMP/err")" || RC=$?
    ERR="$(cat "$TMP/err")"
}
continues() { [ "$RC" -eq 0 ] && jq -e --arg s "$1" '.decision == "continue" and (.reason | contains($s)) and (keys == ["decision","reason"])' <<< "$OUT" >/dev/null 2>&1; }
allowed() { [ "$RC" -eq 0 ] && [ "$OUT" = '{"decision":""}' ]; }
silent() { [ "$RC" -eq 0 ] && [ -z "$OUT" ]; }
review() { "$AI_WF" review "$@" >/dev/null 2>&1 || true; }

# --- S21.7: challenge row ---
mk_spec demo "Tier 3" Draft Align/Specify
gate; check "S21.7: Align/Specify never blocks" silent
set_field specs/demo/handoff.md "Current Phase" Challenge
gate; check "S21.7: Tier 3 draft in Challenge blocks with the exact command" blocks "ai-workflow review challenge demo"
set_field specs/demo/spec.md Tier "Tier 2"
gate; check "S21.7: Tier 2 drafts do not need a challenge" silent
set_field specs/demo/spec.md Tier "Tier 3"

ex_ok=1
gate '{"stop_hook_active":true}'; silent || ex_ok=0
AI_WORKFLOW_DELEGATED=1 gate; silent || ex_ok=0
AI_WORKFLOW_REVIEW_GATE=off gate; silent || ex_ok=0
RC=0; OUT="$(printf 'not json' | python3 -B "$GATE" 2>/dev/null)" || RC=$?; silent || ex_ok=0
RC=0; OUT="$(printf '[]' | python3 -B "$GATE" 2>/dev/null)" || RC=$?; silent || ex_ok=0
RC=0; OUT="$(printf '{"cwd":"%s"}' "$TMP" | python3 -B "$GATE" 2>/dev/null)" || RC=$?; silent || ex_ok=0
check "S21.7: global exemptions stay silent" test "$ex_ok" -eq 1

sed -i '/Review Gate/d' specs/demo/spec.md
gate; check "S21.1: specs without Review Gate never block" silent
git checkout -q -- . 2>/dev/null || true
sed -i '/^- \*\*Status:/a - **Review Gate:** `auto`' specs/demo/spec.md

python3 -c 'import fcntl,sys,time; f=open(sys.argv[1],"w"); fcntl.flock(f,fcntl.LOCK_EX); print("locked",flush=True); time.sleep(20)' \
    "$(mkdir -p .git/ai-workflow/reviews/demo && echo .git/ai-workflow/reviews/demo/challenge.lock)" > "$TMP/locked" &
locker=$!
for _ in $(seq 50); do [ -s "$TMP/locked" ] && break; sleep 0.1; done
gate; check "S21.7: a running review does not block" silent
kill "$locker"; wait "$locker" 2>/dev/null || true

MOCK_VERDICT=NOT_READY review challenge demo
gate; check "S22.3b: a current NOT_READY does not block a session that does not own the spec" silent
printf 'fix\n' >> specs/demo/tasks.md
gate; check "S21.7: editing after NOT_READY makes the challenge due again" blocks "ai-workflow review challenge demo"
MOCK_VERDICT=NOT_READY review challenge demo
MOCK_VERDICT=NOT_READY review challenge demo
printf 'fix\n' >> specs/demo/tasks.md
gate
limit_ok() { silent && grep -Fq "WARN" <<< "$ERR" && grep -Fq "demo" <<< "$ERR"; }
check "S21.7: the round limit stops blocking and warns" limit_ok

# --- S21.7: audit rows ---
set_field specs/demo/spec.md Status Approved
for phase in Build Verify Complete; do
    set_field specs/demo/handoff.md "Current Phase" "$phase"
    gate
    case "$phase" in
        Build) check "S22.3b: Build does not block a session that does not own the spec" silent ;;
        Verify) check "S21.7/S26.6a: Verify blocks with the audit command" blocks "ai-workflow review audit demo --run-verify --reviewer auto"
                check "S26.6a: the Verify reason names the fallback" blocks "add or use \`--evidence <file>\`"
                check "S21.7: the Verify reason keeps evidence outside the repository" blocks "mktemp" ;;
        Complete) check "S21.7: Complete without any audit blocks" blocks "Verify" ;;
    esac
done
mk_spec aaa "Tier 2 (Feature) | Tier 3 (Critical)" Approved Verify
set_field specs/demo/handoff.md "Current Phase" Verify
gate
skip_ok() { blocks "audit demo" && grep -Fq "WARN" <<< "$ERR" && grep -Fq "aaa" <<< "$ERR"; }
check "S21.7: one unusable spec is skipped with a warning and the rest are still checked" skip_ok
rm -r specs/aaa

mk_spec aab "Tier 2" Approved Verify
unreviewable_ok=1
for baseline in none missing-commit snapshot; do # no baseline, unresolvable, and no changes since the baseline
    set_field specs/aab/spec.md "Baseline Commit" "$baseline"
    if [ "$baseline" = snapshot ]; then
        tree="$(export GIT_INDEX_FILE="$TMP/snapshot-index"; git add -A && git write-tree)"
        git branch -f snapshot "$(git commit-tree "$tree" -m snapshot)"
    fi
    gate
    { blocks "audit demo" && grep -Fq "skipped aab" <<< "$ERR"; } || { unreviewable_ok=0; printf 'not skipped: %s\n' "$baseline" >&2; }
done
check "S21.7: a spec in Verify whose diff cannot be built is skipped with a warning" test "$unreviewable_ok" -eq 1
rm -r specs/aab
git branch -qD snapshot

# --- S21.7: an outage pauses the requests for one hour ---
PAUSE=.git/ai-workflow/reviews/demo/audit.unavailable
MOCK_VERDICT="" review audit demo --evidence "$TMP/ev"
gate
pause_ok() { silent && grep -Fq "WARN" <<< "$ERR" && grep -Fq "without a verdict" <<< "$ERR"; }
check "S21.7: after an attempt without a verdict the gate warns instead of blocking" pause_ok
touch -d '2 hours ago' "$PAUSE" 2>/dev/null || touch -t 202001010000 "$PAUSE"
gate; check "S21.7: the review is requested again after the pause" blocks "audit demo"

MOCK_VERDICT=FAIL review audit demo --evidence "$TMP/ev"
check "S21.7: a completed review ends the pause" test ! -e "$PAUSE"
gate; check "S22.3b: a current FAIL does not block a session that does not own the spec" silent
set_field specs/demo/handoff.md "Current Phase" Complete
gate; check "S21.7: Complete after FAIL blocks" blocks "Verify"
mv .git/ai-workflow "$TMP/state"
gate; check "S21.7: a clone with a committed FAIL still blocks Complete" blocks "Verify"
cp specs/demo/handoff.md "$TMP/handoff-parts"
printf '| audit-r9-security | reviewer/security-audit@v2 | - | m | - | PASS |\n' >> specs/demo/handoff.md
gate; check "S32.2f: the PASS of a specialist does not make a clone accept a FAIL" blocks "Verify"
cp "$TMP/handoff-parts" specs/demo/handoff.md
mv "$TMP/state" .git/ai-workflow
MOCK_VERDICT="" review audit demo --evidence "$TMP/ev"
rm .git/ai-workflow/reviews/demo/audit.json
gate; check "S21.7: an attempt without a verdict does not count as an audit" blocks "Verify"

# --- S21.8: closure ---
AI_WORKFLOW_ENGRAM=off MOCK_VERDICT=PASS review audit demo --evidence "$TMP/ev"
sed -i 's/^## 1. Objective$/&\n\nShip the probe objective./' specs/demo/spec.md
sed -i 's/^| `2[^|]*` | `-` | `-` | `-` | `-` |$/| 2026-12-15 | Claude | Keep it simple | Fewer parts | S1 |/' specs/demo/handoff.md
: > "$ENGRAM_CALLS"
AI_WORKFLOW_ENGRAM=off gate
off_ok() { silent && [ ! -s "$ENGRAM_CALLS" ] && [ ! -e .git/ai-workflow/reviews/demo/closure.saved ]; }
check "S21.8: AI_WORKFLOW_ENGRAM=off leaves the closure pending" off_ok
start=$SECONDS
MOCK_HANG=1 gate
hang_ok() { silent && [ $((SECONDS - start)) -le 7 ] && grep -Fq "ENGRAM_SYNC_SKIPPED" <<< "$ERR" && [ ! -e .git/ai-workflow/reviews/demo/closure.saved ]; }
check "S21.8: a hanging engram is cut off and the closure stays pending" hang_ok
gate
closure_ok() {
    silent && grep -Fxq "sdlc/demo/closure" "$ENGRAM_CALLS" && grep -Fq "Ship the probe objective." "$ENGRAM_CALLS" \
        && grep -Fq "Keep it simple" "$ENGRAM_CALLS" && [ -e .git/ai-workflow/reviews/demo/closure.saved ]
}
check "S21.8: the first Complete with PASS saves objective and decisions" closure_ok

# One closure that cannot be recorded must not hide the others.
mk_spec aac "Tier 2" Approved Complete
AI_WORKFLOW_ENGRAM=off MOCK_VERDICT=PASS review audit aac --evidence "$TMP/ev"
rm .git/ai-workflow/reviews/demo/closure.saved
ln -s missing/target .git/ai-workflow/reviews/aac/closure.saved # exists() is false and touch() fails
gate
isolated_ok() { silent && grep -Fq "closure of aac skipped" <<< "$ERR" && [ -e .git/ai-workflow/reviews/demo/closure.saved ]; }
check "S21.8: one failing closure does not hide the others" isolated_ok
rm -r specs/aac .git/ai-workflow/reviews/aac

git add -A && git commit -qm done && printf 'unrelated\n' >> app.txt
: > "$ENGRAM_CALLS"
gate
again_ok() { silent && [ ! -s "$ENGRAM_CALLS" ]; }
check "S21.7/8: later unrelated changes neither reopen a finished spec nor save again" again_ok
rm -rf .git/ai-workflow
gate; check "S21.7: a clone accepts the committed PASS" silent

# --- S21.7: timing ---
for i in $(seq 50); do cp -R specs/demo "specs/perf-$i"; done
set_field specs/perf-9/handoff.md "Current Phase" Verify
ms="$(python3 - "$GATE" "$R" << 'PY'
import json, subprocess, sys, time
start = time.monotonic()
subprocess.run([sys.executable, "-B", sys.argv[1]], input=json.dumps({"cwd": sys.argv[2]}), text=True, capture_output=True)
print(int((time.monotonic() - start) * 1000))
PY
)"
check "S21.7: 50 specs are checked in under 1 second (${ms} ms)" test "$ms" -lt 1000
rm -rf specs/perf-*

# --- S21.9: reminder for commits without saved knowledge ---
git checkout -q -- . && rm -rf .git/ai-workflow
T="$TMP/transcript.jsonl"
n=0
call() { # call <tool> <command> [is_error]
    n=$((n + 1))
    jq -cn --arg id "t$n" --arg name "$1" --arg cmd "$2" '{type:"assistant",message:{content:[{type:"tool_use",id:$id,name:$name,input:{command:$cmd}}]}}' >> "$T"
    jq -cn --arg id "t$n" --argjson e "${3:-false}" '{type:"user",message:{content:[{type:"tool_result",tool_use_id:$id,is_error:$e}]}}' >> "$T"
}
sess() { gate "$(jq -cn --arg t "$T" --arg s "$1" '{transcript_path:$t,session_id:$s}')"; }
commit_cmd='git add -A && git -c user.name=x commit -m "fix: y"'

: > "$T"; call Bash "$commit_cmd"
sess s0; check "S21.9: repositories outside the workflow are not reminded" silent
printf '# Rules\n\n## High-Risk Surfaces\n' > AGENTS.md
sess s1; check "S21.9: a commit without saved knowledge blocks once" blocks "mem_save"
check "S21.9: the reminder tells Claude not to retry a blocked save" blocks "do not retry"
check "S25.3b: the reminder names the memory adapter as the single fallback" blocks "ai-workflow memory save"
sess s1; check "S21.9: the same session is not reminded twice" silent
sess s2; check "S21.9: another session is reminded" blocks "mem_save"
rm AGENTS.md && touch .ai-workflow.yml
sess s3; check "S21.9: .ai-workflow.yml also marks a workflow repository" blocks "mem_save"
: > "$T"; call Bash "$commit_cmd"; call Bash "printf x | ai-workflow memory save --topic t --title t"
sess a1; check "S25.3a: the memory adapter after a commit counts as a save" silent

quiet_ok=1
quiet() { if ! silent; then quiet_ok=0; echo "not silent: $1 ($OUT)" >&2; fi; }
: > "$T"; call Bash "$commit_cmd"; call mcp__engram__mem_save ""; sess q1; quiet "mem_save after the commit"
: > "$T"; call Bash "$commit_cmd"; call mcp__plugin_engram_engram__mem_session_summary ""; sess q2; quiet "session summary"
: > "$T"; call Bash "$commit_cmd"; call Bash "engram save t c"; sess q3; quiet "engram CLI"
: > "$T"; call Bash "$commit_cmd" true; sess q4; quiet "failed commit"
: > "$T"; call Bash "git log --grep commit"; sess q5; quiet "not a commit"
: > "$T"; call Bash "$commit_cmd"
gate "$(jq -cn --arg t "$T" '{transcript_path:$t}')"; quiet "missing session_id"
gate '{"session_id":"q6","transcript_path":"/nonexistent"}'; quiet "missing transcript"
AI_WORKFLOW_ENGRAM=off sess q7; quiet "engram off"
printf 'not json\n[]\n{"message":5}\n' > "$T"; sess q8; quiet "unknown format"
: > "$T"; call Bash "$commit_cmd"
mv .git/ai-workflow/sessions "$TMP/sessions" && : > .git/ai-workflow/sessions
sess q9; quiet "unwritable marker"
rm .git/ai-workflow/sessions && mv "$TMP/sessions" .git/ai-workflow/sessions
check "S21.9: saved, failed, unrelated, unknown, unwritable and disabled cases stay silent" test "$quiet_ok" -eq 1

# Option lists must not make the commit pattern backtrack exponentially.
match="$(timeout 10 python3 -B - "$REPO_ROOT" << 'PY'
import sys
sys.path.insert(0, sys.argv[1] + "/bin/lib")
from review_gate import GIT_COMMIT_RE as r
slow = ["git" + " --long-option" * 60 + " x", "git" + " -c -c" * 60 + " x", "git" + " -c --a" * 60 + " x"]
yes = ["git commit", "git -C /r commit -m x", "git -c a.b=c --no-pager commit", "git --git-dir=/x/.git commit", "git -p commit"]
no = ["git log --grep commit", "git status && echo commit", "gitcommit"]
print(not any(r.search(s) for s in slow + no) and all(r.search(s) for s in yes))
PY
)" || true
check "S21.9: the commit pattern is linear and keeps its matches" test "$match" = True

# --- S28.1: only a save whose first result reports success counts ---
# <id> is a JSON value, so that invalid ids can be written. AS=api-request-blob writes a replayed record.
use() { # use <id> <tool> <command>
    jq -cn --argjson id "$1" --arg name "$2" --arg cmd "$3" --arg as "${AS:-assistant}" \
        '{type:$as,message:{content:[{type:"tool_use",id:$id,name:$name,input:{command:$cmd}}]}}' >> "$T"
}
result() { # result <id> <is_error|none>
    jq -cn --argjson id "$1" --arg e "$2" --arg as "${AS:-user}" \
        '{type:$as,message:{content:[{type:"tool_result",tool_use_id:$id} + (if $e == "none" then {} else {is_error:($e == "true")} end)]}}' >> "$T"
}
committed() { : > "$T"; use '"c1"' Bash "$commit_cmd"; result '"c1"' false; }
save=mcp__engram__mem_save

i=0
while IFS='|' read -r tool cmd; do
    i=$((i + 1))
    : > "$T"; call Bash "$commit_cmd"; call "$tool" "$cmd" true
    sess "f$i"; check "S28.1a: a failed save does not count ($tool $cmd)" blocks "mem_save"
done << 'KINDS'
mcp__engram__mem_save|
mcp__plugin_engram_engram__mem_session_summary|
Bash|engram save t c
Bash|printf x | ai-workflow memory save --topic t --title t
KINDS
check "S28.1a: every save kind was tested" test "$i" -eq 4

committed; use '"s1"' "$save" ""
sess g1; check "S28.1c: a save without a result does not count" blocks "mem_save"
committed; use '"s1"' "$save" ""; result '"s1"' true; use '"s2"' "$save" ""; result '"s2"' false
sess g2; check "S28.1d: a successful save after a failed one counts" silent
committed; use '"s1"' "$save" ""; result '"s1"' none
sess g3; check "S28.1e: a result without is_error is a success" silent

for order in "c1 s1" "s1 c1"; do
    read -r first second <<< "$order"
    : > "$T"; use '"c1"' Bash "$commit_cmd"; use '"s1"' "$save" ""; result "\"$first\"" false; result "\"$second\"" false
    sess "h-$first"; check "S28.1f: commit then save is saved (results: $order)" silent
    : > "$T"; use '"s1"' "$save" ""; use '"c1"' Bash "$commit_cmd"; result "\"$first\"" false; result "\"$second\"" false
    sess "i-$first"; check "S28.1f: save then commit is unsaved (results: $order)" blocks "mem_save"
done
# Late results of older calls must not lower the last commit or save number.
: > "$T"; use '"c1"' Bash "$commit_cmd"; use '"s1"' "$save" ""; use '"c2"' Bash "$commit_cmd"
result '"c2"' false; result '"s1"' false; result '"c1"' false
sess i1; check "S28.1f: a late result of an older commit keeps the newer commit unsaved" blocks "mem_save"
: > "$T"; use '"s1"' "$save" ""; use '"c1"' Bash "$commit_cmd"; use '"s2"' "$save" ""
result '"s2"' false; result '"c1"' false; result '"s1"' false
sess i2; check "S28.1f: a late result of an older save keeps the newer save" silent

replay() { AS=api-request-blob use '"c1"' Bash "$commit_cmd"; AS=api-request-blob result '"c1"' false; AS=api-request-blob use '"s1"' "$save" ""; }
committed; use '"s1"' "$save" ""; result '"s1"' false; replay
sess j1; check "S28.1g: replayed records do not undo a save" silent
committed; use '"s1"' "$save" ""; result '"s1"' true; replay
sess j2; check "S28.1g: replayed records do not hide a failed save" blocks "mem_save"
AS=api-request-blob result '"s1"' none
sess j3; check "S28.1g: a repeated result without an error does not turn a failed save into a success" blocks "mem_save"

i=0
for id in null '""' 5 '[]' '{}'; do
    i=$((i + 1))
    committed; use "$id" "$save" ""; result "$id" false
    sess "k$i"; check "S28.1h: a save with the invalid id $id does not count" blocks "mem_save"
done
committed
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"mcp__engram__mem_save","input":{}}]}}' \
    '{"type":"user","message":{"content":[{"type":"tool_result","is_error":false}]}}' >> "$T"
sess k0; check "S28.1h: a save without an id does not count" blocks "mem_save"

: > "$T"; call mcp__engram__mem_save ""; call Bash "$commit_cmd"
sess r1; check "S21.9: a save before the last commit does not count" blocks "mem_save"
MARKS="$R/.git/ai-workflow/sessions"
touch -d '40 days ago' "$MARKS/old" 2>/dev/null || touch -t 202001010000 "$MARKS/old"
sess r2
check "S21.9: markers older than 30 days are removed" test ! -e "$MARKS/old"
mkdir -p .git/ai-workflow/reviews/demo
printf '{"schema_version":1,"slug":"demo","kind":"audit","content_sha256":"x","verdict":"PASS","round":1,"failed_rounds":0}' > .git/ai-workflow/reviews/demo/audit.json
sess r3; check "S21.9: a closure saved in the same stop counts as saved knowledge" silent
set_field specs/demo/handoff.md "Current Phase" Verify
sess r4; check "S21.7: a due review comes before the reminder" blocks "review audit demo"

# --- S22.2: both agents, and reviewers from the other vendor ---
rm -rf .git/ai-workflow specs/demo .ai-workflow.yml "$ENGRAM_CALLS"
: > "$ENGRAM_CALLS"
author() { # author <slug> <value> ; sets the Author Agent line
    sed -i '/Author Agent/d; s/^- \*\*Current Phase:.*/&\n- **Author Agent:** `'"$2"'`/' "specs/$1/handoff.md"
}
mk_spec two "Tier 3" Draft Challenge
author two -

bad_ok=1
for args in "--agent" "--agent gemini" "--agent=gpt" "--agnt claude" "--agent claude extra" "-h" \
    "claude" "antigravity" "--agent=claude extra" "--agent=antigravity --bogus" "--agent=" "extra --agent claude"; do
    RC=0
    OUT="$(printf '{"cwd":"%s"}' "$R" | python3 -B "$GATE" $args 2>"$TMP/err")" || RC=$?
    { silent && [ "$(grep -c WARN "$TMP/err")" -eq 1 ]; } || { bad_ok=0; echo "'$args' rc=$RC out=$OUT" >&2; }
done
check "S22.2a: an invalid --agent warns once, exits 0 and prints nothing" test "$bad_ok" -eq 1
RC=0
OUT="$(printf '{"cwd":"%s"}' "$R" | python3 -B "$GATE" --agent=antigravity 2>/dev/null)" || RC=$?
check "S22.2a: --agent=<name> is accepted" continues "challenge two"

neutral() { ! jq -r '.reason // ""' <<< "$OUT" | grep -Eiq 'gemini|claude|antigravity|agy|vendor'; } # the reason names no vendor
gate; check "S31.6a: without an author, Claude asks for --reviewer auto" blocks "ai-workflow review challenge two --reviewer auto"
gate_ag; check "S31.6a: so does Antigravity" continues "ai-workflow review challenge two --reviewer auto"
check "S31.6a: the challenge reason names no vendor" neutral
AI_WORKFLOW_REVIEWER=gemini gate_ag
check "S31.6a: the environment does not change the command" continues "--reviewer auto"

ag_bad=""
ag_quiet() { allowed || ag_bad="$ag_bad [$1: rc=$RC $OUT]"; }
gate_ag '{"continuationActive":true}'; ag_quiet "continuation"
gate_ag '{"terminationReason":"ERROR"}'; ag_quiet "terminationReason"
gate_ag '{"fullyIdle":false}'; ag_quiet "not idle"
AI_WORKFLOW_DELEGATED=1 gate_ag; ag_quiet "delegated"
AI_WORKFLOW_REVIEW_GATE=off gate_ag; ag_quiet "off"
gate_ag "{\"cwd\":\"$TMP\"}"; ag_quiet "not a repository"
for input in 'not json' '[]' ''; do
    RC=0; OUT="$(printf '%s' "$input" | python3 -B "$GATE" --agent antigravity 2>/dev/null)" || RC=$?; ag_quiet "stdin '$input'"
done
check "S22.2a: Antigravity always gets a strict decision when it may stop${ag_bad}" test -z "$ag_bad"
ws_ok=1
gate_ag "{\"cwd\":null,\"workspacePaths\":[\"\",5,\"$R\"],\"terminationReason\":\"\",\"fullyIdle\":null}"
continues "challenge two" || ws_ok=0
gate_ag "{\"cwd\":\"\",\"workspacePaths\":\"$R\"}"
allowed || ws_ok=0
check "S22.2b: the repository comes from cwd or the first workspace path" test "$ws_ok" -eq 1

author_bad=""
for name in claude antigravity; do
    author two "$name"
    gate; blocks "--reviewer auto" || author_bad="$author_bad [$name in Claude]"
    gate_ag; continues "--reviewer auto" || author_bad="$author_bad [$name in Antigravity]"
done
check "S31.6a: both agents ask for --reviewer auto, whoever the author is${author_bad}" test -z "$author_bad"
MOCK_VERDICT=READY review challenge two --reviewer gemini
author two antigravity
gate; check "S31.6b: a same-vendor READY is accepted without a warning" test "$RC:$OUT:$ERR" = "0::"
MOCK_VERDICT=READY review challenge two --reviewer claude
ready_ok=1
gate; silent || ready_ok=0
gate_ag; allowed || ready_ok=0
check "S22.2b: READY from the other vendor satisfies both agents" test "$ready_ok" -eq 1
printf '{"schema_version":1,"session_sha256":"x","agent":"claude","updated":1}' > .git/ai-workflow/reviews/two/session-owner.json
gate
owner_warns() { silent && [ "$(grep -c 'WARN.*two.*Author Agent' <<< "$ERR")" -eq 1 ]; }
check "S22.2b: an author that does not match the session owner is reported" owner_warns
author two robot
gate; check "S22.2b: an invalid author skips the spec with one warning" owner_warns
rm .git/ai-workflow/reviews/two/session-owner.json

# Finished specs stay finished in both agents, whoever reviewed them.
set_field specs/two/spec.md Status Approved
set_field specs/two/handoff.md "Current Phase" Verify
author two antigravity
gate; check "S31.6a: the Verify reason asks for an audit" blocks "have no audit"
check "S31.6a: the Verify reason names no vendor" neutral
gate; check "S31.6a: the Verify reason includes --reviewer auto" blocks "ai-workflow review audit two --run-verify --reviewer auto"
complete_bad=""
for pair in claude:gemini antigravity:claude; do
    author two "${pair%%:*}"
    set_field specs/two/handoff.md "Current Phase" Verify
    rm -rf .git/ai-workflow
    set_field specs/two/handoff.md "Current Phase" Complete
    sed -i '/^| audit-r/d' specs/two/handoff.md
    gate; { blocks "its audit has not passed" && neutral; } || complete_bad="$complete_bad [unverified ${pair##*:}: $OUT]"
    MOCK_VERDICT=PASS AI_WORKFLOW_ENGRAM=off review audit two --evidence "$TMP/ev" --reviewer "${pair##*:}"
    for state in receipt clone; do
        [ "$state" = receipt ] || rm -rf .git/ai-workflow
        AI_WORKFLOW_ENGRAM=off gate; silent || complete_bad="$complete_bad [${pair##*:} $state in Claude]"
        AI_WORKFLOW_ENGRAM=off gate_ag; allowed || complete_bad="$complete_bad [${pair##*:} $state in Antigravity]"
    done
done
check "S22.2b: Complete accepts a PASS from either reviewer in both agents${complete_bad}" test -z "$complete_bad"

MOCK_VERDICT=PASS AI_WORKFLOW_ENGRAM=off review audit two --evidence "$TMP/ev" --reviewer claude
: > "$ENGRAM_CALLS"
gate_ag
claude_closure() { allowed && grep -Fq "Completed spec two; Claude audit PASS." "$ENGRAM_CALLS"; }
check "S22.1c: Antigravity saves the closure and attributes it to the reviewer" claude_closure

# --- S31.6b: an own-vendor audit of a Tier 3 spec waits for the human ---
author two claude
MOCK_VERDICT=PASS AI_WORKFLOW_ENGRAM=off review audit two --evidence "$TMP/ev" --reviewer claude
rm -f .git/ai-workflow/reviews/two/closure.saved
: > "$ENGRAM_CALLS"
unconfirmed() { # one warning that names the command, and no closure
    [ "$(grep -c WARN <<< "$ERR")" -eq 1 ] && grep -Fq "ai-workflow review confirm two --force-same-vendor" <<< "$ERR" \
        && [ ! -s "$ENGRAM_CALLS" ] && [ ! -e .git/ai-workflow/reviews/two/closure.saved ]
}
wait_bad=""
for phase in Verify Complete; do
    set_field specs/two/handoff.md "Current Phase" "$phase"
    gate; { silent && unconfirmed; } || wait_bad="$wait_bad [$phase in Claude: $OUT $ERR]"
    gate_ag; { allowed && unconfirmed; } || wait_bad="$wait_bad [$phase in Antigravity: $OUT $ERR]"
done
check "S31.6b: an unconfirmed own-vendor audit warns once, does not block and saves no closure${wait_bad}" test -z "$wait_bad"
"$AI_WF" review confirm two --force-same-vendor >/dev/null 2>&1 || true
gate; check "S31.6b: after the confirmation the closure is saved without a warning" \
    test "$RC:$OUT:$ERR:$(grep -c 'Completed spec two; Claude audit PASS' "$ENGRAM_CALLS")" = "0:::1"
set_field specs/two/spec.md Tier "Tier 2"
set_field specs/two/handoff.md "Current Phase" Verify
MOCK_VERDICT=PASS AI_WORKFLOW_ENGRAM=off review audit two --evidence "$TMP/ev" --reviewer claude
gate; check "S31.6b: an own-vendor Tier 2 audit needs no confirmation" test "$RC:$OUT:$ERR" = "0::"
set_field specs/two/spec.md Tier "Tier 3"
set_field specs/two/handoff.md "Current Phase" Complete
author two antigravity
touch .ai-workflow.yml
: > "$T"; call Bash "$commit_cmd"
gate_ag "$(jq -cn --arg t "$T" '{transcript_path:$t,conversationId:"ag1"}')"
check "S22.2b: Antigravity does not get the transcript reminder" allowed

# --- S22.3a/b: Build gate, for the session that owns the spec ---
rm -rf .git/ai-workflow specs/two .ai-workflow.yml
mk_spec bld "Tier 2" Approved Build
git add -A && git commit -qm "build fixture"
BT=specs/bld/tasks.md
GS=.git/ai-workflow/gate-state
sha() { printf '%s' "$1" | sha256sum | cut -d' ' -f1; }
own() { # own <slug> <session> <agent>
    mkdir -p ".git/ai-workflow/reviews/$1"
    printf '{"schema_version":1,"session_sha256":"%s","agent":"%s","updated":1}' "$(sha "$2")" "$3" > ".git/ai-workflow/reviews/$1/session-owner.json"
}
turn() { gate "$(jq -cn --arg s "$1" '{session_id:$s}')"; }          # a stop that ends a new user turn
task() { printf '### %s\n- **Route:** `%s`\n- **Status:** %s\n\n' "$1" "${3:-worker}" "$2"; }
tasks() { printf '# Tasks\n\n## Task Breakdown\n\n' > "$BT"; cat >> "$BT"; rm -rf "$GS"; } # also forgets the last request

parse_bad=""
expect() { # expect <label> <"pending IDs" | verify | silent> [text expected on stderr]
    turn own1
    case "$2" in
        verify) blocks "Every task of spec bld" || parse_bad="$parse_bad [$1: $OUT $ERR]" ;;
        silent) silent || parse_bad="$parse_bad [$1: $OUT]" ;;
        *) blocks "pending tasks: $2. " || parse_bad="$parse_bad [$1: $OUT $ERR]" ;;
    esac
    if [ -n "${3:-}" ]; then
        grep -Fq "$3" <<< "$ERR" || parse_bad="$parse_bad [$1: no '$3' in '$ERR']"
    elif [ -n "$ERR" ]; then
        parse_bad="$parse_bad [$1: unexpected '$ERR']"
    fi
}
own bld own1 claude
{ task '`T1`: First' '`[ ] pending`'; task 'T1a - Second' 'in progress'; task '`T2` — Third' '[ ] todo'; task 'T3. Fourth' ''; task 'T4' '[ ] pending'
  printf '### Notes\ntext\n### Background for v2 users\n- **Status:** x\n'; } | tasks
expect "heading forms" "T1, T1a, T2, T3, T4"
{ task 'T1: a' '`[x] done`'; task 'T2: b' 'Done.'; task 'T3: c' '[ ] COMPLETED'; task 'T4: d' 'skipped (no need)'; task 'T5: e' '[X]'; } | tasks
expect "done forms" verify
{ task 'T1: a' '[x] done'; task 'T2: b' '[ ] pending' '`human-only`'; task 'T3: c' 'blocked' 'Human-Only *(later)*'; } | tasks
expect "only human tasks left" verify
{ task 'T1: a' '[ ] pending' 'worker, not human-only'; } | tasks
expect "human-only must come first" "T1"
{ task 'T1: a' '[x] done'; task 'T2: b' '`[ ] blocked`'; task 'T3: c' '[!] waiting'; } | tasks
expect "blocked" silent "blocked tasks need the user: T2, T3"
{ task 'T1: a' '[!]'; task 'T2: b' '[ ] pending'; } | tasks
expect "pending next to blocked" "T2"
{ task 'T1: a' '[x] done'; printf '### Task 2: b\n- **Status:** [x] done\n'; } | tasks
expect "malformed ID" silent "### Task 2: b"
{ task 'T1: a' '[x] done'; printf '### T2 b\n- **Status:** [x] done\n'; } | tasks
expect "no separator" silent "### T2 b"
{ task 'T1: a' '[x] done'; printf '### T2: b\n\n## Other\n- **Status:** [x] done\n'; } | tasks
expect "no status" silent "### T2: b"
{ task 'T1: a' '[ ] pending'; printf '### Task 2: b\n'; } | tasks
expect "pending next to malformed" "T1" "### Task 2: b"
printf -- '- [x] one\n- [ ] two\n  - [ ] nested\n## Later\n- [ ] other\n' | tasks
expect "checklist" "two"
printf -- '- [x] one\n- [X] two\n## Later\n- [ ] other\n' | tasks
expect "finished checklist" verify
printf -- '- [ ] loose\n' > "$BT"; rm -rf "$GS"
expect "checklist without the heading" "loose"
printf 'nothing\n' | tasks
expect "no tasks" silent "no readable tasks"
check "S22.3a: tasks.md parsing${parse_bad}" test -z "$parse_bad"

{ task 'T1: a' '[ ] pending'; task 'T2: b' '[ ] pending'; } | tasks
turn other; check "S22.3b: another session is not disturbed" silent
gate; check "S22.3b: a stop without a session is not disturbed" silent
gate_ag '{"conversationId":"own1"}'; check "S22.3b: the other agent is not disturbed" allowed
own bld own1 antigravity
gate_ag '{"conversationId":"own1"}'; check "S22.3b: the owner can be an Antigravity session" continues "pending tasks: T1, T2. "
own bld own1 claude; rm -rf "$GS"
turn own1; check "S22.3b: the owner is told how to pause" blocks "If the user asked you to pause"
state_ok() {
    [ "$(python3 -c 'import os,sys; print(*(oct(os.stat(p).st_mode & 0o777) for p in sys.argv[1:]))' "$GS" "$GS/$(sha own1).json")" = "0o700 0o600" ] \
        && jq -e '.count == 1 and .last_fp == null and (.last_build_fp | startswith("bld:build:"))' "$GS/$(sha own1).json" >/dev/null
}
check "S22.3b: the request is stored per session, readable only by the user" state_ok
turn own1; check "S22.3b: a pause turn without progress may stop" silent
turn own1; check "S22.3b: and so may the next one" silent
git commit -q --allow-empty -m slice
turn own1; check "S22.3b: a new commit is progress" blocks "pending tasks: T1, T2. "
sed -i '0,/\[ \] pending/s//[x] done/' "$BT"
turn own1; check "S22.3b: a finished task is progress" blocks "pending tasks: T2. "
sed -i 's/\[ \] pending/[x] done/' "$BT"
turn own1; check "S22.3/S26.6a: finishing the tasks leads to Verify" blocks "ai-workflow spec phase bld Verify"
check "S31.6a: the end of the build asks for --reviewer auto" blocks "--reviewer auto"
check "S31.6a: and names no vendor" neutral
turn own1; check "S22.3b: the move to Verify is requested once" silent
touch -d '40 days ago' "$GS/old.json" 2>/dev/null || touch -t 202001010000 "$GS/old.json"
git commit -q --allow-empty -m more
turn own1; check "S22.3b: session states older than 30 days are removed" test ! -e "$GS/old.json"
sed -i '/Review Gate/d' specs/bld/spec.md; git commit -q --allow-empty -m legacy
turn own1; check "S22.3: specs without Review Gate are never gated in Build" silent

# --- S22.3b/c: progress within one turn ---
go_on() { gate "$(jq -cn --arg s "$1" '{session_id:$s,stop_hook_active:true}')"; } # a stop after a blocked stop
rm -rf .git/ai-workflow specs/bld
mk_spec loop "Tier 3" Draft Challenge
author loop claude
git add -A && git commit -qm "loop fixture"
export AI_WORKFLOW_ENGRAM=off
LT=specs/loop/tasks.md
own loop own1 claude
turn own1; check "S22.3b: the first stop asks for the challenge" blocks "ai-workflow review challenge loop"
run_state() { jq -e --argjson n "$1" --arg k "loop:$2:" '.count == $n and (.last_fp | startswith($k))' "$GS/$(sha own1).json" >/dev/null; }
check "S22.3b: the request is stored with a count of 1" run_state 1 challenge-run
go_on own1; check "S22.3b: the same request without progress lets the agent stop" silent
MOCK_VERDICT=NOT_READY review challenge loop --reviewer claude # S31.6c: from the author's own vendor
go_on own1; check "S22.3: NOT_READY asks the owner for fixes in the same turn" blocks "returned NOT_READY (failed round 1 of 3)"
check "S31.6a: the fixes are reviewed with --reviewer auto" blocks "--reviewer auto"
check "S31.6a: the request for fixes names no vendor" neutral
check "S22.3: the request for challenge fixes keeps approval human" blocks "Do not change Status"
check "S22.3: the request for fixes allows a pause" blocks "If the user asked you to pause"
check "S22.3b: the second request of the turn is counted" run_state 2 challenge-fix
go_on own1; check "S22.3b: no fix, no second request" silent
turn own1; check "S22.3b: a new turn asks again" blocks "returned NOT_READY"
turn other; check "S22.3b: fixes are not asked from another session" silent
gate_ag '{"conversationId":"own1"}'; check "S22.3b: fixes are not asked from the other agent" allowed
printf 'fix\n' >> "$LT"
go_on own1; check "S22.3: fixed content asks for another challenge in the same turn" blocks "ai-workflow review challenge loop"
MOCK_VERDICT=READY review challenge loop
go_on own1; check "S22.3c: READY waits for the human" silent
turn own1; check "S22.3c: READY waits for the human in new turns too" silent

set_field specs/loop/spec.md Status Approved
set_field specs/loop/handoff.md "Current Phase" Verify
printf 'change\n' >> app.txt
turn own1; check "S22.3: Verify asks for the audit" blocks "ai-workflow review audit loop"
MOCK_VERDICT=FAIL review audit loop --evidence "$TMP/ev"
go_on own1; check "S22.3: FAIL asks the owner for fixes in the same turn" blocks "returned FAIL (failed round 1 of 3)"
check "S31.6a: the audit fixes are reviewed with --reviewer auto" blocks "--reviewer auto"
check "S31.6a: the request for audit fixes names no vendor" neutral
turn other; check "S22.3b: audit fixes are not asked from another session" silent
printf 'fix\n' >> app.txt
go_on own1; check "S22.3: fixed code asks for another audit in the same turn" blocks "ai-workflow review audit loop"
for _ in 1 2; do MOCK_VERDICT=FAIL review audit loop --evidence "$TMP/ev"; done
turn own1
fix_limit_ok() { silent && grep -Fq "round limit reached" <<< "$ERR"; }
check "S22.3c: the third failed round goes to the human" fix_limit_ok
rm .git/ai-workflow/reviews/loop/audit.json

turn own1
cap=1
while [ "$cap" -lt 20 ]; do
    printf 'again\n' >> app.txt
    go_on own1
    blocks "review audit loop" || break
    cap=$((cap + 1))
done
check "S22.3b: one turn is continued at most 8 times (${cap})" test "$cap" -eq 8
turn own1; check "S22.3b: a new turn starts a new count" blocks "review audit loop"

# Build and reviews share the turn: finishing the last task leads to the audit without a new user turn.
set_field specs/loop/handoff.md "Current Phase" Build
{ printf '# Tasks\n\n## Task Breakdown\n\n'; task '`T1`: a' '[ ] pending'; } > "$LT"
sed -i 's/^- \*\*Route:.*/&\n- **Covers Spec IDs:** `S1.1`\n- **Verification Command:** `true`/' "$LT"
turn own1; go_on own1; check "S22.3b: an idle Build continuation may stop" silent
sed -i 's/\[ \] pending/[x] done/' "$LT"
go_on own1; check "S22.3: a finished Build continues to Verify in the same turn" blocks "ai-workflow spec phase loop Verify"
set_field specs/loop/handoff.md "Current Phase" Verify
go_on own1; check "S22.3: and then to the audit" blocks "review audit loop"

# Session state that cannot be used never traps the session.
printf 'x\n' >> app.txt
safe_bad=""
safe() { silent || safe_bad="$safe_bad [$1: $OUT]"; }
gate '{"stop_hook_active":true}'; safe "no session"
go_on fresh; blocks "review audit loop" || safe_bad="$safe_bad [a first request during a continuation]"
for broken in '{' '[]' '{"count":"1","last_fp":null,"last_build_fp":null}' '{"count":1}'; do
    printf '%s' "$broken" > "$GS/$(sha own1).json"
    go_on own1; safe "state $broken"
done
turn own1; blocks "review audit loop" || safe_bad="$safe_bad [a new turn replaces a broken state]"
rm -rf "$GS" && : > "$GS"
turn own1
{ blocks "review audit loop" && grep -Fq "WARN" <<< "$ERR"; } || safe_bad="$safe_bad [unwritable state on a new turn: $OUT $ERR]"
go_on own1; safe "unwritable state on a continuation"
rm "$GS"
check "S22.3b: missing sessions and unusable state let the agent stop${safe_bad}" test -z "$safe_bad"

# Closures and the reminder also run when a continuation ends.
unset AI_WORKFLOW_ENGRAM
MOCK_VERDICT=PASS AI_WORKFLOW_ENGRAM=off review audit loop --evidence "$TMP/ev"
set_field specs/loop/handoff.md "Current Phase" Complete
: > "$ENGRAM_CALLS"
go_on own1
late_closure() { silent && grep -Fxq "sdlc/loop/closure" "$ENGRAM_CALLS"; }
check "S22.3b: a spec completed during a continuation is saved at once" late_closure
touch .ai-workflow.yml
: > "$T"; call Bash "$commit_cmd"
remind() { gate "$(jq -cn --arg t "$T" --arg s "$1" '{transcript_path:$t,session_id:$s,stop_hook_active:true}')"; }
mkdir -p "$GS"
printf '{"count":8,"last_fp":"x","last_build_fp":null}' > "$GS/$(sha rem1).json"
remind rem1; check "S22.3b: the reminder respects the limit of the turn" silent
printf '{"count":7,"last_fp":"x","last_build_fp":null}' > "$GS/$(sha rem1).json"
remind rem1; check "S22.3b: the reminder also runs on a continuation" blocks "mem_save"
remind rem1; check "S22.3b: and only once per session" silent

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
