#!/usr/bin/env python3
"""Budget, marker, legacy-string, and claude-workflow-block diff verifier (T5 / S5.1)."""

from __future__ import annotations

import difflib
import os
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
HOME = Path(os.environ.get("HOME", str(Path.home())))

MAX_LINES = 200
MAX_BYTES = 24000

FORBIDDEN_LEGACY = ("NO Implementation Code", "Docs Only")
REQUIRED_MARKERS = (
    "## High-Risk Surfaces",
    "Tier 1",
    "adversarial-verifier",
    "gentle-ai review mode",
    "~/.config/ai-workflow/prompts/",
)

START_MARKER = "<!-- ai-workflow:start -->"
END_MARKER = "<!-- ai-workflow:end -->"


def extract_claude_workflow_block(claude_md: Path) -> str | None:
    if not claude_md.is_file():
        return None
    lines = claude_md.read_text(encoding="utf-8").splitlines(keepends=True)
    capturing = False
    captured: list[str] = []
    for line in lines:
        if line.strip() == START_MARKER:
            capturing = True
        if capturing:
            captured.append(line)
        if capturing and line.strip() == END_MARKER:
            return "".join(captured)
    return None


def check_target(label: str, text: str, errors: list[str]) -> None:
    line_count = len(text.splitlines())
    byte_count = len(text.encode("utf-8"))
    if line_count > MAX_LINES:
        errors.append(f"{label}: exceeds {MAX_LINES} lines ({line_count})")
    if byte_count > MAX_BYTES:
        errors.append(f"{label}: exceeds {MAX_BYTES} bytes ({byte_count})")
    for forbidden in FORBIDDEN_LEGACY:
        if forbidden in text:
            errors.append(f"{label}: contains forbidden legacy string {forbidden!r}")
    for marker in REQUIRED_MARKERS:
        if marker not in text:
            errors.append(f"{label}: missing required marker {marker!r}")


def main() -> int:
    errors: list[str] = []

    global_rules = REPO_ROOT / "GLOBAL_RULES.md"
    gemini_md = HOME / ".gemini" / "GEMINI.md"
    claude_md = HOME / ".claude" / "CLAUDE.md"
    claude_block_src = REPO_ROOT / "rules" / "claude-workflow-block.md"

    if not global_rules.is_file():
        errors.append(f"Missing {global_rules}")
    else:
        check_target("GLOBAL_RULES.md", global_rules.read_text(encoding="utf-8"), errors)

    if not gemini_md.is_file():
        errors.append(f"Missing {gemini_md}")
    else:
        check_target("~/.gemini/GEMINI.md", gemini_md.read_text(encoding="utf-8"), errors)

    extracted_block = extract_claude_workflow_block(claude_md)
    if extracted_block is None:
        errors.append(f"~/.claude/CLAUDE.md missing {START_MARKER} ... {END_MARKER} block")
    else:
        check_target("~/.claude/CLAUDE.md [ai-workflow block]", extracted_block, errors)
        if not claude_block_src.is_file():
            errors.append(f"Missing canonical source {claude_block_src}")
        else:
            expected_block = claude_block_src.read_text(encoding="utf-8")
            if extracted_block.rstrip("\n") != expected_block.rstrip("\n"):
                diff = "".join(
                    difflib.unified_diff(
                        expected_block.splitlines(keepends=True),
                        extracted_block.splitlines(keepends=True),
                        fromfile="rules/claude-workflow-block.md",
                        tofile="~/.claude/CLAUDE.md [ai-workflow block]",
                    )
                )
                errors.append(f"Block diff mismatch against rules/claude-workflow-block.md:\n{diff}")

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(
        "PASS: verify_budgets.py (GLOBAL_RULES.md, ~/.gemini/GEMINI.md, "
        "~/.claude/CLAUDE.md [ai-workflow block] within <=200 lines / <=24000 bytes, "
        "all 5 markers present, zero legacy strings, zero diff vs rules/claude-workflow-block.md)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
