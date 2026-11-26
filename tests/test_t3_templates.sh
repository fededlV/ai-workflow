#!/usr/bin/env bash
# T3 verification suite: S3.1 (Project Bootstrap Templates v2.5).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AI_WF="$REPO_ROOT/bin/ai-workflow"

PASS_COUNT=0
FAIL_COUNT=0

pass() {
    printf 'PASS: %s\n' "$1"
    PASS_COUNT=$((PASS_COUNT + 1))
}

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
}

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

"$AI_WF" init "$TMP_DIR" >/dev/null
(cd "$TMP_DIR" && "$AI_WF" new-spec sample-feature >/dev/null)

# 1. AGENTS.md contains ## Commands and ## High-Risk Surfaces
if grep -Fq "## Commands" "$TMP_DIR/AGENTS.md" && grep -Fq "## High-Risk Surfaces" "$TMP_DIR/AGENTS.md"; then
    pass "S3.1.1: AGENTS.md contains ## Commands and ## High-Risk Surfaces"
else
    fail "S3.1.1: AGENTS.md missing ## Commands or ## High-Risk Surfaces"
fi

# 2. GLOSSARY.md (with v2.5 terms), CLAUDE.md, GEMINI.md, docs/adr/0000-template.md exist and non-empty
all_present=1
for f in GLOSSARY.md CLAUDE.md GEMINI.md docs/adr/0000-template.md specs/sample-feature/spec.md specs/sample-feature/tasks.md specs/sample-feature/handoff.md; do
    if [ ! -s "$TMP_DIR/$f" ]; then
        fail "S3.1.2: missing or empty $f"
        all_present=0
    fi
done
if [ "$all_present" -eq 1 ]; then
    pass "S3.1.2a: all scaffolded template files exist and are non-empty"
fi

glossary_ok=1
for term in "Tier 1" "Tier 2" "Tier 3" "High-Risk Surfaces" "adversarial-verifier" "ai-delegate"; do
    if ! grep -Fq "$term" "$TMP_DIR/GLOSSARY.md"; then
        fail "S3.1.2b: GLOSSARY.md missing v2.5 term '$term'"
        glossary_ok=0
    fi
done
if [ "$glossary_ok" -eq 1 ]; then
    pass "S3.1.2b: GLOSSARY.md contains v2.5 ubiquitous domain terms"
fi

# 3. handoff.md contains ## Delegation Sessions and ## Prompt Versions
if grep -Fq "Delegation Sessions" "$TMP_DIR/specs/sample-feature/handoff.md" \
    && grep -Fq "Prompt Versions" "$TMP_DIR/specs/sample-feature/handoff.md"; then
    pass "S3.1.3: handoff.md contains Delegation Sessions and Prompt Versions sections"
else
    fail "S3.1.3: handoff.md missing Delegation Sessions or Prompt Versions"
fi

# 4. Neither GEMINI.md nor CLAUDE.md contains legacy "Docs Only" or "NO Implementation Code"
if ! grep -Eq "Docs Only|NO Implementation Code" "$TMP_DIR/GEMINI.md" \
    && ! grep -Eq "Docs Only|NO Implementation Code" "$TMP_DIR/CLAUDE.md"; then
    pass "S3.1.4: neither GEMINI.md nor CLAUDE.md contains legacy Docs Only / NO Implementation Code"
else
    fail "S3.1.4: legacy v1 restriction strings found in GEMINI.md or CLAUDE.md"
fi

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
