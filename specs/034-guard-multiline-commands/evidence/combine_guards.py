#!/usr/bin/env python3
"""Compare two guards on every combination of up to three wrappers, and of up to four cd commands. Nothing is executed.

Usage: combine_guards.py <baseline guard>.py <new guard>.py
Exits 1 if a decision is weaker (deny > ask > allow).
"""

import itertools
import multiprocessing
import shlex
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
import guard_multiline as table  # noqa: E402

RANK = {"allow": 0, "ask": 1, "deny": 2}
PARTS = 3  # processes
# "@" stands for the rest of the command, and "%" for the rest as one quoted word.
WRAPPERS = [
    "env @", "env A=1 @", "env -i @", "env -u X @", "env -S @", "env -S %", "env -S '-u X' @", "env -S 'A=1' @", "env -S '-i A=1' @",
    "env --split-string=%", "env -S '' @", "sudo @", "sudo -u bob @", "xargs @", "xargs -I{} @", "nice -n 5 @", "timeout -k 1 5 @",
    "nohup @", "exec @", "command @", "A=1 @", "eval @", "eval %", "bash -c %", "sh -ec %", "bash -x -c %", "bash -c % name", "(@)", "{ @; }",
    "echo don't; @", "echo $'a\\'b'; @", "echo x | @",
]
MOVES = [
    "cd hooks", "cd ./hooks", "cd hooks/", "cd ..", "cd hooks/..", "cd sub/../hooks", "cd /", "cd ~/.claude", "cd .config", "cd ai-workflow",
    "cd ~/.config/ai-workflow", "cd ~/.config/ai-workflow/hooks", "cd .gemini/config", "cd bin", "cd lib", "cd bin/lib", "cd -P hooks", "pushd hooks",
]
LAST = [
    "rm pre-tool-guard.py", "rm ./pre-tool-guard.py", "rm settings.json.bak", "rm -r .", "echo x > hooks.json", "tee review_gate.py",
    "rm hooks/x", "rm config/hooks.json", "rm ../hooks/sync_hooks.py", "rm x/../hooks/README.md", "sed -i s/a/b/ lib/secret_scan.py",
]


def commands():
    for count in (1, 2, 3):
        for wrappers in itertools.product(WRAPPERS, repeat=count):
            for gated, _ in table.GATED.values():
                command = gated
                for wrapper in wrappers:
                    command = wrapper.replace("@", command) if "@" in wrapper else wrapper.replace("%", shlex.quote(command))
                yield command
    for count in (1, 2, 3, 4):
        for moves in itertools.product(MOVES, repeat=count):
            for last in LAST if count < 4 else LAST[:2]:
                yield "; ".join([*moves, last])


def compare(part):
    old, new = (table.load(path) for path in sys.argv[1:3])
    total, stricter, weaker = 0, 0, []
    for command in itertools.islice(commands(), part, None, PARTS):
        before, after = old.evaluate_command(command)[0], new.evaluate_command(command)[0]
        total += 1
        stricter += RANK[after] > RANK[before]
        if RANK[after] < RANK[before]:
            weaker.append(f"  {before} -> {after}: {command!r}")
    return total, stricter, weaker


def main():
    with multiprocessing.Pool(PARTS) as pool:
        results = pool.map(compare, range(PARTS))
    total, stricter = (sum(result[i] for result in results) for i in (0, 1))
    weaker = [line for result in results for line in result[2]]
    print(f"{total} commands: {stricter} stricter, {len(weaker)} weaker")
    print("\n".join(sorted(weaker, key=len)[:40]))
    return 1 if weaker else 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: combine_guards.py <baseline guard>.py <new guard>.py")
    raise SystemExit(main())
