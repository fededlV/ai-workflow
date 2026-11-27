#!/usr/bin/env python3
"""Non-destructive dual-agent hook merger for Claude Code & Antigravity (Spec 003 / S3.5)."""

from __future__ import annotations

import json
import os
import shutil
import sys
import tempfile
from pathlib import Path

AG_SET_NAME = "ai-workflow-guard"
CLAUDE_MARKER = "pre-tool-guard.py --agent claude"


def atomic_write_json(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    content = (json.dumps(data, indent=2) + "\n").encode("utf-8")
    fd, tmp_name = tempfile.mkstemp(dir=str(path.parent), prefix=".tmp-hooks-")
    try:
        with os.fdopen(fd, "wb") as fh:
            fh.write(content)
        os.replace(tmp_name, path)
    except Exception:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print("Usage: sync_hooks.py <repo_root> <home> <dry_run 0|1> <backup_dir>", file=sys.stderr)
        return 2
    root = Path(argv[0]).resolve()
    home = Path(argv[1]).resolve()
    dry_run = argv[2] == "1"
    backup_dir = Path(argv[3])
    guard_path = str(root / "hooks" / "pre-tool-guard.py")

    # 1. Antigravity ~/.gemini/config/hooks.json (named set "ai-workflow-guard", matcher "*")
    ag_hooks_path = home / ".gemini" / "config" / "hooks.json"
    ag_data: dict = {}
    if ag_hooks_path.is_file():
        ag_data = json.loads(ag_hooks_path.read_text(encoding="utf-8"))
    desired_ag_set = {
        "PreToolUse": [
            {
                "matcher": "*",
                "hooks": [
                    {
                        "type": "command",
                        "command": f"python3 -B {guard_path} --agent antigravity",
                        "timeout": 5,
                    }
                ],
            }
        ]
    }
    ag_changed = ag_data.get(AG_SET_NAME) != desired_ag_set
    if ag_changed:
        if dry_run:
            print(f"MERGE_HOOKS [dry-run]: would update '{AG_SET_NAME}' in {ag_hooks_path}")
        else:
            if ag_hooks_path.is_file():
                backup_dir.mkdir(parents=True, exist_ok=True)
                shutil.copy2(ag_hooks_path, backup_dir / "antigravity-hooks.json")
            ag_data[AG_SET_NAME] = desired_ag_set
            atomic_write_json(ag_hooks_path, ag_data)
            print(f"MERGE_HOOKS: updated '{AG_SET_NAME}' in {ag_hooks_path}")

    # 2. Claude Code ~/.claude/settings.json (append PreToolUse entry, preserve Orca hook)
    cl_settings_path = home / ".claude" / "settings.json"
    cl_data: dict = {}
    if cl_settings_path.is_file():
        cl_data = json.loads(cl_settings_path.read_text(encoding="utf-8"))
    hooks_obj = cl_data.setdefault("hooks", {})
    pre_list = hooks_obj.setdefault("PreToolUse", [])
    desired_cl_entry = {
        "matcher": "Bash|Edit|Write|MultiEdit",
        "hooks": [
            {
                "type": "command",
                "command": f"python3 -B {guard_path} --agent claude",
                "timeout": 5,
            }
        ],
    }
    existing_idx = next(
        (
            idx
            for idx, entry in enumerate(pre_list)
            if isinstance(entry, dict)
            and any(CLAUDE_MARKER in str(h.get("command", "")) for h in entry.get("hooks", []) if isinstance(h, dict))
        ),
        None,
    )
    cl_changed = existing_idx is None or pre_list[existing_idx] != desired_cl_entry
    if cl_changed:
        if dry_run:
            print(f"MERGE_HOOKS [dry-run]: would update PreToolUse guard in {cl_settings_path}")
        else:
            if cl_settings_path.is_file():
                backup_dir.mkdir(parents=True, exist_ok=True)
                shutil.copy2(cl_settings_path, backup_dir / "claude-settings.json")
            if existing_idx is None:
                pre_list.append(desired_cl_entry)
            else:
                pre_list[existing_idx] = desired_cl_entry
            atomic_write_json(cl_settings_path, cl_data)
            print(f"MERGE_HOOKS: updated PreToolUse guard in {cl_settings_path}")

    if not ag_changed and not cl_changed:
        print("MERGE_HOOKS: OK (0 changes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
