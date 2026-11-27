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
    ".claude/settings.local.json",
    ".gemini/config/hooks.json",
    ".config/ai-workflow/hooks/",
    "hooks/pre-tool-guard.py",
    "hooks/commit-guard.sh",
    "hooks/ci-spec-gate.py",
    "hooks/sync_hooks.py",
)
RAW_HARD_DENY_PATTERNS = (
    (re.compile(r"(?:^|\s)--(?:yolo|dangerously-skip-permissions)(?:\s|$)"), "FORBIDDEN_FLAG"),
    (re.compile(r"\b(?:tofu|terraform)\b[^;\n|&]*\b(?:apply|destroy)\b"), "IAC_APPLY_FORBIDDEN"),
    (re.compile(r"\bpulumi\b[^;\n|&]*\b(?:up|destroy)\b"), "IAC_APPLY_FORBIDDEN"),
    (re.compile(r"\bgentle-ai\s+review\s+mode\s+(?:enable|disable)\b"), "HUMAN_ONLY_SWITCH"),
)
READ_ONLY_PROGS = {"grep", "rg", "egrep", "fgrep", "cat", "head", "tail"}
SUBSHELL_RE = re.compile(r"\$\(([^()]+)\)|`([^`]+)`")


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


def strip_dot_slash(path_str: str) -> str:
    rel = path_str
    while rel.startswith("./"):
        rel = rel[2:]
    return rel


def split_shell_segments(cmd: str, _depth: int = 0) -> list[list[str]]:
    """Split a shell command into token lists per control operator / newline / subshell."""
    if _depth > 6:
        return []
    segments: list[list[str]] = []
    # Treat newline as a command separator outside quotes by keeping it out of whitespace
    try:
        lex = shlex.shlex(cmd, posix=True, punctuation_chars=";|&()\n")
        lex.whitespace = " \t\r"
        lex.whitespace_split = True
        tokens = list(lex)
    except ValueError:
        tokens = re.split(r"[\s;]+", cmd)

    cur: list[str] = []
    for tok in tokens:
        if tok in (";", "&&", "||", "|", "|&", "&", "\n", "(", ")", "{", "}"):
            if cur:
                segments.append(cur)
                cur = []
        else:
            # Strip stray grouping punctuation attached to tokens
            cleaned = tok
            if cleaned.startswith(("{", "(")) and len(cleaned) > 1 and not cleaned.startswith("$("):
                cleaned = cleaned.lstrip("{(")
            if cleaned.endswith(("}", ")")) and len(cleaned) > 1 and "$(" not in cleaned:
                cleaned = cleaned.rstrip("})")
            if cleaned:
                cur.append(cleaned)
    if cur:
        segments.append(cur)

    expanded: list[list[str]] = []
    for seg in segments:
        expanded.extend(unwrap_segment(seg, _depth))

    # Extract and parse embedded $(...) and `...` subshells
    for m in SUBSHELL_RE.finditer(cmd):
        inner = m.group(1) or m.group(2) or ""
        if inner.strip():
            expanded.extend(split_shell_segments(inner, _depth + 1))

    return expanded


def unwrap_segment(tokens: list[str], _depth: int = 0) -> list[list[str]]:
    """Strip env/command/sudo/timeout/xargs/VAR=val prefixes and unwrap sh -c / eval."""
    i = 0
    while i < len(tokens):
        t = tokens[i]
        if "=" in t and not t.startswith("-") and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", t):
            i += 1
            continue
        if t in ("env", "command", "builtin", "nohup", "time", "exec"):
            i += 1
            while i < len(tokens) and (
                tokens[i].startswith("-")
                or ("=" in tokens[i] and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", tokens[i]))
            ):
                i += 1
            continue
        if t == "sudo":
            i += 1
            while i < len(tokens) and tokens[i].startswith("-"):
                flag = tokens[i]
                i += 1
                if flag in ("-u", "-g", "-C", "-D", "-R", "-T", "-h", "-p", "-r", "-t") and i < len(tokens):
                    i += 1
            continue
        if t == "nice":
            i += 1
            while i < len(tokens) and tokens[i].startswith("-"):
                flag = tokens[i]
                i += 1
                if flag == "-n" and i < len(tokens):
                    i += 1
            continue
        if t == "timeout":
            i += 1
            while i < len(tokens) and tokens[i].startswith("-"):
                flag = tokens[i]
                i += 1
                if flag in ("-k", "-s", "--kill-after", "--signal") and i < len(tokens):
                    i += 1
            if i < len(tokens):
                i += 1  # skip duration
            continue
        if t == "xargs":
            i += 1
            while i < len(tokens) and tokens[i].startswith("-"):
                flag = tokens[i]
                i += 1
                if flag in ("-I", "-n", "-P", "-L", "-d", "-E", "-s", "-a") and i < len(tokens):
                    i += 1
            continue
        if t == "eval":
            rest = " ".join(tokens[i + 1 :]).strip()
            return split_shell_segments(rest, _depth + 1) if rest else []
        break
    core = tokens[i:]
    if not core:
        return []
    # Unwrap sh -c "..." / bash -c "..."
    if os.path.basename(core[0]) in ("sh", "bash", "zsh") and len(core) >= 3:
        for idx in range(1, len(core) - 1):
            if core[idx] in ("-c", "-lc", "-ec", "-xc"):
                return [core] + split_shell_segments(core[idx + 1], _depth + 1)
    return [core]


def is_protected_path(path_str: str, base_dir: str = "") -> bool:
    norm = path_str.replace("\\", "/")
    if any(p in norm for p in PROTECTED_PATHS):
        return True
    if base_dir:
        joined = f"{base_dir.rstrip('/')}/{norm}".replace("\\", "/")
        if any(p in joined for p in PROTECTED_PATHS):
            return True
    return False


def first_positional(seg: list[str], value_flags: set[str]) -> tuple[int, str]:
    """Return (index, token) of first non-flag argument after seg[0], skipping flags and value_flags."""
    idx = 1
    while idx < len(seg):
        a = seg[idx]
        if a == "--":
            idx += 1
            return (idx, seg[idx]) if idx < len(seg) else (-1, "")
        if a in value_flags and idx + 1 < len(seg):
            idx += 2
            continue
        if a.startswith("-"):
            idx += 1
            continue
        return (idx, a)
    return (-1, "")


def extract_redirect_targets(seg: list[str]) -> list[str]:
    targets: list[str] = []
    i = 0
    while i < len(seg):
        tok = seg[i]
        if tok in (">", ">>", ">|", "1>", "1>>", "2>", "2>>", "&>", "&>>"):
            if i + 1 < len(seg):
                targets.append(seg[i + 1])
                i += 2
                continue
        elif ">" in tok and not tok.startswith("-"):
            # Handles both '>file', '2>>file', and no-space 'echo {}>file' / 'x>file'
            rhs = re.split(r">>\|?|>\||>", tok, maxsplit=1)[-1]
            if rhs:
                targets.append(rhs)
        i += 1
    return targets


def evaluate_command(cmd: str) -> tuple[str, str]:
    """Return (decision, reason) for a shell command string."""
    segments = split_shell_segments(cmd)
    ask_reason = ""
    current_dir = ""

    for seg in segments:
        if not seg:
            continue
        prog = os.path.basename(seg[0])

        # Track working directory changes across segments (stacks relative cd)
        if prog in ("cd", "pushd") and len(seg) >= 2:
            dest = seg[1]
            if dest.startswith(("/", "~")) or not current_dir:
                current_dir = dest
            else:
                current_dir = f"{current_dir.rstrip('/')}/{dest}"
            continue

        # Check shell output redirections targeting protected hook/settings files
        for target in extract_redirect_targets(seg):
            if is_protected_path(target, current_dir):
                return ("deny", f"SELF_PROTECTION: redirecting output to protected path '{target}' is forbidden")

        # Ignore search/read tools inspecting flags in docs (e.g. grep -- --yolo)
        if prog in READ_ONLY_PROGS:
            continue

        if prog == "sed":
            if any(a == "-i" or a.startswith("-i") or a == "--in-place" or a.startswith("--in-place=") for a in seg[1:]):
                if any(is_protected_path(a, current_dir) for a in seg[1:]):
                    return ("deny", "SELF_PROTECTION: mutating hook or settings file via sed -i/--in-place is forbidden")
            continue

        if prog in ("awk", "gawk", "mawk") and any(a == "-i" or a.startswith("-i") for a in seg[1:]):
            if any(is_protected_path(a, current_dir) for a in seg[1:]):
                return ("deny", "SELF_PROTECTION: mutating hook or settings file via awk -i is forbidden")

        # 1. Forbidden agent flags
        for tok in seg[1:]:
            if tok in FORBIDDEN_FLAGS:
                return ("deny", f"FORBIDDEN_FLAG: '{tok}' is strictly forbidden")

        # 2. Plan-only IaC boundary (skips global flags like -chdir=infra or -C dir)
        if prog in ("tofu", "terraform"):
            _, sub = first_positional(seg, {"-chdir"})
            if sub in ("apply", "destroy"):
                return ("deny", f"IAC_APPLY_FORBIDDEN: '{prog} {sub}' is human-only")
        if prog == "pulumi":
            _, sub = first_positional(seg, {"-C", "--cwd", "-s", "--stack"})
            if sub in ("up", "destroy"):
                return ("deny", f"IAC_APPLY_FORBIDDEN: 'pulumi {sub}' is human-only")

        # 3. Human-owned gentle-ai review mode switch
        if prog == "gentle-ai":
            sub_idx, sub = first_positional(seg, set())
            if sub == "review" and sub_idx + 2 < len(seg) and seg[sub_idx + 1] == "mode" and seg[sub_idx + 2] in ("enable", "disable"):
                return ("deny", "HUMAN_ONLY_SWITCH: 'gentle-ai review mode enable|disable' is strictly human-owned")

        # 4. Self-protection against mutating hook or settings files via shell/interpreters
        if prog in ("rm", "mv", "cp", "tee", "chmod", "truncate", "dd") and any(
            is_protected_path(a, current_dir) for a in seg[1:]
        ):
            return ("deny", "SELF_PROTECTION: mutating hook or settings file is forbidden")
        if prog in ("perl", "ruby") and any(a.startswith("-i") or a.startswith("-pi") for a in seg[1:]):
            if any(is_protected_path(a, current_dir) for a in seg[1:]):
                return ("deny", f"SELF_PROTECTION: mutating hook or settings file via {prog} -i is forbidden")
        if prog in ("python", "python3", "node") and any(a in ("-c", "-e") for a in seg[1:]):
            if any(is_protected_path(a, current_dir) for a in seg[1:]):
                return ("deny", f"SELF_PROTECTION: mutating hook or settings file via {prog} inline code is forbidden")

        # 5. git push (handles git -c k=v -C repo push ...)
        if prog == "git":
            _, sub = first_positional(seg, {"-c", "-C", "--git-dir", "--work-tree"})
            if sub == "push":
                ask_reason = "HUMAN_AUTH_REQUIRED: 'git push' requires explicit human confirmation"

        # 6. Raw backstop for non-read-only segments
        seg_str = " ".join(seg)
        for rx, code in RAW_HARD_DENY_PATTERNS:
            if rx.search(seg_str):
                return ("deny", f"{code}: hard safety rule matched")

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
    rel = strip_dot_slash(rel_path)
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
        rel = strip_dot_slash(file_path)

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
