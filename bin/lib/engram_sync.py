#!/usr/bin/env python3
"""Fail-open Engram saves for workflow milestones (Spec 021 / S21.8)."""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from secret_scan import scan_text  # noqa: E402

MAX_CHARS = 8000
DEFAULT_BUDGET = 5.0


def enabled() -> bool:
    return os.environ.get("AI_WORKFLOW_ENGRAM", "on").strip().lower() != "off"


def _find_engram() -> str:
    found = shutil.which("engram")
    if found:
        return found
    local = Path.home() / ".local" / "bin" / "engram"
    if os.access(local, os.X_OK):
        return str(local)
    raise RuntimeError("engram is not installed")


def _run(cmd: list[str], cwd: Path, deadline: float) -> None:
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        raise RuntimeError("time budget exhausted")
    try:
        res = subprocess.run(cmd, cwd=cwd, stdin=subprocess.DEVNULL, capture_output=True, timeout=remaining)
    except subprocess.TimeoutExpired:
        raise RuntimeError("time budget exhausted") from None
    if res.returncode != 0:
        raise RuntimeError(f"engram save exited {res.returncode}")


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
        _run([engram, "save", title, content[:MAX_CHARS], "--type", "decision", "--topic", topic], cwd, deadline)
        return True
    except Exception as exc:  # fail-open by contract: memory must never break a review
        print(f"WARN: ENGRAM_SYNC_SKIPPED ({topic}): {exc}", file=sys.stderr)
        return False


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Save stdin to Engram under a stable topic")
    parser.add_argument("--cwd", default=".")
    parser.add_argument("--topic", required=True)
    parser.add_argument("--title", required=True)
    args = parser.parse_args(argv)
    save(Path(args.cwd).resolve(), args.topic, args.title, sys.stdin.read().rstrip("\n"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
