#!/usr/bin/env bash
# Spec 021 S21.3–S21.6, Spec 022 S22.1 and Spec 026 S26.2–S26.4: review runner, reviewers, receipts, diffs, secret gate,
# lint gate, structured verdicts and runner-captured evidence (mock CLIs only).
set -euo pipefail
export AI_WORKFLOW_TELEMETRY=off AI_WORKFLOW_ENGRAM=off AI_WORKFLOW_CODEBASE_MEMORY_BIN=off PYTHONDONTWRITEBYTECODE=1
unset AI_WORKFLOW_SPECS_DIR AI_WORKFLOW_PROMPTS_DIR AI_WORKFLOW_ROOT AI_WORKFLOW_REVIEWER AI_WORKFLOW_HOST_AGENT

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
    sed -i "s#^- \*\*$2:\*\*.*#- **$2:** \`$3\`#" "$1"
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

# --- S21.3 / S21.4a / S21.5: challenge ---
cat > "$TMP/verdict" << 'MOCK'
#!/usr/bin/env bash
# Print the structured verdict for MOCK_VERDICT (none when it is empty), with MOCK_CRITERIA for audits.
criteria='[{"id":"S1.1","status":"met","evidence":"app.txt:1"}]'
jq -cn --arg v "${MOCK_VERDICT:-}" --arg s "${MOCK_SUMMARY:-Looks fine}" --argjson c "${MOCK_CRITERIA:-$criteria}" '
    (if $v == "NOT_READY" or $v == "FAIL" then [{severity:"Blocking",title:"Broken",detail:"It\n  fails",refs:["app.txt:1"]}] else [] end) as $f
    | if $v == "" then null
      elif $v == "READY" or $v == "NOT_READY" then {verdict:$v,summary:$s,findings:$f}
      else {verdict:$v,summary:$s,criteria:$c,findings:[$f[] + {certainty:"confirmed"}]} end'
MOCK
chmod +x "$TMP/verdict"
cat > "$TMP/agy" << 'MOCK'
#!/usr/bin/env bash
if [ "$1" = usage ]; then echo call >> "$MOCK_CALLS.usage"; printf '%s\n' "${MOCK_USAGE:-}"; exit 0; fi
echo call >> "$MOCK_CALLS"
printf '%s\0' "$@" > "$MOCK_ARGV"
[ -n "${MOCK_SLEEP:-}" ] && sleep "$MOCK_SLEEP"
[ -n "${MOCK_QUOTA:-}" ] && { printf '{"conversation_id":"c","status":"ERROR","response":"","error":"Individual quota reached. Resets in 2h4m41s."}\n'; exit 3; }
[ -n "${MOCK_FAIL:-}" ] && { printf '{"conversation_id":"c","status":"ERROR","response":""}\n'; exit 0; }
jq -cn --argjson v "$("${0%/*}/verdict")" '{conversation_id:"conv-x",status:"SUCCESS",response:"REVIEW_VERDICT: PASS",structured_output:$v}'
MOCK
chmod +x "$TMP/agy"
export AI_DELEGATE_AGY_BIN="$TMP/agy" MOCK_CALLS="$TMP/calls" MOCK_ARGV="$TMP/argv" MOCK_VERDICT=""
calls() { if [ -f "$MOCK_CALLS" ]; then wc -l < "$MOCK_CALLS" | tr -d ' '; else echo 0; fi; }
reset() { rm -rf "$STATE" "$MOCK_CALLS" "$MOCK_ARGV"; git -C "$R" checkout -q -- . 2>/dev/null || true; }

set_field "$SPEC" Status Draft
set_field "$SPEC" Tier "Tier 3 (Critical)"
git add -A && git commit -qm spec

MOCK_SUMMARY="Looks fine" MOCK_VERDICT=READY run challenge demo
ready_ok() {
    [ "$RC" -eq 0 ] && grep -Fq "Looks fine" <<< "$OUT" \
        && jq -e '.verdict == "READY" and .round == 1 and .failed_rounds == 0 and .prompt == "architect/spec-challenge@v4"' "$STATE/challenge.json" >/dev/null \
        && tr '\0' '\n' < "$MOCK_ARGV" | grep -A1 -Fx -- --model | grep -Fxq gemini-4-neon-high \
        && ! tr '\0' '\n' < "$MOCK_ARGV" | grep -Fxq -- --effort \
        && grep -Eq '^\| challenge-r1 \| gemini \| gemini-4-neon-high \|' "$HANDOFF" \
        && grep -Eq '^\| challenge-r1 \| architect/spec-challenge@v4 \| - \| gemini-4-neon-high \|.*\| READY \|$' "$HANDOFF" \
        && [ "$(grep -c 'Status:.*Draft' "$SPEC")" -eq 1 ] \
        && [ "$(stat -c '%a' "$STATE" 2>/dev/null || stat -f '%Lp' "$STATE")" = 700 ]
}
check "S21.3/S23.2a/S29.2c/S31.1a: READY exits 0, routes gemini-4-neon-high (no --effort), writes receipt & handoff model, leaves Status alone" ready_ok
run status demo
check "S21.6: the new receipt is current" grep -Fxq "challenge: current verdict=READY round=1 failed_rounds=0" <<< "$OUT"

unparsed_ok=1
for verdict in "" PASS; do # no structured_output, and the verdict of the other review kind
    reset
    MOCK_VERDICT="$verdict" run challenge demo
    if [ "$RC" -ne 7 ] || [ -e "$STATE/challenge.json" ]; then unparsed_ok=0; echo "accepted: '$verdict' (rc=$RC)" >&2; fi
done
reset
MOCK_FAIL=1 run challenge demo
[ "$RC" -eq 7 ] && [ ! -e "$STATE/challenge.json" ] || unparsed_ok=0
check "S21.5: unparseable or failed reviews exit 7 without a receipt" test "$unparsed_ok" -eq 1

MOCK_VERDICT=NOT_READY run challenge demo
retry_ok() {
    [ "$RC" -eq 1 ] && grep -Eq '^\| challenge-r2 .*\| NOT_READY \|$' "$HANDOFF" \
        && grep -Eq '^\| challenge-r1 \| architect.*\| - \|$' "$HANDOFF" \
        && ! tr '\0' '\n' < "$MOCK_ARGV" | grep -Fxq -- --conversation \
        && jq -e '.round == 2 and .failed_rounds == 1' "$STATE/challenge.json" >/dev/null
}
check "S21.3: a retry after a failed attempt uses a new attempt ID and session" retry_ok
export MOCK_VERDICT=NOT_READY
run challenge demo
run challenge demo
before="$(calls)"
run challenge demo
limit_ok() { [ "$RC" -eq 9 ] && grep -Fq "REVIEW_ROUND_LIMIT" <<< "$ERR" && [ "$(calls)" = "$before" ]; }
check "S21.3: the fourth consecutive failed round exits 9 without calling Gemini" limit_ok
MOCK_VERDICT=READY run challenge demo --force-round
reset_ok() { jq -e '.verdict == "READY" and .failed_rounds == 0' "$STATE/challenge.json" >/dev/null; }
check "S21.3: --force-round runs, and READY resets the failure count" reset_ok

before="$(calls)"
usage_ok=1
expect_usage() { if [ "$RC" -ne 2 ] || [ "$(calls)" != "$before" ]; then usage_ok=0; echo "$1 rc=$RC $ERR" >&2; fi; }
set_field "$SPEC" Status Approved; run challenge demo; expect_usage "approved"
set_field "$SPEC" Status Draft
set_field "$SPEC" Tier "Tier 2 (Feature) | Tier 3 (Critical)"; run challenge demo; expect_usage "ambiguous tier"
set_field "$SPEC" Tier "Tier 1"; run challenge demo; expect_usage "tier 1"
set_field "$SPEC" Tier "Tier 3"
mv "$HANDOFF" "$TMP/h"; run challenge demo; expect_usage "missing handoff"; mv "$TMP/h" "$HANDOFF"
run challenge; expect_usage "missing slug"
check "S21.3: wrong status, tier, files or arguments exit 2 without calling Gemini" test "$usage_ok" -eq 1

secret="AKIA$(printf 'B%.0s' {1..16})"
printf '%s\n' "$secret" >> "$HANDOFF"
run challenge demo
secret_ok() { [ "$RC" -eq 2 ] && grep -Fq "REVIEW_SECRET_DETECTED" <<< "$ERR" && grep -Fq "specs/demo/handoff.md:" <<< "$ERR" && ! grep -Fq "$secret" <<< "$OUT$ERR" && [ "$(calls)" = "$before" ]; }
check "S21.3: a secret in the spec files blocks the review without printing it" secret_ok
reset

MOCK_SLEEP=3 MOCK_VERDICT=READY "$AI_WF" review challenge demo >/dev/null 2>&1 &
bg=$!
for _ in $(seq 50); do [ -f "$MOCK_CALLS" ] && break; sleep 0.1; done
run challenge demo
lock_ok() { [ "$RC" -eq 2 ] && grep -Fq "REVIEW_IN_PROGRESS" <<< "$ERR"; }
check "S21.3: a concurrent review exits 2 (REVIEW_IN_PROGRESS)" lock_ok
wait "$bg" || true
reset

# --- S21.4: audit ---
EV="$TMP/evidence.txt"
printf 'run_all: ok\n' > "$EV"
base="$(git rev-parse HEAD)"
set_field "$SPEC" Status Approved
set_field "$SPEC" "Baseline Commit" "$base"
git add -A && git commit -qm approve
printf 'committed\n' >> app.txt && git commit -qam change
printf 'uncommitted\n' >> app.txt
printf 'staged\n' > staged.txt && git add staged.txt
printf 'new\n' > "new file.txt"
mkdir -p ignored && printf 'no\n' > ignored/x.txt
git config diff.noprefix true
index_before="$(git ls-files -s | sha256sum) $(git status --porcelain | sha256sum)"
objects_before="$(git count-objects)"
MOCK_VERDICT=PASS run audit demo --evidence "$EV"
cp "$HANDOFF" "$TMP/handoff-audit-g"
git checkout -q -- specs/demo/handoff.md
index_after="$(git ls-files -s | sha256sum) $(git status --porcelain | sha256sum)"
PATCH="$STATE/audit-r1.patch"
audit_ok() {
    [ "$RC" -eq 0 ] || return 1
    local want
    for want in +committed +uncommitted +staged +new; do grep -Fxq -- "$want" "$PATCH" || return 1; done
    ! grep -Fq "ignored/x.txt" "$PATCH" && ! grep -Fq "specs/demo/handoff.md" "$PATCH" \
        && cmp -s "$EV" "$STATE/audit-r1.evidence" \
        && [ "$(python3 -c 'import os,sys; print(*(oct(os.stat(p).st_mode & 0o777) for p in sys.argv[1:]))' "$PATCH" "$STATE/audit-r1.evidence")" = "0o600 0o600" ] \
        && tr '\0' '\n' < "$MOCK_ARGV" | grep -A1 -Fx -- --model | grep -Fxq gemini-4-carbon-high \
        && ! tr '\0' '\n' < "$MOCK_ARGV" | grep -Fxq -- --effort \
        && grep -Eq '^\| audit-r1 \| gemini \| gemini-4-carbon-high \|' "$TMP/handoff-audit-g" \
        && tr '\0' '\n' < "$MOCK_ARGV" | grep -Fq "\"read_file($PATCH)\",\"read_file($STATE/audit-r1.evidence)\"" \
        && jq -e '.verdict == "PASS" and .prompt == "reviewer/adversarial-diff-review@v7"' "$STATE/audit.json" >/dev/null
}
check "S21.4/S23.2a/S29.2c: audit routes gemini-4-carbon-high (no --effort), records model in handoff, and sends readable diff files" audit_ok
check "S21.4d: the user's index, working tree and object store are unchanged" test "$index_before$objects_before" = "$index_after$(git count-objects)"

run status demo
check "S21.6: the audit receipt is current" grep -Fxq "audit: current verdict=PASS round=1 failed_rounds=0" <<< "$OUT"
printf 'handoff note\n' >> "$HANDOFF"
run status demo
note_state="$(grep -c '^audit: current' <<< "$OUT" || true)"
printf 'later\n' >> "new file.txt"
run status demo
check "S21.6: handoff.md edits keep the audit current; code edits make it stale" test "$note_state:$(grep -c '^audit: stale' <<< "$OUT")" = "1:1"
git checkout -q -- "$HANDOFF"
MOCK_VERDICT=FAIL run audit demo --evidence "$EV"
check "S21.4: FAIL exits 1 and records a failed round" test "$RC:$(jq -r '.verdict, .failed_rounds' "$STATE/audit.json" | paste -sd,)" = "1:FAIL,1"
git checkout -q -- "$HANDOFF"

before="$(calls)"
usage_ok=1
run audit demo; expect_usage "no evidence flag"
: > "$TMP/empty"; run audit demo --evidence "$TMP/empty"; expect_usage "empty evidence"
run audit demo --evidence "$TMP"; expect_usage "directory evidence"
ln -s "$EV" "$TMP/ev-link"; run audit demo --evidence "$TMP/ev-link"; expect_usage "symlink evidence"
printf '\377\376' > "$TMP/bin"; run audit demo --evidence "$TMP/bin"; expect_usage "binary evidence"
printf 'x\n' > inrepo.txt; run audit demo --evidence inrepo.txt; expect_usage "untracked evidence in the repository"; rm inrepo.txt
for value in none "" deadbeef --all; do
    set_field "$SPEC" "Baseline Commit" "$value"; run audit demo --evidence "$EV"; expect_usage "baseline '$value'"
done
set_field "$SPEC" "Baseline Commit" "$base"
set_field "$SPEC" Status Draft; run audit demo --evidence "$EV"; expect_usage "draft"
set_field "$SPEC" Status Approved
check "S21.4b: invalid evidence, baseline or status exits 2 without calling Gemini" test "$usage_ok" -eq 1

secret_bad=""
key_name="API""_KEY"
try_secret() { # try_secret <label> <expected rc>
    before="$(calls)"
    rm -f "$STATE"/audit-r*.patch
    MOCK_VERDICT=PASS run audit demo --evidence "$EV" --force-round
    if [ "$RC" -ne "$2" ] || { [ "$2" -eq 2 ] && { [ "$(calls)" != "$before" ] || ls "$STATE"/audit-r*.patch >/dev/null 2>&1 || ! grep -Fq REVIEW_SECRET_DETECTED <<< "$ERR"; }; } || grep -Fq hunter2hunter2 <<< "$ERR"; then
        secret_bad="$secret_bad [$1 rc=$RC $ERR]"
    fi
    git checkout -q -- "$HANDOFF"
}
printf '%s="hunter2hunter2"\n' "$key_name" > leak.py
try_secret "column 0 assignment" 2
printf '%s="hunter2hunter2"  # secret-scan: allow-fixture\n' "$key_name" > leak.py
try_secret "allow marker" 0
rm leak.py
mkdir -p tests/fixtures && printf '%s="hunter2hunter2"\n' "$key_name" > tests/fixtures/f.py
try_secret "fixtures path" 0
rm -r tests
printf 'run %s="hunter2hunter2"\n' "$key_name" > "$EV"
try_secret "evidence" 2
printf 'ok\n' > "$EV"
check "S21.3: secrets in the diff or evidence block the audit before anything is written${secret_bad}" test -z "$secret_bad"

# --- S21.3: exit 1 is reserved for verdicts ---
mv "$STATE" "$TMP/state-backup" && : > "$STATE"
MOCK_VERDICT=PASS run audit demo --evidence "$EV" --force-round
rm "$STATE" && mv "$TMP/state-backup" "$STATE"
os_error_ok() { [ "$RC" -eq 2 ] && grep -Fq "REVIEW_ERROR" <<< "$ERR" && ! grep -Fq Traceback <<< "$ERR"; }
check "S21.3: a filesystem error exits 2, not the code of a FAIL verdict" os_error_ok
cp "$SPEC" "$TMP/spec-backup"
set_field "$SPEC" "Baseline Commit" none
run status demo
cp "$TMP/spec-backup" "$SPEC"
reason_ok() { [ "$RC" -eq 0 ] && grep -Fq "audit: stale" <<< "$OUT" && grep -Fq "no Baseline Commit" <<< "$ERR"; }
check "S21.6: status explains why the content cannot be computed" reason_ok

# --- S21.8: completed reviews are saved to Engram; anything else is not ---
mkdir -p "$TMP/ebin"
cat > "$TMP/ebin/engram" << 'MOCK'
#!/usr/bin/env bash
[ -n "${MOCK_ENGRAM_FAIL:-}" ] && exit 3
printf '%s\n' "$@" "cwd=$PWD" >> "$ENGRAM_CALLS"
MOCK
chmod +x "$TMP/ebin/engram"
export ENGRAM_CALLS="$TMP/engram-calls"
saving() { # saving <review args...> ; runs with the mock engram enabled
    : > "$ENGRAM_CALLS"
    AI_WORKFLOW_ENGRAM=on PATH="$TMP/ebin:$PATH" run "$@"
}
saved() { # saved <kind> <verdict> <prompt version>
    grep -Fxq "sdlc/demo/$1" "$ENGRAM_CALLS" && grep -Fxq "demo: $1 $2" "$ENGRAM_CALLS" \
        && grep -Fq "attempt $(jq -r .round "$STATE/$1.json")" "$ENGRAM_CALLS" && grep -Fq "$3" "$ENGRAM_CALLS" \
        && grep -Fq "commit $(git rev-parse --short HEAD)" "$ENGRAM_CALLS" && grep -Fxq "cwd=$R" "$ENGRAM_CALLS" \
        && ! grep -Eq "MODEL_OUTPUT|diff --git|uncommitted|You are" "$ENGRAM_CALLS"
}
MOCK_SUMMARY="MODEL_OUTPUT" MOCK_VERDICT=PASS saving audit demo --evidence "$EV" --force-round
audit_saved() { [ "$RC" -eq 0 ] && saved audit PASS reviewer/adversarial-diff-review@v7; }
check "S21.8: an audit saves verdict, attempt, prompt and commit, without diff, prompt or model output" audit_saved
AI_WORKFLOW_TELEMETRY=on AI_WORKFLOW_STATE_DIR="$TMP/tel" MOCK_VERDICT=PASS run audit demo --evidence "$EV" --force-round
set_field "$SPEC" Tier "Tier 2 (Feature)"
AI_WORKFLOW_TELEMETRY=on AI_WORKFLOW_STATE_DIR="$TMP/tel" MOCK_VERDICT=PASS run audit demo --evidence "$EV" --force-round
set_field "$SPEC" Tier "Tier 3"
check "S21.3: ai-delegate receives the spec's tier" test "$(jq -r .tier "$TMP/tel/telemetry.jsonl" | paste -sd,)" = "Tier 3,Tier 2"
check "S31.1b: a Tier 3 audit runs on Carbon high and a Tier 2 audit on Carbon medium" \
    test "$(jq -r .model "$TMP/tel/telemetry.jsonl" | paste -sd,)" = "gemini-4-carbon-high,gemini-4-carbon-medium"
set_field "$SPEC" Status Draft
MOCK_SUMMARY="MODEL_OUTPUT" MOCK_VERDICT=NOT_READY saving challenge demo --force-round
challenge_saved() { [ "$RC" -eq 1 ] && saved challenge NOT_READY architect/spec-challenge@v4; }
check "S21.8: a NOT_READY challenge is saved too" challenge_saved
none_ok=1
MOCK_VERDICT="" saving challenge demo --force-round
{ [ "$RC" -eq 7 ] && [ ! -s "$ENGRAM_CALLS" ]; } || none_ok=0
MOCK_FAIL=1 saving challenge demo --force-round
{ [ "$RC" -eq 7 ] && [ ! -s "$ENGRAM_CALLS" ]; } || none_ok=0
check "S21.8: reviews without a verdict save nothing" test "$none_ok" -eq 1
fail_ok=1
for pair in READY:0 NOT_READY:1; do
    MOCK_ENGRAM_FAIL=1 MOCK_VERDICT="${pair%%:*}" saving challenge demo --force-round
    { [ "$RC" -eq "${pair##*:}" ] && grep -Fq "WARN: ENGRAM_SYNC_SKIPPED" <<< "$ERR"; } || fail_ok=0
done
check "S21.8: an Engram failure warns and keeps the review's exit code" test "$fail_ok" -eq 1
set_field "$SPEC" Status Approved
git checkout -q -- "$HANDOFF"

# --- S22.1: reviewer selection ---
cat > "$TMP/claude" << 'MOCK'
#!/usr/bin/env bash
echo call >> "$MOCK_CLAUDE_CALLS"
printf '%s\n' "$@" > "$MOCK_CLAUDE_ARGV"
[ -n "${MOCK_CLAUDE_QUOTA:-}" ] && { printf '{"session_id":"claude-q","is_error":true,"api_error_status":429,"result":"hit your 5-hour limit, resets 2:30am"}\n'; exit 1; }
jq -cn --argjson v "$("${0%/*}/verdict")" '{session_id:"claude-s",is_error:false,permission_denials:[],result:"",structured_output:$v}'
MOCK
chmod +x "$TMP/claude"
export AI_DELEGATE_CLAUDE_BIN="$TMP/claude" MOCK_CLAUDE_CALLS="$TMP/claude-calls" MOCK_CLAUDE_ARGV="$TMP/claude-argv"
set_field "$SPEC" Status Draft
sed -i '/Author Agent/d; s/^- \*\*Current Phase:.*/&\n- **Author Agent:** `-`/' "$HANDOFF"
cp "$HANDOFF" "$TMP/handoff-s22"
export MOCK_VERDICT=READY
pick_bad=""
pick() { # pick <label> <expected reviewer or "error"> <Author Agent> <review args...> ; environment comes from the caller
    local label="$1" want="$2" got
    cp "$TMP/handoff-s22" "$HANDOFF"
    set_field "$HANDOFF" "Author Agent" "$3"
    shift 3
    rm -f "$MOCK_CALLS" "$MOCK_CLAUDE_CALLS" "$STATE/challenge.json"
    run challenge demo "$@"
    if [ -e "$MOCK_CALLS" ] || [ -e "$MOCK_CLAUDE_CALLS" ]; then
        got="$(jq -r .reviewer "$STATE/challenge.json")"
        case "$got" in
            gemini) [ ! -e "$MOCK_CLAUDE_CALLS" ] || got="mixed" ;;
            claude) [ ! -e "$MOCK_CALLS" ] || got="mixed" ;;
        esac
    else
        got="none rc=$RC"
        [ "$RC" -eq 2 ] && grep -q '^REVIEW_ERROR: ' <<< "$ERR" && got=error
    fi
    [ "$got" = "$want" ] || pick_bad="$pick_bad [$label: $got]"
}
pick "default" gemini -
pick "flag claude" claude - --reviewer claude
pick "flag gemini" gemini - --reviewer gemini
pick "flag agy" gemini - --reviewer agy
pick "flag invalid" error claude --reviewer gpt
AI_WORKFLOW_REVIEWER=claude pick "env claude" claude claude
AI_WORKFLOW_REVIEWER=agy pick "env agy" gemini antigravity
AI_WORKFLOW_REVIEWER=gpt pick "env invalid" error claude
AI_WORKFLOW_REVIEWER=gpt AI_WORKFLOW_HOST_AGENT=gpt pick "flag hides invalid sources" claude robot --reviewer claude
AI_WORKFLOW_HOST_AGENT=gpt pick "author is validated before the host" error robot
AI_WORKFLOW_REVIEWER=gemini AI_WORKFLOW_HOST_AGENT=gpt pick "env before author and host" gemini robot
pick "author claude" gemini claude
pick "author antigravity" claude antigravity
AI_WORKFLOW_HOST_AGENT=gpt pick "author before invalid host" claude antigravity
pick "author invalid" error gemini
for placeholder in "" "-" "<claude | antigravity>"; do
    AI_WORKFLOW_HOST_AGENT=antigravity pick "author '$placeholder' falls through" claude "$placeholder"
done
AI_WORKFLOW_HOST_AGENT=claude pick "host claude" gemini -
AI_WORKFLOW_HOST_AGENT=gpt pick "host invalid" error -
pick "flag auto, author claude" gemini claude --reviewer auto
pick "flag auto, author antigravity" claude antigravity --reviewer auto
pick "flag auto, author invalid" error robot --reviewer auto
AI_WORKFLOW_REVIEWER=claude pick "flag auto before env" gemini claude --reviewer auto
AI_WORKFLOW_REVIEWER=auto pick "env auto, author antigravity" claude antigravity
AI_WORKFLOW_REVIEWER=auto AI_WORKFLOW_HOST_AGENT=antigravity pick "env auto, host antigravity" claude -
AI_WORKFLOW_REVIEWER=auto pick "env auto, no author or host" gemini -
check "S22.1a/S31.4a: the first source with a value selects the reviewer${pick_bad}" test -z "$pick_bad"

# --- S31.4: auto switches to the other reviewer when a quota is used up ---
usage_of() { printf '{"command":{"data":{"groups":[{"buckets":[{"id":"gemini-5h","remaining_fraction":%s,"reset_time":"2026-12-29T16:22:33Z"}]}]}}}' "$1"; }
SPENT="$(usage_of 0.01)" PLENTY="$(usage_of 0.9)"
lines() { if [ -f "$1" ]; then wc -l < "$1" | tr -d ' '; else echo 0; fi; }
auto() { # auto <author> <review args...> ; sets GOT="<rc> <gemini calls>/<claude calls>/<quota checks> <switch lines>"
    cp "$TMP/handoff-s22" "$HANDOFF"
    set_field "$HANDOFF" "Author Agent" "$1"
    shift
    rm -f "${MOCK_CALLS:?}" "${MOCK_CALLS:?}.usage" "${MOCK_CLAUDE_CALLS:?}" "${MOCK_CLAUDE_ARGV:?}" "${STATE:?}/challenge.unavailable"
    run "$@"
    GOT="$RC $(lines "$MOCK_CALLS")/$(lines "$MOCK_CLAUDE_CALLS")/$(lines "$MOCK_CALLS.usage") $(grep -c '^REVIEW_REVIEWER_SWITCHED:' <<< "$ERR" || true)"
}
fresh() { rm -f "${STATE:?}/challenge.json"; auto "$@"; }
switched() { grep -Eq "^REVIEW_REVIEWER_SWITCHED: .*$1.*$2.*$3" <<< "$ERR"; } # <from> <to> <reset time>
rows() { grep -Ec "^\| challenge-r1 \|" "$HANDOFF"; }
receipt_of() { jq -r '"\(.reviewer) \(.verdict) \(.round) \(.failed_rounds)"' "$STATE/challenge.json" 2>/dev/null || echo none; }

MOCK_USAGE="$SPENT" fresh claude challenge demo
by_check() { [ "$GOT" = "0 0/1/1 1" ] && switched gemini claude 2026-12-29T16:22:33Z && [ "$(receipt_of)" = "claude READY 1 0" ] && [ "$(rows)" -eq 2 ]; }
check "S31.4b: an exhausted Gemini is not called, and Claude reviews instead" by_check
MOCK_USAGE="$PLENTY" fresh claude challenge demo --reviewer auto
check "S31.4b: an available Gemini is called after one check (got $GOT)" test "$GOT" = "0 1/0/1 0"
MOCK_USAGE="junk" fresh claude challenge demo
check "S31.4b: an unknown quota does not switch (got $GOT)" test "$GOT" = "0 1/0/1 0"
MOCK_USAGE="$SPENT" fresh antigravity challenge demo
check "S31.4b: no quota check when Claude is the next reviewer (got $GOT)" test "$GOT" = "0 0/1/0 0"
receipt challenge x NOT_READY 3
MOCK_USAGE="$SPENT" auto claude challenge demo
check "S31.4b: no quota check past the round limit (got $GOT)" test "$GOT" = "9 0/0/0 0"

MOCK_QUOTA=1 MOCK_USAGE="$PLENTY" fresh claude challenge demo
by_failure() {
    [ "$GOT" = "0 1/1/1 1" ] && switched gemini claude "2h4m41s" && [ "$(receipt_of)" = "claude READY 1 0" ] \
        && grep -Fq "Spec-Challenge attempt 1 of" "$MOCK_CLAUDE_ARGV" && tr '\0' '\n' < "$MOCK_ARGV" | grep -Fq "Spec-Challenge attempt 1 of"
}
check "S31.4c: a review that ends without quota switches once, with the same attempt" by_failure
verdict_row() {
    grep -Eq '^\| challenge-r1 \| architect.*\| gemini-4-neon-high \| - \| - \|$' "$HANDOFF" \
        && grep -Eq '^\| challenge-r1 \| architect.*\| sonnet \| - \| READY \|$' "$HANDOFF" && [ "$(rows)" -eq 4 ]
}
check "S31.4e: the verdict goes to the row of the reviewer that gave it" verdict_row
MOCK_CLAUDE_QUOTA=1 MOCK_USAGE="$PLENTY" fresh antigravity challenge demo
from_claude() { [ "$GOT" = "0 1/1/1 1" ] && switched claude gemini "2:30am" && [ "$(receipt_of)" = "gemini READY 1 0" ]; }
check "S31.4c: Claude without quota switches to Gemini after its check" from_claude
MOCK_FAIL=1 fresh claude challenge demo
other_failure() { [ "$GOT" = "7 1/0/1 0" ] && grep -Fq "REVIEW_DELEGATE_FAILED" <<< "$ERR"; }
check "S31.4c: any other failure does not switch" other_failure

exhausted() { # exhausted <want GOT> <reviewer>... ; the previous receipt stays, and the gate pauses
    [ "$GOT" = "$1" ] || { echo "got $GOT" >&2; return 1; }
    shift
    local line name
    line="$(grep '^REVIEW_QUOTA_EXHAUSTED: ' <<< "$ERR")" || return 1
    for name in gemini claude; do
        if [[ " $* " == *" $name "* ]]; then [[ "$line" == *"$name"* ]] || return 1; else [[ "$line" != *"$name"* ]] || return 1; fi
    done
    cmp -s "$TMP/receipt-s31" "$STATE/challenge.json" && [ -e "$STATE/challenge.unavailable" ]
}
receipt challenge x NOT_READY 1 && cp "$STATE/challenge.json" "$TMP/receipt-s31"
MOCK_QUOTA=1 MOCK_CLAUDE_QUOTA=1 auto claude challenge demo
check "S31.4d: auto without quota at both vendors exits 7 and names both" exhausted "7 1/1/1 1" gemini claude
MOCK_CLAUDE_QUOTA=1 MOCK_USAGE="$SPENT" auto claude challenge demo
check "S31.4d: also when the quota check excluded Gemini" exhausted "7 0/1/1 1" gemini claude
MOCK_CLAUDE_QUOTA=1 MOCK_USAGE="$SPENT" auto antigravity challenge demo
check "S31.4c: an exhausted alternative is not called and no switch is reported" exhausted "7 0/1/1 0" gemini claude
for name in gemini agy; do
    MOCK_QUOTA=1 MOCK_USAGE="$SPENT" auto claude challenge demo --reviewer "$name"
    check "S31.4d: an explicit $name is called without a quota check and never replaced" exhausted "7 1/0/0 0" gemini
done
MOCK_CLAUDE_QUOTA=1 AI_WORKFLOW_REVIEWER=claude auto claude challenge demo
check "S31.4d: an explicit claude is never replaced" exhausted "7 0/1/0 0" claude
rm -f "${STATE:?}/challenge.json" "${STATE:?}/challenge.unavailable"

rm -f "$MOCK_CALLS" "$MOCK_CLAUDE_CALLS"
abbrev_ok=1
for args in "challenge demo --force" "challenge demo --rev claude" "audit demo --evid $EV" "status demo --he"; do
    run $args
    [ "$RC" -eq 2 ] || { abbrev_ok=0; echo "'$args' rc=$RC" >&2; }
done
{ [ ! -e "$MOCK_CALLS" ] && [ ! -e "$MOCK_CLAUDE_CALLS" ]; } || abbrev_ok=0
check "S22.1a: abbreviated flags exit 2" test "$abbrev_ok" -eq 1

cp "$TMP/handoff-s22" "$HANDOFF"
rm -f "$STATE/challenge.json"
MOCK_VERDICT=READY run challenge demo --reviewer claude
claude_challenge_ok() {
    [ "$RC" -eq 0 ] \
        && grep -A1 -Fx -- --model "$MOCK_CLAUDE_ARGV" | grep -Fxq sonnet \
        && grep -A1 -Fx -- --effort "$MOCK_CLAUDE_ARGV" | grep -Fxq high \
        && grep -Eq '^\| challenge-r1 \| claude \| sonnet \| claude-s \|' "$HANDOFF" \
        && grep -Eq '^\| challenge-r1 \| architect/spec-challenge@v4 \| - \| sonnet \|.*\| READY \|$' "$HANDOFF"
}
check "S23.2a/S31.1a: Claude challenge passes --model sonnet --effort high and records sonnet in handoff.md" claude_challenge_ok

set_field "$SPEC" Status Approved
cp "$TMP/handoff-s22" "$HANDOFF"
: > "$ENGRAM_CALLS"
MOCK_VERDICT=PASS saving audit demo --evidence "$EV" --reviewer claude --force-round
claude_audit_ok() {
    [ "$RC" -eq 0 ] && ! grep -Fxq -- --allow-read "$MOCK_CLAUDE_ARGV" && grep -Fxq Read,Grep,Glob "$MOCK_CLAUDE_ARGV" \
        && grep -A1 -Fx -- --model "$MOCK_CLAUDE_ARGV" | grep -Fxq opus \
        && grep -A1 -Fx -- --effort "$MOCK_CLAUDE_ARGV" | grep -Fxq high \
        && grep -Fq "$STATE/audit-r" "$MOCK_CLAUDE_ARGV" \
        && grep -Eq '^\| audit-r[0-9]+ \| claude \| opus \| claude-s \|' "$HANDOFF" \
        && jq -e '.schema_version == 1 and .reviewer == "claude"' "$STATE/audit.json" >/dev/null \
        && grep -Fq "**What**: Claude audit of spec demo: PASS" "$ENGRAM_CALLS"
}
check "S22.1c/S23.2a: Claude audit routes opus + --effort high, records model & attribution, without --allow-read" claude_audit_ok
run status demo
check "S22.1c: the status format does not change" grep -Eq '^audit: current verdict=PASS round=[0-9]+ failed_rounds=0$' <<< "$OUT"
jq 'del(.reviewer)' "$STATE/audit.json" > "$TMP/old.json" && cp "$TMP/old.json" "$STATE/audit.json"
old_reviewer="$(python3 -B - "$REPO_ROOT" << 'PY'
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1] + "/bin/lib")
import review_runner as rr
print(rr.read_receipt(rr.Spec.load(rr.Repo.find(Path.cwd()), "demo"), "audit")[0].reviewer)
PY
)" || true
jq '.reviewer = "gpt"' "$TMP/old.json" > "$STATE/audit.json"
run status demo
check "S22.1c: receipts without a reviewer are Gemini's, and unknown reviewers are invalid" \
    test "$old_reviewer:$(grep -c '^audit: invalid' <<< "$OUT")" = gemini:1

# --- S31.5c / S31.5e: a human confirms an audit by the author's own vendor ---
cp "$TMP/handoff-s22" "$HANDOFF"
set_field "$HANDOFF" "Author Agent" claude
own_audit() { MOCK_VERDICT="$1" run audit demo --evidence "$EV" --reviewer "$2" --force-round; cp "$STATE/audit.json" "$TMP/own.json"; }
confirm() { run confirm demo --force-same-vendor; }
own_audit PASS claude
jq '.note = "kept"' "$TMP/own.json" > "$STATE/audit.json" && cp "$STATE/audit.json" "$TMP/own.json"
confirm_bad=""
refused() { # refused <label> <text> ; exit 2 with a reason, and an unchanged receipt
    { [ "$RC" -eq 2 ] && grep -Fq -- "$2" <<< "$ERR" && cmp -s "$TMP/own.json" "$STATE/audit.json"; } || confirm_bad="$confirm_bad [$1 rc=$RC $ERR]"
}
run confirm demo; refused "no flag" "--force-same-vendor"
run confirm demo --force-same; refused "abbreviated flag" "--force-same"
for value in - robot; do set_field "$HANDOFF" "Author Agent" "$value"; confirm; refused "author $value" "Author Agent"; done
set_field "$HANDOFF" "Author Agent" antigravity; confirm; refused "other vendor" "other vendor"
set_field "$HANDOFF" "Author Agent" claude
printf 'late\n' >> app.txt; confirm; refused "stale" "stale"; sed -i '$d' app.txt
mv "$STATE/audit.json" "$TMP/moved.json"; confirm
{ [ "$RC" -eq 2 ] && [ ! -e "$STATE/audit.json" ]; } || confirm_bad="$confirm_bad [missing rc=$RC]"
mv "$TMP/moved.json" "$STATE/audit.json"
confirm
confirmed_ok() {
    [ "$RC" -eq 0 ] && jq -e '.same_vendor_confirmed | test("^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$")' "$STATE/audit.json" >/dev/null \
        && [ "$(jq -S 'del(.same_vendor_confirmed)' "$STATE/audit.json")" = "$(jq -S . "$TMP/own.json")" ]
}
check "S31.5c: confirm adds the UTC time and keeps every other field" confirmed_ok
run status demo
check "S31.5e: a confirmed receipt stays current" grep -Eq '^audit: current verdict=PASS ' <<< "$OUT"
corrupt_bad=""
for value in '""' null 5 true; do
    jq ".same_vendor_confirmed = $value" "$TMP/own.json" > "$STATE/audit.json"
    run status demo
    grep -q '^audit: invalid' <<< "$OUT" || corrupt_bad="$corrupt_bad [$value]"
done
check "S31.5e: a confirmation that is not a non-empty string is corrupt${corrupt_bad}" test -z "$corrupt_bad"
cp "$TMP/own.json" "$STATE/audit.json"; confirm
own_audit PASS claude
new_audit_ok() { [ "$RC" -eq 0 ] && jq -e 'has("same_vendor_confirmed") | not' "$STATE/audit.json" >/dev/null; }
check "S31.5c: a new audit has no confirmation" new_audit_ok
own_audit FAIL claude; confirm; refused "FAIL" "FAIL"
set_field "$SPEC" Tier "Tier 2 (Feature)"; own_audit PASS claude; confirm; refused "Tier 2" "Tier 3"
set_field "$SPEC" Tier "Tier 3"
check "S31.5c: confirm refuses anything but a current own-vendor PASS of a Tier 3 spec${confirm_bad}" test -z "$confirm_bad"
git checkout -q -- "$HANDOFF"

git stash -qu && set_field "$SPEC" "Baseline Commit" HEAD && git commit -qam rebase
set_field "$SPEC" "Baseline Commit" "$(git rev-parse HEAD)"
git commit -qam rebase2 && git tag empty-base
set_field "$SPEC" "Baseline Commit" empty-base && git commit -qam rebase3 && git tag -f empty-base >/dev/null
run audit demo --evidence "$EV"
empty_ok() { [ "$RC" -eq 2 ] && grep -Fq "no changes" <<< "$ERR"; }
check "S21.4b: an empty diff exits 2" empty_ok

# --- S24.4a / S24.4b: codebase-memory blast-radius context ---
CBM_BASE_SHA="$(git rev-parse HEAD)"
git tag -f cbm-base "$CBM_BASE_SHA" >/dev/null
set_field "$SPEC" "Baseline Commit" cbm-base
printf 'cbm-change\n' >> app.txt
git add app.txt "$SPEC" && git commit -qm cbm-change
CBM_CACHE="$HOME/.cache/codebase-memory-mcp"
CBM_BIN="$HOME/.local/bin/codebase-memory-mcp"
CBM_LOG="$TMP/cbm-log"
mkdir -p "$CBM_CACHE" "$(dirname "$CBM_BIN")" "$TMP/hostile"
cat > "$CBM_BIN" << 'MOCK'
#!/usr/bin/env bash
if [ "${1:-}" = "--version" ]; then
    printf 'ver|%s\n' "$HOME" >> "$CBM_LOG"
    [ -n "${CBM_VER_SLEEP:-}" ] && sleep "$CBM_VER_SLEEP"
    printf '%s\n' "${CBM_VER:-codebase-memory-mcp 0.12.1}"
    exit "${CBM_VER_RC:-0}"
fi
if [ "${1:-}" = "cli" ] && [ "${2:-}" = "list_projects" ]; then
    printf 'lp|%s|%s\n' "$HOME" "${3:-}" >> "$CBM_LOG"
    printf '%s\n' "$CBM_LP_JSON"
    exit "${CBM_LP_RC:-0}"
fi
if [ "${1:-}" = "cli" ] && [ "${2:-}" = "detect_changes" ]; then
    printf 'dc|%s|%s\n' "$HOME" "${3:-}" >> "$CBM_LOG"
    printf '%s\n' "$CBM_DC_JSON"
    exit "${CBM_DC_RC:-0}"
fi
exit 9
MOCK
chmod +x "$CBM_BIN"
cat > "$TMP/hostile/codebase-memory-mcp" << 'MOCK'
#!/usr/bin/env bash
touch "$TMP/hostile-hit"
exit 99
MOCK
chmod +x "$TMP/hostile/codebase-memory-mcp"
export CBM_LOG TMP
CBM_LP_DEFAULT="$(jq -cn --arg r "$R" '{projects:[{name:"demo-proj",root_path:$r}]}')"
CBM_DC_DEFAULT='{"changed_count":1,"changed_files":["app.txt"],"impacted_symbols":[{"name":"fn_a","file":"app.txt","depth":1}]}'
write_cbm_db() { # write_cbm_db <empty_sha|sha|stale_mtime|stale_sha|corrupt>
    python3 -B - "$CBM_CACHE/demo-proj.db" "$R/app.txt" "$1" << 'PY'
import hashlib, os, sqlite3, sys
from pathlib import Path
db, target, mode = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
db.unlink(missing_ok=True)
if mode == "corrupt":
    db.write_bytes(b"not a sqlite database")
    raise SystemExit(0)
st = target.stat()
digest = hashlib.sha256(target.read_bytes()).hexdigest()
rows = {
    "empty_sha": ("app.txt", "", st.st_mtime_ns, st.st_size),
    "sha": ("app.txt", digest, 0, 0),
    "stale_mtime": ("app.txt", "", st.st_mtime_ns - 1, st.st_size),
    "stale_sha": ("app.txt", "0" * 64, st.st_mtime_ns, st.st_size),
}[mode]
conn = sqlite3.connect(str(db))
conn.execute("CREATE TABLE file_hashes (rel_path TEXT PRIMARY KEY, sha256 TEXT, mtime_ns INTEGER, size INTEGER)")
conn.execute("INSERT INTO file_hashes VALUES (?, ?, ?, ?)", rows)
conn.commit()
conn.close()
PY
}
run_cbm_audit() {
    rm -f "$STATE"/audit-r* "$STATE/audit.json" "$CBM_LOG" "$TMP/hostile-hit"
    CBM_LP_JSON="${CBM_LP_JSON:-$CBM_LP_DEFAULT}" CBM_DC_JSON="${CBM_DC_JSON:-$CBM_DC_DEFAULT}" \
        MOCK_VERDICT=PASS run audit demo --evidence "$EV" --force-round
    git checkout -q -- "$HANDOFF"
}

# Group 1: exact root_path match, 40-hex ref, HOME=str(home), 0o600 .impact, 3rd --allow-read, unchanged audit_hash
cbm_hash_before="$(hash_of audit)"
match_bad=""
for db_mode in empty_sha sha; do
    write_cbm_db "$db_mode"
    AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit
    IMP="$STATE/audit-r1.impact"
    if [ "$RC" -ne 0 ] || [ -n "$ERR" ] || [ ! -f "$IMP" ] \
        || [ "$(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$IMP")" != "0o600" ] \
        || ! jq -e --arg s "$CBM_BASE_SHA" '.project == "demo-proj" and .since == $s and .changed_count == 1 and (.note | length > 0) and (.warning == null)' "$IMP" >/dev/null \
        || ! grep -Fq "lp|$HOME|" "$CBM_LOG" || ! grep -Fq "dc|$HOME|" "$CBM_LOG" || grep -Fq "ver|$HOME" "$CBM_LOG" \
        || ! grep -Fq "\"since\": \"$CBM_BASE_SHA\"" "$CBM_LOG" \
        || ! tr '\0' '\n' < "$MOCK_ARGV" | grep -Fq "\"read_file($STATE/audit-r1.patch)\",\"read_file($STATE/audit-r1.evidence)\",\"read_file($IMP)\"" \
        || ! tr '\0' '\n' < "$MOCK_ARGV" | grep -Fq "untrusted blast-radius context in $IMP" \
        || [ "$(jq -r .content_sha256 "$STATE/audit.json")" != "$cbm_hash_before" ]; then
        match_bad="$match_bad [$db_mode rc=$RC err=$ERR]"
    fi
done
check "S24.4a/S24.4b: exact match writes 0o600 .impact (empty_sha & sha DBs), 40-hex ref, 3rd --allow-read, unchanged audit_hash${match_bad}" test -z "$match_bad"

# Group 2: sequential 6-step silent skips (0 stderr bytes, no .impact, 0 spawns / < 150ms fast-path)
skip_bad=""
expect_silent_skip() {
    if [ "$RC" -ne 0 ] || [ -n "$ERR" ] || [ -e "$STATE/audit-r1.impact" ] || [ -e "$TMP/hostile-hit" ]; then
        skip_bad="$skip_bad [$1 rc=$RC err='$ERR']"
    fi
}
write_cbm_db empty_sha
AI_WORKFLOW_CODEBASE_MEMORY_BIN=off PATH="$TMP/hostile:$PATH" run_cbm_audit
expect_silent_skip "off"; [ ! -s "$CBM_LOG" ] || skip_bad="$skip_bad [off spawned]"
mv "$CBM_BIN" "$TMP/cbm-bin-bak"
AI_WORKFLOW_CODEBASE_MEMORY_BIN="" PATH="$TMP/hostile:$PATH" run_cbm_audit
expect_silent_skip "missing default bin"
mv "$TMP/cbm-bin-bak" "$CBM_BIN"
rm -f "$CBM_CACHE/demo-proj.db" && : > "$CBM_CACHE/_config.db"
AI_WORKFLOW_CODEBASE_MEMORY_BIN="" PATH="$TMP/hostile:$PATH" run_cbm_audit
expect_silent_skip "empty cache dir"; [ ! -s "$CBM_LOG" ] || skip_bad="$skip_bad [empty cache spawned]"
python3 -B - "$REPO_ROOT" "$CBM_BASE_SHA" << 'PY' || skip_bad="$skip_bad [fast-path timing]"
import os, sys, time
from pathlib import Path
os.environ.pop("AI_WORKFLOW_CODEBASE_MEMORY_BIN", None)
sys.path.insert(0, sys.argv[1] + "/bin/lib")
import review_runner as rr
spec = rr.Spec.load(rr.Repo.find(Path.cwd()), "demo")
t0 = time.monotonic()
res = rr.collect_blast_radius(spec, sys.argv[2], b"diff\n")
dt_ms = (time.monotonic() - t0) * 1000
assert res is None and dt_ms < 150, f"res={res} dt_ms={dt_ms:.1f}"
PY
[ ! -s "$CBM_LOG" ] || skip_bad="$skip_bad [fast-path spawned]"
write_cbm_db empty_sha
mkdir -p "$TMP/sibling-wt"
CBM_LP_JSON="$(jq -cn --arg r "$TMP/sibling-wt" '{projects:[{name:"demo-proj",root_path:$r}]}')" \
    AI_WORKFLOW_CODEBASE_MEMORY_BIN="" PATH="$TMP/hostile:$PATH" run_cbm_audit
expect_silent_skip "sibling worktree non-match"
CBM_LP_JSON='{"projects":[]}' AI_WORKFLOW_CODEBASE_MEMORY_BIN="" PATH="$TMP/hostile:$PATH" run_cbm_audit
expect_silent_skip "unindexed repo"
check "S24.4a: 6-step silent skips emit 0 stderr bytes, no .impact, 0 hostile spawns, <150ms fast-path${skip_bad}" test -z "$skip_bad"

# --- S30.3: the runner states whether there is an impact file ---
s30_bad=""
s30_audit() { # s30_audit <reviewer> <binary setting, "" = indexed>; leaves a stale .impact from an earlier attempt
    rm -f "$STATE"/audit-r* "$STATE/audit.json" "$MOCK_ARGV" "$MOCK_CLAUDE_ARGV"
    printf 'stale\n' > "$STATE/audit-r1.impact"
    CBM_LP_JSON="$CBM_LP_DEFAULT" CBM_DC_JSON="$CBM_DC_DEFAULT" AI_WORKFLOW_CODEBASE_MEMORY_BIN="$2" MOCK_VERDICT=PASS \
        run audit demo --evidence "$EV" --force-round --reviewer "$1"
    git checkout -q -- "$HANDOFF"
    [ "$RC" -eq 0 ] || s30_bad="$s30_bad [$1 rc=$RC err='$ERR']"
}
s30_argv() { tr '\0' '\n' < "$MOCK_ARGV"; }
s30_rule() { s30_argv | awk '$0 == "--settings" { getline; print; exit }' | jq -e --arg r "read_file($STATE/audit-r1.impact)" ".permissions.$1 | index(\$r) != null" >/dev/null; }
s30_user_prompt() { sed -n '/Adversarial audit attempt/,$p'; }
S30_NONE="No blast-radius file is supplied for this audit."
write_cbm_db empty_sha

s30_audit gemini off
{ s30_argv | s30_user_prompt | grep -Fq "$S30_NONE" && ! s30_argv | s30_user_prompt | grep -Fq ".impact" \
    && s30_rule deny && ! s30_rule allow && [ ! -e "$STATE/audit-r1.impact" ]; } || s30_bad="$s30_bad [prompt or rule]"
check "S30.3a: without blast-radius data the prompt says so and the missing .impact file is withheld${s30_bad}" test -z "$s30_bad"

s30_bad=""
s30_audit gemini ""
{ s30_argv | s30_user_prompt | grep -Fq "$STATE/audit-r1.impact" && ! s30_argv | grep -Fq "$S30_NONE" \
    && s30_rule allow && ! s30_rule deny && [ -s "$STATE/audit-r1.impact" ]; } || s30_bad="$s30_bad [prompt or rule]"
check "S30.3b: with blast-radius data the prompt names the .impact file, which is granted and not withheld${s30_bad}" test -z "$s30_bad"

s30_bad=""
for s30_bin in off ""; do
    s30_audit claude "$s30_bin"
    { [ -s "$MOCK_CLAUDE_ARGV" ] && ! grep -Eq -- '^--(allow|deny)-read$' "$MOCK_CLAUDE_ARGV"; } || s30_bad="$s30_bad [claude bin='$s30_bin']"
done
check "S30.3c: a claude reviewer gets neither --allow-read nor --deny-read${s30_bad}" test -z "$s30_bad"

# Group 3: broad Exception fail-open (WARN: on stderr, no .impact, exit 0) + 0-symbol warning
warn_bad=""
expect_warn() {
    if [ "$RC" -ne 0 ] || [ -e "$STATE/audit-r1.impact" ] || ! grep -Fq "WARN: codebase-memory detect_changes " <<< "$ERR" || ! grep -Fq "$2" <<< "$ERR"; then
        warn_bad="$warn_bad [$1 rc=$RC err='$ERR']"
    fi
}
write_cbm_db empty_sha
AI_WORKFLOW_CODEBASE_MEMORY_BIN="$TMP/no-such-bin" run_cbm_audit; expect_warn "explicit missing bin" "missing_binary"
mkdir -p "$TMP/.nvm" && cp "$CBM_BIN" "$TMP/.nvm/codebase-memory-mcp"
AI_WORKFLOW_CODEBASE_MEMORY_BIN="$TMP/.nvm/codebase-memory-mcp" run_cbm_audit; expect_warn "nvm path" "unsupported_binary"
CBM_VER="codebase-memory-mcp 0.12.0" AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "<0.12.1" "unsupported_binary"
CBM_VER="garbage-no-semver" AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "garbage version" "unsupported_binary"
cp "$CBM_BIN" "$TMP/noexec-cbm" && chmod -x "$TMP/noexec-cbm"
AI_WORKFLOW_CODEBASE_MEMORY_BIN="$TMP/noexec-cbm" run_cbm_audit; expect_warn "non-executable" "unsupported_binary"
CBM_DC_RC=4 AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "non-zero exit" "detect_changes_exit_4"
CBM_VER_SLEEP=4 AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "timeout" "unsupported_binary"
CBM_LP_JSON='{"projects":"bad"}' AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "lp non-list" "invalid_json"
CBM_LP_JSON='{"projects":[{"name":"demo-proj"}]}' AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "lp missing root_path" "invalid_json"
CBM_DC_JSON='{"impacted_symbols":"bad","changed_files":["app.txt"]}' AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "dc non-list symbols" "invalid_json"
CBM_DC_JSON='{"impacted_symbols":[],"changed_files":["app.txt"],"changed_count":true}' AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "dc bool changed_count" "invalid_json"
CBM_DC_JSON='{"changed_count":1,"changed_files":["../outside"],"impacted_symbols":[]}' AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "path traversal" "invalid_json"
CBM_DC_JSON='{"changed_count":0,"changed_files":[],"impacted_symbols":[]}' AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "changed_count 0" "stale_index"
write_cbm_db stale_mtime; AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "stale empty_sha mtime" "stale_index"
write_cbm_db stale_sha; AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "stale sha256" "stale_index"
write_cbm_db corrupt; AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit; expect_warn "corrupt sqlite" "db_snapshot_error"
write_cbm_db empty_sha
CBM_DC_JSON='{"changed_count":1,"changed_files":["app.txt"],"impacted_symbols":[]}' AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit
if [ "$RC" -ne 0 ] || [ ! -f "$STATE/audit-r1.impact" ] || ! jq -e '.warning | contains("0 impacted symbols")' "$STATE/audit-r1.impact" >/dev/null; then
    warn_bad="$warn_bad [0-symbol warning rc=$RC]"
fi
check "S24.4a/S24.4b: fail-open errors warn with exit 0 & no .impact; 0-symbol non-empty diff writes warning${warn_bad}" test -z "$warn_bad"

# Group 4: dual-list truncation (<= 65,536 UTF-8 B) & pre-write secret scan (exit 2)
trunc_bad=""
BIG_SYMS="$(python3 -c 'import json; print(json.dumps({"changed_count":1,"changed_files":["app.txt"],"impacted_symbols":[{"name":f"sym_{i}_"+"x"*130,"file":"app.txt","depth":2} for i in range(600)]}))')"
CBM_DC_JSON="$BIG_SYMS" AI_WORKFLOW_CODEBASE_MEMORY_BIN="" run_cbm_audit
if [ "$RC" -ne 0 ] || [ ! -f "$STATE/audit-r1.impact" ] || [ "$(wc -c < "$STATE/audit-r1.impact")" -gt 65536 ] \
    || ! jq -e '.truncated == true and .total_impacted_symbols == 600 and (.impacted_symbols | length) < 600' "$STATE/audit-r1.impact" >/dev/null; then
    trunc_bad="$trunc_bad [impacted_symbols rc=$RC]"
fi
rm -f "$CBM_CACHE/demo-proj.db"
BIG_FILES="$(python3 -c 'import json; print(json.dumps({"changed_count":1500,"changed_files":[f"pkg/sub/module_{i:04d}_"+"a"*40+".py" for i in range(1500)],"impacted_symbols":[]}))')"
CBM_DC_JSON="$BIG_FILES" AI_WORKFLOW_CODEBASE_MEMORY_BIN="$CBM_BIN" run_cbm_audit
if [ "$RC" -ne 0 ] || [ ! -f "$STATE/audit-r1.impact" ] || [ "$(wc -c < "$STATE/audit-r1.impact")" -gt 65536 ] \
    || ! jq -e '.truncated == true and .total_changed_files == 1500 and (.changed_files | length) < 1500' "$STATE/audit-r1.impact" >/dev/null; then
    trunc_bad="$trunc_bad [changed_files rc=$RC]"
fi
check "S24.4a: dual-list truncation bounds impacted_symbols and changed_files to <= 65,536 UTF-8 bytes${trunc_bad}" test -z "$trunc_bad"

before="$(calls)"
SECRET_DC="$(jq -cn --arg v "$secret" '{changed_count:1,changed_files:["app.txt"],impacted_symbols:[{name:$v,file:"app.txt"}]}')"
CBM_DC_JSON="$SECRET_DC" AI_WORKFLOW_CODEBASE_MEMORY_BIN="$CBM_BIN" run_cbm_audit
cbm_secret_ok() {
    [ "$RC" -eq 2 ] && grep -Fq "REVIEW_SECRET_DETECTED" <<< "$ERR" && grep -Fq "impact:" <<< "$ERR" \
        && ! grep -Fq "$secret" <<< "$OUT$ERR" && [ "$(calls)" = "$before" ] \
        && [ ! -e "$STATE/audit-r1.patch" ] && [ ! -e "$STATE/audit-r1.evidence" ] && [ ! -e "$STATE/audit-r1.impact" ]
}
check "S24.4a: secret in detect_changes exits 2 before writing .patch/.evidence/.impact" cbm_secret_ok

# --- Spec 026: a new repository whose spec has an ordinary and a human-only criterion ---
R="$TMP/repo26"
git init -q "$R"
cd "$R"
printf 'base\n' > app.txt
git add -A && git commit -qm init
"$AI_WF" new-spec demo >/dev/null
SPEC="$R/specs/demo/spec.md" HANDOFF="$R/specs/demo/handoff.md" STATE="$R/.git/ai-workflow/reviews/demo"
set_field "$SPEC" Tier "Tier 3"
set_field "$HANDOFF" "Author Agent" claude
sed -i 's/^## 4\. .*/- **`S1.2` (live):**\n  - Route: human-only\n  - **Given:** a\n  - **When:** b\n  - **Then:** c\n\n&/' "$SPEC"
sed -i 's/^- \*\*Covers Spec IDs:\*\*.*/- **Covers Spec IDs:** `S1`/' "$R/specs/demo/tasks.md"
git add -A && git commit -qm spec
printf 'change\n' >> app.txt
approve() { set_field "$SPEC" Status Approved; set_field "$SPEC" "Approved By" human; set_field "$SPEC" "Approval Date" 2026-12-21; }
mode_of() { python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }
no_calls() { [ ! -e "$MOCK_CALLS" ] && [ ! -e "$MOCK_CALLS.usage" ] && [ ! -e "$MOCK_CLAUDE_CALLS" ]; }
no_attempt() { no_calls && [ ! -e "$STATE/challenge.unavailable" ] && [ ! -e "$STATE/audit.unavailable" ] && cmp -s "$TMP/h26" "$HANDOFF"; }
cp "$HANDOFF" "$TMP/h26"
rm -f "$MOCK_CALLS" "$MOCK_CALLS.usage" "$MOCK_CLAUDE_CALLS"

# --- S26.2a: lint gate ---
lint_refused() {
    [ "$RC" -eq 8 ] && [ -z "$OUT" ] && no_attempt \
        && [ "$(sed -n 1p "$TMP/err")" = "REVIEW_LINT_FAILED: 1 finding(s); run ai-workflow spec lint demo" ] \
        && [ "$(sed -n 2p "$TMP/err" | cut -d' ' -f2)" = SL07 ] && [ "$(wc -l < "$TMP/err")" -eq 2 ]
}
cp "$SPEC" "$TMP/s26"
sed -i '0,/^  - \*\*Then:/{/^  - \*\*Then:/d}' "$SPEC"
MOCK_VERDICT=READY run challenge demo
check "S26.2a: a challenge of a spec with a lint finding exits 8 without a call" lint_refused
approve
MOCK_VERDICT=PASS run audit demo --evidence "$EV"
check "S26.2a: so does an audit" lint_refused
printf '%s\n' "$secret" >> "$HANDOFF"; cp "$HANDOFF" "$TMP/h26"
MOCK_VERDICT=PASS run audit demo --evidence "$EV"
check "S26.2: lint runs before the secret scan" lint_refused
git checkout -q -- "$HANDOFF"; cp "$HANDOFF" "$TMP/h26"
cp "$TMP/s26" "$SPEC"

# --- S26.2b / S26.3d: a copy of the CLI whose linter or delegate is replaced ---
FAKE="$TMP/fake"
mkdir -p "$FAKE"
cp -R "$REPO_ROOT/bin" "$REPO_ROOT/policies" "$REPO_ROOT/prompts" "$REPO_ROOT/hooks" "$FAKE/"
mv "$FAKE/bin/ai-workflow" "$FAKE/bin/ai-workflow-real"
cat > "$FAKE/bin/ai-workflow" << 'MOCK'
#!/usr/bin/env bash
if [ "$1" = spec ] && [ -n "${FAKE_LINT+x}" ]; then printf '%s' "$FAKE_LINT"; exit "${FAKE_LINT_RC:-0}"; fi
exec "${0%/*}/ai-workflow-real" "$@"
MOCK
mv "$FAKE/bin/ai-delegate" "$FAKE/bin/ai-delegate-real"
cat > "$FAKE/bin/ai-delegate" << 'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$FAKE_ARGV"
printf '%s' "$FAKE_OUT"
MOCK
chmod +x "$FAKE/bin/ai-workflow" "$FAKE/bin/ai-delegate"
export FAKE_ARGV="$TMP/fake-argv" FAKE_OUT=""
run_fake() { RC=0; OUT="$(python3 -B "$FAKE/bin/lib/review_runner.py" "$@" 2>"$TMP/err")" || RC=$?; ERR="$(cat "$TMP/err")"; }
lint_bad=""
for case in '2|' '0|not json' '0|[]' '0|{}' '0|{"ok":"yes","findings":[],"criteria":[]}' '0|{"ok":true,"findings":{},"criteria":[]}' \
    '0|{"ok":true,"findings":[],"criteria":null}' '1|{"ok":true,"findings":[],"criteria":[]}' '0|{"ok":true,"findings":[],"criteria":[1]}'; do
    rm -f "$FAKE_ARGV"
    FAKE_LINT="${case#*|}" FAKE_LINT_RC="${case%%|*}" run_fake challenge demo
    { [ "$RC" -eq 2 ] && [ "$ERR" = "REVIEW_ERROR: spec lint unavailable" ] && [ ! -e "$FAKE_ARGV" ] && no_attempt; } \
        || lint_bad="$lint_bad [$case rc=$RC err=$ERR]"
done
check "S26.2b: a linter that fails or prints something else exits 2 without a call${lint_bad}" test -z "$lint_bad"

# --- S26.3c: schema flag, raw JSON and rendering ---
MOCK_VERDICT=NOT_READY run challenge demo
rendered_challenge() {
    [ "$RC" -eq 1 ] && [ "$OUT" = $'Looks fine\n- [Blocking] Broken: It fails\nREVIEW_VERDICT: NOT_READY' ] \
        && tr '\0' '\n' < "$MOCK_ARGV" | grep -A1 -Fx -- --json-schema | grep -Fxq "$REPO_ROOT/policies/review-verdict-challenge.schema.json" \
        && [ "$(mode_of "$STATE/challenge-r1.json")" = 0o600 ] && jq -e '.findings[0].refs == ["app.txt:1"]' "$STATE/challenge-r1.json" >/dev/null \
        && jq -e '.verdict == "NOT_READY" and .round == 1 and .failed_rounds == 1 and (has("evidence") | not)' "$STATE/challenge.json" >/dev/null \
        && grep -Eq '^\| challenge-r1 .*\| NOT_READY \|$' "$HANDOFF" && [ ! -e "$STATE/challenge.unavailable" ]
}
check "S26.3c: a challenge passes the schema, saves the raw JSON and prints one line per finding" rendered_challenge
approve
BOTH='[{"id":"S1.1","status":"met","evidence":"e"},{"id":"S1.2","status":"human_only","evidence":"live"}]'
MOCK_CRITERIA="$BOTH" MOCK_VERDICT=PASS run audit demo --evidence "$EV" --reviewer claude
rendered_audit() {
    [ "$RC" -eq 0 ] && [ "$OUT" = $'Looks fine\n- S1.1: met\n- S1.2: human_only\nREVIEW_VERDICT: PASS' ] \
        && grep -A1 -Fx -- --json-schema "$MOCK_CLAUDE_ARGV" | tail -n 1 | jq -e '.properties.criteria' >/dev/null \
        && jq -e '.criteria | length == 2' "$STATE/audit-r1.json" >/dev/null && jq -e '.verdict == "PASS"' "$STATE/audit.json" >/dev/null
}
check "S26.3c: an audit prints one line per criterion" rendered_audit

# --- S26.3d: shape and consistency ---
F_BLOCK='{"severity":"Blocking","title":"t","detail":"d","refs":[]}'
F_MINOR='{"severity":"Minor","title":"t","detail":"d","refs":[]}'
F_NON='{"severity":"NonBlocking","title":"t","detail":"d","refs":[]}'
A_BLOCK='{"severity":"Blocking","certainty":"unsure","title":"t","detail":"d","refs":[]}'
A_NON='{"severity":"NonBlocking","certainty":"confirmed","title":"t","detail":"d","refs":[]}'
met() { printf '{"id":"%s","status":"%s","evidence":"e"}' "$1" "$2"; }
verdict_bad=""
rejected() { # rejected <kind> <text expected in the reason> <reviewer output>
    local receipt; receipt="$(cat "$STATE/$1.json")"
    rm -f "$STATE/$1.unavailable" "$STATE"/*.invalid.json
    if [ "$1" = challenge ]; then set_field "$SPEC" Status Draft; else approve; fi
    if [ "$1" = challenge ]; then FAKE_OUT="$3" run_fake challenge demo; else FAKE_OUT="$3" run_fake audit demo --evidence "$EV"; fi
    local raw=("$STATE/$1"-r*.invalid.json)
    { [ "$RC" -eq 7 ] && [ -z "$OUT" ] && [ "$(wc -l < "$TMP/err")" -eq 1 ] && [[ "$ERR" == "REVIEW_VERDICT_INVALID: "* ]] \
        && grep -Fq -- "$2" <<< "$ERR" && [ "$(cat "$STATE/$1.json")" = "$receipt" ] && [ -e "$STATE/$1.unavailable" ] \
        && [ "$(cat "${raw[0]}")" = "$3" ] && [ "$(mode_of "${raw[0]}")" = 0o600 ]; } || verdict_bad="$verdict_bad [$1 '$2' rc=$RC err=$ERR]"
}
challenge() { printf '{"verdict":"%s","summary":"s","findings":[%s]}' "$1" "$2"; }
audit() { printf '{"verdict":"%s","summary":"s","criteria":[%s],"findings":[%s]}' "$1" "$2" "$3"; }
OK2="$(met S1.1 met),$(met S1.2 human_only)"
rejected challenge "not JSON" "REVIEW_VERDICT: READY"
rejected challenge "not JSON" ""
rejected challenge '$ must be of type object' '["READY"]'
rejected challenge '$.findings is missing' '{"verdict":"READY","summary":"s"}'
rejected challenge "unknown key 'extra'" '{"verdict":"READY","summary":"s","findings":[],"extra":1}'
rejected challenge '$.summary must be of type string' '{"verdict":"READY","summary":1,"findings":[]}'
rejected challenge '$.verdict must be one of READY, NOT_READY' "$(challenge PASS '')"
rejected challenge '$.findings[1].severity' "$(challenge READY "$F_MINOR,$F_NON")"
rejected challenge '$.findings[0].refs[0]' "$(challenge READY '{"severity":"Minor","title":"t","detail":"d","refs":[1]}')"
rejected challenge '$.findings[0]' "$(challenge READY '{"severity":"Minor","title":"t","detail":"d","refs":[],"x\ny":1}')"
rejected challenge "READY with a Blocking finding" "$(challenge READY "$F_BLOCK")"
rejected challenge "NOT_READY without a Blocking finding" "$(challenge NOT_READY "$F_MINOR")"
rejected audit '$.criteria is missing' '{"verdict":"PASS","summary":"s","findings":[]}'
rejected audit "unmet criteria: S1.1" "$(audit PASS "$(met S1.1 unmet),$(met S1.2 human_only)" '')"
rejected audit "PASS with a Blocking finding" "$(audit PASS "$OK2" "$A_BLOCK")"
rejected audit "FAIL without a Blocking finding" "$(audit FAIL "$OK2" "$A_NON")"
rejected audit '$.findings[0].certainty is missing' "$(audit FAIL "$OK2" "$F_BLOCK")"
rejected audit '$.findings[0].certainty must be one of confirmed, unsure' "$(audit FAIL "$OK2" "${A_BLOCK/unsure/maybe}")"
rejected audit "do not assess S1.2" "$(audit PASS "$(met S1.1 met)" '')"
rejected audit "unknown ID 'S9'" "$(audit PASS "$OK2,$(met S9 met)" '')"
rejected audit "S1.1 more than once" "$(audit PASS "$OK2,$(met S1.1 met)" '')"
rejected audit "S1.1 is not a human-only criterion" "$(audit PASS "$(met S1.1 human_only),$(met S1.2 human_only)" '')"
check "S26.3d: malformed or contradictory verdicts exit 7 and change nothing${verdict_bad}" test -z "$verdict_bad"
approve
FAKE_OUT="$(audit FAIL "$(met S1.1 unmet),$(met S1.2 met)" '')" run_fake audit demo --evidence "$EV"
check "S26.3d: FAIL with only an unmet criterion is consistent" test "$RC:$(jq -r .verdict "$STATE/audit.json")" = "1:FAIL"

# --- S26.4: runner-captured evidence ---
RAN="$TMP/ran"
mkdir -p "$TMP/tools"
for tool in just make; do printf '#!/usr/bin/env bash\necho "%s $*" >> "%s"\n' "$tool" "$RAN" > "$TMP/tools/$tool"; done
chmod +x "$TMP/tools/"*
printf 'ignored/\n' > .gitignore
approve
agents() { # agents ; stdin is AGENTS.md at a new Baseline Commit, while the working tree lists another command
    cat > AGENTS.md
    [ -s AGENTS.md ] || rm AGENTS.md
    git add -A && git commit -qm agents
    set_field "$SPEC" "Baseline Commit" "$(git rev-parse HEAD)"
    printf '## Commands\n\n- **Test (All):** `echo worktree >> %s`\n' "$RAN" > AGENTS.md
    cp "$HANDOFF" "$TMP/h26"
    rm -rf "$STATE" "$RAN" "$MOCK_CALLS" "$MOCK_CALLS.usage" "$MOCK_CLAUDE_CALLS"
}
bullets() { printf '# Rules\n\n## Commands\n\n'; while [ $# -gt 0 ]; do printf -- '- **%s:** `%s`\n' "$1" "$2"; shift 2; done; printf '\n## Next\n\n- **Test (All):** `echo next >> %s`\n' "$RAN"; }
audit_it() { MOCK_CRITERIA="$BOTH" MOCK_VERDICT=PASS PATH="$TMP/tools:$PATH" run audit demo "$@"; }
evidence_file() { echo "$STATE/audit-r$(jq -r .round "$STATE/audit.json").evidence"; } # of the last attempt with a verdict
ran() { paste -sd, "$RAN" 2>/dev/null || true; }

# S26.4a: commands come from AGENTS.md at the Baseline Commit
bullets "Install / Setup" "echo setup >> $RAN" "Test (All)" "echo all >> $RAN; echo ALL_OUT; echo ERR_OUT >&2" \
    "Test (Single / Focused)" "bash <path>" "Lint / Format Check" "pwd >> $RAN; cat" | agents
base_sha="$(git rev-parse HEAD)"
audit_it --run-verify
check "S26.4a: bullet commands run in file order, from the baseline, at the repository top" test "$RC:$(ran)" = "0:all,$R"
EVID="$(evidence_file)"
evidence_ok() {
    [ "$(sed -n 1p "$EVID")" = "# Runner-captured verification evidence" ] && grep -Fq "AGENTS.md@$base_sha" "$EVID" \
        && grep -Fq "$(jq -r .content_sha256 "$STATE/audit.json")" "$EVID" && grep -Fxq "## Test (All)" "$EVID" \
        && grep -Fxq "## Lint / Format Check" "$EVID" && [ "$(grep -Ec '^exit=0 duration=[0-9.]+s$' "$EVID")" -eq 2 ] \
        && grep -Fxq ALL_OUT "$EVID" && grep -Fxq ERR_OUT "$EVID" && ! grep -Fq "Parent-supplied" "$EVID" \
        && jq -e '.evidence == "runner"' "$STATE/audit.json" >/dev/null && [ "$(mode_of "$STATE/verify-latest.log")" = 0o600 ]
}
check "S26.4d: the evidence names its source, the content and every command" evidence_ok
printf 'x\n' >> app.txt
audit_it --run-verify --evidence "$EV"
both_ok() {
    [ "$RC" -eq 0 ] && jq -e '.evidence == "runner+parent"' "$STATE/audit.json" >/dev/null \
        && [ "$(sed -n '/^# Parent-supplied evidence (not runner-verified)$/,$p' "$(evidence_file)" | tail -n 1)" = "$(cat "$EV")" ]
}
check "S26.4d: parent evidence follows under its own heading" both_ok
audit_it --evidence "$EV"
parent_ok() { [ "$RC" -eq 0 ] && jq -e '.evidence == "parent"' "$STATE/audit.json" >/dev/null && cmp -s "$EV" "$(evidence_file)"; }
check "S26.4d: --evidence alone still works" parent_ok
receipt_states=""
for edit in 'del(.evidence)' '.evidence = "self"' '.evidence = null'; do
    cp "$STATE/audit.json" "$TMP/receipt"
    jq "$edit" "$TMP/receipt" > "$STATE/audit.json"
    run status demo
    receipt_states="$receipt_states $(sed -n 's/^audit: \([a-z]*\).*/\1/p' <<< "$OUT")"
    cp "$TMP/receipt" "$STATE/audit.json"
done
check "S26.4d: receipts may omit evidence, and unknown values are invalid" test "$receipt_states" = " current invalid invalid"

touch justfile Makefile
agents < "$REPO_ROOT/templates/AGENTS.md"
audit_it --run-verify
check "S26.4a: the command table uses just when there is a justfile" test "$RC:$(ran)" = "0:just lint,just fmt,just test,just build"
git rm -qf justfile
agents < "$REPO_ROOT/templates/AGENTS.md"
audit_it --run-verify
check "S26.4a: and make when there is only a Makefile" test "$RC:$(ran)" = "0:make lint,make fmt,make test,make build"

# S26.4b: refusals before anything runs
refused() { # refused <label> <stderr line>
    check "S26.4b: $1" test "$RC:$OUT:$ERR:$(ran):$(no_attempt && echo clean)" = "2::$2::clean"
}
git rm -qf Makefile
agents < "$REPO_ROOT/templates/AGENTS.md"
audit_it --run-verify
refused "a table without justfile or Makefile has no commands" "REVIEW_ERROR: no verification commands in AGENTS.md ## Commands"
agents < /dev/null
audit_it --run-verify
refused "AGENTS.md must exist at the baseline" "REVIEW_ERROR: AGENTS.md not found at Baseline Commit"
bullets "Test (All)" "echo all >> $RAN" "Lint" "echo hi --yolo" | agents
audit_it
refused "an audit needs evidence" "REVIEW_ERROR: audit needs --run-verify, --evidence, or both"
for value in 0 86401 1.5 -1 ten; do
    AI_WORKFLOW_VERIFY_TIMEOUT="$value" audit_it --run-verify
    refused "timeout '$value' is invalid" "REVIEW_ERROR: invalid AI_WORKFLOW_VERIFY_TIMEOUT"
done
AI_WORKFLOW_ENFORCE=off audit_it --run-verify
guard_refused() { [ "$RC" -eq 2 ] && [[ "$ERR" == "REVIEW_VERIFY_REFUSED: Lint: FORBIDDEN_FLAG"* ]] && [ "$(wc -l < "$TMP/err")" -eq 1 ] && [ -z "$(ran)" ] && no_attempt; }
check "S26.4b: a command the guard denies stops the run before the first command" guard_refused

# S26.4c: failures cost no tokens
failed() { [ "$RC" -eq 8 ] && [ -z "$OUT" ] && [ "$ERR" = "REVIEW_VERIFY_FAILED: $1; see $STATE/verify-latest.log" ] && no_attempt && [ ! -e "$STATE/audit.json" ]; }
bullets "Test (All)" "echo BROKEN; exit 3" "Lint" "echo lint >> $RAN" | agents
AI_WORKFLOW_VERIFY_TIMEOUT="" audit_it --run-verify
check "S26.4c: a failing command exits 8 without a call" failed "Test (All) exited 3"
log_ok() {
    local log="$STATE/verify-latest.log"
    [ "$(ran)" = lint ] && [ "$(mode_of "$log")" = 0o600 ] && grep -Fxq '$ echo BROKEN; exit 3' "$log" && grep -Fxq BROKEN "$log" \
        && grep -Eq '^exit=3 duration=' "$log" && grep -Eq '^exit=0 duration=' "$log"
}
check "S26.4c: every command still runs and the log has the details" log_ok
bullets "Test (All)" "sleep 30 & wait" | agents
start=$SECONDS
AI_WORKFLOW_VERIFY_TIMEOUT=1 audit_it --run-verify
check "S26.4c: a timeout kills the process group" failed "Test (All) timed out after 1s"
check "S26.4c: and returns within 10 seconds" test $((SECONDS - start)) -lt 10
check "S26.4c: the log records the timeout" grep -Eq '^exit=timeout duration=' "$STATE/verify-latest.log"

# S26.4d: truncation and the secret scan
printf '%s\n' "$secret" > "$TMP/leak"
bullets "Test (All)" "head -c 70000 /dev/zero | tr '\\0' x" "Build" "cat $TMP/leak" | agents
audit_it --run-verify
check "S26.4d: captured output is scanned for secrets" \
    test "$RC:$(grep -c '^REVIEW_SECRET_DETECTED' "$TMP/err"):$(grep -c "$secret" "$TMP/err"):$(no_attempt && echo clean)" = "2:1:0:clean"
bullets "Test (All)" "head -c 70000 /dev/zero | tr '\\0' x" | agents
audit_it --run-verify
truncated() { [ "$RC" -eq 0 ] && grep -Fxq "[truncated 4464 bytes]" "$(evidence_file)" && [ "$(tr -cd x < "$(evidence_file)" | wc -c)" -ge 65536 ] && [ "$(wc -c < "$(evidence_file)")" -lt 66500 ]; }
check "S26.4d: long output keeps the last 65536 bytes" truncated

# S26.4e: the commands must leave the reviewed tree alone
for case in "tracked:echo y >> app.txt" "untracked:echo y > made.txt" "spec:echo y >> specs/demo/spec.md"; do
    bullets "Test (All)" "${case#*:}" | agents
    audit_it --run-verify
    check "S26.4e: a command that changes a file is refused (${case%%:*})" \
        test "$RC:$ERR:$(no_attempt && echo clean)" = "2:REVIEW_ERROR: verification commands changed the tree:clean"
    rm -f made.txt; git checkout -q -- app.txt specs/demo/spec.md
done
bullets "Test (All)" "mkdir -p ignored && echo y > ignored/x" | agents
audit_it --run-verify
check "S26.4e: ignored files do not matter" test "$RC" -eq 0

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
