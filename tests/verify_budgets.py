#!/usr/bin/env python3
"""Budget, marker, legacy-string, and claude-workflow-block diff verifier (T5 / S5.1)."""

from __future__ import annotations

import difflib
import json
import os
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
HOME = Path(os.environ.get("HOME", str(Path.home())))

MAX_LINES = 200
MAX_BYTES = 24000


def _load_max_global_rule_bytes() -> int:
    pol = REPO_ROOT / "policies" / "context-budgets.json"
    if pol.is_file():
        try:
            data = json.loads(pol.read_text(encoding="utf-8"))
            val = data.get("max_global_rule_bytes")
            if isinstance(val, int) and not isinstance(val, bool) and val > 0:
                return val
        except Exception:
            pass
    return 10000


MAX_TOTAL_GLOBAL_BYTES = _load_max_global_rule_bytes()
MAX_CLAUDE_TOTAL_LINES = 150
MAX_PERSONA_LINES = 35
MAX_PERSONA_BYTES = 1800
MAX_ENGRAM_LINES = 55
MAX_ENGRAM_BYTES = 3000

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

    # Compact rule caps (S2.1)
    persona_src = REPO_ROOT / "rules" / "persona-compact.md"
    engram_src = REPO_ROOT / "rules" / "engram-compact.md"
    for label, path, max_l, max_b in (
        ("rules/persona-compact.md", persona_src, MAX_PERSONA_LINES, MAX_PERSONA_BYTES),
        ("rules/engram-compact.md", engram_src, MAX_ENGRAM_LINES, MAX_ENGRAM_BYTES),
    ):
        if not path.is_file():
            errors.append(f"Missing {label}")
        else:
            txt = path.read_text(encoding="utf-8")
            lc, bc = len(txt.splitlines()), len(txt.encode("utf-8"))
            if lc > max_l:
                errors.append(f"{label}: exceeds {max_l} lines ({lc})")
            if bc > max_b:
                errors.append(f"{label}: exceeds {max_b} bytes ({bc})")

    # Combined Antigravity global context budget (S3.1)
    ag_rules_dir = HOME / ".gemini" / "config" / "rules"
    ag_total_bytes = len(gemini_md.read_bytes()) if gemini_md.is_file() else 0
    if ag_rules_dir.is_dir():
        for rule_file in sorted(ag_rules_dir.glob("*.md")):
            if rule_file.name.startswith("gentle-ai-"):
                errors.append(f"Unexpected legacy Gentle-AI rule in Antigravity: {rule_file}")
            if not rule_file.exists():
                errors.append(f"Broken symlink in Antigravity rules: {rule_file}")
                continue
            ag_total_bytes += len(rule_file.read_bytes())
    if ag_total_bytes > MAX_TOTAL_GLOBAL_BYTES:
        errors.append(f"Antigravity global rules exceed {MAX_TOTAL_GLOBAL_BYTES} bytes ({ag_total_bytes})")

    # Combined Claude Code global context budget (S3.2)
    if claude_md.is_file():
        cl_text = claude_md.read_text(encoding="utf-8")
        cl_lines = len(cl_text.splitlines())
        cl_bytes = len(cl_text.encode("utf-8"))
        if "<!-- gentle-ai:" in cl_text:
            errors.append("Unexpected legacy <!-- gentle-ai: block in ~/.claude/CLAUDE.md")
        if cl_lines > MAX_CLAUDE_TOTAL_LINES:
            errors.append(f"~/.claude/CLAUDE.md exceeds {MAX_CLAUDE_TOTAL_LINES} lines ({cl_lines})")
        if cl_bytes > MAX_TOTAL_GLOBAL_BYTES:
            errors.append(f"~/.claude/CLAUDE.md exceeds {MAX_TOTAL_GLOBAL_BYTES} bytes ({cl_bytes})")

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(
        f"PASS: verify_budgets.py (Antigravity global={ag_total_bytes} B, "
        f"Claude CLAUDE.md={len(claude_md.read_bytes()) if claude_md.is_file() else 0} B, "
        "all compact caps <=10000 B, all 5 markers present, zero legacy strings, "
        "zero diff vs rules/claude-workflow-block.md)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
