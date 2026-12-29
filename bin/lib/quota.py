#!/usr/bin/env python3
"""Report an agent's remaining quota as one JSON object, without a model call (Spec 031)."""

from __future__ import annotations

import json
import os
import shutil
import signal
import subprocess
import sys
from pathlib import Path
from typing import Any

EXHAUSTED_BELOW = 0.05  # An estimate: a review must fit in what remains.
TIMEOUT_SECONDS = 15


def find_agy() -> str:
    """Find agy in the same order as bin/ai-delegate."""
    override = os.environ.get("AI_DELEGATE_AGY_BIN", "")
    if override:
        return override
    local = str(Path.home() / ".local" / "bin" / "agy")
    return local if os.access(local, os.X_OK) else shutil.which("agy") or local


def run_usage() -> str | None:
    """Return the output of `agy usage --json`, or None when it fails or takes too long."""
    try:
        proc = subprocess.Popen(
            [find_agy(), "usage", "--json"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL, start_new_session=True,
        )
    except OSError:
        return None
    with proc:
        try:
            out, _ = proc.communicate(timeout=TIMEOUT_SECONDS)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
            return None
    return out.decode("utf-8", "replace") if proc.returncode == 0 else None


def lowest_gemini_bucket(raw: str) -> dict[str, Any] | None:
    try:
        groups = json.loads(raw)["command"]["data"]["groups"]
        buckets = [bucket for group in groups for bucket in group["buckets"]]
    except (ValueError, KeyError, TypeError):
        return None
    valid = [
        b for b in buckets
        if isinstance(b, dict) and str(b.get("id")).startswith("gemini-")
        and type(b.get("remaining_fraction")) in (int, float) and 0 <= b["remaining_fraction"] <= 1
    ]
    return min(valid, key=lambda b: b["remaining_fraction"], default=None)


def check(agent: str) -> dict[str, Any]:
    result: dict[str, Any] = {"agent": agent, "state": "unknown", "remaining_fraction": None, "reset_time": None}
    raw = run_usage() if agent == "gemini" else None  # Claude Code has no command that reports the quota.
    bucket = lowest_gemini_bucket(raw) if raw else None
    if bucket is not None:
        fraction, reset = bucket["remaining_fraction"], bucket.get("reset_time")
        result["state"] = "exhausted" if fraction < EXHAUSTED_BELOW else "available"
        result["remaining_fraction"] = fraction
        result["reset_time"] = reset if isinstance(reset, str) and reset else None
    return result


def main(argv: list[str]) -> int:
    if len(argv) != 1 or argv[0] not in ("gemini", "claude"):
        print("USAGE_ERROR: quota.py <gemini|claude>", file=sys.stderr)
        return 2
    print(json.dumps(check(argv[0])))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
