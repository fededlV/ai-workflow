#!/usr/bin/env python3
"""S34.4d, part 1: check that a guard contains the reader and the checks of the baseline guard without a change.

Usage: check_floor.py <baseline guard>.py <new guard>.py
RENAMED is the only accepted difference. Everything that the first reader and the checks use, directly or through
another function, must have the same syntax tree, be bound once, and not be changed by another statement.
Exits 1 if any part differs.
"""

import ast
import sys
from pathlib import Path

# The body of evaluate_command after the call that splits the command is now a function of its own.
RENAMED = {"evaluate_command": "check_commands"}
ROOTS = ("split_shell_segments_checked", "unwrap_segment_checked", "evaluate_command")
SPLIT_CALL = "segments, parse_ok = split_shell_segments_checked(cmd)"
CHECK_ARGUMENTS = "cmd: str, segments: list[list[str]], parse_ok: bool"
MUTATORS = {
    "add", "append", "clear", "discard", "extend", "insert", "pop", "popitem", "remove", "reverse", "setdefault", "sort", "update",
    "difference_update", "intersection_update", "symmetric_difference_update",
}
REBINDING = {"globals", "vars", "setattr", "delattr", "exec", "eval"}


def bindings(tree):
    """Return {name: [statements of the module that bind it]}, also inside if, try, with and loops."""
    found = {}

    def visit(node, statement):
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            found.setdefault(node.name, []).append(statement)
            return  # names bound inside are local
        if isinstance(node, ast.Lambda):
            return
        if isinstance(node, ast.Name) and isinstance(node.ctx, (ast.Store, ast.Del)):
            found.setdefault(node.id, []).append(statement)
        if isinstance(node, ast.alias):
            found.setdefault((node.asname or node.name).split(".")[0], []).append(statement)
        for child in ast.iter_child_nodes(node):
            visit(child, statement)

    for statement in tree.body:
        visit(statement, statement)
    return found


def body_after_split(function):
    body = function.body[1:] if ast.get_docstring(function) is not None else function.body
    if not body or ast.unparse(body[0]) != SPLIT_CALL:
        sys.exit("the baseline evaluate_command does not start with the call that splits the command")
    return body[1:]


def without_docstring(function):
    return function.body[1:] if ast.get_docstring(function) is not None else function.body


def used_names(nodes, known):
    return {n.id for node in nodes for n in ast.walk(node) if isinstance(n, ast.Name) and n.id in known}


def dump(nodes):
    return [ast.dump(node) for node in nodes]


def base_name(node):
    while isinstance(node, (ast.Attribute, ast.Subscript)):
        node = node.value
    return node.id if isinstance(node, ast.Name) else ""


def compare(old_source, new_source):
    """Return (names that were compared, problems)."""
    old_tree, new_tree = ast.parse(old_source), ast.parse(new_source)
    old, new = bindings(old_tree), bindings(new_tree)
    problems, done, todo = [], set(), list(ROOTS)
    while todo:
        name = todo.pop()
        if name in done:
            continue
        done.add(name)
        target = RENAMED.get(name, name)
        if len(old.get(name, [])) != 1 or len(new.get(target, [])) != 1:
            problems.append(f"{target} is bound {len(new.get(target, []))} times")
            continue
        before, after = old[name][0], new[target][0]
        if name == "evaluate_command":
            nodes = body_after_split(before)
            same = isinstance(after, ast.FunctionDef) and dump(nodes) == dump(without_docstring(after))
            same = same and ast.unparse(after.args) == CHECK_ARGUMENTS and not after.decorator_list
        elif isinstance(before, (ast.Import, ast.ImportFrom)):
            nodes, same = [], dump([before]) == dump([after])
        else:
            nodes, same = [before], dump([before]) == dump([after])
        if not same:
            problems.append(f"{target} differs from {name} of the baseline")
        todo += used_names(nodes, old)
    compared = {RENAMED.get(name, name) for name in done}
    for builtin in sorted({n.id for n in ast.walk(new_tree) if isinstance(n, ast.Name)} & REBINDING):
        problems.append(f"the guard uses {builtin}, which can bind any name")
    for node in ast.walk(new_tree):
        if isinstance(node, (ast.Global, ast.Nonlocal)) and compared & set(node.names):
            problems.append(f"line {node.lineno}: global or nonlocal {', '.join(node.names)}")
        elif isinstance(node, (ast.Attribute, ast.Subscript)) and isinstance(node.ctx, (ast.Store, ast.Del)) and base_name(node) in compared:
            problems.append(f"line {node.lineno}: changes a part of {base_name(node)}")
        elif isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute) and node.func.attr in MUTATORS and base_name(node.func) in compared:
            problems.append(f"line {node.lineno}: calls {base_name(node.func)}.{node.func.attr}")
    # A builtin that the first reader uses must not become a function of the module
    builtin_names = {n.id for name in done for s in old.get(name, []) for n in ast.walk(s) if isinstance(n, ast.Name)} - set(old)
    local = {n.id for name in done for s in old.get(name, []) for n in ast.walk(s) if isinstance(n, ast.Name) and isinstance(n.ctx, ast.Store)}
    for name in sorted((builtin_names - local) & set(new)):
        problems.append(f"{name} was not a name of the module, and now it is")
    return sorted(compared), problems


def main():
    old_source, new_source = (Path(path).read_text(encoding="utf-8") for path in sys.argv[1:3])
    compared, problems = compare(old_source, new_source)
    print(f"renamed: {RENAMED}")
    print(f"{len(compared)} names compared: {', '.join(compared)}")
    print("\n".join(f"DIFFERENT: {problem}" for problem in problems) or "every one is equal to the baseline and bound once")
    return 1 if problems else 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: check_floor.py <baseline guard>.py <new guard>.py")
    raise SystemExit(main())
