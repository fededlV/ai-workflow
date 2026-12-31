#!/usr/bin/env python3
"""Dual-agent PreToolUse mechanical guard for Claude Code & Antigravity (Specs 003, 010, 022 and 034)."""

from __future__ import annotations

import fnmatch
import hashlib
import json
import os
import re
import shlex
import signal
import sys
import time
from pathlib import Path

FILE_EDIT_TOOLS = (
    "Edit", "Write", "MultiEdit", "edit_file", "write_file", "replace_file_content",
    "multi_replace_file_content", "write_to_file",
)
HUMAN_GATED_SCRIPTS = ("ai-workflow", "install.sh", "sync_hooks.py", "review_runner.py")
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
    # The Claude Stop gate and every module it imports (Spec 021).
    "bin/lib/review_gate.py",
    "bin/lib/review_runner.py",
    "bin/lib/engram_sync.py",
    "bin/lib/secret_scan.py",
)
RAW_HARD_DENY_PATTERNS = (
    (re.compile(r"(?:^|\s)--(?:yolo|dangerously-skip-permissions)(?:\s|$)"), "FORBIDDEN_FLAG"),
    (
        re.compile(
            r"\b(?:tofu|opentofu|terraform)\b[^;\n|&]*\b(?:apply|destroy|import|force-unlock|taint|untaint|state\s+(?:rm|mv|push|replace-provider)|workspace\s+delete)\b"
        ),
        "IAC_APPLY_FORBIDDEN",
    ),
    (re.compile(r"\bterragrunt\b[^;\n|&]*\b(?:(?:run-all|run\s+--all)\s+)?(?:apply|destroy|import|force-unlock|taint|untaint|state\s+(?:rm|mv|push|replace-provider)|workspace\s+delete)\b"), "IAC_APPLY_FORBIDDEN"),
    (re.compile(r"\bpulumi\b[^;\n|&]*\b(?:up|update|destroy|stack\s+rm)\b"), "IAC_APPLY_FORBIDDEN"),
    (re.compile(r"\bcdktf\b[^;\n|&]*\b(?:deploy|apply|destroy)\b"), "IAC_APPLY_FORBIDDEN"),
    (re.compile(r"\bgentle-ai\s+review\s+mode\s+(?:enable|disable)\b"), "HUMAN_ONLY_SWITCH"),
)
READ_ONLY_PROGS = {"grep", "rg", "egrep", "fgrep", "cat", "head", "tail"}
SAFE_NON_EXEC_PROGS = {"echo", "printf"}
INTERPRETER_PROGS = {
    "sh", "bash", "zsh", "dash", "ksh", "fish", "eval", "xargs",
    "source", ".", "busybox", "node", "perl", "ruby", "awk", "gawk", "mawk",
    "stdbuf", "setsid",
}
IAC_TOOL_NAMES = {"tofu", "opentofu", "terraform", "terragrunt", "pulumi", "cdktf"}
DOCKER_RUN_VALUE_FLAGS = {
    "-a", "--attach", "-c", "--cpu-shares", "--cidfile", "--cpuset-cpus", "--cpuset-mems",
    "--detach-keys", "--device", "--dns", "--dns-opt", "--dns-search", "-e", "--env",
    "--env-file", "--entrypoint", "--expose", "-h", "--hostname", "--ip", "--ip6",
    "--ipc", "-l", "--label", "--label-file", "--link", "--log-driver", "--log-opt",
    "-m", "--memory", "--mount", "--name", "--net", "--network", "-p", "--publish",
    "--pid", "--platform", "--pull", "--restart", "--runtime", "--security-opt",
    "--shm-size", "--stop-signal", "--tmpfs", "-u", "--user", "--ulimit", "-v",
    "--volume", "--volumes-from", "-w", "--workdir",
}
CLOUD_RAW_BACKSTOP_PATTERNS = (
    (
        re.compile(
            r"""(?:^|(?<=[\s'"(\[,/`]))kubectl(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:delete|patch|replace|edit|exec|drain|cordon|taint|scale|apply|create)(?=$|[\s'",\]])"""
        ),
        "CLOUD_MUTATION_FORBIDDEN",
    ),
    (
        re.compile(
            r"""(?:^|(?<=[\s'"(\[,/`]))helm(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:uninstall|delete|rollback|install|upgrade)(?=$|[\s'",\]])"""
        ),
        "CLOUD_MUTATION_FORBIDDEN",
    ),
    (
        re.compile(
            r"""(?:^|(?<=[\s'"(\[,/`]))ansible-(?:playbook|pull)(?=$|[\s'",\])`])"""
        ),
        "CLOUD_MUTATION_FORBIDDEN",
    ),
    (
        re.compile(
            r"""(?:^|(?<=[\s'"(\[,/`]))aws(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:s3[\s'",\]]+(?:rm|rb|mv|sync)|delete-|terminate-|run-instances)"""
        ),
        "CLOUD_MUTATION_FORBIDDEN",
    ),
    (
        re.compile(
            r"""(?:^|(?<=[\s'"(\[,/`]))gcloud(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:delete|deploy|ssh|reset)(?=$|[\s'",\]])"""
        ),
        "CLOUD_MUTATION_FORBIDDEN",
    ),
    (
        re.compile(
            r"""(?:^|(?<=[\s'"(\[,/`]))az(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:delete|create|run-command)(?=$|[\s'",\]])"""
        ),
        "CLOUD_MUTATION_FORBIDDEN",
    ),
    (
        re.compile(
            r"""(?:^|(?<=[\s'"(\[,/`]))(?:docker|podman)(?=[\s'",\])`])[^\n]*?(?<=[\s'"(\[,])(?:(?:system|image|container|network|builder)[\s'",\]]+(?:prune|reset)|volume[\s'",\]]+(?:prune|rm|remove)|(?:(?:container[\s'",\]]+)?rm|rmi)[\s'",\]]+[^\n]*?(?<=[\s'"(\[,])(?:-f|--force)(?=$|[\s'",\]]))"""
        ),
        "CLOUD_MUTATION_FORBIDDEN",
    ),
)
KUBECTL_VALUE_FLAGS = {
    "-n", "--namespace", "--context", "--kubeconfig", "--kuberc", "-s", "--server",
    "--cluster", "--user", "--as", "--as-group", "--as-uid", "--as-user-extra",
    "--cache-dir", "--certificate-authority", "--client-certificate", "--client-key",
    "--token", "--username", "--password", "--profile", "--profile-output",
    "--proxy-url", "--request-timeout", "--tls-server-name", "-v", "--v",
    "--vmodule", "--log-flush-frequency",
}
KUBECTL_BOOL_FLAGS = {
    "--disable-compression", "--insecure-skip-tls-verify",
    "--match-server-version", "--warnings-as-errors",
}
HELM_VALUE_FLAGS = {
    "-n", "--namespace", "--kube-context", "--kubeconfig", "--kube-apiserver",
    "--kube-as-user", "--kube-as-group", "--kube-ca-file", "--kube-token",
    "--kube-tls-server-name", "--burst-limit", "--qps", "--registry-config",
    "--repository-cache", "--repository-config", "--content-cache",
}
HELM_BOOL_FLAGS = {"--debug", "--kube-insecure-skip-tls-verify", "--atomic", "--wait", "--install", "--cleanup-on-fail", "--create-namespace"}
AWS_VALUE_FLAGS = {
    "--profile", "--region", "--endpoint-url", "--output", "--color",
    "--ca-bundle", "--cli-connect-timeout", "--cli-read-timeout", "--query",
}
AWS_BOOL_FLAGS = {"--no-paginate", "--no-cli-pager", "--no-sign-request", "--debug", "--version"}
GCLOUD_VALUE_FLAGS = {
    "--project", "--account", "--configuration", "--impersonate-service-account",
    "--format", "--verbosity", "--billing-project", "--universe-domain",
}
AZ_VALUE_FLAGS = {"--subscription", "--output", "-o", "--query"}
CLOUD_COMMON_BOOL_FLAGS = {"--quiet", "-q", "--help", "-h", "--version"}
DOCKER_GLOBAL_VALUE_FLAGS = {"-H", "--host", "--context", "--config", "-l", "--log-level"}
DOCKER_GLOBAL_BOOL_FLAGS = {"-D", "--debug", "--tls", "--tlsverify"}
GCLOUD_SECRET_PREFIXES = (
    ("secrets", "versions", "access"),
    ("auth", "print-access-token"),
    ("auth", "print-identity-token"),
)
GCLOUD_ALLOW_PREFIXES = (
    ("info",), ("version",), ("help",),
    ("projects", "list"), ("projects", "describe"),
    ("config", "list"), ("config", "get-value"), ("config", "configurations", "list"),
    ("auth", "list"),
    ("compute", "instances", "list"), ("compute", "instances", "describe"),
    ("compute", "zones", "list"), ("compute", "regions", "list"),
    ("container", "clusters", "list"), ("container", "clusters", "describe"),
    ("run", "services", "list"), ("run", "services", "describe"),
    ("iam", "service-accounts", "list"), ("iam", "service-accounts", "describe"),
    ("storage", "ls"), ("artifacts", "repositories", "list"), ("logging", "read"),
)
AZ_SECRET_PREFIXES = (
    ("keyvault", "secret", "show"),
    ("keyvault", "secret", "download"),
    ("account", "get-access-token"),
    ("storage", "account", "keys", "list"),
    ("acr", "credential", "show"),
)
AZ_ALLOW_PREFIXES = (
    ("version",),
    ("account", "show"), ("account", "list"),
    ("group", "list"), ("group", "show"),
    ("vm", "list"), ("vm", "show"),
    ("aks", "list"), ("aks", "show"),
    ("resource", "list"), ("resource", "show"),
    ("role", "assignment", "list"),
    ("storage", "account", "list"), ("storage", "account", "show"),
    ("acr", "list"), ("acr", "show"),
    ("network", "vnet", "list"), ("network", "vnet", "show"),
)

SUBSHELL_RE = re.compile(r"\$\(([^()]+)\)|`([^`]+)`")

# The second reader (Spec 034)
HEREDOC_RE = re.compile(r"""<<(-?)[ \t]*((?:\\.|'[^'\n]*'|"[^"\n]*"|[^\s;|&()<>'"\\])+)""")
SHELL_KEYWORDS = {"if", "then", "elif", "else", "while", "until", "do", "!", "coproc"}
SHELLS = ("sh", "bash", "zsh", "dash", "ksh", "fish")
STRICTNESS = {"allow": 0, "ask": 1, "deny": 2}
CHECK_SECONDS = 3.0  # the hook timeout is 5 s, and a guard that is stopped from outside gives no decision


class CheckTimeout(BaseException):
    """The check needs too long. Not an Exception, so that no handler inside the check swallows it."""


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


def split_shell_segments_checked(cmd: str, _depth: int = 0) -> tuple[list[list[str]], bool]:
    """Split a shell command into token lists and report whether shlex parsed cleanly."""
    if _depth > 6:
        return [], False
    segments: list[list[str]] = []
    parse_ok = True
    # Treat newline as a command separator outside quotes by keeping it out of whitespace
    try:
        lex = shlex.shlex(cmd, posix=True, punctuation_chars=";|&()\n")
        lex.whitespace = " \t\r"
        lex.whitespace_split = True
        tokens = list(lex)
    except ValueError:
        parse_ok = False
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
        unwrapped, ok = unwrap_segment_checked(seg, _depth)
        parse_ok = parse_ok and ok
        expanded.extend(unwrapped)

    # Extract and parse embedded $(...) and `...` subshells
    for m in SUBSHELL_RE.finditer(cmd):
        inner = m.group(1) or m.group(2) or ""
        if inner.strip():
            sub_segs, ok = split_shell_segments_checked(inner, _depth + 1)
            parse_ok = parse_ok and ok
            expanded.extend(sub_segs)

    return expanded, parse_ok


def split_shell_segments(cmd: str, _depth: int = 0) -> list[list[str]]:
    segs, _ = split_shell_segments_checked(cmd, _depth)
    return segs


def unwrap_segment_checked(tokens: list[str], _depth: int = 0) -> tuple[list[list[str]], bool]:
    """Strip env/command/sudo/timeout/xargs/VAR=val prefixes and unwrap sh -c / eval."""
    i = 0
    saw_exec_wrapper = False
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
            saw_exec_wrapper = True
            i += 1
            while i < len(tokens) and tokens[i].startswith("-"):
                flag = tokens[i]
                i += 1
                if flag in ("-I", "-n", "-P", "-L", "-d", "-E", "-s", "-a") and i < len(tokens):
                    i += 1
            continue
        if t == "eval":
            rest = " ".join(tokens[i + 1 :]).strip()
            if not rest:
                return ([["eval"]], False)
            sub, _ = split_shell_segments_checked(rest, _depth + 1)
            return ([["eval"]] + sub, False)
        break
    core = tokens[i:]
    if not core:
        return ([["xargs"]], False) if saw_exec_wrapper else ([], True)
    # Unwrap sh -c "..." / bash -c "..."
    if os.path.basename(core[0]) in ("sh", "bash", "zsh") and len(core) >= 3:
        for idx in range(1, len(core) - 1):
            if core[idx] in ("-c", "-lc", "-ec", "-xc"):
                sub, ok = split_shell_segments_checked(core[idx + 1], _depth + 1)
                return ([core] + sub, ok)
    prefix = [["xargs"]] if saw_exec_wrapper else []
    return (prefix + [core], True)


def unwrap_segment(tokens: list[str], _depth: int = 0) -> list[list[str]]:
    segs, _ = unwrap_segment_checked(tokens, _depth)
    return segs


# The second reader (Spec 034). The first one, split_shell_segments_checked, takes line breaks, comments and heredocs for
# something else than the shell does. It stays unchanged as the floor: evaluate_command gives the stricter decision of the
# two, so a defect in the functions below can only add a question or a denial. Do not merge the two readers.


def is_arithmetic(cmd: str, start: int) -> bool:
    """Return whether the (( at start closes with )) on its line. Otherwise it opens two subshells."""
    depth = 0
    for i in range(start, len(cmd)):
        if cmd[i] == "\n":
            return False
        depth += (cmd[i] == "(") - (cmd[i] == ")")
        if depth == 1 and cmd[i] == ")":
            return cmd.startswith("))", i)
    return False


def logical_lines(cmd: str) -> tuple[list[tuple[str, list[str]]], bool]:
    """Read cmd as the shell does: return ([(line, bodies of its heredocs)], whether every quote is closed).

    A line ends at an unquoted line break. Joined lines are one line, and comments are left out.
    """
    lines: list[tuple[str, list[str]]] = []
    arithmetic = 0  # open parentheses since the (( of an arithmetic expression, where << is a shift
    pending: list[tuple[str, str]] = []  # heredocs whose body starts at the next line: (dash, delimiter)
    cur: list[str] = []
    quote = ""
    i, n = 0, len(cmd)
    while i < n:
        ch = cmd[i]
        if quote == "'":
            cur.append(ch)
            quote = "" if ch == "'" else quote
            i += 1
        elif ch == "\\" and i + 1 < n:
            if cmd[i + 1] != "\n" or quote == "$'":
                cur.append(cmd[i : i + 2])
            i += 2
        elif quote:
            cur.append(ch)
            quote = "" if ch == quote[-1] else quote
            i += 1
        elif ch in "'\"":
            quote = "$'" if ch == "'" and cur and cur[-1] == "$" else ch
            cur.append(ch)
            i += 1
        elif ch == "#" and (not cur or cur[-1] in " \t\r;|&()<>"):
            while i < n and cmd[i] != "\n":
                i += 1
        elif ch in "()" and (arithmetic or (cmd.startswith("((", i) and is_arithmetic(cmd, i))):
            arithmetic += 1 if ch == "(" else -1
            cur.append(ch)
            i += 1
        elif ch == "\n":
            bodies: list[str] = []
            lines.append(("".join(cur), bodies))
            cur = []
            i += 1
            for dash, delimiter in pending:
                body: list[str] = []
                while i < n:
                    end = cmd.find("\n", i)
                    end = n if end < 0 else end
                    line = cmd[i:end]
                    i = min(end + 1, n)
                    if (line.lstrip("\t") if dash else line) == delimiter:
                        break
                    body.append(line)
                bodies.append("\n".join(body))
            pending = []
        elif cmd.startswith("<<<", i):
            cur.append("<<<")
            i += 3
        elif not arithmetic and cmd.startswith("<<", i) and (m := HEREDOC_RE.match(cmd, i)):
            pending.append((m[1], re.sub(r"""\\(.)|['"]""", lambda k: k[1] or "", m[2])))
            cur.append(m[0])
            i = m.end()
        else:
            cur.append(ch)
            i += 1
    lines.append(("".join(cur), []))
    return lines, not quote


def group_segments(tokens: list[str]) -> list[list[str]]:
    """Group the tokens of one line into simple commands. Any run of operators separates two commands."""
    segments: list[list[str]] = [[]]
    for tok in tokens:
        if tok in ("{", "}") or (tok and not tok.strip(";|&()")):
            segments.append([])
            continue
        # Strip stray grouping punctuation attached to tokens
        if tok.startswith(("{", "(")) and len(tok) > 1:
            tok = tok.lstrip("{(")
        if tok.endswith(("}", ")")) and len(tok) > 1 and "$(" not in tok:
            tok = tok.rstrip("})")
        if tok:
            segments[-1].append(tok)
    return [seg for seg in segments if seg]


def loose_segments(text: str) -> list[list[str]]:
    """Split text at every operator and line break, for text whose quotes cannot be trusted."""
    segments: list[list[str]] = []
    for piece in re.split(r"[;|&()\n]", text):
        words = [word for word in (raw.strip("'\"") for raw in piece.split()) if word]
        if words:
            segments.append(words)
        # The text of 'sh -c' is split here too, so check the words after -c as a command of their own
        shell = next((i for i, word in enumerate(words) if os.path.basename(word) in SHELLS), len(words))
        inline = next((i for i in range(shell + 1, len(words)) if re.fullmatch(r"-[a-zA-Z]*c[a-zA-Z]*", words[i])), len(words))
        start = next((i for i in range(inline + 1, len(words)) if words[i][0] not in "-+"), len(words))
        if words[start:]:
            segments.append(words[start:])
    return segments


def read_lines(cmd: str, _depth: int = 0) -> tuple[list[list[str]], bool]:
    """Split a shell command into token lists, in order, and report whether all of it could be read."""
    expanded: list[list[str]] = []

    def expand(segments: list[list[str]]) -> bool:
        clean = True
        for seg in segments:
            unwrapped, ok = unwrap_words(seg, _depth)
            expanded.extend(unwrapped)
            clean = clean and ok
        return clean

    def nest(inner: str) -> bool:
        sub_segs, ok = read_lines(inner, _depth + 1)
        expanded.extend(sub_segs)
        return ok

    if _depth > 6:
        expand(loose_segments(cmd))
        return expanded, False
    lines, closed = logical_lines(cmd)  # an open quote can only be in the last line
    parse_ok = closed
    for number, (line, bodies) in enumerate(lines, start=1):
        try:
            if number == len(lines) and not closed:
                raise ValueError("No closing quotation")
            lex = shlex.shlex(line, posix=True, punctuation_chars=";|&()")
            lex.whitespace = " \t\r"
            lex.whitespace_split = True
            lex.commenters = ""
            segments = group_segments(list(lex))
        except ValueError:
            parse_ok = False
            segments = loose_segments(line)
        parse_ok = expand(segments) and parse_ok
        for body in bodies:
            parse_ok = nest(body) and parse_ok

    # Embedded $(...) and `...` subshells
    for m in SUBSHELL_RE.finditer(cmd):
        inner = m.group(1) or m.group(2) or ""
        if inner.strip():
            parse_ok = nest(inner) and parse_ok

    return expanded, parse_ok


def shell_command_strings(core: list[str]) -> list[str]:
    """Return the texts that a shell may run with -c: the one its options name, and each text after a plain -c."""
    # A -c after the script belongs to the script, which may pass it to a shell
    found = [core[i + 1] for i in range(1, len(core) - 1) if core[i] in ("-c", "-lc", "-ec", "-xc")]
    idx, inline = 1, False
    while idx < len(core) and len(core[idx]) > 1 and core[idx][0] in "-+":
        tok = core[idx]
        idx += 1
        if tok == "--":
            break
        if tok.startswith("--"):
            idx += tok in SHELL_OPTIONS[3]
            continue
        inline = inline or "c" in tok[1:]
        idx += sum(letter in SHELL_OPTIONS[0] for letter in tok[1:])  # each of them takes the next token
    if inline and idx < len(core):
        found.append(core[idx])
    return list(dict.fromkeys(found))


def unwrap_words(tokens: list[str], _depth: int = 0) -> tuple[list[list[str]], bool]:
    """Strip keywords and env/command/sudo/timeout/xargs/VAR=val prefixes, and unwrap sh -c / env -S / eval."""
    i = 0
    saw_exec_wrapper = False
    while i < len(tokens):
        t = tokens[i]
        if "=" in t and not t.startswith("-") and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", t):
            i += 1
            continue
        if t in SHELL_KEYWORDS:
            i += 1
            continue
        t = os.path.basename(t)
        if t in ("env", "command", "builtin", "nohup", "time", "exec"):
            i += 1
            value_flags = {"env": ("-u", "--unset", "-C", "--chdir"), "exec": ("-a",)}.get(t, ())
            while i < len(tokens) and (
                tokens[i].startswith("-")
                or ("=" in tokens[i] and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", tokens[i]))
            ):
                split = re.match(r"(?:-S|--split-string)=?(.*)", tokens[i], re.DOTALL) if t == "env" else None
                if split:
                    # env splits only this value, which may start with options of env. The other arguments stay whole.
                    value, rest = (split[1], tokens[i + 1 :]) if split[1] else ("".join(tokens[i + 1 : i + 2]), tokens[i + 2 :])
                    text = " ".join(["env", value, *map(shlex.quote, rest)]) if value else ""
                    sub, ok = read_lines(text, _depth + 1)
                    return ([["xargs"]] + sub, False) if saw_exec_wrapper else (sub, ok and bool(sub))
                i += 2 if tokens[i] in value_flags else 1
            continue
        if t in ("sudo", "nice", "timeout", "xargs"):
            saw_exec_wrapper = saw_exec_wrapper or t == "xargs"
            value_flags = {
                "sudo": ("-u", "-g", "-C", "-D", "-R", "-T", "-h", "-p", "-r", "-t"),
                "nice": ("-n",),
                "timeout": ("-k", "-s", "--kill-after", "--signal"),
                "xargs": ("-I", "-n", "-P", "-L", "-d", "-E", "-s", "-a"),
            }[t]
            i += 1
            while i < len(tokens) and tokens[i].startswith("-"):
                i += 2 if tokens[i] in value_flags else 1
            i += t == "timeout"  # its duration
            continue
        if t == "eval":
            rest = " ".join(tokens[i + 1 :]).strip()
            if not rest:
                return ([["eval"]], False)
            sub, _ = read_lines(rest, _depth + 1)
            return ([["eval"]] + sub, False)
        break
    core = tokens[i:]
    if not core:
        return ([["xargs"]], False) if saw_exec_wrapper else ([], True)
    # Unwrap sh -c "..." and the same for the other shells
    if os.path.basename(core[0]) in SHELLS and (texts := shell_command_strings(core)):
        read = [read_lines(text, _depth + 1) for text in texts]
        return ([core] + [seg for sub, _ in read for seg in sub], all(ok for _, ok in read))
    prefix = [["xargs"]] if saw_exec_wrapper else []
    return (prefix + [core], True)


def is_protected_path(path_str: str, base_dir: str = "") -> bool:
    norm = path_str.replace("\\", "/")
    if any(p in norm for p in PROTECTED_PATHS):
        return True
    if base_dir:
        joined = f"{base_dir.rstrip('/')}/{norm}".replace("\\", "/")
        if any(p in joined for p in PROTECTED_PATHS):
            return True
    return False


def first_positional(seg: list[str], value_flags: set[str], start: int = 1) -> tuple[int, str]:
    """Return (index, token) of first non-flag argument from start, skipping flags and value_flags."""
    idx = start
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


def normalize_image_tool(image_ref: str) -> str:
    """Strip registry prefix and :tag/@digest from a container image reference."""
    ref = image_ref.split("@", 1)[0]
    last_slash = ref.rfind("/")
    tail = ref[last_slash + 1 :] if last_slash != -1 else ref
    name = tail.split(":", 1)[0].strip().lower()
    return name


def check_iac_segment(prog: str, seg: list[str]) -> tuple[str, str]:
    """Evaluate an IaC or container-wrapped IaC segment.

    Returns ('deny', reason), ('allow_iac', '') for verified read-only IaC commands,
    or ('none', '') when the segment is not an IaC invocation.
    """
    tool = "tofu" if prog == "opentofu" else prog

    if tool in ("tofu", "terraform"):
        sub_idx, sub = first_positional(seg, {"-chdir"})
        if sub in ("apply", "destroy", "import", "force-unlock", "taint", "untaint"):
            return ("deny", f"IAC_APPLY_FORBIDDEN: '{prog} {sub}' is human-only")
        if sub == "state":
            _, sub2 = first_positional(seg, set(), start=sub_idx + 1)
            if sub2 in ("rm", "mv", "push", "replace-provider"):
                return ("deny", f"IAC_APPLY_FORBIDDEN: '{prog} state {sub2}' is human-only")
            if sub2 in ("list", "show", "pull"):
                return ("allow_iac", "")
        if sub == "workspace":
            _, sub2 = first_positional(seg, set(), start=sub_idx + 1)
            if sub2 == "delete":
                return ("deny", f"IAC_APPLY_FORBIDDEN: '{prog} workspace delete' is human-only")
            if sub2 in ("list", "show"):
                return ("allow_iac", "")
        if sub in ("plan", "fmt", "validate", "show", "output", "version", "init", "providers", "graph"):
            return ("allow_iac", "")
        return ("none", "")

    if tool == "terragrunt":
        sub_idx, sub = first_positional(seg, {"--terragrunt-working-dir", "--working-dir", "--config"})
        if sub in ("apply", "destroy", "import", "force-unlock", "taint", "untaint"):
            return ("deny", f"IAC_APPLY_FORBIDDEN: 'terragrunt {sub}' is human-only")
        if sub == "state":
            _, sub2 = first_positional(seg, set(), start=sub_idx + 1)
            if sub2 in ("rm", "mv", "push", "replace-provider"):
                return ("deny", f"IAC_APPLY_FORBIDDEN: 'terragrunt state {sub2}' is human-only")
        if sub == "workspace":
            _, sub2 = first_positional(seg, set(), start=sub_idx + 1)
            if sub2 == "delete":
                return ("deny", "IAC_APPLY_FORBIDDEN: 'terragrunt workspace delete' is human-only")
        if sub == "run-all":
            _, sub2 = first_positional(seg, set(), start=sub_idx + 1)
            if sub2 in ("apply", "destroy"):
                return ("deny", f"IAC_APPLY_FORBIDDEN: 'terragrunt run-all {sub2}' is human-only")
            if sub2 in ("plan", "validate", "output", "show", "hclfmt", "init"):
                return ("allow_iac", "")
        if sub == "run":
            rest = seg[sub_idx + 1 :]
            _, sub2 = first_positional(seg, {"--working-dir", "--queue-exclude-dir"}, start=sub_idx + 1)
            if sub2 in ("apply", "destroy"):
                label = "run --all" if "--all" in rest else "run"
                return ("deny", f"IAC_APPLY_FORBIDDEN: 'terragrunt {label} {sub2}' is human-only")
            if sub2 in ("plan", "validate", "output", "show", "init"):
                return ("allow_iac", "")
        if sub in ("plan", "hclfmt", "validate", "show", "output", "version", "init"):
            return ("allow_iac", "")
        return ("none", "")

    if tool == "pulumi":
        sub_idx, sub = first_positional(seg, {"-C", "--cwd", "-s", "--stack"})
        if sub in ("up", "update", "destroy"):
            return ("deny", f"IAC_APPLY_FORBIDDEN: 'pulumi {sub}' is human-only")
        if sub == "stack":
            _, sub2 = first_positional(seg, set(), start=sub_idx + 1)
            if sub2 == "rm":
                return ("deny", "IAC_APPLY_FORBIDDEN: 'pulumi stack rm' is human-only")
            if sub2 in ("ls", "output", "history"):
                return ("allow_iac", "")
            return ("none", "")
        if sub in ("preview", "about", "version", "whoami"):
            return ("allow_iac", "")
        return ("none", "")

    if tool == "cdktf":
        _, sub = first_positional(seg, {"-o", "--output", "--app"})
        if sub in ("deploy", "apply", "destroy"):
            return ("deny", f"IAC_APPLY_FORBIDDEN: 'cdktf {sub}' is human-only")
        if sub in ("diff", "synth", "list", "output", "get"):
            return ("allow_iac", "")
        return ("none", "")

    if tool in ("docker", "podman"):
        sub_idx, sub = first_positional(seg, {"-H", "--host", "--context", "--config"})
        if sub != "run":
            return ("none", "")
        entrypoint_tool = ""
        idx = sub_idx + 1
        while idx < len(seg):
            tok = seg[idx]
            if tok == "--":
                idx += 1
                break
            if tok == "--entrypoint" and idx + 1 < len(seg):
                entrypoint_tool = os.path.basename(seg[idx + 1]).strip().lower()
                idx += 2
                continue
            if tok.startswith("--entrypoint="):
                entrypoint_tool = os.path.basename(tok.split("=", 1)[1]).strip().lower()
                idx += 1
                continue
            if tok in DOCKER_RUN_VALUE_FLAGS and idx + 1 < len(seg):
                idx += 2
                continue
            if tok.startswith("-"):
                idx += 1
                continue
            break
        if idx >= len(seg):
            return ("none", "")
        image_tool = normalize_image_tool(seg[idx])
        container_args = seg[idx + 1 :]
        matched_tool = entrypoint_tool if entrypoint_tool in IAC_TOOL_NAMES else (
            image_tool if image_tool in IAC_TOOL_NAMES else ""
        )
        if not matched_tool:
            return ("none", "")
        return check_iac_segment(matched_tool, [matched_tool] + container_args)

    return ("none", "")


def strict_first_positional(
    seg: list[str],
    value_flags: set[str],
    bool_flags: set[str],
    start: int = 1,
) -> tuple[int, str, bool]:
    """Fail-closed positional finder: denies unknown separate-token flags before subcommand."""
    idx = start
    while idx < len(seg):
        a = seg[idx]
        if a == "--":
            idx += 1
            return (idx, seg[idx], True) if idx < len(seg) else (-1, "", True)
        if a in value_flags:
            if idx + 1 < len(seg):
                idx += 2
                continue
            return (-1, a, False)
        if a in bool_flags:
            idx += 1
            continue
        if a.startswith("--") and "=" in a:
            idx += 1
            continue
        if a.startswith("-"):
            return (-1, a, False)
        return (idx, a, True)
    return (-1, "", True)


def _has_force_flag(tokens: list[str]) -> bool:
    for t in tokens:
        if t in ("-f", "--force"):
            return True
        if t.startswith("--force=") and t.split("=", 1)[1].strip().lower() in ("1", "t", "true", "yes"):
            return True
        if t.startswith("-") and not t.startswith("--") and "f" in t[1:]:
            return True
    return False


def _has_kubectl_manifest_flag(tok: str) -> bool:
    if tok.startswith(("--filename", "--kustomize", "--recursive")):
        return True
    if tok.startswith("-") and not tok.startswith("--") and len(tok) > 1:
        for ch in tok[1:]:
            if ch in ("f", "k", "R"):
                return True
            if ch in ("o", "l", "L", "n", "s", "v"):
                break
    return False


def check_cloud_ops_segment(prog: str, seg: list[str]) -> tuple[str, str]:
    """Fail-closed read-only/dry-run guard for Kubernetes, Helm, Ansible, Cloud CLIs, and Docker prune."""
    if prog == "kubectl":
        sub_idx, sub, ok = strict_first_positional(seg, KUBECTL_VALUE_FLAGS, KUBECTL_BOOL_FLAGS)
        if not ok:
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: unknown pre-subcommand flag '{sub}' on kubectl")
        if not sub:
            if any(t in ("--help", "-h", "--version") for t in seg[1:]):
                return ("allow_cloud", "")
            return ("deny", "CLOUD_MUTATION_FORBIDDEN: missing kubectl subcommand")
        rest = seg[sub_idx + 1 :]
        all_args = seg[1:]
        if sub in ("get", "describe"):
            for tok in all_args:
                if _has_kubectl_manifest_flag(tok):
                    return ("deny", f"CLOUD_SECRET_READ_FORBIDDEN: 'kubectl {sub}' with -f/-k/-R can read live Secrets")
                if sub == "get" and (tok == "--raw" or tok.startswith("--raw=")):
                    return ("deny", "CLOUD_SECRET_READ_FORBIDDEN: 'kubectl get --raw' is forbidden")
                for part in tok.lower().split(","):
                    res = part.split("/", 1)[0].split(".", 1)[0]
                    if res in ("secret", "secrets"):
                        return ("deny", "CLOUD_SECRET_READ_FORBIDDEN: reading Kubernetes Secrets is forbidden")
            return ("allow_cloud", "")
        if sub == "config":
            _, sub2, ok2 = strict_first_positional(seg, KUBECTL_VALUE_FLAGS, KUBECTL_BOOL_FLAGS, start=sub_idx + 1)
            if not ok2:
                return ("deny", f"CLOUD_MUTATION_FORBIDDEN: unknown flag '{sub2}' on kubectl config")
            if sub2 == "view":
                if any(t in ("--raw", "--flatten") or t.startswith(("--raw=", "--flatten=")) for t in all_args):
                    return ("deny", "CLOUD_SECRET_READ_FORBIDDEN: 'kubectl config view --raw|--flatten' is forbidden")
                return ("allow_cloud", "")
            if sub2 in ("current-context", "get-contexts", "get-clusters"):
                return ("allow_cloud", "")
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: 'kubectl config {sub2}' is forbidden")
        if sub == "auth":
            _, sub2, ok2 = strict_first_positional(seg, KUBECTL_VALUE_FLAGS, KUBECTL_BOOL_FLAGS, start=sub_idx + 1)
            if ok2 and sub2 in ("can-i", "whoami"):
                return ("allow_cloud", "")
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: 'kubectl auth {sub2}' is forbidden")
        if sub == "rollout":
            _, sub2, ok2 = strict_first_positional(seg, KUBECTL_VALUE_FLAGS, KUBECTL_BOOL_FLAGS, start=sub_idx + 1)
            if ok2 and sub2 in ("status", "history"):
                return ("allow_cloud", "")
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: 'kubectl rollout {sub2}' is forbidden")
        if sub in ("apply", "create"):
            dry_run_idxs = [i for i, t in enumerate(rest) if t == "--dry-run" or t.startswith("--dry-run=")]
            if dry_run_idxs:
                last_i = dry_run_idxs[-1]
                prev = rest[last_i - 1] if last_i > 0 else ""
                if prev.startswith("-") and "=" not in prev and prev not in KUBECTL_BOOL_FLAGS:
                    return ("deny", f"CLOUD_MUTATION_FORBIDDEN: '{rest[last_i]}' may be consumed as value of '{prev}'")
                if rest[last_i] in ("--dry-run=client", "--dry-run=server"):
                    return ("allow_cloud", "")
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: 'kubectl {sub}' requires final --dry-run=client|server")
        if sub in (
            "logs", "explain", "diff", "kustomize", "events", "wait",
            "api-resources", "api-versions", "version", "cluster-info", "top",
        ):
            return ("allow_cloud", "")
        return ("deny", f"CLOUD_MUTATION_FORBIDDEN: 'kubectl {sub}' is forbidden")

    if prog == "helm":
        if any(t == "--post-renderer" or t.startswith("--post-renderer=") for t in seg[1:]):
            return ("deny", "CLOUD_MUTATION_FORBIDDEN: 'helm --post-renderer' executes an arbitrary binary")
        sub_idx, sub, ok = strict_first_positional(seg, HELM_VALUE_FLAGS, HELM_BOOL_FLAGS)
        if not ok:
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: unknown pre-subcommand flag '{sub}' on helm")
        if sub in ("install", "upgrade"):
            rest = seg[sub_idx + 1 :]
            dry_run_idxs = [i for i, t in enumerate(rest) if t == "--dry-run" or t.startswith("--dry-run=")]
            if dry_run_idxs:
                last_i = dry_run_idxs[-1]
                prev = rest[last_i - 1] if last_i > 0 else ""
                if prev.startswith("-") and "=" not in prev and prev not in HELM_BOOL_FLAGS:
                    return ("deny", f"CLOUD_MUTATION_FORBIDDEN: '{rest[last_i]}' may be consumed as value of '{prev}'")
                if rest[last_i] in ("--dry-run", "--dry-run=true", "--dry-run=client", "--dry-run=server"):
                    return ("allow_cloud", "")
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: 'helm {sub}' requires final --dry-run")
        if sub in (
            "template", "lint", "show", "list", "ls", "status", "get",
            "history", "search", "repo", "version", "diff", "env", "verify",
        ):
            return ("allow_cloud", "")
        return ("deny", f"CLOUD_MUTATION_FORBIDDEN: 'helm {sub}' is forbidden")

    if prog == "ansible-pull":
        return ("deny", "CLOUD_MUTATION_FORBIDDEN: 'ansible-pull' is forbidden")

    if prog == "ansible-vault":
        if len(seg) >= 2 and seg[1] in ("--version", "--help", "-h"):
            return ("allow_cloud", "")
        _, sub = first_positional(seg, set())
        if sub in ("view", "decrypt", "edit", "rekey"):
            return ("deny", f"CLOUD_SECRET_READ_FORBIDDEN: 'ansible-vault {sub}' is forbidden")
        return ("deny", f"CLOUD_MUTATION_FORBIDDEN: 'ansible-vault {sub}' is forbidden")

    if prog == "ansible-playbook":
        if any(t in ("--check", "-C", "--syntax-check", "--list-tasks", "--list-hosts") for t in seg[1:]):
            return ("allow_cloud", "")
        return ("deny", "CLOUD_MUTATION_FORBIDDEN: 'ansible-playbook' requires --check/-C/--syntax-check/--list-tasks/--list-hosts")

    if prog == "ansible":
        mod = ""
        idx = 1
        while idx < len(seg):
            t = seg[idx]
            if t.startswith(("-M", "--module-path")):
                return ("deny", "CLOUD_MUTATION_FORBIDDEN: ad-hoc 'ansible' custom module path (-M/--module-path) is forbidden")
            if t.startswith("--module-") and not (t == "--module-name" or t.startswith("--module-name=")):
                return ("deny", f"CLOUD_MUTATION_FORBIDDEN: ambiguous flag '{t}' on ad-hoc ansible")
            if t in ("-m", "--module-name") and idx + 1 < len(seg):
                mod = seg[idx + 1]
                idx += 2
                continue
            if t.startswith("--module-name="):
                mod = t.split("=", 1)[1]
            elif t.startswith("-") and not t.startswith("--") and len(t) > 2 and "m" in t[1:]:
                return ("deny", f"CLOUD_MUTATION_FORBIDDEN: bundled module flag '{t}' on ad-hoc ansible is forbidden")
            idx += 1
        mod_base = mod.rsplit(".", 1)[-1].lower() if mod else ""
        if mod_base not in ("ping", "setup", "debug", "stat"):
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: ad-hoc 'ansible' module '{mod_base or 'command'}' is forbidden")
        if any(t in ("--check", "-C", "--list-hosts") for t in seg[1:]):
            return ("allow_cloud", "")
        return ("deny", "CLOUD_MUTATION_FORBIDDEN: ad-hoc 'ansible' requires --check/-C/--list-hosts")

    if prog == "aws":
        if seg[1:] == ["--version"]:
            return ("allow_cloud", "")
        svc_idx, svc, ok1 = strict_first_positional(seg, AWS_VALUE_FLAGS, AWS_BOOL_FLAGS)
        if not ok1 or not svc:
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: invalid aws invocation '{svc}'")
        _, act, ok2 = strict_first_positional(seg, AWS_VALUE_FLAGS, AWS_BOOL_FLAGS, start=svc_idx + 1)
        if not ok2 or not act:
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: invalid aws {svc} invocation '{act}'")
        act_l = act.lower()
        if (
            (svc == "s3api" and act_l == "get-object")
            or any(k in act_l for k in ("token", "credential", "password", "secret"))
            or any(t == "--with-decryption" or t.startswith("--with-decryption=") for t in seg[1:])
            or (
                svc == "ssm"
                and any(
                    t in ("--cli-input-json", "--cli-input-yaml")
                    or t.startswith(("--cli-input-json=", "--cli-input-yaml="))
                    for t in seg[1:]
                )
            )
        ):
            return ("deny", f"CLOUD_SECRET_READ_FORBIDDEN: 'aws {svc} {act}' is forbidden")
        if (
            (svc == "configure" and act_l == "list")
            or (svc == "sts" and act_l == "get-caller-identity")
            or (svc == "s3" and act_l == "ls")
            or act_l.startswith(("describe-", "list-", "get-", "head-"))
        ):
            return ("allow_cloud", "")
        return ("deny", f"CLOUD_MUTATION_FORBIDDEN: 'aws {svc} {act}' is forbidden")

    if prog in ("gcloud", "az"):
        vflags = GCLOUD_VALUE_FLAGS if prog == "gcloud" else AZ_VALUE_FLAGS
        start_idx, first_tok, ok = strict_first_positional(seg, vflags, CLOUD_COMMON_BOOL_FLAGS)
        if not ok:
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: unknown global flag '{first_tok}' on {prog}")
        if not first_tok:
            if any(t in ("--version", "--help", "-h") for t in seg[1:]):
                return ("allow_cloud", "")
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: missing {prog} subcommand")
        cmd_tokens: list[str] = []
        idx = start_idx
        while idx < len(seg) and not seg[idx].startswith("-"):
            cmd_tokens.append(seg[idx])
            idx += 1
        cmd_path = tuple(cmd_tokens)
        secret_prefixes = GCLOUD_SECRET_PREFIXES if prog == "gcloud" else AZ_SECRET_PREFIXES
        allow_prefixes = GCLOUD_ALLOW_PREFIXES if prog == "gcloud" else AZ_ALLOW_PREFIXES
        if any(cmd_path[: len(p)] == p for p in secret_prefixes):
            return ("deny", f"CLOUD_SECRET_READ_FORBIDDEN: '{prog} {' '.join(cmd_path)}' is forbidden")
        if any(cmd_path[: len(p)] == p for p in allow_prefixes):
            return ("allow_cloud", "")
        return ("deny", f"CLOUD_MUTATION_FORBIDDEN: '{prog} {' '.join(cmd_path)}' is forbidden")

    if prog in ("docker", "podman"):
        sub_idx, sub, ok = strict_first_positional(seg, DOCKER_GLOBAL_VALUE_FLAGS, DOCKER_GLOBAL_BOOL_FLAGS)
        if not ok:
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: unknown global flag '{sub}' on {prog}")
        if not sub:
            return ("allow_cloud", "")
        rest = seg[sub_idx + 1 :]
        _, sub2 = first_positional(seg, set(), start=sub_idx + 1)
        if sub in ("system", "image", "container", "network", "builder") and sub2 == "prune":
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: '{prog} {sub} prune' is forbidden")
        if prog == "podman" and sub == "system" and sub2 == "reset":
            return ("deny", "CLOUD_MUTATION_FORBIDDEN: 'podman system reset' is forbidden")
        if sub == "volume" and sub2 in ("prune", "rm", "remove"):
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: '{prog} volume {sub2}' is forbidden")
        if sub in ("rm", "rmi") and _has_force_flag(rest):
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: '{prog} {sub} -f/--force' is forbidden")
        if sub in ("container", "image") and sub2 in ("rm", "remove") and _has_force_flag(rest):
            return ("deny", f"CLOUD_MUTATION_FORBIDDEN: '{prog} {sub} {sub2} -f/--force' is forbidden")
        return ("allow_cloud", "")

    return ("none", "")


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


def is_interpreter_prog(prog: str) -> bool:
    return prog in INTERPRETER_PROGS or prog.startswith("python")


def is_safe_git_commit(seg: list[str]) -> bool:
    """Allow backstop skip ONLY for plain 'git commit' without -c/--exec/-x."""
    if not seg or os.path.basename(seg[0]) != "git":
        return False
    for tok in seg[1:]:
        if tok in ("-c", "--config-env", "--exec", "-x") or tok.startswith(("-c=", "--exec=")):
            return False
    _, sub = first_positional(seg, {"-C", "--git-dir", "--work-tree"})
    return sub == "commit"


def is_segment_backstop_safe(seg: list[str]) -> bool:
    """Return True ONLY when safe to skip IAC raw backstop (never includes allow_cloud)."""
    if not seg:
        return True
    prog = os.path.basename(seg[0])
    if prog in SAFE_NON_EXEC_PROGS or prog in READ_ONLY_PROGS:
        return True
    if is_safe_git_commit(seg):
        return True
    return check_iac_segment(prog, seg)[0] == "allow_iac"


def is_segment_cloud_backstop_safe(seg: list[str]) -> bool:
    if is_segment_backstop_safe(seg):
        return True
    prog = os.path.basename(seg[0])
    return check_cloud_ops_segment(prog, seg)[0] == "allow_cloud"


# Per interpreter: option letters that take a value, whether the value may be attached to the letter, option letters
# after which no script file runs (a syntax check, a module or inline code), and long options that take a value.
PYTHON_OPTIONS = ("XW", True, "mc", ("--check-hash-based-pycs",))
SHELL_OPTIONS = ("oO", False, "nc", ("--rcfile", "--init-file"))
STDBUF_OPTIONS = ("ioe", True, "", ("--input", "--output", "--error"))


def script_index(name: str, seg: list[str]) -> int:
    """Return the index of the script or command that the interpreter seg[0] runs, or -1."""
    if name.startswith("python"):
        options = PYTHON_OPTIONS
    elif name in ("sh", "bash", "zsh", "dash", "ksh", "fish"):
        options = SHELL_OPTIONS
    else:
        options = STDBUF_OPTIONS if name == "stdbuf" else ("", True, "", ())
    value_letters, attached, stop_letters, long_options = options
    idx = 1
    while idx < len(seg):
        tok = seg[idx]
        if tok == "--" or (tok == "-" and options is SHELL_OPTIONS):
            idx += 1
            break
        if len(tok) < 2 or tok[0] not in "-+":
            break
        idx += 1
        if tok.startswith("--"):
            idx += tok in long_options
            continue
        for pos, letter in enumerate(tok[1:], start=1):
            if letter in stop_letters:
                return -1
            if letter in value_letters:
                idx += not attached or pos == len(tok) - 1  # the value is the next token
                if attached:
                    break
    return idx if idx < len(seg) else -1


def find_gated_script(seg: list[str]) -> tuple[str, list[str]]:
    """Return (name, arguments) when seg runs one of HUMAN_GATED_SCRIPTS, directly or through interpreters."""
    while seg:
        name = os.path.basename(seg[0])
        if name in HUMAN_GATED_SCRIPTS:
            return (name, seg[1:])
        if not is_interpreter_prog(name):
            break
        idx = script_index(name, seg)
        if idx < 0:
            break
        seg = seg[idx:]
    return ("", [])


def check_human_gate_segment(seg: list[str]) -> str:
    """Return why seg needs a human: it installs hooks, or forces a review past its round limit (S22.5a)."""
    name, args = find_gated_script(seg)
    if not name:
        return ""
    if name == "sync_hooks.py":
        if len(args) < 3 or args[2] != "1":
            return "HUMAN_AUTH_REQUIRED: 'sync_hooks.py' changes the installed hooks"
        return ""
    command = first_positional(args, set(), start=0)[1] if name == "ai-workflow" else ""
    if name == "install.sh" or command == "sync-links":
        # After --backup-dir, --dry-run would be a directory name.
        dry_run = any(a == "--dry-run" and (i == 0 or args[i - 1] != "--backup-dir") for i, a in enumerate(args))
        if "--with-hooks" in args and not dry_run:
            return f"HUMAN_AUTH_REQUIRED: '{name}' with --with-hooks changes the installed hooks"
    if (name == "review_runner.py" or command == "review") and any(a.startswith("--force") for a in args):
        return "HUMAN_AUTH_REQUIRED: forcing a review round past the limit is a human decision"
    return ""


def claim_spec(file_path: str, cwd: str, session: str, agent: str) -> None:
    """Record the session that edits a spec as its owner, so that only its stops are gated (S22.3b)."""
    path = Path(cwd or os.getcwd(), file_path)
    if path.name not in ("spec.md", "handoff.md", "tasks.md") or path.parent.parent.name != "specs":
        return
    if not session or os.environ.get("AI_WORKFLOW_DELEGATED") == "1":
        return  # a delegated worker must not take the spec from its orchestrator
    try:
        sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "bin" / "lib"))
        import review_runner as rr

        path = path.resolve()
        existing = next(parent for parent in path.parents if parent.is_dir())
        repo = rr.Repo.find(existing)
        slug = path.parent.name
        if path.parent.parent != repo.top / "specs" or not rr.SLUG_RE.fullmatch(slug):
            return
        spec = rr.Spec(repo, slug, "", "", "")
        rr.ensure_state(spec)
        owner = {
            "schema_version": 1,
            "session_sha256": hashlib.sha256(session.encode()).hexdigest(),
            "agent": agent,
            "updated": int(time.time()),
        }
        rr.atomic_write(spec.state / "session-owner.json", (json.dumps(owner) + "\n").encode())
    except Exception as exc:  # never deny an edit because of this record
        print(f"WARN: the spec owner was not recorded: {exc.__class__.__name__}", file=sys.stderr)


def check_commands(cmd: str, segments: list[list[str]], parse_ok: bool) -> tuple[str, str]:
    """Return (decision, reason) for a shell command string that one of the two readers has split into segments."""
    has_interpreter = any(
        bool(s) and is_interpreter_prog(os.path.basename(s[0])) for s in segments
    )
    has_subshell_syntax = "$(" in cmd or "`" in cmd
    has_redirect = any(bool(extract_redirect_targets(s)) for s in segments)
    all_segments_safe = bool(segments) and all(is_segment_backstop_safe(s) for s in segments)
    # Whole-command narrowing: skip IAC raw backstop ONLY when shlex parsed cleanly,
    # no interpreter/subshell/redirect exists, and EVERY segment in the command is safe.
    skip_iac_backstop = (
        parse_ok
        and not has_interpreter
        and not has_subshell_syntax
        and not has_redirect
        and all_segments_safe
    )
    if has_interpreter or has_subshell_syntax or not parse_ok:
        for rx, code in CLOUD_RAW_BACKSTOP_PATTERNS:
            if rx.search(cmd):
                return ("deny", f"{code}: hard safety rule matched")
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

        # 2. Plan-only IaC boundary (OpenTofu/Terraform/Terragrunt/Pulumi/CDKTF + docker/podman run)
        iac_status, iac_reason = check_iac_segment(prog, seg)
        if iac_status == "deny":
            return ("deny", iac_reason)
        is_safe_iac = iac_status == "allow_iac"

        # 2b. Fail-closed Cloud/K8s/Helm/Ansible/Docker-prune guardrails (Spec 015)
        cloud_status, cloud_reason = check_cloud_ops_segment(prog, seg)
        if cloud_status == "deny":
            return ("deny", cloud_reason)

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

        # 5b. Hook installation and forced review rounds
        ask_reason = check_human_gate_segment(seg) or ask_reason

        # 6. Raw backstop for non-read-only segments (skip_iac_backstop is whole-command scoped)
        seg_str = " ".join(seg)
        for rx, code in RAW_HARD_DENY_PATTERNS:
            if code == "IAC_APPLY_FORBIDDEN" and skip_iac_backstop:
                continue
            if rx.search(seg_str):
                return ("deny", f"{code}: hard safety rule matched")
        if not is_segment_cloud_backstop_safe(seg):
            for rx, code in CLOUD_RAW_BACKSTOP_PATTERNS:
                if rx.search(seg_str):
                    return ("deny", f"{code}: hard safety rule matched")

    if ask_reason:
        return ("ask", ask_reason)
    return ("allow", "")


def check_first(cmd: str) -> tuple[str, str]:
    """Decide with the first reader, the floor."""
    segments, parse_ok = split_shell_segments_checked(cmd)
    return check_commands(cmd, segments, parse_ok)


def check_second(cmd: str) -> tuple[str, str]:
    """Decide with the second reader. check_commands skips a cd before it looks at its redirections, so look here."""
    segments, parse_ok = read_lines(cmd)
    for seg in segments:
        if os.path.basename(seg[0]) in ("cd", "pushd"):
            for target in extract_redirect_targets(seg):
                if is_protected_path(target):
                    return ("deny", f"SELF_PROTECTION: redirecting output to protected path '{target}' is forbidden")
    return check_commands(cmd, segments, parse_ok)


def decide_after_error(cmd: str, exc: Exception) -> tuple[str, str]:
    for rx, code in (*RAW_HARD_DENY_PATTERNS, *CLOUD_RAW_BACKSTOP_PATTERNS):
        if rx.search(cmd):
            return ("deny", f"{code}: hard safety rule matched")
    return ("ask", f"HUMAN_AUTH_REQUIRED: the guard could not read this command ({exc.__class__.__name__})")


def evaluate_command(cmd: str) -> tuple[str, str]:
    """Return the stricter (decision, reason) of the two readers, and the one of the first reader when they are equal."""
    result = ("allow", "")
    for check in (check_first, check_second):
        try:
            found = check(cmd)
        except Exception as exc:
            found = decide_after_error(cmd, exc)
        if STRICTNESS[found[0]] > STRICTNESS[result[0]]:
            result = found
        if result[0] == "deny":
            break  # nothing is stricter, and an error or the time limit of the second reader must not change it
    return result


def stop_check(*_args: object) -> None:
    raise CheckTimeout


def decide_command(cmd: str) -> tuple[str, str]:
    """Evaluate cmd. When that needs too long, ask the human instead of ending without a decision."""
    previous = signal.signal(signal.SIGALRM, stop_check)
    signal.setitimer(signal.ITIMER_REAL, CHECK_SECONDS)
    try:
        result = evaluate_command(cmd)
        signal.setitimer(signal.ITIMER_REAL, 0)  # inside the try: the signal may still arrive here
    except CheckTimeout:
        result = ("ask", f"HUMAN_AUTH_REQUIRED: the guard reached its time limit of {CHECK_SECONDS:g} s on this command")
    signal.signal(signal.SIGALRM, previous)
    return result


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
        for rx, code in (*RAW_HARD_DENY_PATTERNS, *CLOUD_RAW_BACKSTOP_PATTERNS):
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
        decision, reason = decide_command(cmd_str)
        return emit(agent, decision, reason)

    if file_path and tool_name in FILE_EDIT_TOOLS:
        decision, reason = evaluate_file_edit(file_path, mode)
        if decision == "allow":
            session = str(data.get("conversationId") or data.get("session_id") or "")
            host = "antigravity" if agent == "antigravity" or "toolCall" in data else "claude"
            claim_spec(file_path, str(data.get("cwd") or ""), session, host)
        return emit(agent, decision, reason)

    return emit(agent, "allow")


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
