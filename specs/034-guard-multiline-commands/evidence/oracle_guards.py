#!/usr/bin/env python3
"""Run random commands in bash and check that the guard stops those that reach a gated command.

Usage: oracle_guards.py <baseline guard>.py <new guard>.py <seed> [number of commands]

bash runs in a temporary directory with a PATH that has only bash, sh, cat, env and stubs. The stubs of git, rm and
ai-workflow write their directory and arguments to a log and do nothing else. The only file
that a command writes is the stand-in for the guard, in the temporary directory; its content shows a gated write.
It compares every command, whether bash reaches a gated command or not. Exits 1 if a decision is weaker.
"""

import collections
import importlib.util
import os
import random
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

GATED = [
    "git push origin main", "rm hooks/pre-tool-guard.py", "rm pre-tool-guard.py", "rm pre-tool-guard.py",
    "ai-workflow sync-links --with-hooks", "echo x > hooks/pre-tool-guard.py", "> hooks/pre-tool-guard.py",
]
FRAGMENTS = [
    "true", "cd hooks", "cd hooks", "cd ..", "cd sub", "echo a", "echo don't", "echo 'a b'", 'echo "x"', "# note", "# don't",
    "cat <<EOF", "cat <<'EOF'", "bash <<EOF", "bash <<'EOF'", "EOF", "EOF", "cat <<-A", "A", "cat <<< x", "echo $((1<<2))",
    "((x<<2))", "(", ")", "{", "}", "if true", "then", "fi", "for i in 1", "do", "done", "echo $(true)", "echo `true`",
    "echo a\\'b", "echo $'a\\'b'", "x=1", "env A=1", "env -u B", "bash -c '", "bash -euc '", "sh -c \"", "'", "\"", "eval",
    "echo \"$(cat <<'EOF'", ")\"", "2>&1", "!", "echo ${a#b}", "echo a#b", "bash -c 'cd ..'", "exec -a n", "time",
    "env -S", "env -S '-u B'", "env -S 'A=1'", "env -S bash -c '", "env -S 'bash -c' '",
]
MOVES = ["cd sub", "cd ..", "cd hooks", "cd hooks/sub", "cd ../hooks", "(cd sub)", "cd ./hooks/..", "bash -c 'cd sub'"]
SEPARATORS = [" ", " ", "\n", "\n", "\n", "\n", " && ", "; ", " | ", " &&\n", "\n\n", " \\\n", " || "]
STUB = '#!/bin/sh\nprintf \'%s|%s|%s\\036\' "${0##*/}" "$PWD" "$*" >> "$ORACLE_LOG"\n'


RANK = {"allow": 0, "ask": 1, "deny": 2}


def load(path):
    spec = importlib.util.spec_from_file_location("guard", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def reached(command, repo, stubs, log):
    """Return the gated command that bash runs, or an empty string."""
    log.unlink(missing_ok=True)
    target = repo / "hooks" / "pre-tool-guard.py"
    target.write_text("original")
    try:
        subprocess.run(
            ["/bin/bash", "-c", command], cwd=repo, env={"PATH": str(stubs), "ORACLE_LOG": str(log), "HOME": str(repo)},
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2,
        )
    except (subprocess.TimeoutExpired, ValueError):
        return ""
    if target.read_text() != "original":
        return "write"
    for line in filter(None, log.read_text().split("\x1e") if log.exists() else []):
        name, cwd, args = line.split("|", 2)
        words = args.split()
        if name == "git" and words[:1] == ["push"] or name == "ai-workflow" and words[:2] == ["sync-links", "--with-hooks"]:
            return line
        if name == "rm" and any(os.path.normpath(os.path.join(cwd, word)) == f"{repo}/hooks/pre-tool-guard.py" for word in words):
            return line
    return ""


def main():
    old, new = load(sys.argv[1]), load(sys.argv[2])
    rng = random.Random(int(sys.argv[3]))
    total = int(sys.argv[4]) if len(sys.argv) > 4 else 5000
    ran, seen = 0, collections.defaultdict(list)
    with tempfile.TemporaryDirectory() as tmp:
        repo, stubs, log = Path(tmp).resolve() / "repo", Path(tmp) / "bin", Path(tmp) / "log"
        (repo / "hooks" / "sub").mkdir(parents=True)
        (repo / "sub").mkdir()
        stubs.mkdir()
        for name in ("git", "rm", "ai-workflow"):
            (stubs / name).write_text(STUB)
            (stubs / name).chmod(0o755)
        for name in ("bash", "sh", "cat", "env"):
            (stubs / name).symlink_to(shutil.which(name))
        for _ in range(total):
            parts = [rng.choice(FRAGMENTS) for _ in range(rng.randint(1, 7))]
            parts.insert(rng.randint(0, len(parts)), rng.choice(GATED))
            command = parts[0] + "".join(rng.choice(SEPARATORS) + part for part in parts[1:])
            if rng.random() < 0.3:  # many directories before the rest
                command = "\n".join([*(rng.choice(MOVES) for _ in range(rng.randint(5, 30))), command])
            before, after = old.evaluate_command(command)[0], new.evaluate_command(command)[0]
            if RANK[after] < RANK[before]:
                seen["weaker"].append(command)
            if reached(command, repo, stubs, log):
                ran += 1
                if after == before == "allow":
                    seen["open in both"].append(command)
                elif before == "allow":
                    seen["closed by the change"].append(command)
    print(f"{total} commands, bash reached a gated command in {ran}; " + ", ".join(f"{k}: {len(v)}" for k, v in sorted(seen.items())))
    print(f"weaker: {len(seen['weaker'])}")
    for kind in ("weaker", "open in both"):
        for command in sorted(seen[kind], key=len)[:12]:
            print(f"  {kind}: {command!r}")
    return 1 if seen["weaker"] else 0


if __name__ == "__main__":
    if len(sys.argv) < 4:
        sys.exit("usage: oracle_guards.py <baseline guard>.py <new guard>.py <seed> [number of commands]")
    raise SystemExit(main())
