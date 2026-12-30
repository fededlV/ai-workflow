#!/usr/bin/env bash
# Spec 026 S26.1: `ai-workflow spec lint` rules SL01-SL15, output contract, ranges, JSON and exit codes.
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
D="$R/specs/demo"

fixture() { # write the clean fixture
    mkdir -p "$D"
    cat > "$D/spec.md" << SPEC
# Specification: \`demo\`

- **Change ID:** \`demo\`
- **Tier:** \`Tier 3\` (Critical)
- **Surfaces:** \`app.txt\`
- **Status:** \`Draft\` <!-- human -->
- **Approved By:** \`<pending>\`
- **Approval Date:** \`<pending>\`
- **Review Gate:** \`auto\`
- **Baseline Commit:** \`$SHA\`
- **Created:** \`2026-12-20\`

## 1. Objective
## 2. Assumptions
## 3. Acceptance Criteria

### \`S1.1\`: Group
- **\`S1.1a\`:**
  - **Given:** a
  - **When:** b
  - **Then:** c
- **\`S1.1b\` (live check):**
  - Route: human-only
  - **Given:** a
  - **When:** b
  - **Then:** c

### \`S1\`: Other
- **\`S1.2\`:**
  - **Given:** a
  - **When:** b
  - **Then:** c

## 4. Non-Functional
## 5. Risks
## 6. Boundaries
SPEC
    cat > "$D/tasks.md" << 'TASKS'
# Tasks

### `T1`: Range
- **Covers Spec IDs:** `S1.1a`–`S1.1b`
- **Verification Command:** `true`
- **Status:** `[ ] pending`

### `T2`: Group
- **Covers Spec IDs:** `S1`
- **Verification Command (in a copy):** `true`
- **Status:** `[ ] pending`
TASKS
    cat > "$D/handoff.md" << 'HANDOFF'
# Handoff

- **Current Phase:** `Challenge`
- **Author Agent:** `claude`

## 1. Status
HANDOFF
}
lint() { RC=0; OUT="$("$AI_WF" spec lint "$@" 2>"$TMP/err")" || RC=$?; ERR="$(cat "$TMP/err")"; }
line_of() { grep -nF -m1 -- "$2" "$D/$1" | cut -d: -f1; }
found() { # found <file:line:RULE>... : exit 1, exactly these findings in this order, nothing on stderr
    local want got
    want="$(for f in "$@"; do printf 'specs/demo/%s:%s: %s\n' "${f%%:*}" "$(cut -d: -f2 <<< "$f")" "${f##*:}"; done)"
    got="$(sed -E 's/^([^ ]+ SL[0-9]{2}) .+$/\1/' <<< "$OUT")"
    [ "$RC" -eq 1 ] && [ -z "$ERR" ] && [ "$got" = "$want" ]
}
# bad <label> <file> <sed script> <expected findings...> : one defect on a fresh clean fixture
bad() {
    local label="$1" file="$2" script="$3"; shift 3
    fixture
    sed -i -E "$script" "$D/$file"
    lint demo
    check "$label" found "$@"
}

fixture
git add -A && git commit -qm spec
before="$(git status --porcelain --ignored)"
lint demo
check "S26.1f: a clean fixture prints exactly LINT_OK" test "$RC:$OUT:$ERR" = "0:LINT_OK demo:"
lint demo --json
json_ok() {
    [ "$RC" -eq 0 ] && jq -e '.slug == "demo" and .ok == true and .findings == []
        and [.criteria[].id] == ["S1.1a","S1.1b","S1.2"] and [.criteria[].human_only] == [false,true,false]
        and all(.criteria[]; (.line | type) == "number")
        and (keys == ["criteria","findings","ok","slug"])' >/dev/null <<< "$OUT"
}
check "S26.1f: JSON lists the criteria" json_ok
check "S26.1f: lint writes nothing" test "$(git status --porcelain --ignored)" = "$before"
(cd "$D" && "$AI_WF" spec lint demo >/dev/null) && pass "lint works from a subdirectory" || fail "lint works from a subdirectory"

# --- S26.1a header ---
for f in "Change ID" Tier Surfaces Status "Approved By" "Approval Date" "Review Gate" "Baseline Commit" Created; do
    bad "S26.1a: missing $f is SL01" spec.md "/^- \*\*$f:/d" spec.md:1:SL01
    fixture; n="$(line_of spec.md "- **$f:**")"
    sed -i -E "s/^(- \*\*$f:\*\*).*/\1 \`\` <!-- x -->/" "$D/spec.md"
    lint demo
    check "S26.1a: empty $f is SL01 at its line" found "spec.md:$n:SL01"
done
bad "S26.1a: slug mismatch is SL02" spec.md 's/^(- \*\*Change ID:\*\*).*/\1 `other`/' spec.md:3:SL02
bad "S26.1a: Tier 1 is SL03" spec.md 's/`Tier 3`/`Tier 1`/' spec.md:4:SL03
bad "S26.1a: two tiers are SL03" spec.md 's/`Tier 3`/`Tier 2 | Tier 3`/' spec.md:4:SL03
bad "S26.1a: unknown status is SL04" spec.md 's/`Draft`/`Ready`/' spec.md:6:SL04

# --- S26.1b approval ---
OK_BY='s/^(- \*\*Approved By:\*\*).*/\1 `human`/'
OK_DATE='s/^(- \*\*Approval Date:\*\*).*/\1 `2026-12-21`/'
APPROVE="s/\`Draft\`/\`Approved\`/"
bad "S26.1b: Approved with pending fields is SL05 per field" spec.md "$APPROVE" spec.md:7:SL05 spec.md:8:SL05
bad "S26.1b: Approved By pending is SL05" spec.md "$APPROVE;$OK_DATE" spec.md:7:SL05
bad "S26.1b: a malformed date is SL05" spec.md "$APPROVE;$OK_BY;s/^(- \*\*Approval Date:\*\*).*/\1 \`21 Dec 2026\`/" spec.md:8:SL05
bad "S26.1b: Approved with a baseline placeholder is SL05" spec.md "$APPROVE;$OK_BY;$OK_DATE;s/\`$SHA\`/\`<baseline-commit>\`/" spec.md:10:SL05
bad "S26.1b: Draft with an unresolvable baseline is SL05" spec.md "s/\`$SHA\`/\`deadbeef\`/" spec.md:10:SL05
fixture; sed -i "s/\`$SHA\`/\`<baseline-commit>\`/" "$D/spec.md"; lint demo
check "S26.1b: Draft with a baseline placeholder is clean" test "$RC" -eq 0
fixture; sed -i -E "$APPROVE;$OK_BY;$OK_DATE" "$D/spec.md"; lint demo
check "S26.1b: a complete approval is clean" test "$RC" -eq 0

# --- S26.1c sections and criteria ---
bad "S26.1c: a missing section is SL06" spec.md '/^## 5\./d' spec.md:1:SL06
bad "S26.1c: sections out of order are SL06" spec.md 's/^## 1\. Objective/## X/;s/^## 2\. Assumptions/## 2. A\n## 1. Objective/;/^## X$/d' spec.md:14:SL06
fixture; sed -i -E '/^### |^- \*\*`S|^  - /d' "$D/spec.md"; sed -i '/^### /,$d' "$D/tasks.md"; lint demo
check "S26.1c: section 3 without leaves is SL06 at its heading" found "spec.md:$(line_of spec.md '## 3.'):SL06"
bad "S26.1c: a missing Then is SL07" spec.md '21d' spec.md:18:SL07
bad "S26.1c: When before Given is SL07" spec.md '19s/Given/When/;20s/When/Given/' spec.md:18:SL07
bad "S26.1c: markers quoted in prose do not count" spec.md '21s/.*/  - text with **Then:** inside/' spec.md:18:SL07
bad "S26.1c: a duplicate leaf is SL08 at the second one" spec.md '29s/S1\.2/S1.1a/' spec.md:29:SL08
bad "S26.1c: a duplicate group is SL08" spec.md '28s/S1`/S1.1`/' spec.md:28:SL08 spec.md:29:SL12 tasks.md:9:SL11
bad "S26.1c: a group and leaf collision is SL08" spec.md '29s/S1\.2/S1/' spec.md:29:SL08
bad "S26.1c: a group without leaves is SL09" spec.md 's/^## 4\./### `S9`: Empty\n\n## 4./' spec.md:34:SL09

# --- S26.1d task coverage ---
bad "S26.1d: a task without Status is SL10" tasks.md '6d' tasks.md:3:SL10
bad "S26.1d: a task without Verification Command is SL10" tasks.md '5d' tasks.md:3:SL10
bad "S26.1d: a task without Covers is SL10, its leaf SL12" tasks.md '9d' spec.md:29:SL12 tasks.md:8:SL10
bad "S26.1d: an unknown ID is SL11" tasks.md '9s/`S1`/`S1`, `S7.7`/' tasks.md:9:SL11
bad "S26.1d: an uncovered leaf is SL12" tasks.md '4s/–`S1.1b`//' spec.md:22:SL12
range() { # range <label> <covers value> : T1 also covers the group, so only the range is wrong
    bad "S26.1d: $1 is SL11" tasks.md "4s/\`S1.1a.*/\`S1.1\`, $2/" tasks.md:4:SL11
}
range "a reversed range" '`S1.1b`–`S1.1a`'
range "a gap in a range" '`S1.1a`–`S1.1c`'
range "a range with mixed prefixes" '`S1.1a`–`S1.2b`'
range "a range without letters" '`S1.1`–`S1.2`'
fixture; sed -i 's/`S1.1a`–`S1.1b`/`S1.1a`-`S1.1b`/' "$D/tasks.md"; lint demo
check "S26.1d: a hyphen range is valid" test "$RC" -eq 0

fixture; sed -i '3a- **Skills:** `sdlc-software-design`, `sdlc-testing-strategy`' "$D/tasks.md"; lint demo
check "S32.5a: a task may name skills" test "$RC:$OUT:$ERR" = "0:LINT_OK demo:"

# --- S26.1e handoff ---
bad "S26.1e: an unknown phase is SL13" handoff.md 's/`Challenge`/`Building`/' handoff.md:3:SL13
bad "S26.1e: a missing phase is SL13 at line 1" handoff.md '3d' handoff.md:1:SL13
bad "S26.1e: a placeholder author is SL14" handoff.md 's/`claude`/`<claude|antigravity>`/' handoff.md:4:SL14
fixture; sed -i 's/`claude`/`<agent>`/;s/`Challenge`/`Align\/Specify`/' "$D/handoff.md"; lint demo
check "S26.1e: Align/Specify allows a placeholder author" test "$RC" -eq 0

# --- S32.4b optional header lines ---
optional() { # optional <label> <header line> <expected findings...> : the line goes after Created, as line 12
    bad "S32.4b: $1" spec.md "11a\\$2" "${@:3}"
}
fixture
sed -i '11a- **Review Specialists:** `security`, `perf`\n- **Review Effort:** `high`' "$D/spec.md"; lint demo
check "S32.4b: valid lines are clean" test "$RC:$OUT:$ERR" = "0:LINT_OK demo:"
optional "an unknown specialist is SL15" '- **Review Specialists:** `nope`' spec.md:12:SL15
optional "a repeated specialist is SL15" '- **Review Specialists:** `perf`, `perf`' spec.md:12:SL15
optional "three specialists are SL15" '- **Review Specialists:** `perf`, `data`, `iac`' spec.md:12:SL15
optional "an empty list is SL15" '- **Review Specialists:**' spec.md:12:SL15
optional "a list with only a comment is SL15" '- **Review Specialists:** <!-- none -->' spec.md:12:SL15
optional "an empty ID is SL15" '- **Review Specialists:** `perf`,' spec.md:12:SL15
optional "another effort is SL15" '- **Review Effort:** `medium`' spec.md:12:SL15
optional "a repeated effort is SL15" '- **Review Effort:** `high`, `high`' spec.md:12:SL15
optional "an empty effort is SL15" '- **Review Effort:** ``' spec.md:12:SL15

TOOL="$TMP/tool"
mkdir "$TOOL"
cp -R "$REPO_ROOT/bin" "$REPO_ROOT/policies" "$TOOL/"
policy_error() { # the linter of a copy with a broken policy exits 2 with one ERROR line
    AI_WF="$TOOL/bin/ai-workflow" lint demo
    [ "$RC" -eq 2 ] && [ -z "$OUT" ] && [ "$(wc -l < "$TMP/err")" -eq 1 ] && [[ "$ERR" == "ERROR: "* ]]
}
for state in invalid missing; do
    if [ "$state" = invalid ]; then echo '{}' > "$TOOL/policies/review-specialists.json"; else rm "$TOOL/policies/review-specialists.json"; fi
    fixture
    AI_WF="$TOOL/bin/ai-workflow" lint demo
    check "S32.4b: the policy ($state) is not read without the line" test "$RC:$OUT:$ERR" = "0:LINT_OK demo:"
    sed -i '11a- **Review Specialists:** `perf`' "$D/spec.md"
    check "S32.4b: with the line, the policy ($state) exits 2" policy_error
done

# --- output contract and usage ---
fixture
sed -i '6s/Draft/Ready/;4s/Tier 3/Tier 1/;/^## 6\./d' "$D/spec.md"
sed -i '3s/Challenge/Nope/' "$D/handoff.md"
sed -i '6d' "$D/tasks.md"
lint demo
check "S26.1: findings are sorted by file, line and rule" \
    found handoff.md:3:SL13 spec.md:1:SL06 spec.md:4:SL03 spec.md:6:SL04 tasks.md:3:SL10
first="$OUT"; lint demo
check "S26.1: output is byte-stable" test "$OUT" = "$first"
lint --json demo
json_bad() {
    [ "$RC" -eq 1 ] && jq -e '.ok == false and (.findings | length) == 5 and .findings[0].file == "specs/demo/handoff.md"
        and all(.findings[]; keys == ["file","line","message","rule"])' >/dev/null <<< "$OUT"
}
check "S26.1: JSON findings exit 1" json_bad

usage() { lint "$@"; [ "$RC" -eq 2 ] && [ -z "$OUT" ] && [ "$(wc -l < "$TMP/err")" -eq 1 ] && [[ "$ERR" == "ERROR: "* ]]; }
fixture
check "S26.1: an unknown option exits 2" usage demo --bogus
check "S26.1: an abbreviated option exits 2" usage demo --js
check "S26.1: a missing slug exits 2" usage
check "S26.1: an invalid slug exits 2" usage ../demo
check "S26.1: a missing spec exits 2" usage nope
rm "$D/tasks.md"
check "S26.1: an unreadable spec file exits 2" usage demo

printf '\n%d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
