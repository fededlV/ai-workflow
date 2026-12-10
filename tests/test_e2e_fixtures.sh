#!/usr/bin/env bash
# Spec 017 verification suite: S17.1–S17.5 (portability, root README, install.sh,
# CLI help/version/clone-path portability, and real-fixture E2E validation).
set -euo pipefail

SECONDS=0
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
REAL_HOME="${HOME:?HOME must be set}"

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP_BASE="$(mktemp -d)"
trap 'rm -rf "$TMP_BASE"' EXIT

ISO_HOME="$TMP_BASE/iso_home"
mkdir -p "$ISO_HOME"

# M1 fail-fast guard: ensure ISO_HOME is strictly isolated from real HOME
ISO_HOME_REAL="$(python3 -B -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$ISO_HOME")"
REAL_HOME_REAL="$(python3 -B -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$REAL_HOME")"
TMP_BASE_REAL="$(python3 -B -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$TMP_BASE")"
if [ "$ISO_HOME_REAL" = "$REAL_HOME_REAL" ] || [[ "$ISO_HOME_REAL" != "$TMP_BASE_REAL/"* ]]; then
    printf 'FATAL: ISO_HOME (%s) is not isolated under TMP_BASE (%s)\n' "$ISO_HOME_REAL" "$TMP_BASE_REAL" >&2
    exit 99
fi

# --- S17.3: bin/ai-workflow, bin/project-bootstrap & bin/ai-delegate portability, help & version ---
readlink_hits="$((grep -cE 'readlink -[fm]' "$REPO_ROOT/bin/ai-workflow" "$REPO_ROOT/bin/project-bootstrap" "$REPO_ROOT/bin/ai-delegate" || true) | awk -F: '{s+=$2} END{print s+0}')"
if [ "$readlink_hits" -eq 0 ]; then
    pass "S17.3(a): zero GNU readlink -f/-m calls in bin/ai-workflow, bin/project-bootstrap, bin/ai-delegate"
else
    fail "S17.3(a): found $readlink_hits readlink -f/-m calls in CLI scripts"
fi

CLONE_DIR="$TMP_BASE/custom-clone/ai-workflow"
mkdir -p "$CLONE_DIR"
tar -C "$REPO_ROOT" --exclude=.git -cf - . | tar -C "$CLONE_DIR" -xf -
CLONE_REAL="$(python3 -B -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$CLONE_DIR")"

LINK_BIN_DIR="$TMP_BASE/link_bin"
mkdir -p "$LINK_BIN_DIR"
ln -s "$CLONE_DIR/bin/ai-workflow" "$LINK_BIN_DIR/ai-workflow"

EXPECTED_VER="$(tr -d '[:space:]' < "$REPO_ROOT/VERSION")"
ver_ok=1
for flag in version --version -v; do
    v_out="$(env -u AI_WORKFLOW_ROOT -u XDG_CONFIG_HOME HOME="$ISO_HOME" "$LINK_BIN_DIR/ai-workflow" "$flag" 2>&1)"
    if [ "$v_out" != "ai-workflow $EXPECTED_VER" ]; then
        ver_ok=0
        fail "S17.3(b): '$flag' returned '$v_out', expected 'ai-workflow $EXPECTED_VER'"
    fi
done
if [ "$ver_ok" -eq 1 ]; then
    pass "S17.3(b): version / --version / -v all return 'ai-workflow $EXPECTED_VER'"
fi

NO_VER_DIR="$TMP_BASE/no-ver-clone"
mkdir -p "$NO_VER_DIR/bin"
cp "$CLONE_DIR/bin/ai-workflow" "$NO_VER_DIR/bin/ai-workflow"
rc=0
nv_err="$(env -u AI_WORKFLOW_ROOT -u XDG_CONFIG_HOME HOME="$ISO_HOME" "$NO_VER_DIR/bin/ai-workflow" version 2>&1)" || rc=$?
if [ "$rc" -eq 1 ] && printf '%s' "$nv_err" | grep -Fq "VERSION_ERROR"; then
    pass "S17.3(c): missing VERSION exits 1 with VERSION_ERROR"
else
    fail "S17.3(c): expected rc=1 VERSION_ERROR, got rc=$rc err='$nv_err'"
fi

help_out="$(env -u AI_WORKFLOW_ROOT -u XDG_CONFIG_HOME HOME="$ISO_HOME" "$LINK_BIN_DIR/ai-workflow" help 2>&1)"
help_ok=1
for token in "version" "PROFILES:" "PACKS:" "INSTALL:" "./install.sh" \
    "ci|docker|devcontainer|sre|docs|api-contracts|data-docs|release|templates|k8s-gitops|cloud-aws|cloud-gcp|toolchain|ai-app|mobile"; do
    if ! printf '%s' "$help_out" | grep -Fq "$token"; then
        help_ok=0
        fail "S17.3(d): help output missing '$token'"
    fi
done
if [ "$help_ok" -eq 1 ]; then
    pass "S17.3(d): help documents version, PROFILES, PACKS, INSTALL, and all 15 add modules"
fi

sync_dry="$(env -u AI_WORKFLOW_ROOT -u XDG_CONFIG_HOME HOME="$ISO_HOME" "$LINK_BIN_DIR/ai-workflow" sync-links --dry-run 2>&1)"
if printf '%s' "$sync_dry" | grep -Fq -- "-> $CLONE_REAL/bin/ai-workflow" \
    && ! printf '%s' "$sync_dry" | grep -Fq "$REAL_HOME/.config/ai-workflow"; then
    pass "S17.3(e): symlinked sync-links --dry-run resolves non-standard clone path ($CLONE_REAL)"
else
    fail "S17.3(e): symlinked sync-links --dry-run did not resolve $CLONE_REAL (out=$sync_dry)"
fi

prompt_out="$(env -u AI_WORKFLOW_ROOT -u XDG_CONFIG_HOME HOME="$ISO_HOME" "$LINK_BIN_DIR/ai-workflow" prompts resolve reviewer/adversarial-diff-review 2>&1)"
if [ -n "$prompt_out" ] && printf '%s' "$prompt_out" | grep -Fq "Adversarial Verifier"; then
    pass "S17.3(f): symlinked prompts resolve works from non-standard clone without AI_WORKFLOW_ROOT"
else
    fail "S17.3(f): symlinked prompts resolve failed (out=$prompt_out)"
fi

echo ""
printf 'Summary: %d passed, %d failed (elapsed: %ds)\n' "$PASS_COUNT" "$FAIL_COUNT" "$SECONDS"
[ "$FAIL_COUNT" -eq 0 ]
