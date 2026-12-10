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
    "ci|docker|devcontainer|sre|docs|api-contracts|data-docs|release|templates|k8s-gitops|cloud-aws|cloud-gcp|toolchain|ai-app|mobile|error-log"; do
    if ! printf '%s' "$help_out" | grep -Fq "$token"; then
        help_ok=0
        fail "S17.3(d): help output missing '$token'"
    fi
done
if [ "$help_ok" -eq 1 ]; then
    pass "S17.3(d): help documents version, PROFILES, PACKS, INSTALL, and all 16 add modules"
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
    'Supported modules (16): `ci`, `docker`, `devcontainer`, `sre`, `docs`, `api-contracts`, `data-docs`, `release`, `templates`, `k8s-gitops`, `cloud-aws`, `cloud-gcp`, `toolchain`, `ai-app`, `mobile`, `error-log`.' \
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

# S18.2: Relative-path CDPATH decoy test + zero hardcoded /home/fede in distributed dirs
CDPATH_DECOY="$TMP_BASE/cdpath_decoy"
mkdir -p "$CDPATH_DECOY/$(basename "$REPO_ROOT")"
cdpath_rc=0
cdpath_out="$(cd "$(dirname "$REPO_ROOT")" && CDPATH="$CDPATH_DECOY" HOME="$SHIM_HOME" bash "$(basename "$REPO_ROOT")/install.sh" --dry-run 2>&1)" || cdpath_rc=$?
hardcoded_hits="$( (grep -rn '/home/fede' "$REPO_ROOT/bin" "$REPO_ROOT/hooks" "$REPO_ROOT/scripts" "$REPO_ROOT/install.sh" "$REPO_ROOT/README.md" "$REPO_ROOT/templates" "$REPO_ROOT/packs" "$REPO_ROOT/plugins" 2>/dev/null || true) | wc -l | tr -d ' ')"
if [ "$cdpath_rc" -eq 0 ] && ! printf '%s' "$cdpath_out" | grep -Fq "PREREQ_ERROR" && [ "$hardcoded_hits" -eq 0 ]; then
    pass "S18.2: install.sh resists relative-path CDPATH decoy and 0 hardcoded /home/fede paths in distributed dirs"
else
    fail "S18.2: CDPATH or hardcoded-path check failed (cdpath_rc=$cdpath_rc hardcoded_hits=$hardcoded_hits)"
fi

# --- S17.4 Helpers (using LIVE_HOME installed via install.sh, env vars explicitly unset) ---
run_wf() {
    env -u AI_WORKFLOW_ROOT -u XDG_CONFIG_HOME -u AI_WORKFLOW_ENFORCE \
        HOME="$LIVE_HOME" "$LIVE_HOME/.local/bin/ai-workflow" "$@"
}

init_git_repo() {
    local dir="$1"
    local remote_url="$2"
    local commits="${3:-8}"
    mkdir -p "$dir"
    GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$dir" init -q
    GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$dir" config user.email "e2e@example.com"
    GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$dir" config user.name "E2E Tester"
    GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$dir" remote add origin "$remote_url"
    for n in $(seq 1 "$commits"); do
        printf 'c%d\n' "$n" >> "$dir/.history"
        GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$dir" add .history
        GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$dir" commit -q -m "chore: commit $n"
    done
}

check_doctor_zero_fail() {
    local repo="$1"
    local doc_rc=0
    local doc_json
    doc_json="$(run_wf doctor --project "$repo" --json 2>/dev/null)" || doc_rc=$?
    if [ "$doc_rc" -ne 0 ] && [ "$doc_rc" -ne 3 ]; then
        return 1
    fi
    python3 -B -c 'import json, sys; d = json.loads(sys.stdin.read()); assert d["summary"]["fail"] == 0, d["summary"]' <<< "$doc_json"
}

# --- S17.4 Fixture 1: API Serverless (in-progress, GitHub remote) ---
API_REPO="$TMP_BASE/fixture_api_serverless"
init_git_repo "$API_REPO" "https://github.com/example/finance-api.git" 8
mkdir -p "$API_REPO/src"
printf 'export default { fetch() { return new Response("ok"); } };\n' > "$API_REPO/src/index.ts"
printf 'name = "finance-api"\n' > "$API_REPO/wrangler.toml"
printf 'export default [];\n' > "$API_REPO/eslint.config.mjs"
printf 'export default {};\n' > "$API_REPO/drizzle.config.ts"
printf 'lockfileVersion: "9.0"\n' > "$API_REPO/pnpm-lock.yaml"
cat > "$API_REPO/package.json" << 'EOF'
{
  "name": "finance-api",
  "scripts": {
    "lint": "eslint .",
    "test": "vitest run",
    "build": "tsc --noEmit"
  },
  "dependencies": {
    "hono": "^4.6.0",
    "drizzle-orm": "^0.36.0",
    "openai": "^4.70.0"
  }
}
EOF

api_init="$(run_wf init "$API_REPO" --yes </dev/null 2>&1)"
api_ci="$(run_wf add ci "$API_REPO" 2>&1)"
api_ac1="$(run_wf add api-contracts "$API_REPO" 2>&1)"
api_ac2="$(run_wf add api-contracts "$API_REPO" 2>&1)"
api_ai1="$(run_wf add ai-app "$API_REPO" 2>&1)"
api_ai2="$(run_wf add ai-app "$API_REPO" 2>&1)"
(cd "$API_REPO" && run_wf new-spec add-webhooks >/dev/null 2>&1)
api_st=0; run_wf status "$API_REPO" >/dev/null 2>&1 || api_st=$?
api_up=0; run_wf upgrade "$API_REPO" --dry-run >/dev/null 2>&1 || api_up=$?

if printf '%s' "$api_init" | grep -Fq "Profile: minimal" \
    && printf '%s' "$api_init" | grep -Fq "Selected packs: [core,lang-ts,ai-app,api,data]" \
    && grep -Fq "pnpm run lint" "$API_REPO/justfile" \
    && grep -Fq "pnpm run test" "$API_REPO/justfile" \
    && [ ! -e "$API_REPO/biome.json" ] \
    && [ ! -e "$API_REPO/docker/ts.Dockerfile" ] \
    && [ ! -e "$API_REPO/Makefile" ] \
    && [ -f "$API_REPO/.github/workflows/ci.yml" ] \
    && [ ! -e "$API_REPO/.gitlab-ci.yml" ] \
    && [ -f "$API_REPO/docs/api-versioning-sunset.md" ] \
    && printf '%s' "$api_ac2" | grep -Fq "0 created, 0 overwritten" \
    && [ -f "$API_REPO/evals/product/golden-dataset.jsonl" ] \
    && printf '%s' "$api_ai2" | grep -Fq "0 created, 0 overwritten" \
    && grep -Fq '**Status:** `Draft`' "$API_REPO/specs/add-webhooks/spec.md" \
    && [ "$api_st" -eq 0 ] \
    && check_doctor_zero_fail "$API_REPO" \
    && [ "$api_up" -eq 0 ]; then
    pass "S17.4(1): API Serverless E2E lifecycle passed (init, add ci/api-contracts/ai-app, new-spec, status, doctor, upgrade)"
else
    fail "S17.4(1): API Serverless E2E lifecycle failed (st=$api_st up=$api_up)"
fi

# --- S17.4 Fixture 2: React Native / Expo (in-progress, GitHub remote) ---
RN_REPO="$TMP_BASE/fixture_rn_expo"
init_git_repo "$RN_REPO" "https://github.com/example/finance-app.git" 8
mkdir -p "$RN_REPO/app"
printf 'export default function Layout() { return null; }\n' > "$RN_REPO/app/_layout.tsx"
printf '{"expo":{"name":"finance-app","slug":"finance-app"}}\n' > "$RN_REPO/app.json"
printf 'module.exports = {};\n' > "$RN_REPO/babel.config.js"
printf '{"rules":{}}\n' > "$RN_REPO/.eslintrc.json"
printf '# yarn lockfile v1\n' > "$RN_REPO/yarn.lock"
cat > "$RN_REPO/package.json" << 'EOF'
{
  "name": "finance-app",
  "scripts": {
    "lint": "eslint .",
    "test": "jest"
  },
  "dependencies": {
    "react": "18.3.1",
    "react-native": "0.76.0",
    "expo": "~52.0.0",
    "expo-router": "~4.0.0",
    "expo-secure-store": "~14.0.0"
  }
}
EOF

rn_init="$(run_wf init "$RN_REPO" --yes </dev/null 2>&1)"
rn_created="$(printf '%s\n' "$rn_init" | grep -c '\[CREATE\]' || true)"
run_wf add mobile "$RN_REPO" >/dev/null 2>&1
rn_st=0; run_wf status "$RN_REPO" >/dev/null 2>&1 || rn_st=$?
printf '\n# custom-user-marker\n' >> "$RN_REPO/AGENTS.md"
rn_agents_before="$(cat "$RN_REPO/AGENTS.md")"
run_wf upgrade "$RN_REPO" >/dev/null 2>&1
rn_agents_after="$(cat "$RN_REPO/AGENTS.md")"

if printf '%s' "$rn_init" | grep -Fq "Profile: minimal" \
    && [ "$rn_created" -le 10 ] \
    && printf '%s' "$rn_init" | grep -Fq "Selected packs: [core,lang-ts,mobile]" \
    && grep -Fq "yarn run lint" "$RN_REPO/justfile" \
    && grep -Fq "yarn run test" "$RN_REPO/justfile" \
    && [ ! -e "$RN_REPO/perf/lighthouserc.json" ] \
    && [ ! -e "$RN_REPO/docker/ts.Dockerfile" ] \
    && [ ! -e "$RN_REPO/biome.json" ] \
    && [ -f "$RN_REPO/docs/mobile-quality-checklist.md" ] \
    && [ -f "$RN_REPO/docs/mobile-security-permissions.md" ] \
    && [ -f "$RN_REPO/docs/mobile-deep-links.md" ] \
    && [ -f "$RN_REPO/docs/mobile-testing-release.md" ] \
    && [ -f "$RN_REPO/eas.json.example" ] \
    && [ -f "$RN_REPO/e2e/maestro/smoke.yaml" ] \
    && [ "$rn_st" -eq 0 ] \
    && check_doctor_zero_fail "$RN_REPO" \
    && [ "$rn_agents_before" = "$rn_agents_after" ]; then
    pass "S17.4(2): RN/Expo E2E lifecycle passed ($rn_created files, 6 mobile exports, doctor=0 fail, AGENTS.md preserved)"
else
    fail "S17.4(2): RN/Expo E2E lifecycle failed (created=$rn_created st=$rn_st)"
fi

# --- S17.4 Fixture 3: Monorepo (in-progress, GitLab remote) ---
MONO_REPO="$TMP_BASE/fixture_monorepo"
init_git_repo "$MONO_REPO" "https://gitlab.com/acme/platform.git" 8
mkdir -p "$MONO_REPO/apps/web" "$MONO_REPO/services/api" "$MONO_REPO/packages/shared"
printf 'packages:\n  - "apps/*"\n  - "packages/*"\n' > "$MONO_REPO/pnpm-workspace.yaml"
printf '{"name":"platform","private":true,"workspaces":["apps/*","packages/*"]}\n' > "$MONO_REPO/package.json"
printf '{"name":"@acme/web","dependencies":{"next":"^15.0.0","react":"^19.0.0"}}\n' > "$MONO_REPO/apps/web/package.json"
cat > "$MONO_REPO/services/api/pyproject.toml" << 'EOF'
[project]
name = "acme-api"
version = "0.1.0"
dependencies = ["fastapi>=0.115", "sqlalchemy>=2.0"]
EOF
printf '{"name":"@acme/shared","devDependencies":{"typescript":"^5.6.0"}}\n' > "$MONO_REPO/packages/shared/package.json"

mono_det="$(python3 -B "$REPO_ROOT/bin/lib/detect_packs.py" "$MONO_REPO" --ci-provider auto --json)"
mono_init="$(run_wf init "$MONO_REPO" --profile standard --yes </dev/null 2>&1)"
docker_hash_before="$(python3 -B - "$MONO_REPO" << 'PYEOF'
import hashlib, sys
from pathlib import Path
root = Path(sys.argv[1])
rels = ["docker/python.Dockerfile", "docker/python.dockerignore", "docker/ts.Dockerfile", "docker/ts.dockerignore"]
print(" ".join(hashlib.sha256((root / r).read_bytes()).hexdigest() if (root / r).is_file() else "MISSING" for r in rels))
PYEOF
)"
mono_docker="$(run_wf add docker "$MONO_REPO" 2>&1)"
docker_hash_after="$(python3 -B - "$MONO_REPO" << 'PYEOF'
import hashlib, sys
from pathlib import Path
root = Path(sys.argv[1])
rels = ["docker/python.Dockerfile", "docker/python.dockerignore", "docker/ts.Dockerfile", "docker/ts.dockerignore"]
print(" ".join(hashlib.sha256((root / r).read_bytes()).hexdigest() if (root / r).is_file() else "MISSING" for r in rels))
PYEOF
)"
run_wf add sre "$MONO_REPO" >/dev/null 2>&1
mono_st=0; run_wf status "$MONO_REPO" >/dev/null 2>&1 || mono_st=$?

if printf '%s' "$mono_det" | grep -Fq '"monorepo"' \
    && printf '%s' "$mono_init" | grep -Fq "Selected packs: [core,lang-python,lang-ts,api,data,web]" \
    && [ -f "$MONO_REPO/.gitlab-ci.yml" ] \
    && [ ! -e "$MONO_REPO/.github/workflows/ci.yml" ] \
    && [ ! -e "$MONO_REPO/Makefile" ] \
    && ! printf '%s' "$docker_hash_before" | grep -Fq "MISSING" \
    && printf '%s' "$mono_docker" | grep -Fq "Done: 0 created, 0 overwritten, 4 preserved." \
    && [ "$docker_hash_before" = "$docker_hash_after" ] \
    && [ -f "$MONO_REPO/docs/sre/slo-spec.md" ] \
    && [ "$mono_st" -eq 0 ] \
    && check_doctor_zero_fail "$MONO_REPO"; then
    pass "S17.4(3): Monorepo E2E lifecycle passed (GitLab CI only, 4 Docker files preserved on add docker, SRE, doctor=0 fail)"
else
    fail "S17.4(3): Monorepo E2E lifecycle failed (st=$mono_st docker_out=$mono_docker)"
fi

# --- S17.4 Fixture 4: IaC / Cloud / K8s (legacy via k8s/, GitHub remote) ---
IAC_REPO="$TMP_BASE/fixture_iac_k8s"
init_git_repo "$IAC_REPO" "https://github.com/example/platform-infra.git" 6
mkdir -p "$IAC_REPO/infra" "$IAC_REPO/k8s"
printf '# custom-user-main-tf\nterraform {}\n' > "$IAC_REPO/infra/main.tf"
printf 'variable "env" { type = string }\n' > "$IAC_REPO/infra/variables.tf"
printf 'apiVersion: kustomize.config.k8s.io/v1beta1\nkind: Kustomization\nresources: []\n' > "$IAC_REPO/k8s/kustomization.yaml"
printf '[defaults]\ninventory = inventory.ini\n' > "$IAC_REPO/ansible.cfg"
iac_main_before="$(cat "$IAC_REPO/infra/main.tf")"

iac_init="$(run_wf init "$IAC_REPO" --profile standard --task-runner make --yes </dev/null 2>&1)"
iac_main_after="$(cat "$IAC_REPO/infra/main.tf")"
run_wf add k8s-gitops "$IAC_REPO" >/dev/null 2>&1
run_wf add cloud-aws "$IAC_REPO" >/dev/null 2>&1
run_wf add toolchain "$IAC_REPO" >/dev/null 2>&1
iac_st=0; run_wf status "$IAC_REPO" >/dev/null 2>&1 || iac_st=$?

guard_ok=1
if ! env -u AI_WORKFLOW_ENFORCE python3 -B - "$REPO_ROOT/hooks/pre-tool-guard.py" << 'PYEOF'
import json, subprocess, sys

guard = sys.argv[1]
cases = [
    ("tofu apply -auto-approve", "deny", "IAC_APPLY_FORBIDDEN"),
    ("kubectl apply -f k8s/", "deny", "CLOUD_MUTATION_FORBIDDEN"),
    ("tofu plan", "allow", ""),
    ("kubectl get pods", "allow", ""),
]
for cmd, expected_decision, expected_code in cases:
    payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": cmd}})
    proc = subprocess.run(
        ["python3", "-B", guard, "--agent", "claude"],
        input=payload,
        text=True,
        capture_output=True,
        check=False,
    )
    assert proc.returncode == 0, f"{cmd}: rc={proc.returncode} stderr={proc.stderr}"
    data = json.loads(proc.stdout)
    out = data.get("hookSpecificOutput", {})
    assert out.get("permissionDecision") == expected_decision, f"{cmd}: got {out}"
    if expected_code:
        assert expected_code in out.get("permissionDecisionReason", ""), f"{cmd}: missing {expected_code} in {out}"
PYEOF
then
    guard_ok=0
fi

if printf '%s' "$iac_init" | grep -Fq "Detected entry mode: legacy" \
    && printf '%s' "$iac_init" | grep -Fq "Selected packs: [core,infra]" \
    && printf '%s' "$iac_init" | grep -qE '\[SKIP\][[:space:]]+infra/main\.tf' \
    && [ "$iac_main_before" = "$iac_main_after" ] \
    && [ -f "$IAC_REPO/Makefile" ] \
    && [ ! -e "$IAC_REPO/justfile" ] \
    && grep -Fq "tofu" "$IAC_REPO/Makefile" \
    && [ -f "$IAC_REPO/k8s/base/deployment.yaml" ] \
    && [ -f "$IAC_REPO/k8s/policy/k8s_security.rego" ] \
    && [ -f "$IAC_REPO/infra/overlays/aws/backend.tf.example" ] \
    && [ -f "$IAC_REPO/mise.toml" ] \
    && [ "$guard_ok" -eq 1 ] \
    && [ "$iac_st" -eq 0 ] \
    && check_doctor_zero_fail "$IAC_REPO"; then
    pass "S17.4(4): IaC/Cloud/K8s E2E lifecycle passed (legacy, infra/main.tf preserved, Makefile+tofu, guard JSON, doctor=0 fail)"
else
    fail "S17.4(4): IaC/Cloud/K8s E2E lifecycle failed (st=$iac_st guard_ok=$guard_ok)"
fi

# --- S18.4: Opt-in error-log template, add error-log module, and behavioral guidance ---
ERR_LOG_TPL="$REPO_ROOT/packs/core/files/docs/error-log.md"
err_lines="$(wc -l < "$ERR_LOG_TPL" | tr -d ' ')"
err_dry="$(run_wf add error-log "$API_REPO" --dry-run 2>&1)"
err_live="$(run_wf add error-log "$API_REPO" 2>&1)"
err_idem="$(run_wf add error-log "$API_REPO" 2>&1)"
err_behav_ok=1
for bf in "$REPO_ROOT/GLOBAL_RULES.md" "$REPO_ROOT/templates/AGENTS.md" "$REPO_ROOT/plugins/sdlc-studio/skills/sdlc-tdd-builder/SKILL.md"; do
    if ! grep -Fq 'docs/error-log.md' "$bf" || ! grep -Fq 'ERRORES.md' "$bf"; then
        err_behav_ok=0
    fi
done
if [ -f "$ERR_LOG_TPL" ] && [ "$err_lines" -le 45 ] \
    && grep -Fq "Root Cause" "$ERR_LOG_TPL" \
    && grep -Fq "Resolution" "$ERR_LOG_TPL" \
    && grep -Fq "Prevention" "$ERR_LOG_TPL" \
    && python3 -B -c "import sys; sys.path.insert(0, '$REPO_ROOT/bin/lib'); import secret_scan; from pathlib import Path; assert not secret_scan.scan_file(Path('$ERR_LOG_TPL'))" 2>/dev/null \
    && printf '%s' "$err_dry" | grep -Fq "docs/error-log.md" \
    && [ -f "$API_REPO/docs/error-log.md" ] \
    && printf '%s' "$err_live" | grep -Fq "Done: 1 created, 0 overwritten, 0 preserved." \
    && printf '%s' "$err_idem" | grep -Fq "Done: 0 created, 0 overwritten, 1 preserved." \
    && [ "$err_behav_ok" -eq 1 ]; then
    pass "S18.4: error-log template ($err_lines <= 45 lines, 0 secrets), add error-log idempotency, and behavioral guidance verified"
else
    fail "S18.4: error-log verification failed (lines=$err_lines behav=$err_behav_ok)"
fi

# --- S17.5: Runtime budget (< 30s) ---
if [ "$SECONDS" -lt 30 ]; then
    pass "S17.5: E2E suite completed within runtime budget (${SECONDS}s < 30s)"
else
    fail "S17.5: E2E suite exceeded 30s runtime budget (${SECONDS}s)"
fi

echo ""
printf 'Summary: %d passed, %d failed (elapsed: %ds)\n' "$PASS_COUNT" "$FAIL_COUNT" "$SECONDS"
[ "$FAIL_COUNT" -eq 0 ]
