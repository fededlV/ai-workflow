#!/usr/bin/env bash
# Stage 1 DevSecOps scan runner (Spec 006 / S6.3 + OQ-8).
# Runs gitleaks, semgrep, and osv-scanner locally (graceful SKIP) or fail-closed with --ci,
# collects SARIF outputs, and enforces Critical+High gating via scripts/check_severity_gate.py.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
GATE_SCRIPT="$SCRIPT_DIR/check_severity_gate.py"
SBOM_SCRIPT="$SCRIPT_DIR/validate_sbom.py"

STAGE="1"
CI_MODE="0"
NO_DOCKER="1"
USE_DOCKER="0"
TARGET_DIR="."
EXCEPTIONS_FILE=""
IMAGE_REF=""
PREVIEW_URL="${PREVIEW_URL:-}"
PREVIEW_URL_PATTERN="${PREVIEW_URL_PATTERN:-^https://([a-z0-9-]+\.)*preview\.[a-z0-9.-]+(/.*)?$}"

# Optional caller-supplied digest-pinned Docker images (used ONLY with explicit --use-docker).
# Must match <repo>@sha256:<64 lowercase hex chars> (never fake all-zero digests).
GITLEAKS_IMAGE="${GITLEAKS_IMAGE:-}"
SEMGREP_IMAGE="${SEMGREP_IMAGE:-}"
OSV_SCANNER_IMAGE="${OSV_SCANNER_IMAGE:-}"
TRIVY_IMAGE="${TRIVY_IMAGE:-}"
SYFT_IMAGE="${SYFT_IMAGE:-}"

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
        --image)
            [ $# -ge 2 ] || { echo "USAGE_ERROR: --image requires a digest-pinned ref" >&2; exit 2; }
            IMAGE_REF="$2"; shift 2 ;;
        --preview-url)
            [ $# -ge 2 ] || { echo "USAGE_ERROR: --preview-url requires a URL" >&2; exit 2; }
            PREVIEW_URL="$2"; shift 2 ;;
        -h|--help)
            echo "Usage: run-devsecops-scan.sh [--stage 1|2|3] [--ci] [--no-docker|--use-docker] [--target <dir>] [--exceptions <file.json>] [--image <repo@sha256:...>] [--preview-url <url>]"
            exit 0
            ;;
        *) echo "USAGE_ERROR: unknown flag '$1'" >&2; exit 2 ;;
    esac
done

# Deterministic preflight validation order: stage -> --image -> --preview-url
case "$STAGE" in
    1|2|3) ;;
    *) echo "USAGE_ERROR: --stage must be 1, 2, or 3 (got $STAGE)" >&2; exit 2 ;;
esac

if [ -n "$IMAGE_REF" ]; then
    if [[ ! "$IMAGE_REF" =~ ^[a-zA-Z0-9][a-zA-Z0-9._/-]*(:[a-zA-Z0-9._-]+)?@sha256:[0-9a-f]{64}$ ]] || [[ "$IMAGE_REF" =~ @sha256:0{60,} ]]; then
        printf 'MUTABLE_REF: --image must be digest-pinned (<repo>@sha256:<64-hex>), got %s\n' "$IMAGE_REF" >&2
        exit 2
    fi
fi

if [ -n "$PREVIEW_URL" ]; then
    if [[ ! "$PREVIEW_URL" =~ $PREVIEW_URL_PATTERN ]]; then
        printf 'INVALID_PREVIEW_URL: URL does not match preview allowlist pattern: %s\n' "$PREVIEW_URL" >&2
        exit 2
    fi
fi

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
        else
            failed_tools+=("$name(no-sarif,rc=$rc)")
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

sbom_files=()

if [ "$STAGE" = "1" ]; then
    run_tool gitleaks GITLEAKS_IMAGE "$GITLEAKS_IMAGE" "$SARIF_DIR/gitleaks.sarif" \
        detect --source "$TARGET_DIR" --no-git --report-format sarif --report-path "$SARIF_DIR/gitleaks.sarif"
    run_tool semgrep SEMGREP_IMAGE "$SEMGREP_IMAGE" "$SARIF_DIR/semgrep.sarif" \
        --config auto --sarif --output "$SARIF_DIR/semgrep.sarif" "$TARGET_DIR"
    run_tool osv-scanner OSV_SCANNER_IMAGE "$OSV_SCANNER_IMAGE" "$SARIF_DIR/osv.sarif" \
        --format sarif --output "$SARIF_DIR/osv.sarif" --recursive "$TARGET_DIR"
elif [ "$STAGE" = "2" ]; then
    run_tool trivy TRIVY_IMAGE "$TRIVY_IMAGE" "$SARIF_DIR/trivy.sarif" \
        fs --format sarif --output "$SARIF_DIR/trivy.sarif" "$TARGET_DIR"
    if command -v syft >/dev/null 2>&1; then
        ran_tools+=("syft")
        set +e
        syft "dir:$TARGET_DIR" -o "cyclonedx-json=$SARIF_DIR/sbom.cdx.json"
        s_rc=$?
        set -e
        if [ -s "$SARIF_DIR/sbom.cdx.json" ]; then
            sbom_files+=("$SARIF_DIR/sbom.cdx.json")
        else
            failed_tools+=("syft(rc=$s_rc)")
            printf 'WARN (syft): exited %d without producing SBOM\n' "$s_rc" >&2
        fi
    else
        missing_tools+=("syft")
        printf 'SKIP (syft): tool absent from PATH\n'
    fi
elif [ "$STAGE" = "3" ]; then
    if command -v cosign >/dev/null 2>&1; then
        if [ -z "$IMAGE_REF" ]; then
            echo "MUTABLE_REF: --image <repo@sha256:...> is required for cosign signing" >&2
            exit 2
        fi
        ran_tools+=("cosign")
        if ! cosign sign --yes -- "$IMAGE_REF"; then
            failed_tools+=("cosign")
            printf 'WARN (cosign): signing failed for %s\n' "$IMAGE_REF" >&2
        fi
    else
        missing_tools+=("cosign")
        printf 'SKIP (cosign): tool absent from PATH\n'
    fi
    if command -v zap-baseline.py >/dev/null 2>&1; then
        if [ -z "$PREVIEW_URL" ]; then
            echo "INVALID_PREVIEW_URL: --preview-url is required for zap-baseline.py" >&2
            exit 2
        fi
        ran_tools+=("zap-baseline.py")
        if ! zap-baseline.py -t "$PREVIEW_URL" -I; then
            failed_tools+=("zap-baseline.py")
            printf 'WARN (zap-baseline.py): baseline DAST failed for %s\n' "$PREVIEW_URL" >&2
        fi
    else
        missing_tools+=("zap-baseline.py")
        printf 'SKIP (zap-baseline.py): tool absent from PATH\n'
    fi
fi

if [ "$CI_MODE" = "1" ] && [ "${#missing_tools[@]}" -gt 0 ]; then
    printf 'TOOL_MISSING: required Stage %s scanner(s) absent in --ci mode: %s\n' "$STAGE" "${missing_tools[*]}" >&2
    exit 1
fi

if [ "$CI_MODE" = "1" ] && [ "${#failed_tools[@]}" -gt 0 ]; then
    printf 'SCANNER_FAILED: scanner(s) failed or produced no output in --ci mode: %s\n' "${failed_tools[*]}" >&2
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

for sb in "${sbom_files[@]}"; do
    if ! python3 -B "$SBOM_SCRIPT" "$sb"; then
        gate_failed=1
    fi
done

printf 'DEVSECOPS_STAGE%s_DONE: ran=%d skipped=%d sarif=%d sbom=%d\n' "$STAGE" "${#ran_tools[@]}" "${#missing_tools[@]}" "${#sarif_files[@]}" "${#sbom_files[@]}"
[ "$gate_failed" -eq 0 ]
