#!/usr/bin/env python3
"""Non-destructive dual-agent hook merger for Claude Code & Antigravity (Spec 003 / S3.5).

Uses JSON-span splicing so existing entries (e.g. Orca hooks) remain strictly byte-identical.
"""

from __future__ import annotations

import json
import os
import shlex
import shutil
import sys
import tempfile
from pathlib import Path

AG_SET_NAME = "ai-workflow-guard"
CLAUDE_MARKER = "pre-tool-guard.py --agent claude"
DECODER = json.JSONDecoder()


def atomic_write_text(path: Path, text: str) -> None:
    target = path.resolve() if path.is_symlink() else path
    target.parent.mkdir(parents=True, exist_ok=True)
    orig_mode = target.stat().st_mode if target.exists() else 0o644
    content = text.encode("utf-8")
    fd, tmp_name = tempfile.mkstemp(dir=str(target.parent), prefix=".tmp-hooks-")
    try:
        with os.fdopen(fd, "wb") as fh:
            fh.write(content)
        os.chmod(tmp_name, orig_mode)
        os.replace(tmp_name, target)
    except Exception:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise


def skip_ws(text: str, pos: int) -> int:
    while pos < len(text) and text[pos] in " \t\r\n":
        pos += 1
    return pos


def scan_object(text: str, start: int) -> tuple[dict[str, tuple[int, int, int]], int]:
    """Return ({key: (key_start, val_start, val_end)}, close_brace_idx) for object at start."""
    pos = skip_ws(text, start)
    if pos >= len(text) or text[pos] != "{":
        raise ValueError("Expected JSON object")
    pos = skip_ws(text, pos + 1)
    entries: dict[str, tuple[int, int, int]] = {}
    if pos < len(text) and text[pos] == "}":
        return entries, pos
    while True:
        key_start = pos
        key, pos = DECODER.raw_decode(text, pos)
        if not isinstance(key, str):
            raise ValueError("Expected string key")
        pos = skip_ws(text, pos)
        if pos >= len(text) or text[pos] != ":":
            raise ValueError("Expected ':'")
        val_start = skip_ws(text, pos + 1)
        _, val_end = DECODER.raw_decode(text, val_start)
        entries[key] = (key_start, val_start, val_end)
        pos = skip_ws(text, val_end)
        if pos < len(text) and text[pos] == ",":
            pos = skip_ws(text, pos + 1)
            continue
        if pos < len(text) and text[pos] == "}":
            return entries, pos
        raise ValueError("Expected ',' or '}'")


def scan_array(text: str, start: int) -> tuple[list[tuple[object, int, int]], int]:
    """Return ([(val, item_start, item_end)], close_bracket_idx) for array at start."""
    pos = skip_ws(text, start)
    if pos >= len(text) or text[pos] != "[":
        raise ValueError("Expected JSON array")
    pos = skip_ws(text, pos + 1)
    items: list[tuple[object, int, int]] = []
    if pos < len(text) and text[pos] == "]":
        return items, pos
    while True:
        item_start = pos
        val, item_end = DECODER.raw_decode(text, pos)
        items.append((val, item_start, item_end))
        pos = skip_ws(text, item_end)
        if pos < len(text) and text[pos] == ",":
            pos = skip_ws(text, pos + 1)
            continue
        if pos < len(text) and text[pos] == "]":
            return items, pos
        raise ValueError("Expected ',' or ']'")


def indent_block(obj: object, base_indent: str) -> str:
    raw = json.dumps(obj, indent=2, ensure_ascii=False)
    lines = raw.splitlines()
    if len(lines) <= 1:
        return raw
    return lines[0] + "\n" + "\n".join(base_indent + ln for ln in lines[1:])


def splice_object_key(text: str, obj_start: int, key: str, value: object, indent: str) -> str:
    entries, close_idx = scan_object(text, obj_start)
    formatted_val = indent_block(value, indent)
    if key in entries:
        _, val_start, val_end = entries[key]
        return text[:val_start] + formatted_val + text[val_end:]
    pair = f'{indent}{json.dumps(key, ensure_ascii=False)}: {formatted_val}'
    if entries:
        last_val_end = max(v[2] for v in entries.values())
        return text[:last_val_end] + ",\n" + pair + text[last_val_end:]
    return text[:close_idx] + "\n" + pair + "\n" + indent[:-2] + text[close_idx:]


def splice_array_item(text: str, arr_start: int, idx: int | None, value: object, indent: str) -> str:
    items, close_idx = scan_array(text, arr_start)
    formatted = indent_block(value, indent)
    if idx is not None:
        _, item_start, item_end = items[idx]
        return text[:item_start] + formatted + text[item_end:]
    if items:
        last_end = items[-1][2]
        return text[:last_end] + ",\n" + indent + formatted + text[last_end:]
    return text[:close_idx] + "\n" + indent + formatted + "\n" + indent[:-2] + text[close_idx:]


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print("Usage: sync_hooks.py <repo_root> <home> <dry_run 0|1> <backup_dir>", file=sys.stderr)
        return 2
    root = Path(argv[0]).resolve()
    home = Path(argv[1]).resolve()
    dry_run = argv[2] == "1"
    backup_dir = Path(argv[3])
    guard_cmd_path = shlex.quote(str(root / "hooks" / "pre-tool-guard.py"))

    # 1. Antigravity ~/.gemini/config/hooks.json (named set "ai-workflow-guard", matcher "*")
    ag_hooks_path = home / ".gemini" / "config" / "hooks.json"
    ag_raw = ""
    ag_data: dict = {}
    if ag_hooks_path.is_file():
        ag_raw = ag_hooks_path.read_text(encoding="utf-8")
        try:
            parsed = json.loads(ag_raw)
        except json.JSONDecodeError as exc:
            print(f"HOOK_MERGE_ERROR: malformed JSON in {ag_hooks_path}: {exc}", file=sys.stderr)
            return 1
        if not isinstance(parsed, dict):
            print(f"HOOK_MERGE_ERROR: root of {ag_hooks_path} must be a JSON object", file=sys.stderr)
            return 1
        ag_data = parsed

    desired_ag_set = {
        "PreToolUse": [
            {
                "matcher": "*",
                "hooks": [
                    {
                        "type": "command",
                        "command": f"python3 -B {guard_cmd_path} --agent antigravity",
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
                new_ag_text = splice_object_key(ag_raw, 0, AG_SET_NAME, desired_ag_set, "  ")
            else:
                new_ag_text = json.dumps({AG_SET_NAME: desired_ag_set}, indent=2, ensure_ascii=False) + "\n"
            # Verify resulting JSON parses cleanly before writing
            json.loads(new_ag_text)
            atomic_write_text(ag_hooks_path, new_ag_text)
            print(f"MERGE_HOOKS: updated '{AG_SET_NAME}' in {ag_hooks_path}")

    # 2. Claude Code ~/.claude/settings.json (splice PreToolUse entry, preserve Orca hook byte-identically)
    cl_settings_path = home / ".claude" / "settings.json"
    cl_raw = ""
    cl_data: dict = {}
    if cl_settings_path.is_file():
        cl_raw = cl_settings_path.read_text(encoding="utf-8")
        try:
            parsed = json.loads(cl_raw)
        except json.JSONDecodeError as exc:
            print(f"HOOK_MERGE_ERROR: malformed JSON in {cl_settings_path}: {exc}", file=sys.stderr)
            return 1
        if not isinstance(parsed, dict):
            print(f"HOOK_MERGE_ERROR: root of {cl_settings_path} must be a JSON object", file=sys.stderr)
            return 1
        cl_data = parsed

    hooks_obj = cl_data.get("hooks")
    if hooks_obj is not None and not isinstance(hooks_obj, dict):
        print(f"HOOK_MERGE_ERROR: 'hooks' in {cl_settings_path} must be a JSON object", file=sys.stderr)
        return 1
    pre_list = hooks_obj.get("PreToolUse") if isinstance(hooks_obj, dict) else None
    if pre_list is not None and not isinstance(pre_list, list):
        print(f"HOOK_MERGE_ERROR: 'hooks.PreToolUse' in {cl_settings_path} must be a JSON list", file=sys.stderr)
        return 1

    desired_cl_entry = {
        "matcher": "Bash|Edit|Write|MultiEdit",
        "hooks": [
            {
                "type": "command",
                "command": f"python3 -B {guard_cmd_path} --agent claude",
                "timeout": 5,
            }
        ],
    }
    existing_idx = None
    if isinstance(pre_list, list):
        existing_idx = next(
            (
                idx
                for idx, entry in enumerate(pre_list)
                if isinstance(entry, dict)
                and any(
                    CLAUDE_MARKER in str(h.get("command", ""))
                    for h in entry.get("hooks", [])
                    if isinstance(h, dict)
                )
            ),
            None,
        )
    cl_changed = existing_idx is None or (pre_list is not None and pre_list[existing_idx] != desired_cl_entry)
    if cl_changed:
        if dry_run:
            print(f"MERGE_HOOKS [dry-run]: would update PreToolUse guard in {cl_settings_path}")
        else:
            if cl_settings_path.is_file():
                backup_dir.mkdir(parents=True, exist_ok=True)
                shutil.copy2(cl_settings_path, backup_dir / "claude-settings.json")
                root_entries, _ = scan_object(cl_raw, 0)
                if "hooks" not in root_entries:
                    new_cl_text = splice_object_key(cl_raw, 0, "hooks", {"PreToolUse": [desired_cl_entry]}, "  ")
                else:
                    _, hooks_start, _ = root_entries["hooks"]
                    hooks_entries, _ = scan_object(cl_raw, hooks_start)
                    if "PreToolUse" not in hooks_entries:
                        new_cl_text = splice_object_key(cl_raw, hooks_start, "PreToolUse", [desired_cl_entry], "    ")
                    else:
                        _, pre_start, _ = hooks_entries["PreToolUse"]
                        new_cl_text = splice_array_item(cl_raw, pre_start, existing_idx, desired_cl_entry, "      ")
            else:
                new_cl_text = (
                    json.dumps({"hooks": {"PreToolUse": [desired_cl_entry]}}, indent=2, ensure_ascii=False) + "\n"
                )
            json.loads(new_cl_text)
            atomic_write_text(cl_settings_path, new_cl_text)
            print(f"MERGE_HOOKS: updated PreToolUse guard in {cl_settings_path}")

    if not ag_changed and not cl_changed:
        print("MERGE_HOOKS: OK (0 changes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
