#!/usr/bin/env python3
"""Read-only secret-pattern scanner with strict value redaction (Spec 002 / D-03)."""

from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ALLOW_MARKER = "secret-scan: allow-fixture"
ALLOW_PREFIXES = ("tests/fixtures/",)

# High-confidence secret patterns: (rule_id, compiled_regex)
PATTERNS: list[tuple[str, re.Pattern[str]]] = [
    ("AWS_ACCESS_KEY", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("GITHUB_PAT", re.compile(r"\bgh[pousr]_[A-Za-z0-9_]{20,}\b")),
    ("OPENAI_KEY", re.compile(r"\bsk-[A-Za-z0-9]{20,}\b")),
    ("FIGMA_PAT", re.compile(r"\bfigd_[A-Za-z0-9_-]{12,}\b")),
    ("PRIVATE_KEY_BLOCK", re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----")),
    ("BEARER_TOKEN", re.compile(r"\bBearer\s+[A-Za-z0-9._-]{20,}\b")),
    (
        "LITERAL_SECRET_ASSIGN",
        re.compile(
            r"""(?:^|[\s,{])["']?([A-Z0-9_]*(?:_API_KEY|_SECRET_KEY|_ACCESS_TOKEN|_AUTH_TOKEN)|API_KEY|SECRET_KEY|ACCESS_TOKEN|GITHUB_TOKEN|AWS_SECRET_ACCESS_KEY)["']?\s*[:=]\s*["']([^"'\s${}<>]{8,})["']"""
        ),
    ),
]


def scan_text(text: str, rel_path: str) -> list[dict[str, object]]:
    """Return redacted findings (NEVER includes matched secret values)."""
    if any(rel_path.startswith(prefix) for prefix in ALLOW_PREFIXES):
        return []
    findings: list[dict[str, object]] = []
    for lineno, line in enumerate(text.splitlines(), start=1):
        if ALLOW_MARKER in line:
            continue
        for rule_id, regex in PATTERNS:
            m = regex.search(line)
            if m:
                key_name = m.group(1) if m.lastindex and m.lastindex >= 1 else rule_id
                findings.append(
                    {
                        "file": rel_path,
                        "line": lineno,
                        "rule": rule_id,
                        "key": key_name,
                        "redacted": True,
                    }
                )
    return findings


def scan_file(path: Path, display_path: str | None = None) -> list[dict[str, object]]:
    if not path.is_file():
        return []
    try:
        text = path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return []
    return scan_text(text, display_path or str(path))


def scan_git_repo(repo_root: Path) -> list[dict[str, object]]:
    res = subprocess.run(
        ["git", "-C", str(repo_root), "ls-files"],
        capture_output=True,
        text=True,
        check=True,
    )
    findings: list[dict[str, object]] = []
    for rel in res.stdout.splitlines():
        if not rel:
            continue
        findings.extend(scan_file(repo_root / rel, display_path=rel))
    return findings


def main(argv: list[str]) -> int:
    as_json = "--json" in argv
    args = [a for a in argv if a != "--json"]
    if len(args) == 2 and args[0] == "--git-repo":
        findings = scan_git_repo(Path(args[1]))
    elif len(args) >= 1:
        findings = []
        for p in args:
            findings.extend(scan_file(Path(p)))
    else:
        print("Usage: secret_scan.py [--json] (--git-repo <dir> | <file>...)", file=sys.stderr)
        return 2

    if as_json:
        print(json.dumps({"findings": findings, "count": len(findings)}, indent=2))
    else:
        for f in findings:
            print(f"SECRET_FOUND: {f['file']}:{f['line']} rule={f['rule']} key={f['key']} (value redacted)")
    return 1 if findings else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
