#!/usr/bin/env bash
# Stage 1 DevSecOps scan runner (Spec 006 / S6.3).
# Runs gitleaks, semgrep, and osv-scanner locally (graceful SKIP) or fail-closed with --ci.
set -euo pipefail

STAGE="1"
CI_MODE="0"
NO_DOCKER="0"
USE_DOCKER="0"
TARGET_DIR="."

# Digest-pinned open-source scanner images (used ONLY with explicit --use-docker)
GITLEAKS_IMG="ghcr.io/gitleaks/gitleaks@sha256:0000000000000000000000000000000000000000000000000000000000000001"
SEMGREP_IMG="returntocorp/semgrep@sha256:0000000000000000000000000000000000000000000000000000000000000002"
OSV_IMG="ghcr.io/google/osv-scanner@sha256:0000000000000000000000000000000000000000000000000000000000000003"

while [ $# -gt 0 ]; do
    case "$1" in
        --stage) STAGE="${2:-1}"; shift 2 ;;
        --ci) CI_MODE="1"; shift ;;
        --no-docker) NO_DOCKER="1"; USE_DOCKER="0"; shift ;;
        --use-docker) USE_DOCKER="1"; NO_DOCKER="0"; shift ;;
        --target) TARGET_DIR="${2:-.}"; shift 2 ;;
        -h|--help)
            echo "Usage: run-devsecops-scan.sh [--stage 1] [--ci] [--no-docker|--use-docker] [--target <dir>]"
            exit 0
            ;;
        *) echo "USAGE_ERROR: unknown flag '$1'" >&2; exit 2 ;;
    esac
done

missing_tools=()
ran_tools=()

run_tool() {
    local name="$1"
    local img="$2"
    shift 2
    if command -v "$name" >/dev/null 2>&1; then
        ran_tools+=("$name")
        "$name" "$@"
    elif [ "$USE_DOCKER" = "1" ] && [ "$NO_DOCKER" = "0" ] && command -v docker >/dev/null 2>&1; then
        ran_tools+=("$name(docker)")
        docker run --rm -v "$(cd "$TARGET_DIR" && pwd):/src:ro" -w /src "$img" "$@"
    else
        missing_tools+=("$name")
        printf 'SKIP (%s): tool absent from PATH\n' "$name"
    fi
}

if [ "$STAGE" = "1" ]; then
    run_tool gitleaks "$GITLEAKS_IMG" detect --source "$TARGET_DIR" --no-git
    run_tool semgrep "$SEMGREP_IMG" --config auto --error "$TARGET_DIR"
    run_tool osv-scanner "$OSV_IMG" --recursive "$TARGET_DIR"
else
    echo "USAGE_ERROR: only --stage 1 is supported in v2.6 (got $STAGE)" >&2
    exit 2
fi

if [ "$CI_MODE" = "1" ] && [ "${#missing_tools[@]}" -gt 0 ]; then
    printf 'TOOL_MISSING: required Stage 1 scanner(s) absent in --ci mode: %s\n' "${missing_tools[*]}" >&2
    exit 1
fi

printf 'DEVSECOPS_STAGE1_DONE: ran=%d skipped=%d\n' "${#ran_tools[@]}" "${#missing_tools[@]}"
exit 0
