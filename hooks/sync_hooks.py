#!/usr/bin/env python3
"""Non-destructive dual-agent hook merger for Claude Code & Antigravity (Spec 003 / S3.5, Spec 022 / S22.2c).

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
STOP_MARKER = "bin/lib/review_gate.py"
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


def load_json_object(path: Path) -> tuple[str, dict]:
    """Return (raw text, parsed object); a missing file is an empty object."""
    if not path.is_file():
        return "{}", {}
    raw = path.read_text(encoding="utf-8")
    try:
        parsed = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise ValueError(f"malformed JSON in {path}: {exc}") from None
    if not isinstance(parsed, dict):
        raise ValueError(f"root of {path} must be a JSON object")
    return raw, parsed


def find_entry(entries: list, marker: str) -> int | None:
    for idx, entry in enumerate(entries):
        handlers = entry.get("hooks") if isinstance(entry, dict) else None
        for handler in handlers if isinstance(handlers, list) else []:
            if isinstance(handler, dict) and marker in str(handler.get("command", "")):
                return idx
    return None


def upsert_claude_hook(raw: str, event: str, marker: str, entry: dict) -> str:
    """Return raw with entry added to, or updated in, hooks[event]. Other hooks are preserved."""
    root_entries, _ = scan_object(raw, 0)
    if "hooks" not in root_entries:
        return splice_object_key(raw, 0, "hooks", {event: [entry]}, "  ")
    hooks_start = root_entries["hooks"][1]
    hook_entries, _ = scan_object(raw, hooks_start)
    if event not in hook_entries:
        return splice_object_key(raw, hooks_start, event, [entry], "    ")
    items = json.loads(raw)["hooks"][event]
    idx = find_entry(items, marker)
    if idx is not None:  # replace only our handler: the user may have added others to the same entry
        handlers = list(items[idx]["hooks"])
        ours = next(i for i, h in enumerate(handlers) if isinstance(h, dict) and marker in str(h.get("command", "")))
        handlers[ours] = entry["hooks"][0]
        entry = {**items[idx], **entry, "hooks": handlers}
        if items[idx] == entry:
            return raw
    return splice_array_item(raw, hook_entries[event][1], idx, entry, "      ")


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print("Usage: sync_hooks.py <repo_root> <home> <dry_run 0|1> <backup_dir>", file=sys.stderr)
        return 2
    root = Path(argv[0]).resolve()
    home = Path(argv[1]).resolve()
    dry_run = argv[2] == "1"
    backup_dir = Path(argv[3])
    guard_cmd_path = shlex.quote(str(root / "hooks" / "pre-tool-guard.py"))
    gate_cmd_path = shlex.quote(str(root / "bin" / "lib" / "review_gate.py"))
    ag_path = home / ".gemini" / "config" / "hooks.json"
    cl_path = home / ".claude" / "settings.json"

    # Validate both files before any backup or write.
    try:
        ag_raw, ag_data = load_json_object(ag_path)
        cl_raw, cl_data = load_json_object(cl_path)
        cl_hooks = cl_data.get("hooks", {})
        if not isinstance(cl_hooks, dict):
            raise ValueError(f"'hooks' in {cl_path} must be a JSON object")
        for event in ("PreToolUse", "Stop"):
            if not isinstance(cl_hooks.get(event, []), list):
                raise ValueError(f"'hooks.{event}' in {cl_path} must be a JSON list")
    except ValueError as exc:
        print(f"HOOK_MERGE_ERROR: {exc}", file=sys.stderr)
        return 1

    # 1. Antigravity: named set "ai-workflow-guard" with the PreToolUse guard and the Stop review gate
    guard = {"type": "command", "command": f"python3 -B {guard_cmd_path} --agent antigravity", "timeout": 5}
    # Stop takes a flat list of handlers, and every run must print a decision, even when the script is missing.
    gate_cmd = (
        f"if [ -f {gate_cmd_path} ]; then python3 -B {gate_cmd_path} --agent antigravity; "
        """else printf '{"decision":""}\\n'; fi"""
    )
    ag_gate = {"type": "command", "command": gate_cmd, "timeout": 10}
    ag_set = {"PreToolUse": [{"matcher": "*", "hooks": [guard]}], "Stop": [ag_gate]}
    ag_new = ag_raw
    if ag_data.get(AG_SET_NAME) != ag_set:
        ag_new = splice_object_key(ag_raw, 0, AG_SET_NAME, ag_set, "  ")

    # 2. Claude Code: PreToolUse guard and Stop review gate
    guard = {"type": "command", "command": f"python3 -B {guard_cmd_path} --agent claude", "timeout": 5}
    # A missing script makes python3 exit 2, which Claude Code reads as "keep working", so check for it first.
    gate_cmd = f"test ! -f {gate_cmd_path} || python3 -B {gate_cmd_path}"
    gate = {"type": "command", "command": gate_cmd, "timeout": 10}
    cl_new = upsert_claude_hook(
        cl_raw, "PreToolUse", CLAUDE_MARKER, {"matcher": "Bash|Edit|Write|MultiEdit", "hooks": [guard]}
    )
    cl_new = upsert_claude_hook(cl_new, "Stop", STOP_MARKER, {"hooks": [gate]})

    changed = False
    for path, old, new, backup_name, label in (
        (ag_path, ag_raw, ag_new, "antigravity-hooks.json", f"'{AG_SET_NAME}'"),
        (cl_path, cl_raw, cl_new, "claude-settings.json", "ai-workflow hooks"),
    ):
        if new == old:
            continue
        changed = True
        if dry_run:
            print(f"MERGE_HOOKS [dry-run]: would update {label} in {path}")
            continue
        json.loads(new)  # verify the spliced text before writing
        if not path.is_file():
            new += "\n"
        else:
            backup_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, backup_dir / backup_name)
        atomic_write_text(path, new)
        print(f"MERGE_HOOKS: updated {label} in {path}")

    if not changed:
        print("MERGE_HOOKS: OK (0 changes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
