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

printf '\n=== Summary: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
