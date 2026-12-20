#!/usr/bin/env python3
"""Engram saves: fail-open for workflow milestones (Spec 021 / S21.8) and strict for agents (Spec 025)."""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path
from typing import TextIO

sys.path.insert(0, str(Path(__file__).resolve().parent))
from secret_scan import scan_text  # noqa: E402

MAX_CHARS = 8000
DEFAULT_BUDGET = 5.0
TYPES = ("decision", "architecture", "bugfix", "discovery", "pattern", "config", "preference")
TOPIC_RE = re.compile(r"[a-z0-9][a-z0-9._/-]{0,127}")
OPTIONS = ("--topic", "--title", "--type", "--project", "--cwd")
SAFE_OPTION_RE = re.compile(r"--?[a-z][a-z0-9-]{0,29}")
USAGE = (
    "usage: ai-workflow memory save --topic <key> --title <title> [--type <type>] [--project <name>] [--cwd <dir>]"
    f" < content\n  types: {', '.join(TYPES)}"
)
EXIT_USAGE, EXIT_SECRET, EXIT_ENGRAM, EXIT_DISABLED = 2, 3, 4, 5


class EngramError(RuntimeError):
    """A failure whose message is a short reason that never contains saved content."""


class UsageError(ValueError):
    pass


def enabled() -> bool:
    return os.environ.get("AI_WORKFLOW_ENGRAM", "on").strip().lower() != "off"


def _find_engram() -> str:
    found = shutil.which("engram")
    if found:
        return found
    local = Path.home() / ".local" / "bin" / "engram"
    if os.access(local, os.X_OK):
        return str(local)
    raise EngramError("not installed")


def _positional(value: str) -> str:
    # engram parses a leading "-" as a flag and has no "--"; it trims the added space when storing.
    return f" {value}" if value.startswith("-") else value


def _run(cmd: list[str], cwd: Path, deadline: float) -> None:
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        raise EngramError("timeout")
    try:
        res = subprocess.run(cmd, cwd=cwd, stdin=subprocess.DEVNULL, capture_output=True, timeout=remaining)
    except subprocess.TimeoutExpired:
        raise EngramError("timeout") from None
    except OSError as exc:
        raise EngramError(exc.__class__.__name__) from None
    if res.returncode != 0:
        raise EngramError(f"exit {res.returncode}")


def _save_cmd(engram: str, title: str, content: str, type_: str, topic: str, project: str | None) -> list[str]:
    cmd = [engram, "save", _positional(title), _positional(content), "--type", type_]
    if project is not None:
        cmd += ["--project", project]
    return cmd + ["--topic", topic]


def save(cwd: Path, topic: str, title: str, content: str, deadline: float | None = None) -> bool:
    """Upsert one observation by topic in the project of cwd. Never raises; returns True when saved."""
    if not enabled():
        return False
    if deadline is None:
        deadline = time.monotonic() + DEFAULT_BUDGET
    try:
        if scan_text(f"{title}\n{content}", "engram"):
            raise RuntimeError("secret pattern detected in content (redacted)")
        engram = _find_engram()
        # Engram detects the project from cwd and binds it on the first save. `resolve-hook-project`
        # returns {} for repositories without memories, so it cannot be used to choose --project.
        _run(_save_cmd(engram, title, content[:MAX_CHARS], "decision", topic, None), cwd, deadline)
        return True
    except Exception as exc:  # fail-open by contract: memory must never break a review
        print(f"WARN: ENGRAM_SYNC_SKIPPED ({topic}): {exc}", file=sys.stderr)
        return False


def parse_memory_args(argv: list[str]) -> dict[str, str] | None:
    """Parse `--opt value` / `--opt=value`; the token after an option is its value even if it starts with "-".

    Returns None when help was asked for in option position.
    """
    values: dict[str, str] = {}
    i = 0
    while i < len(argv):
        token = argv[i]
        if token in ("-h", "--help"):
            return None
        name, sep, inline = token.partition("=")
        if name not in OPTIONS:
            # Echo only plain option names: argv may hold newlines or text the user did not mean to print.
            shown = f" {name}" if SAFE_OPTION_RE.fullmatch(name) else ""
            raise UsageError(f"unknown option{shown}" if name.startswith("-") else "unexpected positional argument")
        if name in values:
            raise UsageError(f"{name} given more than once")
        if sep:
            values[name], i = inline, i + 1
        elif i + 1 < len(argv):
            values[name], i = argv[i + 1], i + 2
        else:
            raise UsageError(f"{name} needs a value")
    return values


def validate(values: dict[str, str], stdin: TextIO) -> tuple[Path, str, str, str, str, str | None]:
    """Return (cwd, topic, title, content, type, project) or raise UsageError.

    Arguments are checked before stdin is read, so misuse fails at once instead of waiting for input.
    """
    for name in ("--topic", "--title"):
        if name not in values:
            raise UsageError(f"{name} is required")
    topic, title = values["--topic"], values["--title"]
    type_, project, cwd = values.get("--type", "decision"), values.get("--project"), values.get("--cwd", ".")
    if any("\0" in v for v in (title, project or "", cwd)):
        raise UsageError("input contains a NUL byte")
    if not title.strip():
        raise UsageError("--title must not be empty")
    if not TOPIC_RE.fullmatch(topic):
        raise UsageError("invalid --topic (lowercase letters, digits, '.', '/' and '-'; at most 128 characters)")
    if type_ not in TYPES:
        raise UsageError(f"invalid --type (allowed: {', '.join(TYPES)})")
    if project is not None and (not project.strip() or project.startswith("-")):
        raise UsageError("invalid --project")
    if not cwd.strip() or not Path(cwd).is_dir():
        raise UsageError("--cwd is not a directory")
    try:
        content = stdin.read().rstrip("\n")
    except UnicodeDecodeError:
        raise UsageError("content on stdin is not valid UTF-8") from None
    if "\0" in content:
        raise UsageError("input contains a NUL byte")
    if not content.strip():
        raise UsageError("content on stdin is empty")
    if len(content) > MAX_CHARS:
        raise UsageError(f"content exceeds {MAX_CHARS} characters")
    return Path(cwd).resolve(), topic, title, content, type_, project


def save_strict(cwd: Path, topic: str, title: str, content: str, type_: str, project: str | None) -> int:
    """Save validated input; return 0, or 5 (disabled), 3 (secret) or 4 (engram failure) after one stderr line."""
    if not enabled():
        print("SKIPPED: AI_WORKFLOW_ENGRAM=off", file=sys.stderr)
        return EXIT_DISABLED
    if scan_text(f"{topic}\n{project or ''}\n{title}\n{content}", "engram"):
        print("REFUSED: secret pattern detected (redacted)", file=sys.stderr)
        return EXIT_SECRET
    try:
        cmd = _save_cmd(_find_engram(), title, content, type_, topic, project)
        _run(cmd, cwd, time.monotonic() + DEFAULT_BUDGET)
    except EngramError as exc:
        print(f"ERROR: engram save failed: {exc}", file=sys.stderr)
        return EXIT_ENGRAM
    print(f"SAVED topic={topic} type={type_}")
    return 0


def memory_save_main(argv: list[str], stdin: TextIO) -> int:
    try:
        values = parse_memory_args(argv)
        if values is None:
            print(USAGE)
            return 0
        checked = validate(values, stdin)
    except UsageError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return EXIT_USAGE
    return save_strict(*checked)


def main(argv: list[str]) -> int:
    if argv[:1] == ["memory-save"]:
        return memory_save_main(argv[1:], sys.stdin)
    parser = argparse.ArgumentParser(description="Save stdin to Engram under a stable topic")
    parser.add_argument("--cwd", default=".")
    parser.add_argument("--topic", required=True)
    parser.add_argument("--title", required=True)
    args = parser.parse_args(argv)
    save(Path(args.cwd).resolve(), args.topic, args.title, sys.stdin.read().rstrip("\n"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
