#!/usr/bin/env python3
"""Deterministic anti-slopsquatting / typosquatting dependency checker (Spec 006 / S6.6)."""

from __future__ import annotations

import sys

POPULAR_PACKAGES: dict[str, set[str]] = {
    "pypi": {
        "requests", "fastapi", "uvicorn", "pydantic", "pytest", "sqlalchemy",
        "numpy", "pandas", "django", "flask", "httpx", "click", "typer",
        "cryptography", "pyyaml", "boto3", "celery", "redis", "alembic", "ruff",
    },
    "npm": {
        "react", "react-dom", "react-native", "next", "express", "typescript",
        "eslint", "prettier", "vitest", "jest", "axios", "zod", "prisma",
        "lodash", "tailwindcss", "vite", "fastify", "playwright", "biome",
    },
    "go": {
        "github.com/gin-gonic/gin", "github.com/gofiber/fiber",
        "github.com/stretchr/testify", "github.com/spf13/cobra",
        "go.uber.org/zap", "github.com/jackc/pgx",
    },
}


def levenshtein(a: str, b: str) -> int:
    if len(a) < len(b):
        a, b = b, a
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, start=1):
        curr = [i]
        for j, cb in enumerate(b, start=1):
            curr.append(min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = curr
    return prev[-1]


def main(argv: list[str]) -> int:
    ecosystem = "pypi"
    pkgs: list[str] = []
    i = 0
    while i < len(argv):
        if argv[i] == "--ecosystem" and i + 1 < len(argv):
            ecosystem = argv[i + 1].lower()
            i += 2
        elif not argv[i].startswith("-"):
            pkgs.append(argv[i].strip().lower())
            i += 1
        else:
            print("Usage: check_dep_typosquat.py --ecosystem <pypi|npm|go> <pkg>...", file=sys.stderr)
            return 2

    if ecosystem not in POPULAR_PACKAGES or not pkgs:
        print("USAGE_ERROR: specify --ecosystem <pypi|npm|go> and at least one package name", file=sys.stderr)
        return 2

    known = POPULAR_PACKAGES[ecosystem]
    suspects: list[str] = []
    for pkg in pkgs:
        if pkg in known:
            continue
        for popular in sorted(known):
            dist = levenshtein(pkg, popular)
            max_dist = 1 if min(len(pkg), len(popular)) <= 4 else 2
            if 1 <= dist <= max_dist:
                suspects.append(f"TYPOSQUAT_SUSPECT: '{pkg}' is close to '{popular}' (edit-distance {dist}, {ecosystem})")
                break

    if suspects:
        for s in suspects:
            print(s, file=sys.stderr)
        return 1

    print(f"PASS: {len(pkgs)} package(s) passed offline typosquat check ({ecosystem})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
