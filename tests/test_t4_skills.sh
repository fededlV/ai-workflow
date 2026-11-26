#!/usr/bin/env bash
# T4 verification suite: S4.1–S4.3 (sdlc-studio plugin, adversarial-verifier,
# 6 skills, cross-environment symlinks, legacy subagent exclusion, anti-duplication).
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
)

# S4.1: Schema validation for plugin.json, adversarial-verifier.md, and all 6 SKILL.md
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
    pass "S4.2.2: all 6 Claude skills and adversarial-verifier.md symlinks valid"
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

printf '\nSummary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
