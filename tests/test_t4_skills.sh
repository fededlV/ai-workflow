#!/usr/bin/env bash
# T4 verification suite: S4.1–S4.3 (sdlc-studio plugin, adversarial-verifier,
# 10 skills, cross-environment symlinks, legacy subagent exclusion, anti-duplication).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN_SRC="$REPO_ROOT/plugins/sdlc-studio"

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

SKILLS=(
    "sdlc-intake-and-spec"
    "sdlc-model-router"
    "sdlc-tdd-builder"
    "sdlc-qa-and-browser"
    "sdlc-security-and-adversarial-review"
    "sdlc-release-and-observability"
    "sdlc-testing-strategy"
    "sdlc-orchestrator"
    "sdlc-code-intelligence"
    "sdlc-software-design"
)

# S4.1: Schema validation for plugin.json, adversarial-verifier.md, and all 10 SKILL.md
if python3 "$REPO_ROOT/tests/validate_schemas.py" --skills >/dev/null 2>&1; then
    pass "S4.1: validate_schemas.py --skills passes"
else
    fail "S4.1: validate_schemas.py --skills failed"
fi

# S4.1 extra: sdlc-model-router/scripts/ai-delegate.sh symlink resolves to bin/ai-delegate
ROUTER_SCRIPT="$PLUGIN_SRC/skills/sdlc-model-router/scripts/ai-delegate.sh"
if [ -L "$ROUTER_SCRIPT" ] && [ "$(readlink -f "$ROUTER_SCRIPT")" = "$REPO_ROOT/bin/ai-delegate" ]; then
    pass "S4.1b: sdlc-model-router/scripts/ai-delegate.sh resolves to bin/ai-delegate"
else
    fail "S4.1b: sdlc-model-router/scripts/ai-delegate.sh missing or invalid symlink"
fi

# S4.2.1: ~/.gemini/config/plugins/sdlc-studio symlink
AGY_PLUGIN="$HOME/.gemini/config/plugins/sdlc-studio"
if [ -L "$AGY_PLUGIN" ] && [ "$(readlink -f "$AGY_PLUGIN")" = "$PLUGIN_SRC" ]; then
    pass "S4.2.1: ~/.gemini/config/plugins/sdlc-studio symlink valid"
else
    fail "S4.2.1: ~/.gemini/config/plugins/sdlc-studio symlink missing or invalid"
fi

# S4.2.2: Claude Code skills & adversarial-verifier symlinks
all_claude_links=1
for skill in "${SKILLS[@]}"; do
    dst="$HOME/.claude/skills/$skill"
    if [ ! -L "$dst" ] || [ ! -f "$dst/SKILL.md" ]; then
        fail "S4.2.2: ~/.claude/skills/$skill missing or broken symlink"
        all_claude_links=0
    fi
done
VERIFIER_DST="$HOME/.claude/agents/adversarial-verifier.md"
if [ ! -L "$VERIFIER_DST" ] || [ "$(readlink -f "$VERIFIER_DST")" != "$PLUGIN_SRC/agents/adversarial-verifier.md" ]; then
    fail "S4.2.2: ~/.claude/agents/adversarial-verifier.md missing or invalid symlink"
    all_claude_links=0
fi
if [ "$all_claude_links" -eq 1 ]; then
    pass "S4.2.2: all 10 Claude skills and adversarial-verifier.md symlinks valid"
fi

# S4.2.3: Legacy agent-skills/agents does not exist
if [ ! -e "$HOME/.gemini/config/plugins/agent-skills/agents" ]; then
    pass "S4.2.3: legacy ~/.gemini/config/plugins/agent-skills/agents absent"
else
    fail "S4.2.3: legacy ~/.gemini/config/plugins/agent-skills/agents still exists"
fi

# S4.3: Zero prose duplication against GLOBAL_RULES.md
if python3 "$REPO_ROOT/tests/validate_schemas.py" --no-duplication >/dev/null 2>&1; then
    pass "S4.3: zero prose duplication (>=50 chars) against GLOBAL_RULES.md"
else
    fail "S4.3: prose duplication check failed"
fi

# S5.4 negative test: exact 41-line sdlc-testing-strategy/SKILL.md must fail validate_schemas.py --skills
TMP_PLUGIN="$(mktemp -d)"
trap 'rm -rf "$TMP_PLUGIN"' EXIT
cp -a "$PLUGIN_SRC/." "$TMP_PLUGIN/"
cur_lines="$(wc -l < "$TMP_PLUGIN/skills/sdlc-testing-strategy/SKILL.md" | tr -d ' ')"
pad_needed=$(( 41 - cur_lines ))
for _ in $(seq 1 "$pad_needed"); do
    printf '# extra line\n' >> "$TMP_PLUGIN/skills/sdlc-testing-strategy/SKILL.md"
done
set +e
neg_out="$(AI_WORKFLOW_PLUGIN_DIR="$TMP_PLUGIN" python3 "$REPO_ROOT/tests/validate_schemas.py" --skills 2>&1)"
neg_rc=$?
set -e
if [ "$neg_rc" -ne 0 ] && printf '%s' "$neg_out" | grep -Fq "exceeds max_lines=40"; then
    pass "S5.4: negative test confirms >40-line sdlc-testing-strategy/SKILL.md fails schema check"
else
    fail "S5.4: negative 41-line skill test should fail (rc=$neg_rc, out=$neg_out)"
fi

# S22.4a negative test: a 56-line sdlc-orchestrator/SKILL.md must fail validate_schemas.py --skills
rm -rf "$TMP_PLUGIN" && mkdir -p "$TMP_PLUGIN" && cp -a "$PLUGIN_SRC/." "$TMP_PLUGIN/"
ORCH="$TMP_PLUGIN/skills/sdlc-orchestrator/SKILL.md"
for _ in $(seq "$(wc -l < "$ORCH")" 55); do
    printf '# extra line\n' >> "$ORCH"
done
neg_rc=0
neg_out="$(AI_WORKFLOW_PLUGIN_DIR="$TMP_PLUGIN" python3 "$REPO_ROOT/tests/validate_schemas.py" --skills 2>&1)" || neg_rc=$?
if [ "$neg_rc" -ne 0 ] && printf '%s' "$neg_out" | grep -Fq "sdlc-orchestrator/SKILL.md exceeds max_lines=55 (56 lines)"; then
    pass "S22.4a: negative test confirms >55-line sdlc-orchestrator/SKILL.md fails schema check"
else
    fail "S22.4a: negative 56-line skill test should fail (rc=$neg_rc, out=$neg_out)"
fi

# S24.3a negative test: a 51-line sdlc-code-intelligence/SKILL.md must fail validate_schemas.py --skills
rm -rf "$TMP_PLUGIN" && mkdir -p "$TMP_PLUGIN" && cp -a "$PLUGIN_SRC/." "$TMP_PLUGIN/"
CI_SKILL="$TMP_PLUGIN/skills/sdlc-code-intelligence/SKILL.md"
if [ -f "$CI_SKILL" ]; then
    for _ in $(seq "$(wc -l < "$CI_SKILL")" 50); do
        printf '# extra line\n' >> "$CI_SKILL"
    done
    neg_rc=0
    neg_out="$(AI_WORKFLOW_PLUGIN_DIR="$TMP_PLUGIN" python3 "$REPO_ROOT/tests/validate_schemas.py" --skills 2>&1)" || neg_rc=$?
    if [ "$neg_rc" -ne 0 ] && printf '%s' "$neg_out" | grep -Fq "sdlc-code-intelligence/SKILL.md exceeds max_lines=50 (51 lines)"; then
        pass "S24.3a: negative test confirms >50-line sdlc-code-intelligence/SKILL.md fails schema check"
    else
        fail "S24.3a: negative 51-line skill test should fail (rc=$neg_rc, out=$neg_out)"
    fi
else
    fail "S24.3a: missing $CI_SKILL"
fi

# S32.5a / S32.5b: the builder's skills and the software design skill
says() { # says <label> <file> <text>... ; line breaks do not matter
    local label="$1" file="$REPO_ROOT/$2" text want missing=""; shift 2
    text="$(tr -s '\n ' ' ' < "$file" 2>/dev/null)" || text=""
    for want in "$@"; do [[ "$text" == *"$want"* ]] || missing="$missing [$want]"; done
    if [ -z "$missing" ]; then pass "$label"; else fail "$label:$missing"; fi
}
DESIGN="plugins/sdlc-studio/skills/sdlc-software-design/SKILL.md"
says "S32.5b: the design skill decides about every topic" "$DESIGN" "same business rule" "SOLID" "real boundar" "problem that exists now" \
    "Coupling" "small green steps" "existing architecture" "packs" "linters" "\`Blocking\` only when" "concrete harm"
if [ "$(wc -l < "$REPO_ROOT/$DESIGN")" -le 60 ] && [ "$(wc -c < "$REPO_ROOT/$DESIGN")" -le 3000 ]; then
    pass "S32.5c: the design skill leaves room in the budget"
else
    fail "S32.5c: the design skill is missing or too long"
fi
says "S32.5a: the task template has the optional line" "templates/specs/_template/tasks.md" "- **Skills:**"
says "S32.5a: the orchestrator passes the skills and keeps its rules" "plugins/sdlc-studio/skills/sdlc-orchestrator/SKILL.md" \
    "\`Skills\` line" "one builder per task" "Run tasks in parallel only when they share no files and no dependency"

# S32.4c / S32.7a: the rules describe specialists, adjudication and the two header lines
SK="plugins/sdlc-studio/skills"
says "S32.4c: intake says when to ask for high effort or a specialist" "$SK/sdlc-intake-and-spec/SKILL.md" "\`Review Effort: high\`" \
    "new architecture" "authentication or permissions" "irreversible data migration" "public contract" "concurrency" "money" "root cause" \
    "\`Review Specialists\`" "paths do not show"
says "S32.7a: the orchestrator explains the parts of an audit" "$SK/sdlc-orchestrator/SKILL.md" "specialist" "REVIEW_ADJUDICATION_FAILED"
says "S32.7a: the security skill names the specialists" "$SK/sdlc-security-and-adversarial-review/SKILL.md" "review-specialists.json" "\`unsure\`"
says "S32.7a: the global rules mention specialists" GLOBAL_RULES.md "specialist" "\`high\` effort"
says "S32.7a: the glossary defines the new terms" GLOSSARY.md "**Specialist Reviewer:**" "**Finding Adjudication:**" "\`SL01\`–\`SL15\`"
says "S32.7a: the README documents the header lines" README.md "Review Specialists" "Review Effort"
says "S32.7a: the changelog has the change" CHANGELOG.md "\`specs/032\`" "sdlc-software-design"
says "S32.7a: the enforcement matrix has the selection" docs/enforcement-matrix.md "specialists.py"
says "S32.7b: ADR 0014 has the decision, alternatives, results and limits" docs/adr/0014-specialized-reviewers.md \
    "## Decision" "## Alternatives Considered" "## Replay of Past Audits" "### Limits" "not replayed"

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
