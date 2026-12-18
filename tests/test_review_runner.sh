#!/usr/bin/env bash
# Spec 021 S21.3–S21.6 and Spec 022 S22.1: review runner, reviewers, receipts, diffs and secret gate (mock CLIs only).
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
cat > "$TMP/agy" << 'MOCK'
#!/usr/bin/env bash
echo call >> "$MOCK_CALLS"
printf '%s\0' "$@" > "$MOCK_ARGV"
[ -n "${MOCK_SLEEP:-}" ] && sleep "$MOCK_SLEEP"
[ -n "${MOCK_FAIL:-}" ] && { printf '{"conversation_id":"c","status":"ERROR","response":""}\n'; exit 0; }
jq -cn --arg r "$MOCK_RESPONSE" '{conversation_id:"conv-x",status:"SUCCESS",response:$r}'
MOCK
chmod +x "$TMP/agy"
export AI_DELEGATE_AGY_BIN="$TMP/agy" MOCK_CALLS="$TMP/calls" MOCK_ARGV="$TMP/argv" MOCK_RESPONSE=""
calls() { if [ -f "$MOCK_CALLS" ]; then wc -l < "$MOCK_CALLS" | tr -d ' '; else echo 0; fi; }
reset() { rm -rf "$STATE" "$MOCK_CALLS" "$MOCK_ARGV"; git -C "$R" checkout -q -- . 2>/dev/null || true; }

set_field "$SPEC" Status Draft
set_field "$SPEC" Tier "Tier 3 (Critical)"
git add -A && git commit -qm spec

MOCK_RESPONSE=$'Looks fine\nREVIEW_VERDICT: READY\n' run challenge demo
ready_ok() {
    [ "$RC" -eq 0 ] && grep -Fq "Looks fine" <<< "$OUT" \
        && jq -e '.verdict == "READY" and .round == 1 and .failed_rounds == 0 and .prompt == "architect/spec-challenge@v3"' "$STATE/challenge.json" >/dev/null \
        && tr '\0' '\n' < "$MOCK_ARGV" | grep -A1 -Fx -- --model | grep -Fxq gemini-4-neon-high \
        && ! tr '\0' '\n' < "$MOCK_ARGV" | grep -Fxq -- --effort \
        && grep -Eq '^\| challenge-r1 \| gemini \| gemini-4-neon-high \|' "$HANDOFF" \
        && grep -Eq '^\| challenge-r1 \| architect/spec-challenge@v3 \| - \| gemini-4-neon-high \|.*\| READY \|$' "$HANDOFF" \
        && [ "$(grep -c 'Status:.*Draft' "$SPEC")" -eq 1 ] \
        && [ "$(stat -c '%a' "$STATE" 2>/dev/null || stat -f '%Lp' "$STATE")" = 700 ]
}
check "S21.3/S23.2a: READY exits 0, routes gemini-4-neon-high (no --effort), writes receipt & handoff model, leaves Status alone" ready_ok
run status demo
check "S21.6: the new receipt is current" grep -Fxq "challenge: current verdict=READY round=1 failed_rounds=0" <<< "$OUT"

unparsed_ok=1
for resp in "NOT READY FOR APPROVAL" $'REVIEW_VERDICT: READY\ntrailing' "REVIEW_VERDICT: PASS" "Verdict REVIEW_VERDICT: READY" "REVIEW_VERDICT: READY."; do
    reset
    MOCK_RESPONSE="$resp" run challenge demo
    if [ "$RC" -ne 7 ] || [ -e "$STATE/challenge.json" ]; then unparsed_ok=0; echo "accepted: $resp (rc=$RC)" >&2; fi
done
reset
MOCK_FAIL=1 run challenge demo
[ "$RC" -eq 7 ] && [ ! -e "$STATE/challenge.json" ] || unparsed_ok=0
check "S21.5: unparseable or failed reviews exit 7 without a receipt" test "$unparsed_ok" -eq 1

MOCK_RESPONSE="REVIEW_VERDICT: NOT_READY" run challenge demo
retry_ok() {
    [ "$RC" -eq 1 ] && grep -Eq '^\| challenge-r2 .*\| NOT_READY \|$' "$HANDOFF" \
        && grep -Eq '^\| challenge-r1 \| architect.*\| - \|$' "$HANDOFF" \
        && ! tr '\0' '\n' < "$MOCK_ARGV" | grep -Fxq -- --conversation \
        && jq -e '.round == 2 and .failed_rounds == 1' "$STATE/challenge.json" >/dev/null
}
check "S21.3: a retry after a failed attempt uses a new attempt ID and session" retry_ok
export MOCK_RESPONSE="REVIEW_VERDICT: NOT_READY"
run challenge demo
run challenge demo
before="$(calls)"
run challenge demo
limit_ok() { [ "$RC" -eq 9 ] && grep -Fq "REVIEW_ROUND_LIMIT" <<< "$ERR" && [ "$(calls)" = "$before" ]; }
check "S21.3: the fourth consecutive failed round exits 9 without calling Gemini" limit_ok
MOCK_RESPONSE="REVIEW_VERDICT: READY" run challenge demo --force-round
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

MOCK_SLEEP=3 MOCK_RESPONSE="REVIEW_VERDICT: READY" "$AI_WF" review challenge demo >/dev/null 2>&1 &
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
MOCK_RESPONSE="REVIEW_VERDICT: PASS" run audit demo --evidence "$EV"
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
        && tr '\0' '\n' < "$MOCK_ARGV" | grep -A1 -Fx -- --model | grep -Fxq gemini-4-neon-high \
        && ! tr '\0' '\n' < "$MOCK_ARGV" | grep -Fxq -- --effort \
        && grep -Eq '^\| audit-r1 \| gemini \| gemini-4-neon-high \|' "$TMP/handoff-audit-g" \
        && tr '\0' '\n' < "$MOCK_ARGV" | grep -Fq "\"read_file($PATCH)\",\"read_file($STATE/audit-r1.evidence)\"" \
        && jq -e '.verdict == "PASS" and .prompt == "reviewer/adversarial-diff-review@v4"' "$STATE/audit.json" >/dev/null
}
check "S21.4/S23.2a: audit routes gemini-4-neon-high (no --effort), records model in handoff, and sends readable diff files" audit_ok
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
MOCK_RESPONSE="REVIEW_VERDICT: FAIL" run audit demo --evidence "$EV"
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
    MOCK_RESPONSE="REVIEW_VERDICT: PASS" run audit demo --evidence "$EV" --force-round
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
MOCK_RESPONSE="REVIEW_VERDICT: PASS" run audit demo --evidence "$EV" --force-round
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
MOCK_RESPONSE=$'MODEL_OUTPUT\nREVIEW_VERDICT: PASS' saving audit demo --evidence "$EV" --force-round
audit_saved() { [ "$RC" -eq 0 ] && saved audit PASS reviewer/adversarial-diff-review@v4; }
check "S21.8: an audit saves verdict, attempt, prompt and commit, without diff, prompt or model output" audit_saved
AI_WORKFLOW_TELEMETRY=on AI_WORKFLOW_STATE_DIR="$TMP/tel" MOCK_RESPONSE="REVIEW_VERDICT: PASS" run audit demo --evidence "$EV" --force-round
set_field "$SPEC" Tier "Tier 2 (Feature)"
AI_WORKFLOW_TELEMETRY=on AI_WORKFLOW_STATE_DIR="$TMP/tel" MOCK_RESPONSE="REVIEW_VERDICT: PASS" run audit demo --evidence "$EV" --force-round
set_field "$SPEC" Tier "Tier 3"
check "S21.3: ai-delegate receives the spec's tier" test "$(jq -r .tier "$TMP/tel/telemetry.jsonl" | paste -sd,)" = "Tier 3,Tier 2"
set_field "$SPEC" Status Draft
MOCK_RESPONSE=$'MODEL_OUTPUT\nREVIEW_VERDICT: NOT_READY' saving challenge demo --force-round
challenge_saved() { [ "$RC" -eq 1 ] && saved challenge NOT_READY architect/spec-challenge@v3; }
check "S21.8: a NOT_READY challenge is saved too" challenge_saved
none_ok=1
MOCK_RESPONSE="no verdict" saving challenge demo --force-round
{ [ "$RC" -eq 7 ] && [ ! -s "$ENGRAM_CALLS" ]; } || none_ok=0
MOCK_FAIL=1 saving challenge demo --force-round
{ [ "$RC" -eq 7 ] && [ ! -s "$ENGRAM_CALLS" ]; } || none_ok=0
check "S21.8: reviews without a verdict save nothing" test "$none_ok" -eq 1
fail_ok=1
for pair in READY:0 NOT_READY:1; do
    MOCK_ENGRAM_FAIL=1 MOCK_RESPONSE="REVIEW_VERDICT: ${pair%%:*}" saving challenge demo --force-round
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
jq -cn --arg r "$MOCK_RESPONSE" '{session_id:"claude-s",is_error:false,permission_denials:[],result:$r}'
MOCK
chmod +x "$TMP/claude"
export AI_DELEGATE_CLAUDE_BIN="$TMP/claude" MOCK_CLAUDE_CALLS="$TMP/claude-calls" MOCK_CLAUDE_ARGV="$TMP/claude-argv"
set_field "$SPEC" Status Draft
sed -i '/Author Agent/d; s/^- \*\*Current Phase:.*/&\n- **Author Agent:** `-`/' "$HANDOFF"
cp "$HANDOFF" "$TMP/handoff-s22"
export MOCK_RESPONSE="REVIEW_VERDICT: READY"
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
check "S22.1a: the first source with a value selects the reviewer${pick_bad}" test -z "$pick_bad"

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
MOCK_RESPONSE="REVIEW_VERDICT: READY" run challenge demo --reviewer claude
claude_challenge_ok() {
    [ "$RC" -eq 0 ] \
        && grep -A1 -Fx -- --model "$MOCK_CLAUDE_ARGV" | grep -Fxq opus \
        && grep -A1 -Fx -- --effort "$MOCK_CLAUDE_ARGV" | grep -Fxq high \
        && grep -Eq '^\| challenge-r1 \| claude \| opus \| claude-s \|' "$HANDOFF" \
        && grep -Eq '^\| challenge-r1 \| architect/spec-challenge@v3 \| - \| opus \|.*\| READY \|$' "$HANDOFF"
}
check "S23.2a: Claude challenge passes --model opus --effort high and records opus in handoff.md" claude_challenge_ok

set_field "$SPEC" Status Approved
cp "$TMP/handoff-s22" "$HANDOFF"
: > "$ENGRAM_CALLS"
MOCK_RESPONSE="REVIEW_VERDICT: PASS" saving audit demo --evidence "$EV" --reviewer claude --force-round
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
git checkout -q -- "$HANDOFF"

git stash -qu && set_field "$SPEC" "Baseline Commit" HEAD && git commit -qam rebase
set_field "$SPEC" "Baseline Commit" "$(git rev-parse HEAD)"
git commit -qam rebase2 && git tag empty-base
set_field "$SPEC" "Baseline Commit" empty-base && git commit -qam rebase3 && git tag -f empty-base >/dev/null
run audit demo --evidence "$EV"
empty_ok() { [ "$RC" -eq 2 ] && grep -Fq "no changes" <<< "$ERR"; }
check "S21.4b: an empty diff exits 2" empty_ok

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
