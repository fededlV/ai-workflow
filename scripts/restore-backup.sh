#!/usr/bin/env bash
# Backup verification and restore utility for AI-Workflow v2.5 bootstrap (T0).
#
# Usage:
#   scripts/restore-backup.sh --create <backup-dir>   Snapshot managed files & write manifest.sha256
#   scripts/restore-backup.sh --verify <backup-dir>   Verify all required snapshot files & checksums
#   scripts/restore-backup.sh <backup-dir>            Verify snapshot and restore files into $HOME
set -euo pipefail

REQUIRED_FILES=(
    ".gemini/GEMINI.md"
    ".gemini/settings.json"
    ".claude/CLAUDE.md"
    ".gentle-ai/state.json"
)

usage() {
    printf 'Usage: %s [--create|--verify] <backup-dir>\n' "$0" >&2
    exit 2
}

if [ $# -lt 1 ]; then
    usage
fi

MODE="restore"
BACKUP_DIR=""

case "$1" in
    --create)
        MODE="create"
        [ $# -eq 2 ] || usage
        BACKUP_DIR="$2"
        ;;
    --verify)
        MODE="verify"
        [ $# -eq 2 ] || usage
        BACKUP_DIR="$2"
        ;;
    -h|--help)
        usage
        ;;
    *)
        [ $# -eq 1 ] || usage
        BACKUP_DIR="$1"
        ;;
esac

BACKUP_DIR="${BACKUP_DIR%/}"

do_create() {
    mkdir -p "$BACKUP_DIR"
    for rel in "${REQUIRED_FILES[@]}"; do
        local src="$HOME/$rel"
        local dst="$BACKUP_DIR/$rel"
        if [ ! -f "$src" ]; then
            printf 'ERROR: source file missing: %s\n' "$src" >&2
            exit 1
        fi
        mkdir -p "$(dirname "$dst")"
        cp -p "$src" "$dst"
    done
    (
        cd "$BACKUP_DIR"
        sha256sum "${REQUIRED_FILES[@]}" > manifest.sha256
    )
    printf 'BACKUP CREATED: %s (%d files)\n' "$BACKUP_DIR" "${#REQUIRED_FILES[@]}"
}

do_verify() {
    if [ ! -d "$BACKUP_DIR" ]; then
        printf 'ERROR: backup directory not found: %s\n' "$BACKUP_DIR" >&2
        exit 1
    fi
    if [ ! -f "$BACKUP_DIR/manifest.sha256" ]; then
        printf 'ERROR: manifest.sha256 not found in %s\n' "$BACKUP_DIR" >&2
        exit 1
    fi
    for rel in "${REQUIRED_FILES[@]}"; do
        local f="$BACKUP_DIR/$rel"
        if [ ! -s "$f" ]; then
            printf 'ERROR: missing or empty backup file: %s\n' "$f" >&2
            exit 1
        fi
        if ! grep -Fq "  $rel" "$BACKUP_DIR/manifest.sha256"; then
            printf 'ERROR: required file missing from manifest.sha256: %s\n' "$rel" >&2
            exit 1
        fi
    done
    (
        cd "$BACKUP_DIR"
        sha256sum -c --quiet manifest.sha256
    )
    printf 'BACKUP VERIFIED: %s (%d files OK)\n' "$BACKUP_DIR" "${#REQUIRED_FILES[@]}"
}

do_restore() {
    do_verify
    for rel in "${REQUIRED_FILES[@]}"; do
        local src="$BACKUP_DIR/$rel"
        local dst="$HOME/$rel"
        mkdir -p "$(dirname "$dst")"
        if [ -L "$dst" ]; then
            rm -f "$dst"
        fi
        cp -p "$src" "$dst"
    done
    printf 'BACKUP RESTORED: %s -> %s (%d files)\n' "$BACKUP_DIR" "$HOME" "${#REQUIRED_FILES[@]}"
}

case "$MODE" in
    create)  do_create ;;
    verify)  do_verify ;;
    restore) do_restore ;;
esac
