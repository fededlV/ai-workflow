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

# --- S17.1: Root README.md completeness, line budget & secret hygiene ---
README_FILE="$REPO_ROOT/README.md"
readme_lines="$(wc -l < "$README_FILE" | tr -d ' ')"
readme_ok=1
if [ ! -f "$README_FILE" ] || [ "$readme_lines" -gt 220 ]; then
    readme_ok=0
    fail "S17.1(a): README.md missing or exceeds 220 lines ($readme_lines)"
fi
for tok in "Bash >= 4" "brew install bash" "python3" "PyYAML" "./install.sh" "--with-hooks" \
    "minimal" "standard" "full" \
    "core" "lang-ts" "lang-python" "lang-go" "lang-java" "api" "web" "mobile" "data" "infra" "ai-app" \
    "ci" "docker" "devcontainer" "sre" "docs" "api-contracts" "data-docs" "release" "templates" \
    "k8s-gitops" "cloud-aws" "cloud-gcp" "toolchain" \
    "~/.ai-setup-backup/" "antigravity-hooks.json" "claude-settings.json" "bash tests/run_all.sh"; do
    if ! grep -Fq -- "$tok" "$README_FILE"; then
        readme_ok=0
        fail "S17.1(b): README.md missing required token '$tok'"
    fi
done
if ! python3 -B -c "import sys; sys.path.insert(0, '$REPO_ROOT/bin/lib'); import secret_scan; from pathlib import Path; f = secret_scan.scan_file(Path('$README_FILE')); assert not f, f" 2>/dev/null; then
    readme_ok=0
    fail "S17.1(c): README.md failed secret_scan.scan_file()"
fi
if [ "$readme_ok" -eq 1 ]; then
    pass "S17.1: root README.md ($readme_lines <= 220 lines) has all required sections and 0 secret findings"
fi

# --- S17.2: Portable install.sh behavior, idempotency, conflict guard & prerequisite checks ---
INSTALL_SH="$REPO_ROOT/install.sh"
if bash -n "$INSTALL_SH" && [ "$( (grep -cE 'readlink -[fm]|sha256sum|sed -i|stat -c' "$INSTALL_SH" || true) )" -eq 0 ]; then
    pass "S17.2(0): install.sh syntax valid and zero GNU-only commands"
else
    fail "S17.2(0): install.sh syntax or GNU-only command check failed"
fi

if "$INSTALL_SH" --help 2>&1 | grep -Fq "USAGE:"; then
    pass "S17.2(a): install.sh --help exits 0 and prints usage"
else
    fail "S17.2(a): install.sh --help failed"
fi

rc=0
unk_err="$("$INSTALL_SH" --unknown-flag 2>&1)" || rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$unk_err" | grep -Fq "USAGE_ERROR"; then
    pass "S17.2(b): install.sh --unknown-flag exits 2 with USAGE_ERROR"
else
    fail "S17.2(b): expected rc=2 USAGE_ERROR, got rc=$rc err='$unk_err'"
fi

DRY_HOME="$TMP_BASE/inst_dry"
mkdir -p "$DRY_HOME"
dry_out="$(HOME="$DRY_HOME" "$INSTALL_SH" --dry-run 2>&1)"
dry_entries="$(find "$DRY_HOME" -mindepth 1 | wc -l | tr -d ' ')"
if printf '%s' "$dry_out" | grep -Fq "DRY-RUN COMPLETE" && [ "$dry_entries" -eq 0 ]; then
    pass "S17.2(c1): install.sh --dry-run exits 0 with zero writes to ISO_HOME"
else
    fail "S17.2(c1): install.sh --dry-run wrote $dry_entries entries (out=$dry_out)"
fi

mkdir -p "$DRY_HOME/.gemini"
printf 'custom-gemini\n' > "$DRY_HOME/.gemini/GEMINI.md"
dry_conf="$(HOME="$DRY_HOME" "$INSTALL_SH" --dry-run 2>&1)"
if printf '%s' "$dry_conf" | grep -Fq "CONFLICT:" && [ "$(cat "$DRY_HOME/.gemini/GEMINI.md")" = "custom-gemini" ]; then
    pass "S17.2(c2): install.sh --dry-run with conflict exits 0, prints CONFLICT, leaves file untouched"
else
    fail "S17.2(c2): install.sh --dry-run conflict check failed (out=$dry_conf)"
fi

LIVE_HOME="$TMP_BASE/inst_live"
mkdir -p "$LIVE_HOME"
live_out="$(HOME="$LIVE_HOME" "$INSTALL_SH" 2>&1)"
if [ -L "$LIVE_HOME/.local/bin/ai-workflow" ] \
    && [ -L "$LIVE_HOME/.local/bin/ai-delegate" ] \
    && [ -L "$LIVE_HOME/.local/bin/project-bootstrap" ] \
    && [ -L "$LIVE_HOME/.gemini/GEMINI.md" ] \
    && [ -f "$LIVE_HOME/.claude/CLAUDE.md" ] \
    && printf '%s' "$live_out" | grep -Fq 'export PATH="$HOME/.local/bin:$PATH"' \
    && [ ! -e "$LIVE_HOME/.bashrc" ] && [ ! -e "$LIVE_HOME/.zshrc" ]; then
    pass "S17.2(d): clean live install creates symlinks/CLAUDE.md, prints PATH hint, leaves rc files absent"
else
    fail "S17.2(d): clean live install check failed (out=$live_out)"
fi

idem_out="$(HOME="$LIVE_HOME" "$INSTALL_SH" 2>&1)"
if printf '%s' "$idem_out" | grep -Fq "STATUS: OK (0 changes)"; then
    pass "S17.2(e): second install.sh run is strictly idempotent (STATUS: OK (0 changes))"
else
    fail "S17.2(e): second install.sh run was not idempotent (out=$idem_out)"
fi

CONF_HOME="$TMP_BASE/inst_conflict"
mkdir -p "$CONF_HOME/.gemini"
printf 'original-gemini-content\n' > "$CONF_HOME/.gemini/GEMINI.md"
rc=0
conf_err="$(HOME="$CONF_HOME" "$INSTALL_SH" 2>&1)" || rc=$?
if [ "$rc" -eq 7 ] && printf '%s' "$conf_err" | grep -Fq "CONFLICT" \
    && [ ! -L "$CONF_HOME/.gemini/GEMINI.md" ] \
    && [ "$(cat "$CONF_HOME/.gemini/GEMINI.md")" = "original-gemini-content" ]; then
    pass "S17.2(f1): conflicting file without --force-backup exits 7 without mutating"
else
    fail "S17.2(f1): expected rc=7 CONFLICT, got rc=$rc err='$conf_err'"
fi

HOME="$CONF_HOME" "$INSTALL_SH" --force-backup --backup-dir "$CONF_HOME/bak" >/dev/null 2>&1
if [ -L "$CONF_HOME/.gemini/GEMINI.md" ] \
    && [ -f "$CONF_HOME/bak/GEMINI.md" ] \
    && [ "$(cat "$CONF_HOME/bak/GEMINI.md")" = "original-gemini-content" ]; then
    pass "S17.2(f2): --force-backup backs up GEMINI.md to --backup-dir and installs symlink"
else
    fail "S17.2(f2): --force-backup recovery failed"
fi

HOOKS_HOME="$TMP_BASE/inst_hooks"
mkdir -p "$HOOKS_HOME"
HOME="$HOOKS_HOME" "$INSTALL_SH" --with-hooks >/dev/null 2>&1
if python3 -B -c "import json; json.load(open('$HOOKS_HOME/.claude/settings.json')); json.load(open('$HOOKS_HOME/.gemini/config/hooks.json'))" 2>/dev/null; then
    pass "S17.2(g): --with-hooks writes valid JSON hooks for Claude Code and Antigravity"
else
    fail "S17.2(g): --with-hooks JSON hook validation failed"
fi

# S17.2(h): Prerequisite failure shims (missing python3, Python < 3.10, missing PyYAML)
SHIM_HOME="$TMP_BASE/inst_shim"
mkdir -p "$SHIM_HOME"
NO_PY_BIN="$TMP_BASE/no_py_bin"
mkdir -p "$NO_PY_BIN"
for cmd in bash git dirname pwd readlink command; do
    p="$(command -v "$cmd" 2>/dev/null || true)"
    [ -n "$p" ] && [ -x "$p" ] && ln -sf "$p" "$NO_PY_BIN/$cmd"
done
rc=0
err_nopy="$(HOME="$SHIM_HOME" PATH="$NO_PY_BIN" "$INSTALL_SH" --dry-run 2>&1)" || rc=$?
OLD_PY_BIN="$TMP_BASE/old_py_bin"
mkdir -p "$OLD_PY_BIN"
cat > "$OLD_PY_BIN/python3" << 'SHIM'
#!/usr/bin/env bash
if printf '%s' "$*" | grep -Fq "version_info"; then
    if printf '%s' "$*" | grep -Fq "print("; then printf '3.9.18\n'; exit 0; fi
    exit 1
fi
exit 0
SHIM
chmod +x "$OLD_PY_BIN/python3"
rc_old=0
err_old="$(HOME="$SHIM_HOME" PATH="$OLD_PY_BIN:$PATH" "$INSTALL_SH" --dry-run 2>&1)" || rc_old=$?

NO_YAML_BIN="$TMP_BASE/no_yaml_bin"
mkdir -p "$NO_YAML_BIN"
cat > "$NO_YAML_BIN/python3" << 'SHIM'
#!/usr/bin/env bash
if printf '%s' "$*" | grep -Fq "import yaml"; then exit 1; fi
exit 0
SHIM
chmod +x "$NO_YAML_BIN/python3"
rc_yaml=0
err_yaml="$(HOME="$SHIM_HOME" PATH="$NO_YAML_BIN:$PATH" "$INSTALL_SH" --dry-run 2>&1)" || rc_yaml=$?
shim_writes="$(find "$SHIM_HOME" -mindepth 1 | wc -l | tr -d ' ')"

if [ "$rc" -eq 1 ] && printf '%s' "$err_nopy" | grep -Fq "PREREQ_ERROR" \
    && [ "$rc_old" -eq 1 ] && printf '%s' "$err_old" | grep -Fq "PREREQ_ERROR" \
    && [ "$rc_yaml" -eq 1 ] && printf '%s' "$err_yaml" | grep -Fq "PREREQ_ERROR" \
    && [ "$shim_writes" -eq 0 ]; then
    pass "S17.2(h): missing python3, Python < 3.10, and missing PyYAML all exit 1 (PREREQ_ERROR) with 0 writes"
else
    fail "S17.2(h): prereq shims failed (rc=$rc/$rc_old/$rc_yaml writes=$shim_writes)"
fi

SYMLINK_INST="$TMP_BASE/run_elsewhere/install-link.sh"
mkdir -p "$(dirname "$SYMLINK_INST")"
ln -s "$INSTALL_SH" "$SYMLINK_INST"
if (cd "$TMP_BASE" && HOME="$SHIM_HOME" "$SYMLINK_INST" --dry-run >/dev/null 2>&1); then
    pass "S17.2(i): symlinked install.sh invoked outside repo resolves real root and passes --dry-run"
else
    fail "S17.2(i): symlinked install.sh failed"
fi

echo ""
printf 'Summary: %d passed, %d failed (elapsed: %ds)\n' "$PASS_COUNT" "$FAIL_COUNT" "$SECONDS"
[ "$FAIL_COUNT" -eq 0 ]
