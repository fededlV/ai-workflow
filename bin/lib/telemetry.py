#!/usr/bin/env python3
"""Local-only, metadata-only workflow telemetry writer with locked 180-day rotation (Spec 013)."""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

ALLOWED_KEYS = frozenset({
    "timestamp",
    "project_hash",
    "spec",
    "task",
    "tier",
    "agent",
    "model",
    "prompt_id",
    "iterations",
    "verifier_findings",
    "escaped_defect",
    "exit_code",
    "effort",
    "input_tokens",
    "output_tokens",
    "cache_read_tokens",
    "cache_write_tokens",
    "thinking_tokens",
})
EFFORTS = ("low", "medium", "high", "xhigh", "max")
# Path of each token count inside the CLI's usage object. agy uses the same names as the log.
TOKEN_PATHS: dict[str, tuple[str, ...]] = {
    "input_tokens": ("input_tokens",),
    "output_tokens": ("output_tokens",),
    "cache_read_tokens": ("cache_read_tokens",),
    "cache_write_tokens": ("cache_write_tokens",),
    "thinking_tokens": ("thinking_tokens",),
}
CLAUDE_TOKEN_PATHS: dict[str, tuple[str, ...]] = {
    **TOKEN_PATHS,
    "cache_read_tokens": ("cache_read_input_tokens",),
    "cache_write_tokens": ("cache_creation_input_tokens",),
    "thinking_tokens": ("output_tokens_details", "thinking_tokens"),
}
SAFE_ID_RE = re.compile(r"^[A-Za-z0-9._/-]{1,128}$")
TIER_MAP = {"1": "Tier 1", "2": "Tier 2", "3": "Tier 3", "Tier 1": "Tier 1", "Tier 2": "Tier 2", "Tier 3": "Tier 3"}


def resolve_state_dir() -> Path:
    explicit = os.environ.get("AI_WORKFLOW_STATE_DIR", "").strip()
    if explicit:
        return Path(explicit)
    xdg = os.environ.get("XDG_STATE_HOME", "").strip()
    if xdg:
        return Path(xdg) / "ai-workflow"
    return Path.home() / ".local" / "state" / "ai-workflow"


def sanitize_id(raw: str) -> str:
    val = raw.strip()
    if not val:
        return ""
    if val.startswith(("/", "~")) or ".." in val or not SAFE_ID_RE.match(val):
        return ""
    return val


def resolve_canonical_repo_root(project_dir: str) -> Path:
    """Resolve main git repo root (mapping subdirs and sibling worktrees identically)."""
    p = Path(project_dir).resolve()
    try:
        res = subprocess.run(
            ["git", "-C", str(p), "rev-parse", "--git-common-dir"],
            capture_output=True,
            text=True,
        )
        if res.returncode == 0 and res.stdout.strip():
            common = Path(res.stdout.strip())
            if not common.is_absolute():
                common = (p / common).resolve()
            else:
                common = common.resolve()
            if common.name == ".git":
                return common.parent
    except OSError:
        pass
    return p


def compute_project_hash(project_dir: str) -> str:
    resolved = str(resolve_canonical_repo_root(project_dir))
    return hashlib.sha256(resolved.encode("utf-8")).hexdigest()[:16]


def parse_iso_utc(ts: str) -> datetime | None:
    try:
        cleaned = ts.replace("Z", "+00:00")
        dt = datetime.fromisoformat(cleaned)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc)
    except Exception:
        return None


def token_counts(agent: str, raw_usage: str) -> dict[str, int | None]:
    """Return the token counts of a usage object; a missing or invalid count is None."""
    try:
        usage = json.loads(raw_usage)
    except ValueError:
        usage = None
    counts: dict[str, int | None] = {}
    for field, path in (CLAUDE_TOKEN_PATHS if agent == "claude" else TOKEN_PATHS).items():
        value = usage
        for key in path:
            value = value.get(key) if isinstance(value, dict) else None
        counts[field] = value if type(value) is int and value >= 0 else None
    return counts


def build_record(args: argparse.Namespace) -> dict[str, Any]:
    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    tier_val = TIER_MAP.get(args.tier.strip(), None) if args.tier else None
    findings_val: int | None = None
    if args.findings != "":
        findings_val = int(args.findings)
    rec: dict[str, Any] = {
        "timestamp": now,
        "project_hash": compute_project_hash(args.project_dir),
        "spec": sanitize_id(args.spec),
        "task": sanitize_id(args.task),
        "tier": tier_val,
        "agent": args.agent if args.agent in ("claude", "gemini") else "unknown",
        "model": sanitize_id(args.model) or "default",
        "prompt_id": sanitize_id(args.prompt_id),
        "iterations": max(1, int(args.iterations)),
        "verifier_findings": findings_val,
        "escaped_defect": bool(args.escaped_defect),
        "exit_code": int(args.exit_code),
        "effort": args.effort if args.effort in EFFORTS else None,
        **token_counts(args.agent, args.usage),
    }
    # Enforce strict closed allowlist
    return {k: rec[k] for k in sorted(ALLOWED_KEYS)}


def append_rotated(state_dir: Path, record: dict[str, Any], retention_days: int) -> None:
    state_dir.mkdir(parents=True, exist_ok=True)
    lock_path = state_dir / ".telemetry.lock"
    log_path = state_dir / "telemetry.jsonl"
    cutoff = datetime.now(timezone.utc) - timedelta(days=max(1, retention_days))

    with open(lock_path, "a+", encoding="utf-8") as lock_fh:
        fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX)
        try:
            kept: list[str] = []
            if log_path.is_file():
                for line in log_path.read_text(encoding="utf-8", errors="ignore").splitlines():
                    stripped = line.strip()
                    if not stripped:
                        continue
                    try:
                        obj = json.loads(stripped)
                        if not isinstance(obj, dict):
                            continue
                        ts = parse_iso_utc(str(obj.get("timestamp", "")))
                        if ts is not None and ts < cutoff:
                            continue
                        kept.append(stripped)
                    except json.JSONDecodeError:
                        # Preserve unparseable lines untouched for metrics malformed_lines reporting
                        kept.append(stripped)
            kept.append(json.dumps(record, separators=(",", ":")))

            fd, tmp_name = tempfile.mkstemp(dir=str(state_dir), prefix=".telemetry-tmp-")
            try:
                with os.fdopen(fd, "w", encoding="utf-8") as tfh:
                    tfh.write("\n".join(kept) + "\n")
                os.replace(tmp_name, log_path)
            except Exception:
                if os.path.exists(tmp_name):
                    os.unlink(tmp_name)
                raise
        finally:
            fcntl.flock(lock_fh.fileno(), fcntl.LOCK_UN)


def main(argv: list[str] | None = None) -> int:
    if os.environ.get("AI_WORKFLOW_TELEMETRY", "on").strip().lower() in ("off", "0", "false", "no"):
        return 0

    parser = argparse.ArgumentParser(description="Append local metadata-only telemetry record.")
    parser.add_argument("--project-dir", default=".")
    parser.add_argument("--spec", default="")
    parser.add_argument("--task", default="")
    parser.add_argument("--tier", default="")
    parser.add_argument("--agent", default="claude")
    parser.add_argument("--model", default="default")
    parser.add_argument("--prompt-id", default="")
    parser.add_argument("--iterations", type=int, default=1)
    parser.add_argument("--findings", default="")
    parser.add_argument("--escaped-defect", action="store_true")
    parser.add_argument("--exit-code", type=int, default=0)
    parser.add_argument("--effort", default="")
    parser.add_argument("--usage", default="", help="JSON usage object of the CLI's envelope")
    args = parser.parse_args(argv)

    try:
        retention = int(os.environ.get("AI_WORKFLOW_TELEMETRY_RETENTION_DAYS", "180"))
    except ValueError:
        retention = 180

    try:
        rec = build_record(args)
        append_rotated(resolve_state_dir(), rec, retention)
    except Exception as exc:
        print(f"WARN: telemetry write skipped ({exc})", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
