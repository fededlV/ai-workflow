#!/usr/bin/env bash
# Spec 004 verification suite: brownfield entry-mode detection, --dry-run, symlink guards, templates.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DETECT="$REPO_ROOT/bin/lib/detect_mode.py"

PASS_COUNT=0
FAIL_COUNT=0

pass() { printf 'PASS: %s\n' "$1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { printf 'FAIL: %s\n' "$1" >&2; FAIL_COUNT=$((FAIL_COUNT + 1)); }

TMP_BASE="$(mktemp -d)"
trap 'rm -rf "$TMP_BASE"' EXIT

init_git_repo() {
    local d="$1"
    mkdir -p "$d"
    git -C "$d" init -q -b main
    git -C "$d" config user.email "test@example.com"
    git -C "$d" config user.name "Test User"
}

assert_mode() {
    local label="$1"
    local dir="$2"
    local expected_mode="$3"
    local expected_warn="${4:-}"

    local start_ns end_ns elapsed_ms out rc
    start_ns="$(date +%s%N)"
    set +e
    out="$(python3 -B "$DETECT" "$dir" --json 2>&1)"
    rc=$?
    set -e
    end_ns="$(date +%s%N)"
    elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))

    if [ "$rc" -ne 0 ]; then
        fail "$label (expected rc=0, got rc=$rc: $out)"
        return
    fi

    local mode sig_count has_warn
    mode="$(printf '%s' "$out" | python3 -c 'import json,sys; print(json.load(sys.stdin)["mode"])' 2>/dev/null || echo "PARSE_ERR")"
    sig_count="$(printf '%s' "$out" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["signals"]))' 2>/dev/null || echo "0")"
    if [ "$mode" != "$expected_mode" ]; then
        fail "$label (expected mode=$expected_mode, got $mode; out=$out)"
        return
    fi
    if [ "$sig_count" -lt 1 ]; then
        fail "$label (expected non-empty signals[], got $out)"
        return
    fi
    if [ -n "$expected_warn" ]; then
        has_warn="$(printf '%s' "$out" | python3 -c "import json,sys; print('yes' if '$expected_warn' in json.load(sys.stdin).get('warnings',[]) else 'no')")"
        if [ "$has_warn" != "yes" ]; then
            fail "$label (expected warning '$expected_warn', got $out)"
            return
        fi
    fi
    if [ "$elapsed_ms" -ge 300 ]; then
        fail "$label (latency ${elapsed_ms}ms >= 300ms)"
        return
    fi
    pass "$label -> $mode (${elapsed_ms}ms)"
}

# S4.1(a): Empty git repo -> greenfield
R_A="$TMP_BASE/repo_a"
init_git_repo "$R_A"
assert_mode "S4.1(a) empty git repo" "$R_A" "greenfield"

# S4.1(b): src/app.py + 10 commits, no tags/deploy -> in-progress
R_B="$TMP_BASE/repo_b"
init_git_repo "$R_B"
mkdir -p "$R_B/src"
printf 'print("hi")\n' > "$R_B/src/app.py"
git -C "$R_B" add .
for i in $(seq 1 10); do
    printf '# commit %d\n' "$i" >> "$R_B/src/app.py"
    git -C "$R_B" commit -q -am "commit $i"
done
assert_mode "S4.1(b) src/app.py + 10 commits" "$R_B" "in-progress"

# S4.1(c): src/app.py + Dockerfile + tag v1.2.0 -> legacy
R_C="$TMP_BASE/repo_c"
init_git_repo "$R_C"
mkdir -p "$R_C/src"
printf 'print("hi")\n' > "$R_C/src/app.py"
printf 'FROM python:3.12-slim\n' > "$R_C/Dockerfile"
git -C "$R_C" add . && git -C "$R_C" commit -q -m "init"
git -C "$R_C" tag v1.2.0
assert_mode "S4.1(c) Dockerfile + tag v1.2.0" "$R_C" "legacy"

# S4.1(d): src/app.py + 2 commits (no tags/deploy) -> in-progress
R_D="$TMP_BASE/repo_d"
init_git_repo "$R_D"
mkdir -p "$R_D/src"
printf 'x = 1\n' > "$R_D/src/app.py"
git -C "$R_D" add . && git -C "$R_D" commit -q -m "c1"
printf 'x = 2\n' > "$R_D/src/app.py"
git -C "$R_D" commit -q -am "c2"
assert_mode "S4.1(d) src/app.py + 2 commits" "$R_D" "in-progress"

# S4.1(e): tag 1.2.0 without v prefix -> legacy
R_E="$TMP_BASE/repo_e"
init_git_repo "$R_E"
printf '# readme\n' > "$R_E/README.md"
git -C "$R_E" add . && git -C "$R_E" commit -q -m "c1"
git -C "$R_E" tag 1.2.0
assert_mode "S4.1(e) tag 1.2.0 (no v prefix)" "$R_E" "legacy"

# S4.1(f): non-git dir with Dockerfile -> legacy + no_git_repo warning
R_F="$TMP_BASE/nongit_f"
mkdir -p "$R_F"
printf 'FROM alpine:3.20\n' > "$R_F/Dockerfile"
assert_mode "S4.1(f) non-git dir with Dockerfile" "$R_F" "legacy" "no_git_repo"

# Edge case: nested subdir inside a legacy parent git repo must NOT inherit parent tags
NESTED="$R_C/subproject"
mkdir -p "$NESTED"
assert_mode "S4.1 nested subdir ignores parent git tags" "$NESTED" "greenfield" "nested_git_subdir"

# Edge case: .github/workflows/release.yaml with deploy: -> legacy
R_CI="$TMP_BASE/repo_ci"
init_git_repo "$R_CI"
mkdir -p "$R_CI/.github/workflows"
printf 'jobs:\n  deploy:\n    runs-on: ubuntu-latest\n' > "$R_CI/.github/workflows/release.yaml"
assert_mode "S4.1 .github/workflows/*.yaml deploy job" "$R_CI" "legacy"

# Edge case: non-existent directory -> exit 3 PATH_NOT_FOUND
set +e
err_out="$(python3 -B "$DETECT" "$TMP_BASE/does-not-exist" --json 2>&1)"
err_rc=$?
set -e
if [ "$err_rc" -eq 3 ] && printf '%s' "$err_out" | grep -q 'PATH_NOT_FOUND'; then
    pass "S4.1 non-existent dir exits 3 (PATH_NOT_FOUND)"
else
    fail "S4.1 non-existent dir (expected rc=3 PATH_NOT_FOUND, got rc=$err_rc: $err_out)"
fi

BOOTSTRAP="$REPO_ROOT/bin/project-bootstrap"
ISO_HOME="$TMP_BASE/iso_home"
mkdir -p "$ISO_HOME"

# S4.2(a): project-bootstrap --dry-run on existing legacy repo -> 0 writes
R_DRY="$TMP_BASE/repo_dry"
init_git_repo "$R_DRY"
printf '# readme\n' > "$R_DRY/README.md"
printf 'FROM alpine:3.20\n' > "$R_DRY/Dockerfile"
before_snap="$(cd "$R_DRY" && find . -maxdepth 4 | sort)"
set +e
dry_out="$(HOME="$ISO_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$BOOTSTRAP" "$R_DRY" --dry-run </dev/null 2>&1)"
dry_rc=$?
set -e
after_snap="$(cd "$R_DRY" && find . -maxdepth 4 | sort)"
if [ "$dry_rc" -eq 0 ] && [ "$before_snap" = "$after_snap" ] && printf '%s' "$dry_out" | grep -qi 'legacy' && printf '%s' "$dry_out" | grep -q '\[CREATE\]'; then
    pass "S4.2(a) project-bootstrap --dry-run on legacy repo (0 writes)"
else
    fail "S4.2(a) project-bootstrap --dry-run (rc=$dry_rc, snap_equal=$([ "$before_snap" = "$after_snap" ] && echo yes || echo no), out=$dry_out)"
fi

# S4.2(b): project-bootstrap --dry-run on non-existent target dir -> 0 dirs/files created
R_NEW="$TMP_BASE/brand_new_dry"
set +e
new_out="$(HOME="$ISO_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$BOOTSTRAP" "$R_NEW" --dry-run </dev/null 2>&1)"
new_rc=$?
set -e
if [ "$new_rc" -eq 0 ] && [ ! -e "$R_NEW" ] && printf '%s' "$new_out" | grep -qi 'greenfield'; then
    pass "S4.2(b) project-bootstrap --dry-run on non-existent dir (0 dirs created)"
else
    fail "S4.2(b) project-bootstrap --dry-run non-existent (rc=$new_rc, exists=$([ -e "$R_NEW" ] && echo yes || echo no))"
fi

# S4.2(c): --force creates backup in $HOME/.ai-setup-backup/bootstrap-* before overwriting
R_FORCE="$TMP_BASE/repo_force"
mkdir -p "$R_FORCE"
printf 'ORIGINAL AGENTS CONTENT\n' > "$R_FORCE/AGENTS.md"
set +e
force_out="$(HOME="$ISO_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$BOOTSTRAP" "$R_FORCE" --mode greenfield --force --yes </dev/null 2>&1)"
force_rc=$?
set -e
backup_found="$(find "$ISO_HOME/.ai-setup-backup" -path '*/bootstrap-*/AGENTS.md' 2>/dev/null | head -n 1 || true)"
if [ "$force_rc" -eq 0 ] && [ -n "$backup_found" ] && grep -q 'ORIGINAL AGENTS CONTENT' "$backup_found"; then
    pass "S4.2(c) --force backs up existing AGENTS.md before overwriting"
else
    fail "S4.2(c) --force backup (rc=$force_rc, backup='$backup_found', out=$force_out)"
fi

# Invalid --mode -> exit 2 USAGE_ERROR
set +e
inv_out="$(HOME="$ISO_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$BOOTSTRAP" "$R_DRY" --mode invalid-mode --dry-run </dev/null 2>&1)"
inv_rc=$?
set -e
if [ "$inv_rc" -eq 2 ] && printf '%s' "$inv_out" | grep -q 'USAGE_ERROR'; then
    pass "S4.2 invalid --mode exits 2 (USAGE_ERROR)"
else
    fail "S4.2 invalid --mode (expected rc=2 USAGE_ERROR, got rc=$inv_rc: $inv_out)"
fi

# S4.5(a): Dangling symlink destination -> exit 6 BOUNDARY_VIOLATION, 0 bytes outside
R_SYM1="$TMP_BASE/repo_sym_dangling"
OUTSIDE_FILE="$TMP_BASE/outside_dangling_target"
mkdir -p "$R_SYM1"
ln -s "$OUTSIDE_FILE" "$R_SYM1/AGENTS.md"
set +e
sym1_out="$(HOME="$ISO_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$BOOTSTRAP" "$R_SYM1" --mode legacy --yes </dev/null 2>&1)"
sym1_rc=$?
set -e
if [ "$sym1_rc" -eq 6 ] && printf '%s' "$sym1_out" | grep -q 'BOUNDARY_VIOLATION' && [ ! -e "$OUTSIDE_FILE" ]; then
    pass "S4.5(a) dangling symlink rejected (exit 6 BOUNDARY_VIOLATION, 0 outside writes)"
else
    fail "S4.5(a) dangling symlink (rc=$sym1_rc, outside_exists=$([ -e "$OUTSIDE_FILE" ] && echo yes || echo no), out=$sym1_out)"
fi

# S4.5(b): Symlinked directory escaping TARGET_DIR -> exit 6 BOUNDARY_VIOLATION, 0 bytes outside
R_SYM2="$TMP_BASE/repo_sym_dir"
OUTSIDE_DIR="$TMP_BASE/outside_dir"
mkdir -p "$R_SYM2" "$OUTSIDE_DIR"
ln -s "$OUTSIDE_DIR" "$R_SYM2/docs"
set +e
sym2_out="$(HOME="$ISO_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$BOOTSTRAP" "$R_SYM2" --mode legacy --yes </dev/null 2>&1)"
sym2_rc=$?
set -e
outside_count="$(find "$OUTSIDE_DIR" -mindepth 1 | wc -l | tr -d ' ')"
if [ "$sym2_rc" -eq 6 ] && printf '%s' "$sym2_out" | grep -q 'BOUNDARY_VIOLATION' && [ "$outside_count" -eq 0 ]; then
    pass "S4.5(b) symlinked dir escaping target rejected (exit 6 BOUNDARY_VIOLATION, 0 outside writes)"
else
    fail "S4.5(b) symlinked dir (rc=$sym2_rc, outside_count=$outside_count, out=$sym2_out)"
fi

# S4.4: Health audit template structure (8 axes + Impact x Effort x Risk + Characterization + Strangler Fig) & mode isolation
AUDIT_TPL="$REPO_ROOT/templates-optional/entry-modes/legacy/docs/health-audit-report.md"
missing_sections=""
for pat in "Architecture" "Tech Debt" "Security" "Dependencies" "Infra" "Observability" "Tests" "Docs" "Impact" "Effort" "Risk" "Characterization Test Plan" "Strangler Fig Plan"; do
    if ! grep -Fq "$pat" "$AUDIT_TPL" 2>/dev/null; then
        missing_sections="$missing_sections $pat"
    fi
done
if [ -f "$AUDIT_TPL" ] && [ -z "$missing_sections" ]; then
    pass "S4.4(a) health-audit-report.md contains all 8 audit axes, backlog table, characterization & strangler fig plans"
else
    fail "S4.4(a) health-audit-report.md missing:$missing_sections"
fi

R_GREEN="$TMP_BASE/repo_green_isolated"
mkdir -p "$R_GREEN"
HOME="$ISO_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$BOOTSTRAP" "$R_GREEN" --mode greenfield --yes </dev/null >/dev/null
if [ -f "$R_GREEN/docs/product-brief.md" ] && [ ! -e "$R_GREEN/docs/health-audit-report.md" ] && [ ! -e "$R_GREEN/docs/reverse-spec-report.md" ]; then
    pass "S4.4(b) greenfield bootstrap copies product-brief.md and excludes legacy/in-progress templates"
else
    fail "S4.4(b) greenfield mode isolation failed"
fi

R_LEG="$TMP_BASE/repo_leg_isolated"
mkdir -p "$R_LEG"
HOME="$ISO_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$BOOTSTRAP" "$R_LEG" --mode legacy --yes </dev/null >/dev/null
if [ -f "$R_LEG/docs/health-audit-report.md" ] && [ -f "$R_LEG/specs/000-characterization-baseline/spec.md" ] && [ ! -e "$R_LEG/docs/product-brief.md" ]; then
    pass "S4.4(c) legacy bootstrap copies health-audit-report.md + characterization spec and excludes greenfield templates"
else
    fail "S4.4(c) legacy mode isolation failed"
fi

# T3: ai-workflow init delegates to project-bootstrap (--dry-run zero writes)
AI_WF="$REPO_ROOT/bin/ai-workflow"
before_init="$(cd "$R_DRY" && find . -maxdepth 4 | sort)"
set +e
init_out="$(HOME="$ISO_HOME" AI_WORKFLOW_ROOT="$REPO_ROOT" "$AI_WF" init "$R_DRY" --dry-run </dev/null 2>&1)"
init_rc=$?
set -e
after_init="$(cd "$R_DRY" && find . -maxdepth 4 | sort)"
if [ "$init_rc" -eq 0 ] && [ "$before_init" = "$after_init" ] && printf '%s' "$init_out" | grep -qi 'legacy' && printf '%s' "$init_out" | grep -q '\[CREATE\]'; then
    pass "T3: ai-workflow init --dry-run delegates to project-bootstrap with 0 writes"
else
    fail "T3: ai-workflow init --dry-run failed (rc=$init_rc, out=$init_out)"
fi

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
