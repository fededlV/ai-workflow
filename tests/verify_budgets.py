#!/usr/bin/env python3
"""Budget, marker, legacy-string, diff, and footprint verifier (S5.1 / S23.5b)."""

from __future__ import annotations

import argparse
import difflib
import json
import os
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
HOME = Path(os.environ.get("HOME", str(Path.home())))

MAX_LINES = 200
MAX_BYTES = 24000

# Explicit fallback defaults when policies/context-budgets.json is missing or invalid.
DEFAULT_CONTEXT_BUDGETS: dict[str, int] = {
    "max_global_rule_bytes": 10000,
    "max_global_skills_warn": 25,
    "max_global_mcps_warn": 5,
    "max_skill_lines": 60,
    "max_skill_bytes": 4000,
    "max_sdlc_skills_total_bytes": 24000,
    "max_global_mcps_fail": 8,
}


def _load_json_dict(path: Path) -> dict | None:
    if not path.is_file():
        return None
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError):
        return None
    return data if isinstance(data, dict) else None


def load_context_budgets(policies_dir: Path) -> dict[str, int]:
    budgets = dict(DEFAULT_CONTEXT_BUDGETS)
    data = _load_json_dict(policies_dir / "context-budgets.json")
    if data is None:
        return budgets
    for key in DEFAULT_CONTEXT_BUDGETS:
        val = data.get(key)
        if isinstance(val, int) and not isinstance(val, bool) and val > 0:
            budgets[key] = val
    return budgets


MAX_TOTAL_GLOBAL_BYTES = load_context_budgets(REPO_ROOT / "policies")["max_global_rule_bytes"]
MAX_CLAUDE_TOTAL_LINES = 150
MAX_PERSONA_LINES = 35
MAX_PERSONA_BYTES = 1800
MAX_ENGRAM_LINES = 55
MAX_ENGRAM_BYTES = 3000
MAX_CODEBASE_MEMORY_LINES = 25
MAX_CODEBASE_MEMORY_BYTES = 1500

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


def _disabled_ag_plugins(home: Path) -> set[str]:
    data = _load_json_dict(home / ".gemini" / "config" / "config.json")
    plugins = data.get("plugins") if isinstance(data, dict) else None
    if not isinstance(plugins, dict):
        return set()
    return {str(k) for k, v in plugins.items() if isinstance(v, dict) and v.get("enabled") is False}


def collect_active_mcps(
    home: Path, disabled_plugins: set[str], claude_settings: dict | None
) -> tuple[dict[str, list[str]], dict[str, list[str]]]:
    ag_servers: dict[str, list[str]] = {}
    cl_servers: dict[str, list[str]] = {}
    ag_mcp = _load_json_dict(home / ".gemini" / "config" / "mcp_config.json")
    if isinstance(ag_mcp, dict) and isinstance(ag_mcp.get("mcpServers"), dict):
        for name in ag_mcp["mcpServers"]:
            ag_servers.setdefault(str(name), []).append("mcp_config.json")
    ag_plugins_dir = home / ".gemini" / "config" / "plugins"
    if ag_plugins_dir.is_dir():
        for pdir in sorted(ag_plugins_dir.iterdir()):
            if not pdir.is_dir() or pdir.name in disabled_plugins:
                continue
            plugin_servers: set[str] = set()
            for fname in ("mcp_config.json", ".mcp.json"):
                pdata = _load_json_dict(pdir / fname)
                servers = pdata.get("mcpServers", pdata) if isinstance(pdata, dict) else None
                if isinstance(servers, dict):
                    plugin_servers.update(str(n) for n in servers)
            for sname in sorted(plugin_servers):
                ag_servers.setdefault(sname, []).append(f"plugin:{pdir.name}")
    cl_json = _load_json_dict(home / ".claude.json")
    for src_data, label in ((cl_json, "~/.claude.json"), (claude_settings, "~/.claude/settings.json")):
        if isinstance(src_data, dict) and isinstance(src_data.get("mcpServers"), dict):
            for name in src_data["mcpServers"]:
                cl_servers.setdefault(str(name), []).append(label)
    return ag_servers, cl_servers


def count_enabled_skills(home: Path, disabled_plugins: set[str], claude_settings: dict | None) -> int:
    total = 0
    for skills_root in (home / ".gemini" / "config" / "skills", home / ".claude" / "skills"):
        if skills_root.is_dir():
            total += len(list(skills_root.rglob("SKILL.md")))
    ag_plugins_root = home / ".gemini" / "config" / "plugins"
    if ag_plugins_root.is_dir():
        for pdir in sorted(ag_plugins_root.iterdir()):
            if pdir.is_dir() and pdir.name not in disabled_plugins:
                total += len(list(pdir.rglob("SKILL.md")))
    enabled_plugins = claude_settings.get("enabledPlugins", {}) if isinstance(claude_settings, dict) else {}
    cl_cache_root = home / ".claude" / "plugins" / "cache"
    if isinstance(enabled_plugins, dict) and cl_cache_root.is_dir():
        for pkey, enabled in sorted(enabled_plugins.items()):
            if not enabled:
                continue
            pname, *rest = str(pkey).split("@", 1)
            candidates = [cl_cache_root / rest[0] / pname, cl_cache_root / pname] if rest else [cl_cache_root / pname]
            for cand in candidates:
                if cand.is_dir():
                    total += len(list(cand.rglob("SKILL.md")))
                    break
    return total


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Verify global rule budgets and skill/MCP footprint.")
    parser.add_argument("--strict-footprint", action="store_true", help="Escalate soft footprint warnings to FAIL.")
    args = parser.parse_args(argv)

    home = Path(os.environ.get("HOME", str(Path.home())))
    policies_dir = Path(os.environ.get("AI_WORKFLOW_POLICIES_DIR") or (REPO_ROOT / "policies"))
    plugin_dir = Path(os.environ.get("AI_WORKFLOW_PLUGIN_DIR") or (REPO_ROOT / "plugins" / "sdlc-studio"))
    rules_dir = Path(os.environ.get("AI_WORKFLOW_RULES_DIR") or (REPO_ROOT / "rules"))
    budgets = load_context_budgets(policies_dir)
    max_total_global_bytes = budgets["max_global_rule_bytes"]

    errors: list[str] = []
    warnings: list[str] = []

    global_rules = REPO_ROOT / "GLOBAL_RULES.md"
    gemini_md = home / ".gemini" / "GEMINI.md"
    claude_md = home / ".claude" / "CLAUDE.md"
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

    # Compact rule caps (S2.1 / S24.2b)
    persona_src = rules_dir / "persona-compact.md"
    engram_src = rules_dir / "engram-compact.md"
    codebase_memory_src = rules_dir / "codebase-memory-compact.md"
    for label, path, max_l, max_b in (
        ("rules/persona-compact.md", persona_src, MAX_PERSONA_LINES, MAX_PERSONA_BYTES),
        ("rules/engram-compact.md", engram_src, MAX_ENGRAM_LINES, MAX_ENGRAM_BYTES),
        (
            "rules/codebase-memory-compact.md",
            codebase_memory_src,
            MAX_CODEBASE_MEMORY_LINES,
            MAX_CODEBASE_MEMORY_BYTES,
        ),
    ):
        if not path.is_file():
            errors.append(f"Missing {label}")
        else:
            try:
                txt = path.read_text(encoding="utf-8")
            except (OSError, UnicodeDecodeError) as exc:
                errors.append(f"{label}: unreadable UTF-8 ({exc})")
                continue
            lc, bc = len(txt.splitlines()), len(txt.encode("utf-8"))
            if lc > max_l:
                errors.append(f"{label}: exceeds {max_l} lines ({lc})")
            if bc > max_b:
                errors.append(f"{label}: exceeds {max_b} bytes ({bc})")

    # Combined Antigravity global context budget (S3.1)
    ag_rules_dir = home / ".gemini" / "config" / "rules"
    ag_total_bytes = len(gemini_md.read_bytes()) if gemini_md.is_file() else 0
    if ag_rules_dir.is_dir():
        for rule_file in sorted(ag_rules_dir.glob("*.md")):
            if rule_file.name.startswith("gentle-ai-"):
                errors.append(f"Unexpected legacy Gentle-AI rule in Antigravity: {rule_file}")
            if not rule_file.exists():
                errors.append(f"Broken symlink in Antigravity rules: {rule_file}")
                continue
            ag_total_bytes += len(rule_file.read_bytes())
    if ag_total_bytes > max_total_global_bytes:
        errors.append(f"Antigravity global rules exceed {max_total_global_bytes} bytes ({ag_total_bytes})")

    # Combined Claude Code global context budget (S3.2)
    if claude_md.is_file():
        cl_text = claude_md.read_text(encoding="utf-8")
        cl_lines = len(cl_text.splitlines())
        cl_bytes = len(cl_text.encode("utf-8"))
        if "<!-- gentle-ai:" in cl_text:
            errors.append("Unexpected legacy <!-- gentle-ai: block in ~/.claude/CLAUDE.md")
        if cl_lines > MAX_CLAUDE_TOTAL_LINES:
            errors.append(f"~/.claude/CLAUDE.md exceeds {MAX_CLAUDE_TOTAL_LINES} lines ({cl_lines})")
        if cl_bytes > max_total_global_bytes:
            errors.append(f"~/.claude/CLAUDE.md exceeds {max_total_global_bytes} bytes ({cl_bytes})")

    # Repo sdlc-studio skill size caps (S23.5b hard FAIL)
    skills_root = plugin_dir / "skills"
    sdlc_skill_files = sorted(skills_root.glob("*/SKILL.md")) if skills_root.is_dir() else []
    sdlc_skills_total_bytes = 0
    for sf in sdlc_skill_files:
        stxt = sf.read_text(encoding="utf-8")
        lc, bc = len(stxt.splitlines()), len(stxt.encode("utf-8"))
        sdlc_skills_total_bytes += bc
        rel = f"{sf.parent.name}/SKILL.md"
        if lc > budgets["max_skill_lines"]:
            errors.append(f"sdlc-studio skill {rel}: exceeds max_skill_lines={budgets['max_skill_lines']} ({lc} lines)")
        if bc > budgets["max_skill_bytes"]:
            errors.append(f"sdlc-studio skill {rel}: exceeds max_skill_bytes={budgets['max_skill_bytes']} ({bc} bytes)")
    if sdlc_skills_total_bytes > budgets["max_sdlc_skills_total_bytes"]:
        errors.append(f"sdlc-studio skills total exceeds max_sdlc_skills_total_bytes={budgets['max_sdlc_skills_total_bytes']} ({sdlc_skills_total_bytes} bytes)")

    # Active MCP & enabled skill footprint checks (S23.5b)
    disabled_plugins = _disabled_ag_plugins(home)
    claude_settings = _load_json_dict(home / ".claude" / "settings.json")
    ag_servers, cl_servers = collect_active_mcps(home, disabled_plugins, claude_settings)
    ag_unique_count, cl_unique_count = len(ag_servers), len(cl_servers)
    active_mcps_total = ag_unique_count + cl_unique_count
    if ag_unique_count > budgets["max_global_mcps_fail"]:
        errors.append(f"Antigravity active unique MCPs exceed max_global_mcps_fail={budgets['max_global_mcps_fail']} ({ag_unique_count})")
    if cl_unique_count > budgets["max_global_mcps_fail"]:
        errors.append(f"Claude Code active unique MCPs exceed max_global_mcps_fail={budgets['max_global_mcps_fail']} ({cl_unique_count})")

    enabled_skills_total = count_enabled_skills(home, disabled_plugins, claude_settings)
    if enabled_skills_total > budgets["max_global_skills_warn"]:
        warnings.append(f"Enabled global skills exceed max_global_skills_warn={budgets['max_global_skills_warn']} (count={enabled_skills_total})")
    if active_mcps_total > budgets["max_global_mcps_warn"]:
        warnings.append(f"Combined active unique MCPs exceed max_global_mcps_warn={budgets['max_global_mcps_warn']} ({active_mcps_total})")
    dup_mcps = [f"antigravity:{k}({','.join(v)})" for k, v in sorted(ag_servers.items()) if len(v) > 1]
    dup_mcps.extend(f"claude:{k}({','.join(v)})" for k, v in sorted(cl_servers.items()) if len(v) > 1)
    if dup_mcps:
        warnings.append(f"Duplicate active MCP server definition(s): {', '.join(dup_mcps)}")

    if args.strict_footprint:
        errors.extend(warnings)
    else:
        for warn in warnings:
            print(f"WARN: {warn}", file=sys.stderr)

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(
        f"PASS: verify_budgets.py (Antigravity global={ag_total_bytes} B, "
        f"Claude CLAUDE.md={len(claude_md.read_bytes()) if claude_md.is_file() else 0} B, "
        f"sdlc_skills={len(sdlc_skill_files)}/{sdlc_skills_total_bytes} B, "
        f"active_mcps={active_mcps_total}, "
        f"all compact caps <={max_total_global_bytes} B, all 5 markers present, zero legacy strings, "
        "zero diff vs rules/claude-workflow-block.md)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
