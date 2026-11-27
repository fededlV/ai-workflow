#!/usr/bin/env bash
# Standalone git commit-msg and pre-commit guard (Spec 003 / S3.3).
set -euo pipefail

mode="${1:-}"
shift || true

case "$mode" in
    commit-msg)
        msg_file="${1:-}"
        if [ -z "$msg_file" ] || [ ! -f "$msg_file" ]; then
            echo "Usage: commit-guard.sh commit-msg <msg-file>" >&2
            exit 2
        fi
        first_line="$(head -n 1 "$msg_file")"
        # Reject AI Co-Authored-By trailers (word-bounded AI to avoid false positives on Kai/Michael/@gmail.com)
        if grep -qiE '^Co-Authored-By:.*(Claude|Gemini|Antigravity|OpenAI|Copilot|noreply@anthropic\.com|(^|[^a-zA-Z0-9])AI([^a-zA-Z0-9]|$))' "$msg_file"; then
            echo "COMMIT_REJECTED: AI Co-Authored-By trailer is forbidden." >&2
            exit 1
        fi
        # Exempt Merge, Revert, fixup!, squash! commits
        if printf '%s\n' "$first_line" | grep -qE '^(Merge |Revert "|fixup! |squash! )'; then
            exit 0
        fi
        # Enforce Conventional Commits
        if ! printf '%s\n' "$first_line" | grep -qE '^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(\([a-zA-Z0-9._/-]+\))?!?: .+'; then
            echo "COMMIT_REJECTED: commit message must follow Conventional Commits (got: $first_line)" >&2
            exit 1
        fi
        exit 0
        ;;
    pre-commit)
        max_lines="${AI_WORKFLOW_MAX_DIFF_LINES:-400}"
        # Count authored staged lines excluding lockfiles and minified/generated files
        authored_lines="$(git diff --cached --numstat -- \
            ':!package-lock.json' ':!pnpm-lock.yaml' ':!yarn.lock' \
            ':!poetry.lock' ':!uv.lock' ':!go.sum' ':!Cargo.lock' \
            ':!*.min.js' ':!*.min.css' \
            | awk '$1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ {sum += $1 + $2} END {print sum + 0}')"
        if [ "$authored_lines" -gt "$max_lines" ]; then
            echo "COMMIT_REJECTED: staged authored diff is $authored_lines lines (limit: $max_lines)." >&2
            exit 1
        fi
        exit 0
        ;;
    *)
        echo "Usage: commit-guard.sh (commit-msg <file> | pre-commit)" >&2
        exit 2
        ;;
esac
