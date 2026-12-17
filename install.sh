#!/usr/bin/env bash
# install.sh — Portable, idempotent installer for ai-workflow (Linux & macOS with Bash >= 4).
# Verifies prerequisites, syncs CLI symlinks/skills/rule blocks via `bin/ai-workflow sync-links`,
# and runs read-only `doctor --global` validation without modifying shell rc files or gentle-ai.
set -euo pipefail

usage() {
    cat << 'EOF'
install.sh — Portable installer for ai-workflow

USAGE:
    ./install.sh [OPTIONS]

OPTIONS:
    --dry-run             Run preflight checks and preview sync-links actions (zero writes)
    --with-hooks          Also install opt-in PreToolUse guardrails (Claude Code & Antigravity) and the dual-agent Stop review gate
    --force-backup        Back up conflicting files before replacing them with managed symlinks
    --backup-dir <dir>    Custom backup directory (forwarded to sync-links)
    --skip-doctor         Skip post-install `ai-workflow doctor --global` verification
    -h, --help            Display this help message
EOF
}

# Pure-bash symlink-safe resolution of this script's repository root (POSIX readlink only, no python3)
resolve_repo_root() {
    local CDPATH=
    local src="${BASH_SOURCE[0]}"
    local dir target
    while [ -L "$src" ]; do
        dir="$(cd -P "$(dirname "$src")" && pwd)"
        target="$(readlink "$src")"
        case "$target" in
            /*) src="$target" ;;
            *)  src="$dir/$target" ;;
        esac
    done
    cd -P "$(dirname "$src")" && pwd
}

DRY_RUN="0"
SKIP_DOCTOR="0"
FORCE_BACKUP="0"
WITH_HOOKS="0"
BACKUP_DIR=""
SYNC_ARGS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run)
            DRY_RUN="1"
            SYNC_ARGS+=("--dry-run")
            shift
            ;;
        --with-hooks)
            WITH_HOOKS="1"
            SYNC_ARGS+=("--with-hooks")
            shift
            ;;
        --force-backup)
            FORCE_BACKUP="1"
            SYNC_ARGS+=("--force-backup")
            shift
            ;;
        --backup-dir)
            if [ $# -lt 2 ] || [ -z "${2:-}" ]; then
                printf 'USAGE_ERROR: --backup-dir requires a directory argument\n' >&2
                exit 2
            fi
            BACKUP_DIR="$2"
            SYNC_ARGS+=("--backup-dir" "$2")
            shift 2
            ;;
        --backup-dir=*)
            BACKUP_DIR="${1#--backup-dir=}"
            if [ -z "$BACKUP_DIR" ]; then
                printf 'USAGE_ERROR: --backup-dir requires a directory argument\n' >&2
                exit 2
            fi
            SYNC_ARGS+=("--backup-dir" "$BACKUP_DIR")
            shift
            ;;
        --skip-doctor)
            SKIP_DOCTOR="1"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            printf 'USAGE_ERROR: unknown option: %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

# Preflight 1: Bash >= 4 (required by bin/project-bootstrap; stock macOS ships Bash 3.2)
if [ -z "${BASH_VERSINFO[0]:-}" ] || [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
    printf 'PREREQ_ERROR: Bash >= 4 is required (found %s). On macOS, run: brew install bash\n' "${BASH_VERSION:-unknown}" >&2
    exit 1
fi

# Preflight 2: Repository integrity
REPO_ROOT="$(resolve_repo_root)"
if [ ! -x "$REPO_ROOT/bin/ai-workflow" ] || [ ! -f "$REPO_ROOT/VERSION" ]; then
    printf 'PREREQ_ERROR: could not locate bin/ai-workflow and VERSION under resolved root: %s\n' "$REPO_ROOT" >&2
    exit 1
fi

# Preflight 3: Required tools (git, python3 >= 3.10, PyYAML)
if ! command -v git >/dev/null 2>&1; then
    printf 'PREREQ_ERROR: git is required but was not found in PATH\n' >&2
    exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
    printf 'PREREQ_ERROR: python3 (>= 3.10) is required but was not found in PATH\n' >&2
    exit 1
fi

if ! python3 -B -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 10) else 1)' >/dev/null 2>&1; then
    py_ver="$(python3 -B -c 'import sys; print(".".join(map(str, sys.version_info[:3])))' 2>/dev/null || printf 'unknown')"
    printf 'PREREQ_ERROR: Python >= 3.10 is required (found %s)\n' "$py_ver" >&2
    exit 1
fi

if ! python3 -B -c 'import yaml' >/dev/null 2>&1; then
    printf 'PREREQ_ERROR: PyYAML is required (install via: python3 -m pip install --user pyyaml)\n' >&2
    exit 1
fi

# Informational check for optional tools
optional_missing=""
for tool in just make jq; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        optional_missing="${optional_missing} ${tool}"
    fi
done
if [ -n "$optional_missing" ]; then
    printf 'INFO: optional tools not found (non-blocking):%s\n' "$optional_missing"
fi

# Sync managed symlinks, skills, rule blocks, and (opt-in) hooks
sync_rc=0
AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" sync-links ${SYNC_ARGS[@]+"${SYNC_ARGS[@]}"} || sync_rc=$?
if [ "$sync_rc" -eq 7 ]; then
    printf 'CONFLICT: existing files would be replaced. Re-run with --force-backup (and optional --backup-dir <dir>) to back them up safely.\n' >&2
    exit 7
elif [ "$sync_rc" -ne 0 ]; then
    exit "$sync_rc"
fi

if [ "$DRY_RUN" = "1" ]; then
    printf 'DRY-RUN COMPLETE: zero filesystem changes made.\n'
    exit 0
fi

# Post-install read-only health check (rc 0 = all pass; rc 3 = 0 fail with optional-config warnings)
if [ "$SKIP_DOCTOR" = "0" ]; then
    doc_rc=0
    AI_WORKFLOW_ROOT="$REPO_ROOT" "$REPO_ROOT/bin/ai-workflow" doctor --global || doc_rc=$?
    if [ "$doc_rc" -ne 0 ] && [ "$doc_rc" -ne 3 ]; then
        printf 'ERROR: post-install doctor --global failed (exit %d).\n' "$doc_rc" >&2
        bak_hint="${BACKUP_DIR:-$HOME/.ai-setup-backup/sync-links-*}"
        if [ "$FORCE_BACKUP" = "1" ]; then
            printf 'ROLLBACK: remove managed symlinks and restore files from %s (cp -P for files, cp -RP for dirs, ln -s "$(cat <bak>/<name>)" <dst> for symlinks).\n' "$bak_hint" >&2
        fi
        if [ "$WITH_HOOKS" = "1" ]; then
            printf 'ROLLBACK (hooks): restore antigravity-hooks.json -> ~/.gemini/config/hooks.json and claude-settings.json -> ~/.claude/settings.json from %s.\n' "$bak_hint" >&2
        fi
        exit "$doc_rc"
    fi
fi

# Non-invasive PATH guidance (never edits ~/.bashrc or ~/.zshrc)
case ":${PATH:-}:" in
    *":$HOME/.local/bin:"*) ;;
    *)
        printf '\nNOTE: %s/.local/bin is not in your PATH. Add this to your shell profile (~/.bashrc or ~/.zshrc):\n' "$HOME"
        printf '  export PATH="$HOME/.local/bin:$PATH"\n'
        ;;
esac

printf 'INSTALL COMPLETE: ai-workflow is ready (run `ai-workflow help` to get started).\n'
