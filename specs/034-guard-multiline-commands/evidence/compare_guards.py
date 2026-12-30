#!/usr/bin/env python3
"""S34.4d: compare the decisions of two versions of the guard. The guard only reads the commands; nothing runs them.

Usage: compare_guards.py <baseline guard> <new guard>. Get the baseline with
git show 26a2132:hooks/pre-tool-guard.py > <file>.py (Python imports it, so it needs the suffix)
Exits 1 if a decision is weaker and its reference command does not explain it.
"""

import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE.parents[2] / "tests"))
import guard_multiline as table  # noqa: E402

RANK = {"allow": 0, "ask": 1, "deny": 2}
CLOUD = "kubectl delete pod x"

# Weaker decisions that S34.4d accepts: command -> the same simple command alone on one line
# (without keyword, wrapper of S34.3b, comment or heredoc). The baseline must give it the new decision.
REFERENCES = {
    "if grep -q -- --yolo f; then\n  echo y\nfi": "grep -q -- --yolo f",
    f"for x in 1; do echo {CLOUD}; done": f"echo {CLOUD}",
    f"if grep '{CLOUD}' f; then echo y; fi": f"grep '{CLOUD}' f",
    "env -u FOO grep -- --yolo f": "grep -- --yolo f",
    "./install.sh --with-hooks \\\n--dry-run": "./install.sh --with-hooks --dry-run",
    "kubectl apply -f k8s/ \\\n--dry-run=client": "kubectl apply -f k8s/ --dry-run=client",
}
# Samples of handoff.md that are not in the table of the tests. "@" stands for each gated command.
SAMPLES = [
    "env -iu FOO @", "su -c '@'", "find . -maxdepth 0 -exec @ \\;", "stdbuf -oL @", "setsid @", "sudo --user bob @",
    "echo a | xargs --max-args 1 @", 'echo "$(echo $(true); @)"', "true 2>&1\n@", "true && (@)", "echo $(\n@\n)", "{\n@\n}",
    "case a in\na) @ ;;\nesac", "f() { @; }; f", "function f { @; }; f", "echo '@'", "bash --norc -c '@'", "time -p @",
    "nohup @ &", "eval '@'", "cat > f <<'EOF'\nnever run @\nEOF", "cat > f <<'EOF'\ndon't run @\nEOF",
    "true # don't @", "echo x | @", "bash -x -c '@' name",
]
SINGLE = [
    CLOUD, "bash -m install.sh --with-hooks", "echo x >| hooks/pre-tool-guard.py", "echo x >& hooks/pre-tool-guard.py",
    "rm ';' hooks/pre-tool-guard.py", "ai-workflow sync-links 2>&1 --with-hooks", "env -C hooks rm pre-tool-guard.py",
    "echo 'tofu apply' | xargs env -S", "echo 'tofu apply' | xargs -I{} env -S '{}'", f"echo '{CLOUD}' | xargs env -S",
    "echo x | tee \\\n hooks/pre-tool-guard.py", "kubectl \\\n  delete pod x", "claude \\\n --yolo", "tofu plan 2>&1 |\n tee out",
]


def commands() -> list[str]:
    suites = [json.loads(line) for line in (HERE / "suite-commands.jsonl").read_text(encoding="utf-8").splitlines()]
    samples = [form.replace("@", gated) for form in SAMPLES for gated, _ in table.GATED.values()]
    return list(dict.fromkeys([*suites, *(case.command for case in table.cases()), *samples, *SINGLE, *REFERENCES]))


def main() -> int:
    old, new = (table.load(path) for path in sys.argv[1:3])
    stricter = accepted = failed = 0
    listed = commands()
    for command in listed:
        before, after = old.evaluate_command(command)[0], new.evaluate_command(command)[0]
        stricter += RANK[after] > RANK[before]
        if RANK[after] >= RANK[before]:
            continue
        reference = REFERENCES.get(command)
        if reference and old.evaluate_command(reference)[0] == after:
            accepted += 1
            print(f"accepted: {before} -> {after}: {command!r}; reference: {reference!r}")
        else:
            failed += 1
            print(f"WEAKER: {before} -> {after}: {command!r}")
    print(f"{len(listed)} commands: {stricter} stricter, {accepted} weaker and accepted, {failed} weaker and not accepted")
    return 1 if failed else 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: compare_guards.py <baseline guard> <new guard>")
    raise SystemExit(main())
