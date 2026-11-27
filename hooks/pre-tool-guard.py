#!/usr/bin/env python3
"""Dual-agent PreToolUse mechanical guard for Claude Code & Antigravity (Spec 003)."""

from __future__ import annotations

import fnmatch
import json
import os
import re
import shlex
import sys
from pathlib import Path

FORBIDDEN_FLAGS = {"--yolo", "--dangerously-skip-permissions"}
PROTECTED_PATHS = (
    ".claude/settings.json",
    ".gemini/config/hooks.json",
    ".config/ai-workflow/hooks/",
    "hooks/pre-tool-guard.py",
    "hooks/commit-guard.sh",
    "hooks/ci-spec-gate.py",
)
RAW_HARD_DENY_PATTERNS = (
    (re.compile(r"(?:^|\s)--(?:yolo|dangerously-skip-permissions)(?:\s|$)"), "FORBIDDEN_FLAG"),
    (re.compile(r"\b(?:tofu|terraform)\s+(?:apply|destroy)\b"), "IAC_APPLY_FORBIDDEN"),
    (re.compile(r"\bpulumi\s+(?:up|destroy)\b"), "IAC_APPLY_FORBIDDEN"),
    (re.compile(r"\bgentle-ai\s+review\s+mode\s+(?:enable|disable)\b"), "HUMAN_ONLY_SWITCH"),
)


def emit(agent: str, decision: str, reason: str = "") -> int:
    if agent == "antigravity":
        payload: dict[str, object] = {"decision": decision}
        if reason:
            payload["reason"] = reason
    else:
        hook_out: dict[str, str] = {
            "hookEventName": "PreToolUse",
            "permissionDecision": decision,
        }
        if reason:
            hook_out["permissionDecisionReason"] = reason
        payload = {"hookSpecificOutput": hook_out}
    sys.stdout.write(json.dumps(payload) + "\n")
    return 0


def split_shell_segments(cmd: str) -> list[list[str]]:
    """Split a shell command into token lists per && / || / ; / | segment, unwrapping wrappers."""
    segments: list[list[str]] = []
    # Split on shell control operators outside quotes via shlex(punctuation_chars=True)
    try:
        lex = shlex.shlex(cmd, posix=True, punctuation_chars=";|&")
        lex.whitespace_split = True
        tokens = list(lex)
    except ValueError:
        tokens = cmd.split()

    cur: list[str] = []
    for tok in tokens:
        if tok in (";", "&&", "||", "|", "&"):
            if cur:
                segments.append(cur)
                cur = []
        else:
            cur.append(tok)
    if cur:
        segments.append(cur)

    expanded: list[list[str]] = []
    for seg in segments:
        expanded.extend(unwrap_segment(seg))
    return expanded


def unwrap_segment(tokens: list[str]) -> list[list[str]]:
    """Strip env/command/VAR=val prefixes and unwrap sh -c / bash -c inner commands."""
    i = 0
    while i < len(tokens):
        t = tokens[i]
        if "=" in t and not t.startswith("-") and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", t):
            i += 1
            continue
        if t in ("env", "command", "sudo", "nohup"):
            i += 1
            while i < len(tokens) and (tokens[i].startswith("-") or ("=" in tokens[i] and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", tokens[i]))):
                i += 1
            continue
        break
    core = tokens[i:]
    if not core:
        return []
    # Unwrap sh -c "..." / bash -c "..."
    if core[0] in ("sh", "bash", "zsh", "/bin/sh", "/bin/bash") and len(core) >= 3 and core[1] in ("-c", "-lc"):
        return [core] + split_shell_segments(core[2])
    return [core]


def is_protected_path(path_str: str) -> bool:
    norm = path_str.replace("\\", "/")
    return any(p in norm for p in PROTECTED_PATHS)


def evaluate_command(cmd: str) -> tuple[str, str]:
    """Return (decision, reason) for a shell command string."""
    segments = split_shell_segments(cmd)
    ask_reason = ""
    for seg in segments:
        if not seg:
            continue
        prog = os.path.basename(seg[0])

        # Ignore search/read tools inspecting flags in docs (e.g. grep -- --yolo)
        if prog in ("grep", "rg", "egrep", "fgrep", "cat", "head", "tail", "sed", "awk"):
            # Check for in-place mutating sed targeting protected hook/settings files
            if prog == "sed" and any(a == "-i" or a.startswith("-i") for a in seg[1:]):
                if any(is_protected_path(a) for a in seg[1:]):
                    return ("deny", "SELF_PROTECTION: mutating hook or settings file via sed -i is forbidden")
            continue

        # 1. Forbidden agent flags
        for tok in seg[1:]:
            if tok in FORBIDDEN_FLAGS:
                return ("deny", f"FORBIDDEN_FLAG: '{tok}' is strictly forbidden")

        # 2. Plan-only IaC boundary
        if prog in ("tofu", "terraform") and len(seg) >= 2 and seg[1] in ("apply", "destroy"):
            return ("deny", f"IAC_APPLY_FORBIDDEN: '{prog} {seg[1]}' is human-only")
        if prog == "pulumi" and len(seg) >= 2 and seg[1] in ("up", "destroy"):
            return ("deny", f"IAC_APPLY_FORBIDDEN: 'pulumi {seg[1]}' is human-only")

        # 3. Human-owned gentle-ai review mode switch
        if prog == "gentle-ai" and len(seg) >= 4 and seg[1:3] == ["review", "mode"] and seg[3] in ("enable", "disable"):
            return ("deny", "HUMAN_ONLY_SWITCH: 'gentle-ai review mode enable|disable' is strictly human-owned")

        # 4. Self-protection against rm/mv/cp/tee/python mutating hook or settings files
        if prog in ("rm", "mv", "cp", "tee", "chmod") and any(is_protected_path(a) for a in seg[1:]):
            return ("deny", "SELF_PROTECTION: mutating hook or settings file is forbidden")

        # 5. git push (handles git -c k=v push ...)
        if prog == "git":
            sub_idx = 1
            while sub_idx < len(seg):
                a = seg[sub_idx]
                if a in ("-c", "-C", "--git-dir", "--work-tree") and sub_idx + 1 < len(seg):
                    sub_idx += 2
                    continue
                if a.startswith("-"):
                    sub_idx += 1
                    continue
                if a == "push":
                    ask_reason = "HUMAN_AUTH_REQUIRED: 'git push' requires explicit human confirmation"
                break

    if ask_reason:
        return ("ask", ask_reason)
    return ("allow", "")


def parse_high_risk_globs(agents_md: Path) -> list[str]:
    if not agents_md.is_file():
        return []
    text = agents_md.read_text(encoding="utf-8", errors="ignore")
    m = re.search(r"##\s+High-Risk Surfaces.*?```globs\s*\n(.*?)```", text, flags=re.DOTALL)
    if not m:
        return []
    return [line.strip() for line in m.group(1).splitlines() if line.strip() and not line.strip().startswith("#")]


def glob_match(rel_path: str, pattern: str) -> bool:
    rel = rel_path.lstrip("./")
    if fnmatch.fnmatch(rel, pattern):
        return True
    if pattern.startswith("**/") and fnmatch.fnmatch(rel, pattern[3:]):
        return True
    return False


def has_approved_spec_for_path(repo_root: Path, rel_path: str) -> bool:
    specs_dir = repo_root / "specs"
    if not specs_dir.is_dir():
        return False
    for spec_file in specs_dir.glob("*/spec.md"):
        txt = spec_file.read_text(encoding="utf-8", errors="ignore")
        status_m = re.search(r"\*\*Status:\*\*\s*`?Approved`?", txt)
        if not status_m:
            continue
        surf_m = re.search(r"\*\*Surfaces:\*\*\s*(.+)", txt)
        if not surf_m:
            continue
        raw_globs = [g.strip().strip("`") for g in surf_m.group(1).split(",") if g.strip()]
        if any(glob_match(rel_path, g) for g in raw_globs):
            return True
    return False


def evaluate_file_edit(file_path: str, mode: str) -> tuple[str, str]:
    if is_protected_path(file_path):
        return ("deny", f"SELF_PROTECTION: editing protected hook/settings path '{file_path}' is forbidden")

    # Surface-scoped Status: Approved spec gate (P-08)
    cwd = Path(os.environ.get("AI_WORKFLOW_CWD", str(Path.cwd()))).resolve()
    agents_md = cwd / "AGENTS.md"
    if not agents_md.is_file():
        print("WARN: AGENTS.md not found; spec gate fail-open", file=sys.stderr)
        return ("allow", "")

    globs = parse_high_risk_globs(agents_md)
    if not globs:
        return ("allow", "")

    try:
        rel = str(Path(file_path).resolve().relative_to(cwd))
    except ValueError:
        rel = file_path.lstrip("./")

    if any(glob_match(rel, g) for g in globs):
        if not has_approved_spec_for_path(cwd, rel):
            msg = f"SPEC_NOT_APPROVED: '{rel}' matches High-Risk Surfaces without a matching Status: Approved spec"
            if mode == "block":
                return ("deny", msg)
            print(f"WARN: {msg}", file=sys.stderr)
    return ("allow", "")


def main(argv: list[str]) -> int:
    agent = "claude"
    if "--agent" in argv:
        idx = argv.index("--agent")
        if idx + 1 < len(argv):
            agent = argv[idx + 1]

    # Process-level kill switch (NOT affected by inline command strings)
    mode = os.environ.get("AI_WORKFLOW_ENFORCE", "warn").strip().lower()
    if mode == "off":
        return emit(agent, "allow")

    raw = sys.stdin.read()
    try:
        data = json.loads(raw) if raw.strip() else {}
        if not isinstance(data, dict):
            raise ValueError("root not object")
    except (json.JSONDecodeError, ValueError):
        # Fail-closed for hard safety patterns even on malformed JSON
        for rx, code in RAW_HARD_DENY_PATTERNS:
            if rx.search(raw):
                return emit(agent, "deny", f"{code}: hard safety rule matched in malformed payload")
        print("WARN: malformed hook JSON payload; failing open for non-hard rules", file=sys.stderr)
        return emit(agent, "allow")

    # Normalize Claude vs Antigravity payload
    tool_name = ""
    cmd_str = ""
    file_path = ""
    if agent == "antigravity" or "toolCall" in data:
        tc = data.get("toolCall", {})
        if isinstance(tc, dict):
            tool_name = str(tc.get("name", ""))
            args = tc.get("args", {}) if isinstance(tc.get("args"), dict) else {}
            cmd_str = str(args.get("CommandLine", "") or args.get("command", ""))
            file_path = str(args.get("Path", "") or args.get("TargetFile", "") or args.get("file_path", ""))
    else:
        tool_name = str(data.get("tool_name", ""))
        ti = data.get("tool_input", {}) if isinstance(data.get("tool_input"), dict) else {}
        cmd_str = str(ti.get("command", ""))
        file_path = str(ti.get("file_path", "") or ti.get("path", ""))

    if cmd_str and tool_name in ("Bash", "run_command", ""):
        decision, reason = evaluate_command(cmd_str)
        return emit(agent, decision, reason)

    if file_path and tool_name in ("Edit", "Write", "MultiEdit", "edit_file", "write_file", "replace_file_content", "multi_replace_file_content", "write_to_file"):
        decision, reason = evaluate_file_edit(file_path, mode)
        return emit(agent, decision, reason)

    return emit(agent, "allow")


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
