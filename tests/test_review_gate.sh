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
cat > "$TMP/bin/agy" << 'MOCK'
#!/usr/bin/env bash
jq -cn --arg r "$MOCK_RESPONSE" '{conversation_id:"c",status:"SUCCESS",response:$r}'
MOCK
cat > "$TMP/bin/mock-claude" << 'MOCK'
#!/usr/bin/env bash
jq -cn --arg r "$MOCK_RESPONSE" '{session_id:"c",result:$r}'
MOCK
chmod +x "$TMP/bin/"*
export AI_DELEGATE_CLAUDE_BIN="$TMP/bin/mock-claude"
export PATH="$TMP/bin:$PATH" ENGRAM_CALLS="$TMP/engram-calls" AI_DELEGATE_AGY_BIN="$TMP/bin/agy" MOCK_RESPONSE=""
: > "$ENGRAM_CALLS"

R="$TMP/repo"
git init -q "$R"
cd "$R"
printf 'base\n' > app.txt
git add -A && git commit -qm init
printf 'run ok\n' > "$TMP/ev"

set_field() { sed -i "s#^- \*\*$2:\*\*.*#- **$2:** \`$3\`#" "$1"; }
mk_spec() { # mk_spec <slug> <tier> <status> <phase>
    "$AI_WF" new-spec "$1" >/dev/null
    set_field "specs/$1/spec.md" Tier "$2"
    set_field "specs/$1/spec.md" Status "$3"
    set_field "specs/$1/handoff.md" "Current Phase" "$4"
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

MOCK_RESPONSE="REVIEW_VERDICT: NOT_READY" review challenge demo
gate; check "S21.7: a current NOT_READY receipt lets Claude report findings" silent
printf 'fix\n' >> specs/demo/tasks.md
gate; check "S21.7: editing after NOT_READY makes the challenge due again" blocks "ai-workflow review challenge demo"
MOCK_RESPONSE="REVIEW_VERDICT: NOT_READY" review challenge demo
MOCK_RESPONSE="REVIEW_VERDICT: NOT_READY" review challenge demo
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
        Build) check "S21.7: Build never blocks" silent ;;
        Verify) check "S21.7: Verify blocks with the audit command and mktemp evidence" blocks "ai-workflow review audit demo --evidence"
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
MOCK_RESPONSE="no verdict" review audit demo --evidence "$TMP/ev"
gate
pause_ok() { silent && grep -Fq "WARN" <<< "$ERR" && grep -Fq "without a verdict" <<< "$ERR"; }
check "S21.7: after an attempt without a verdict the gate warns instead of blocking" pause_ok
touch -d '2 hours ago' "$PAUSE" 2>/dev/null || touch -t 202001010000 "$PAUSE"
gate; check "S21.7: the review is requested again after the pause" blocks "audit demo"

MOCK_RESPONSE="REVIEW_VERDICT: FAIL" review audit demo --evidence "$TMP/ev"
check "S21.7: a completed review ends the pause" test ! -e "$PAUSE"
gate; check "S21.7: a current FAIL lets Claude report findings" silent
set_field specs/demo/handoff.md "Current Phase" Complete
gate; check "S21.7: Complete after FAIL blocks" blocks "Verify"
mv .git/ai-workflow "$TMP/state"
gate; check "S21.7: a clone with a committed FAIL still blocks Complete" blocks "Verify"
mv "$TMP/state" .git/ai-workflow
MOCK_RESPONSE="no verdict" review audit demo --evidence "$TMP/ev"
rm .git/ai-workflow/reviews/demo/audit.json
gate; check "S21.7: an attempt without a verdict does not count as an audit" blocks "Verify"

# --- S21.8: closure ---
AI_WORKFLOW_ENGRAM=off MOCK_RESPONSE="REVIEW_VERDICT: PASS" review audit demo --evidence "$TMP/ev"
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
AI_WORKFLOW_ENGRAM=off MOCK_RESPONSE="REVIEW_VERDICT: PASS" review audit aac --evidence "$TMP/ev"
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
sess s1; check "S21.9: the same session is not reminded twice" silent
sess s2; check "S21.9: another session is reminded" blocks "mem_save"
rm AGENTS.md && touch .ai-workflow.yml
sess s3; check "S21.9: .ai-workflow.yml also marks a workflow repository" blocks "mem_save"

quiet_ok=1
quiet() { if ! silent; then quiet_ok=0; echo "not silent: $1 ($OUT)" >&2; fi; }
call mcp__engram__mem_save ""; sess q1; quiet "mem_save after the commit"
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
for args in "--agent" "--agent gemini" "--agent=gpt" "--agnt claude" "--agent claude extra" "-h"; do
    RC=0
    OUT="$(printf '{"cwd":"%s"}' "$R" | python3 -B "$GATE" $args 2>"$TMP/err")" || RC=$?
    { silent && [ "$(grep -c WARN "$TMP/err")" -eq 1 ]; } || { bad_ok=0; echo "'$args' rc=$RC out=$OUT" >&2; }
done
check "S22.2a: an invalid --agent warns once, exits 0 and prints nothing" test "$bad_ok" -eq 1

gate; check "S22.2b: without an author, Claude asks Gemini" blocks "ai-workflow review challenge two --reviewer gemini"
gate_ag; check "S22.2b: without an author, Antigravity asks Claude" continues "ai-workflow review challenge two --reviewer claude"
AI_WORKFLOW_REVIEWER=gemini gate_ag
check "S22.2b: the command names the reviewer even when the environment overrides it" continues "--reviewer claude"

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
for pair in claude:gemini antigravity:claude; do
    author two "${pair%%:*}"
    gate; blocks "--reviewer ${pair##*:}" || author_bad="$author_bad [${pair%%:*} in Claude]"
    gate_ag; continues "--reviewer ${pair##*:}" || author_bad="$author_bad [${pair%%:*} in Antigravity]"
done
check "S22.2b: the author decides the reviewer in both agents${author_bad}" test -z "$author_bad"
MOCK_RESPONSE="REVIEW_VERDICT: READY" review challenge two --reviewer gemini
author two antigravity
gate; check "S22.2b: a same-vendor receipt is not accepted" blocks "--reviewer claude"
MOCK_RESPONSE="REVIEW_VERDICT: READY" review challenge two --reviewer claude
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
gate; check "S22.1c: the Verify reason names the expected reviewer" blocks "no Claude audit"
gate; check "S22.2b: the Verify reason includes --reviewer" blocks "ai-workflow review audit two --evidence <file> --reviewer claude"
complete_bad=""
for pair in claude:gemini antigravity:claude; do
    author two "${pair%%:*}"
    set_field specs/two/handoff.md "Current Phase" Verify
    rm -rf .git/ai-workflow
    set_field specs/two/handoff.md "Current Phase" Complete
    sed -i '/^| audit-r/d' specs/two/handoff.md
    gate; blocks "its $(sed 's/./\U&/' <<< "${pair##*:}") audit has not passed" || complete_bad="$complete_bad [unverified ${pair##*:}: $OUT]"
    MOCK_RESPONSE="REVIEW_VERDICT: PASS" AI_WORKFLOW_ENGRAM=off review audit two --evidence "$TMP/ev" --reviewer "${pair##*:}"
    for state in receipt clone; do
        [ "$state" = receipt ] || rm -rf .git/ai-workflow
        AI_WORKFLOW_ENGRAM=off gate; silent || complete_bad="$complete_bad [${pair##*:} $state in Claude]"
        AI_WORKFLOW_ENGRAM=off gate_ag; allowed || complete_bad="$complete_bad [${pair##*:} $state in Antigravity]"
    done
done
check "S22.2b: Complete accepts a PASS from either reviewer in both agents${complete_bad}" test -z "$complete_bad"

MOCK_RESPONSE="REVIEW_VERDICT: PASS" AI_WORKFLOW_ENGRAM=off review audit two --evidence "$TMP/ev" --reviewer claude
: > "$ENGRAM_CALLS"
gate_ag
claude_closure() { allowed && grep -Fq "Completed spec two; Claude audit PASS." "$ENGRAM_CALLS"; }
check "S22.1c: Antigravity saves the closure and attributes it to the reviewer" claude_closure
touch .ai-workflow.yml
: > "$T"; call Bash "$commit_cmd"
gate_ag "$(jq -cn --arg t "$T" '{transcript_path:$t,conversationId:"ag1"}')"
check "S22.2b: Antigravity does not get the transcript reminder" allowed

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
