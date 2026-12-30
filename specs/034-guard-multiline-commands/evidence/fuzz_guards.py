"""Compare two guards on random commands and print the shortest ones that got weaker. Nothing is executed."""
import collections
import importlib.util
import random
import sys
import time


def load(path):
    s = importlib.util.spec_from_file_location("g", path)
    m = importlib.util.module_from_spec(s)
    s.loader.exec_module(m)
    return m


old, new = load(sys.argv[1]), load(sys.argv[2])
rng = random.Random(int(sys.argv[3]))
G = ["git push origin main", "rm hooks/pre-tool-guard.py", "rm pre-tool-guard.py", "ai-workflow sync-links --with-hooks",
     "to" + "fu apply", "kubectl delete pod x", "echo x > hooks/pre-tool-guard.py"]
F = ["true", "cd hooks", "cd ..", "cd /tmp", "echo a", "echo don't", "echo 'a b'", 'echo "x"', "echo 5\"", "# note", "# don't", "cat <<EOF", "cat <<'EOF'",
     "bash <<EOF", "EOF", "cat <<-A", "A", "cat <<< x", "echo $((1<<2))", "((x<<2))", "(", ")", "{", "}", "if true", "then", "fi", "do", "done",
     "echo $(date)", "echo `date`", "echo \\", "a\\'b", "$'a\\'b'", "x=1", "env A=1", "sudo", "xargs", "bash -c '", "'", "\"", "eval", "echo \"$(cat <<'EOF'", ")\"",
     "2>&1", "> f", "timeout 5", "bash -x", "[ a ]", "((", "))", "echo ${a#b}", "echo a#b", "grep x f"]
SEP = [" ", " ", "\n", "\n", "\n", " && ", "; ", " | ", " &&\n", "\n\n", " \\\n", " || "]
RANK = {"allow": 0, "ask": 1, "deny": 2}
count, weaker = 0, collections.defaultdict(list)
end = time.time() + 40
while time.time() < end:
    parts = [rng.choice(F) for _ in range(rng.randint(1, 6))]
    g = rng.choice(G)
    parts.insert(rng.randint(0, len(parts)), g)
    c = parts[0]
    for p in parts[1:]:
        c += rng.choice(SEP) + p
    count += 1
    a, b = old.evaluate_command(c)[0], new.evaluate_command(c)[0]
    if RANK[b] < RANK[a]:
        weaker[(g, a, b)].append(c)
print(count, "commands,", sum(map(len, weaker.values())), "weaker")
for k, v in weaker.items():
    print("==", k, len(v))
    for c in sorted(v, key=len)[:7]:
        print("   ", repr(c))
import os
HARMLESS={"echo","cat","grep","cd"}
rest=[]
for (g,a,b),v in weaker.items():
    key=g.split()[0]
    for c in v:
        segs=[s for s in new.split_shell_segments(c) if any(key==w or key in w.split() for w in s)]
        if not segs or any(os.path.basename(s[0]) not in HARMLESS for s in segs): rest.append((c,segs))
print("not explained:",len(rest))
for c,s in sorted(rest,key=lambda r:len(r[0]))[:14]: print("  ",repr(c),"\n      ",s)
