#!/usr/bin/env bash
# Stage 1 DevSecOps scan runner (Spec 006 / S6.3 + OQ-8).
# Runs gitleaks, semgrep, and osv-scanner locally (graceful SKIP) or fail-closed with --ci,
# collects SARIF outputs, and enforces Critical+High gating via scripts/check_severity_gate.py.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
GATE_SCRIPT="$SCRIPT_DIR/check_severity_gate.py"

STAGE="1"
CI_MODE="0"
NO_DOCKER="1"
USE_DOCKER="0"
TARGET_DIR="."
EXCEPTIONS_FILE=""

# Optional caller-supplied digest-pinned Docker images (used ONLY with explicit --use-docker).
# Must match <repo>@sha256:<64 lowercase hex chars> (never fake all-zero digests).
GITLEAKS_IMAGE="${GITLEAKS_IMAGE:-}"
SEMGREP_IMAGE="${SEMGREP_IMAGE:-}"
OSV_SCANNER_IMAGE="${OSV_SCANNER_IMAGE:-}"

while [ $# -gt 0 ]; do
    case "$1" in
        --stage)
            [ $# -ge 2 ] || { echo "USAGE_ERROR: --stage requires a value" >&2; exit 2; }
            STAGE="$2"; shift 2 ;;
        --ci) CI_MODE="1"; shift ;;
        --no-docker) NO_DOCKER="1"; USE_DOCKER="0"; shift ;;
        --use-docker) USE_DOCKER="1"; NO_DOCKER="0"; shift ;;
        --target)
            [ $# -ge 2 ] || { echo "USAGE_ERROR: --target requires a value" >&2; exit 2; }
            TARGET_DIR="$2"; shift 2 ;;
        --exceptions)
            [ $# -ge 2 ] || { echo "USAGE_ERROR: --exceptions requires a value" >&2; exit 2; }
            EXCEPTIONS_FILE="$2"; shift 2 ;;
        -h|--help)
            echo "Usage: run-devsecops-scan.sh [--stage 1] [--ci] [--no-docker|--use-docker] [--target <dir>] [--exceptions <file.json>]"
            exit 0
            ;;
        *) echo "USAGE_ERROR: unknown flag '$1'" >&2; exit 2 ;;
    esac
done

validate_digest_image() {
    local var_name="$1"
    local img="$2"
    if [[ ! "$img" =~ @sha256:[0-9a-f]{64}$ ]] || [[ "$img" =~ @sha256:0{60,} ]]; then
        printf 'DOCKER_DIGEST_REQUIRED: %s must be a real @sha256:<64-hex> pinned image when using --use-docker\n' "$var_name" >&2
        exit 2
    fi
}

SARIF_DIR="$(mktemp -d)"
trap 'rm -rf "$SARIF_DIR"' EXIT

missing_tools=()
ran_tools=()
sarif_files=()
failed_tools=()

run_tool() {
    local name="$1"
    local img_var="$2"
    local img="$3"
    local out_file="$4"
    shift 4
    local rc=0

    if command -v "$name" >/dev/null 2>&1; then
        ran_tools+=("$name")
        set +e
        "$name" "$@"
        rc=$?
        set -e
        if [ -s "$out_file" ]; then
            sarif_files+=("$out_file")
        elif [ "$rc" -ne 0 ]; then
            failed_tools+=("$name(rc=$rc)")
            printf 'WARN (%s): exited %d without producing SARIF\n' "$name" "$rc" >&2
        fi
    elif [ "$USE_DOCKER" = "1" ] && [ "$NO_DOCKER" = "0" ] && command -v docker >/dev/null 2>&1; then
        validate_digest_image "$img_var" "$img"
        ran_tools+=("$name(docker)")
        local abs_target
        abs_target="$(cd "$TARGET_DIR" && pwd)"
        local docker_args=()
        for a in "$@"; do
            if [ "$a" = "$TARGET_DIR" ]; then
                docker_args+=("/src")
            elif [ "$a" = "$out_file" ]; then
                docker_args+=("/out/$(basename "$out_file")")
            else
                docker_args+=("$a")
            fi
        done
        set +e
        docker run --rm -v "$abs_target:/src:ro" -v "$SARIF_DIR:/out:rw" -w /src "$img" "${docker_args[@]}"
        rc=$?
        set -e
        if [ -s "$out_file" ]; then
            sarif_files+=("$out_file")
        elif [ "$rc" -ne 0 ]; then
            failed_tools+=("$name(docker,rc=$rc)")
            printf 'WARN (%s docker): exited %d without producing SARIF\n' "$name" "$rc" >&2
        fi
    else
        missing_tools+=("$name")
        printf 'SKIP (%s): tool absent from PATH\n' "$name"
    fi
}

if [ "$STAGE" = "1" ]; then
    run_tool gitleaks GITLEAKS_IMAGE "$GITLEAKS_IMAGE" "$SARIF_DIR/gitleaks.sarif" \
        detect --source "$TARGET_DIR" --no-git --report-format sarif --report-path "$SARIF_DIR/gitleaks.sarif"
    run_tool semgrep SEMGREP_IMAGE "$SEMGREP_IMAGE" "$SARIF_DIR/semgrep.sarif" \
        --config auto --sarif --output "$SARIF_DIR/semgrep.sarif" "$TARGET_DIR"
    run_tool osv-scanner OSV_SCANNER_IMAGE "$OSV_SCANNER_IMAGE" "$SARIF_DIR/osv.sarif" \
        --format sarif --output "$SARIF_DIR/osv.sarif" --recursive "$TARGET_DIR"
else
    echo "USAGE_ERROR: only --stage 1 is supported in v2.6 (got $STAGE)" >&2
    exit 2
fi

if [ "$CI_MODE" = "1" ] && [ "${#missing_tools[@]}" -gt 0 ]; then
    printf 'TOOL_MISSING: required Stage 1 scanner(s) absent in --ci mode: %s\n' "${missing_tools[*]}" >&2
    exit 1
fi

if [ "$CI_MODE" = "1" ] && [ "${#failed_tools[@]}" -gt 0 ]; then
    printf 'SCANNER_FAILED: scanner(s) crashed without producing SARIF in --ci mode: %s\n' "${failed_tools[*]}" >&2
    exit 1
fi

# Evaluate all produced SARIF files through Critical+High severity gate (OQ-8)
gate_failed=0
for sf in "${sarif_files[@]}"; do
    gate_args=("$sf")
    if [ -n "$EXCEPTIONS_FILE" ]; then
        gate_args=(--exceptions "$EXCEPTIONS_FILE" "$sf")
    fi
    if ! python3 -B "$GATE_SCRIPT" "${gate_args[@]}"; then
        gate_failed=1
    fi
done

printf 'DEVSECOPS_STAGE1_DONE: ran=%d skipped=%d sarif=%d\n' "${#ran_tools[@]}" "${#missing_tools[@]}" "${#sarif_files[@]}"
[ "$gate_failed" -eq 0 ]
