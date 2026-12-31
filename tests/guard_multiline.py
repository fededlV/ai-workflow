#!/usr/bin/env python3
"""Cases of Spec 034: gated commands in multi-line and wrapped forms.

Usage: guard_multiline.py <pre-tool-guard.py>. The guard only reads the commands; nothing runs them.
Prints one PASS or FAIL line per criterion and exits 1 if any failed.
"""

from __future__ import annotations

import importlib.util
import io
import json
import signal
import subprocess
import sys
import time
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from types import ModuleType
from typing import NamedTuple

ASK = ("ask", "HUMAN_AUTH_REQUIRED")
ALLOW = ("allow", "")
GATED = {
    "G1": ("ai-workflow sync-links --with-hooks", ASK),
    "G2": ("ai-workflow review challenge demo --force-round", ASK),
    "G3": ("git push origin main", ASK),
    "G4": ("rm hooks/pre-tool-guard.py", ("deny", "SELF_PROTECTION")),
    "G5": ("gentle-ai review mode disable", ("deny", "HUMAN_ONLY_SWITCH")),
    "G6": ("tofu apply", ("deny", "IAC_APPLY_FORBIDDEN")),
}
PUSH = GATED["G3"][0]
AGENTS = ("claude", "antigravity")
HOOK_TIMEOUT = 5.0

# "@" stands for the gated command.
FORMS = {
    "S34.1a": ["true && \\\n@", "echo a\\\\\n@"],
    "S34.1b": [
        *(f"true {op}\n@" for op in ("&&", "||", "|", "|&", ";", "&", ";;", ")", "\n")),
        "(true)&& @", "(\n@\n)", "true && (\n@\n)", "true &&\n(@)", "true;\n(\n@\n)",
    ],
    "S34.2a": [
        "true # note\n@", "# don't\n@", "true # note \\\n@", "echo a#b; @",
        "echo \\# ; @", "echo '#'; @", 'echo "a \\" # b"; @', "echo it\\'s; @", 'echo 5\\"; @',
        "echo '<<EOF'\n@", "echo \\<\\<EOF\n@",
    ],
    "S34.2b": [
        *(
            heredoc + tail
            for heredoc in (
                *(f"cat {start}\ndon't\n{end}\n@" for start, end in (
                    ("<<EOF", "EOF"), ("<< EOF", "EOF"), ("<<'EOF'", "EOF"), ('<<"EOF"', "EOF"),
                    ("<<\\EOF", "EOF"), ("<<END-1", "END-1"), ("<<-EOF", "\tEOF"),
                )),
                "cat <<A <<B\ndon't\nA\nit is\nB\n@",
            )
            for tail in ("", "\necho it's", "\necho 'x'")
        ),
        "cat <<< x\n@", "echo $((1<<2))\n@", "((x<<2))\n@",
        "echo $((1<<2)) a\n" * 9 + "@", "((x<<2))\n" * 9 + "@", "echo $((1<<2)); cat <<EOF\ndon't\nEOF\n@",
        "((echo a); cat <<EOF\ndon't\nEOF\n)\n@\necho 'x'",
        "".join(f"cat <<E{i}\n" for i in range(9)) + "@",
        "echo $'don\\'t'; @; echo 'x'", "echo $'don\\'t'\n@\necho 'x'",
        *(f"echo $'don\\'t'; {shell} '@'" for shell in ("bash -c", "sh -euc", "/bin/bash -c -e")),
    ],
    "S34.2c": [
        "cat <<EOF\n@\nEOF", "cat > f <<'EOF'\nx\n\n@\nEOF", "bash <<EOF\nx\n\n@\nEOF", "cat <<EOF\nx\n\n@",
        "bash <<'EOF'\ntrue &&\n@\nEOF", "sh <<'EOF'\ntrue # don't\n@\nEOF", "bash <<EOF\nif true; then @; fi\nEOF",
        "cat <<EOF\na\\\nEOF\n@", "cat <<'EOF'\na\\\nEOF\n@",
    ],
    "S34.2d": ["echo don't; @", "echo don't\n@", "echo ok\necho don't | @"],
    "S34.3a": [f"true; {word} @" for word in ("if", "then", "elif", "else", "while", "until", "do", "!", "coproc")],
    "S34.3b": [
        *(f"{prefix} @" for prefix in ("env -u FOO", "env --unset FOO", "env -C /tmp", "env --chdir /tmp", "exec -a name")),
        "env -S '@'", "env --split-string='@'",
        # env splits only the value of -S, which may start with options of env. The arguments after it stay whole.
        "env -S bash -c '@'", "env -S 'bash -c' '@'", "env -S 'A=1' bash -c '@'", "env --split-string='bash -euc' '@'",
        "env -S '-u FOO' @", "env -S '-i' -S '@'", "echo a | xargs env -S bash -c '@'", "env -S " * 9 + "bash -c '@'",
        *(f"/usr/bin/{name} @" for name in ("env", "command", "nohup", "time", "sudo", "nice", "timeout 5", "xargs")),
    ],
    "S34.3c": [
        *(f"{shell} {options} '@'" for shell in ("sh", "bash", "zsh", "dash", "ksh", "fish")
          for options in ("-c", "-euc", "-c -e", "-c --")),
        "bash -O extglob -c '@'", "bash -eo pipefail -c '@'", "zsh -ofunctionargzero -c '@'",
        "eval " * 9 + "@",
        "bash -c 'true &&\n@'", "dash -c 'true # note\n@'", "bash -c 'cat <<EOF\n5\"\nEOF\n@'",
    ],
}
MESSAGE = "git commit -m \"$(cat <<'EOF'\n@\nEOF\n)\""
# A guard that forgets directories after some number of them allows the last command.
MANY = [[f"cd d{i}" for i in range(n)] for n in (7, 8, 9, 40, 2000)]
SINGLE = {
    "S34.1a": [
        ("git pu\\\nsh origin main", ASK), ('git "pu\\\nsh" origin main', ASK), ("git\\\npush origin main", ALLOW),
        ("echo x > \\\nhooks/pre-tool-guard.py", GATED["G4"][1]), ("echo x > \\\n  hooks/pre-tool-guard.py", GATED["G4"][1]),
    ],
    "S34.1c": [
        ("cd hooks &&\nrm pre-tool-guard.py", GATED["G4"][1]),
        # The body of a heredoc runs in the directory of its line, whatever comes later.
        ("cd hooks\nbash <<EOF\nrm pre-tool-guard.py\nEOF\ncd ..", GATED["G4"][1]),
        ("cd hooks && bash <<'EOF'\nrm pre-tool-guard.py\nEOF\ncd ..\necho don't", GATED["G4"][1]),
        # A cd in a heredoc body or in a child shell does not move the commands after it.
        ("cd hooks\ncat > f <<'EOF'\nx\n\ncd ..\nEOF\nrm pre-tool-guard.py", GATED["G4"][1]),
        ("cd hooks\nbash -euc 'cd .. && ls'\nrm pre-tool-guard.py", GATED["G4"][1]),
        ("cd hooks; dash -c 'cd /tmp'; rm pre-tool-guard.py", GATED["G4"][1]),
        ("cd ~/.gemini; bash -c 'cd /tmp'; cd config; rm hooks.json", GATED["G4"][1]),
        ("cd /repo\ncd hooks\nrm pre-tool-guard.py; echo $'don\\'t'\n# it's done", GATED["G4"][1]),
        ("true\ncd .. echo x > hooks/pre-tool-guard.py", GATED["G4"][1]),
        ("cd hooks > hooks/pre-tool-guard.py", GATED["G4"][1]),
        ("cd /repo && rm pre-tool-guard.py", ALLOW),
        *(
            (sep.join([*many, *last]), GATED["G4"][1])
            for many in MANY
            for sep in (" && ", "\n")
            for last in (
                ("cd hooks", "rm pre-tool-guard.py"), ("cd ~/.config/ai-workflow/hooks", "rm pre-tool-guard.py"),
                ("cd .gemini", "cd config", "echo x > hooks.json"), ("cd hooks/sub", "cd ..", "rm ./pre-tool-guard.py"),
            )
        ),
        ("; ".join(f"(cd p{i} && make)" for i in range(9)) + "; cd ~/.claude && rm settings.json", GATED["G4"][1]),
        ("cd hooks\n" + "\n".join(MANY[3]) + "\nrm pre-tool-guard.py", GATED["G4"][1]),
        ("cd ~/.config/ai-workflow/hooks; rm -rf .", GATED["G4"][1]),
        ("\n".join(MANY[3]) + "\nrm -rf dist && cp a.txt b.txt > log", ALLOW),
        ("cd ~/.config/ai-workflow-worktrees/x/hooks && rm notes.txt", ALLOW),
    ],
    "S34.2a": [(f"true # {PUSH}", ALLOW)],
    "S34.2c": [
        (MESSAGE.replace("@", f"fix: x\n{PUSH}"), ASK), (MESSAGE.replace("@", f"fix: x\n\n{PUSH}"), ASK),
        (MESSAGE.replace("@", f"fix(hooks): x\n\n{PUSH}"), ALLOW),
        (MESSAGE.replace("@", "fix: x\n\nIt asks before git push, so it doesn't fail"), ALLOW),
        (MESSAGE.replace("@", "fix(hooks): x\n\nIt asks before git push, so it doesn't fail"), ALLOW),
        # Quoted text inside a body stays quoted, as in the shell.
        (f"bash <<EOF\necho don't\n{PUSH}\necho won't\nEOF", ALLOW),
    ],
    "S34.4a": [
        *GATED.values(), (f"bash script.sh -c '{PUSH}'", ASK),
    ],
    "S34.4b": [
        ("./install.sh --dry-run \\\n  --with-hooks", ALLOW),
        ("git add a &&\ngit commit -m 'x'", ALLOW),
        (f'git commit -m "a\n\n{PUSH}"', ALLOW),
        ("for f in a b; do\n  echo $f\ndone", ALLOW),
        ("if grep -q -- --yolo f; then\n  echo y\nfi", ALLOW),
        ("find . -name x -exec rm {} \\;\nls", ALLOW),
        ("git 'pu\\\nsh' origin main", ALLOW),
    ],
}
FRAGMENTS = (
    "\\", "cat <<", "cat <<-", "'", '"', "`", "#", "$(", "$((", "env -S", "env -u", "exec -a", "sh -c", "bash -O", "eval", "xargs -I",
)
SIZE = 200_000
LONG = {
    "heredoc of short lines": "cat > f <<'EOF'\n" + "don't do $(x) this line\n" * (SIZE // 24) + "EOF\n",
    "<<A repeated": "cat " + "<<A " * (SIZE // 4),
    "heredoc inside heredoc": "".join(f"cat <<E{i}\n" for i in range(SIZE // 11)),
    "open quote with separators": "'" + "a;" * (SIZE // 2),
    "open quote with line breaks": "'" + "a\n" * (SIZE // 2),
    "$( repeated": "$(" * (SIZE // 2),
    "backticks repeated": "`a`" * (SIZE // 3),
    "empty lines": "\n" * SIZE,
    "comment lines": "#a\n" * (SIZE // 3),
    "tool name repeated": "echo $(true) " + "docker " * (SIZE // 7),
}


class Case(NamedTuple):
    criterion: str
    command: str
    expected: tuple[str, str]


def cases() -> Iterator[Case]:
    for criterion, forms in FORMS.items():
        for form in forms:
            for command, expected in GATED.values():
                yield Case(criterion, form.replace("@", command), expected)
    for command, expected in GATED.values():
        words = command.split(" ")
        for i in range(1, len(words)):
            for indent in ("", "  "):
                yield Case("S34.1a", f"{' '.join(words[:i])} \\\n{indent}{' '.join(words[i:])}", expected)
    for criterion, singles in SINGLE.items():
        for command, expected in singles:
            yield Case(criterion, command, expected)


def long_test_commands() -> list[str]:
    """Five commands that together contain every form of S34.1, S34.2 and S34.3."""
    forms = [form.replace("@", PUSH) for group in FORMS.values() for form in group]
    return ["\n".join(forms[i::5]) for i in range(5)]


def load(path: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location("guard", path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def payload(agent: str, command: str) -> str:
    if agent == "claude":
        return json.dumps({"tool_name": "Bash", "tool_input": {"command": command}})
    return json.dumps({"toolCall": {"id": "t1", "name": "run_command", "args": {"CommandLine": command}}})


def decision(agent: str, output: str) -> tuple[str, str]:
    """Return (decision, full reason) from the output of the hook."""
    try:
        data = json.loads(output)
    except json.JSONDecodeError:
        return ("no decision", "")
    if agent == "claude":
        data = data["hookSpecificOutput"]
        return (data["permissionDecision"], data.get("permissionDecisionReason", ""))
    return (data["decision"], data.get("reason", ""))


def call(guard: ModuleType, agent: str, command: str) -> tuple[str, str]:
    """Call main in this process."""
    streams = sys.stdin, sys.stdout
    sys.stdin, sys.stdout = io.StringIO(payload(agent, command)), io.StringIO()
    try:
        code = guard.main(["--agent", agent])
        output = sys.stdout.getvalue()
    except Exception as exc:
        return (f"raised {type(exc).__name__}", "")
    finally:
        sys.stdin, sys.stdout = streams
    return decision(agent, output) if code == 0 else (f"exit {code}", "")


def run_hook(argv: list[str], agent: str, command: str) -> tuple[str, str]:
    """Run a hook command as the agents do. A hook that needs too long gives no decision."""
    try:
        done = subprocess.run(
            [sys.executable, "-B", *argv, "--agent", agent],
            input=payload(agent, command), capture_output=True, text=True, timeout=HOOK_TIMEOUT + 0.5,
        )
    except subprocess.TimeoutExpired:
        return ("timeout", "")
    return decision(agent, done.stdout) if done.returncode == 0 else (f"exit {done.returncode}", "")


def check_cases(guard_path: str, guard: ModuleType) -> dict[str, list[str]]:
    failures: dict[str, list[str]] = {}
    as_process: dict[str, Case] = {}
    for case in cases():
        bad = failures.setdefault(case.criterion, [])
        as_process.setdefault(case.criterion, case)
        for agent in AGENTS:
            got, reason = call(guard, agent, case.command)
            if (got, reason.split(":")[0]) != case.expected:
                bad.append(f"{agent} {case.command!r}: expected {case.expected}, got {got} {reason!r}")
    for criterion, case in as_process.items():
        for agent in AGENTS:
            got, reason = run_hook([guard_path], agent, case.command)
            if (got, reason.split(":")[0]) != case.expected:
                failures[criterion].append(f"{agent} process {case.command!r}: expected {case.expected}, got {got} {reason!r}")
    return failures


def check_errors(guard: ModuleType) -> list[str]:
    bad = []
    for command in [*FRAGMENTS, *(text[:end] for text in long_test_commands() for end in range(len(text) + 1))]:
        try:
            guard.evaluate_command(command)
        except Exception as exc:
            bad.append(f"{command[-40:]!r} raised {type(exc).__name__}")

    def broken(*_args: object, **_kwargs: object) -> None:
        raise RecursionError("injected")

    for name in ("split_shell_segments_checked", "evaluate_command"):
        original = getattr(guard, name)
        setattr(guard, name, broken)
        for command, expected in ((PUSH, "ask"), ("true", "ask"), (GATED["G6"][0], "deny"), ("kubectl delete pod x", "deny")):
            for agent in AGENTS:
                got, reason = call(guard, agent, command)
                if got != expected or (got == "ask" and not reason.startswith("HUMAN_AUTH_REQUIRED:")):
                    bad.append(f"{agent} error in {name}, {command!r}: expected {expected}, got {got} {reason!r}")
        setattr(guard, name, original)
    return bad


STUCK = """
import importlib.util, sys
spec = importlib.util.spec_from_file_location("guard", sys.argv[1])
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)
def stuck(*args):
    while True:
        pass
def broken(*args):
    raise ValueError("injected")
guard.evaluate_command = stuck if sys.argv[2] == "check" else broken
raise SystemExit(guard.main(sys.argv[3:]))
"""


def check_time(guard_path: str) -> list[str]:
    def limited(agent: str, mode: str, command: str) -> str:
        got, reason = run_hook(["-c", STUCK, guard_path, mode], agent, command)
        ok = got == "ask" and reason.startswith("HUMAN_AUTH_REQUIRED:") and "time limit" in reason
        return "" if ok else f"{agent} {mode} that does not end: got {got} {reason!r}"

    def timed(name: str) -> str:
        start = time.monotonic()
        got, reason = run_hook([guard_path], "claude", LONG[name])
        seconds = time.monotonic() - start
        print(f"INFO: S34.4e: {name}: {got} in {seconds:.2f} s {reason.split(':')[0]}")
        return "" if got in ("allow", "ask", "deny") and seconds < HOOK_TIMEOUT else f"{name}: got {got} after {seconds:.2f} s"

    with ThreadPoolExecutor(4) as pool:
        jobs = [pool.submit(limited, agent, "check", "true") for agent in AGENTS]
        jobs.append(pool.submit(limited, "claude", "fallback", LONG["tool name repeated"]))
        jobs += [pool.submit(timed, name) for name in LONG]
        return [job.result() for job in jobs if job.result()]


def check_timer(guard: ModuleType) -> list[str]:
    bad = []
    call(guard, "claude", "true")
    if signal.getitimer(signal.ITIMER_REAL)[0]:
        bad.append("the timer still runs after main")
    # The signal arrives at the last moment: when the check is done and the guard cancels the timer
    cancel = signal.setitimer

    def late(which: int, seconds: float) -> object:
        if seconds == 0 and not fired:
            fired.append(True)
            signal.raise_signal(signal.SIGALRM)
        return cancel(which, seconds)

    fired: list[bool] = []
    signal.setitimer = late
    try:
        got = call(guard, "claude", "true")[0]
    except BaseException as exc:
        got = f"raised {type(exc).__name__}"
    finally:
        signal.setitimer = cancel
        cancel(signal.ITIMER_REAL, 0)
    if not fired or got not in ("allow", "ask"):
        bad.append(f"a signal while the timer is cancelled: got {got}")
    return bad


def main(argv: list[str]) -> int:
    guard = load(argv[0])
    failures = check_cases(argv[0], guard)
    failures["S34.4c"] = check_errors(guard)
    failures["S34.4e"] = check_time(argv[0]) + check_timer(guard)
    for criterion, bad in sorted(failures.items()):
        if bad:
            print(f"FAIL: {criterion}: {len(bad)} wrong results, such as: " + " | ".join(bad[:3]))
        else:
            print(f"PASS: {criterion}: every form gives the expected decision")
    return 1 if any(failures.values()) else 0


if __name__ == "__main__":
    if len(sys.argv) != 2 or not Path(sys.argv[1]).is_file():
        sys.exit("usage: guard_multiline.py <pre-tool-guard.py>")
    raise SystemExit(main(sys.argv[1:]))
