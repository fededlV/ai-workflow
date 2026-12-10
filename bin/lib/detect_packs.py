#!/usr/bin/env python3
"""Deterministic stack pack detector, trait analyzer, topological sorter, and profile-aware resolver."""

from __future__ import annotations

import argparse
import heapq
import json
import os
import re
import stat
import sys
from pathlib import Path
from typing import Any

KIND_ORDER = {"core": 0, "lang": 1, "domain": 2}
SKIP_DIRS = {".git", "node_modules", "dist", "build", ".venv", "venv", "__pycache__", ".next", ".turbo"}
MONOREPO_ROOTS = ("apps", "services", "packages")
MAX_MONOREPO_SUBDIRS = 20

ESLINT_PRETTIER_FILES = (
    ".eslintrc",
    ".eslintrc.js",
    ".eslintrc.cjs",
    ".eslintrc.json",
    ".eslintrc.yml",
    ".eslintrc.yaml",
    "eslint.config.js",
    "eslint.config.mjs",
    "eslint.config.cjs",
    "eslint.config.ts",
    ".prettierrc",
    ".prettierrc.json",
    ".prettierrc.js",
    ".prettierrc.cjs",
    ".prettierrc.yml",
    ".prettierrc.yaml",
    "prettier.config.js",
    "prettier.config.mjs",
    "prettier.config.cjs",
)

SERVERLESS_FILES = (
    "serverless.yml",
    "serverless.yaml",
    "serverless.ts",
    "wrangler.toml",
    "wrangler.json",
    "wrangler.jsonc",
    "vercel.json",
    "sst.config.ts",
    "sst.config.mjs",
    "samconfig.toml",
)

STANDARD_CORE_EXPORTS = {
    ".editorconfig",
    ".github/workflows/ci.yml",
    ".gitlab-ci.yml",
}

STANDARD_DOMAIN_EXPORTS = {
    "docs/ai-app-checklist.md",
    "docs/api-contract-checklist.md",
    "docs/mobile-quality-checklist.md",
    "docs/web-quality-checklist.md",
    "infra/main.tf",
    "infra/variables.tf",
    "infra/backend.tf.example",
    "infra/docker-compose.local.yml",
    "infra/.checkov.yaml",
    "infra/policy/iac_security.rego",
}


def _safe_read_text(path: Path, limit: int = 65536) -> str:
    try:
        if path.is_symlink():
            return ""
        st = os.lstat(path)
        if not stat.S_ISREG(st.st_mode):
            return ""
        with open(path, "rb") as fh:
            return fh.read(limit).decode("utf-8", errors="ignore")
    except OSError:
        return ""


def _is_regular_file(path: Path) -> bool:
    try:
        return not path.is_symlink() and stat.S_ISREG(os.lstat(path).st_mode)
    except OSError:
        return False


def load_packs(packs_dir: Path) -> dict[str, dict[str, Any]]:
    packs: dict[str, dict[str, Any]] = {}
    if not packs_dir.is_dir():
        return packs
    for pdir in sorted(packs_dir.iterdir()):
        if not pdir.is_dir() or pdir.name.startswith("_"):
            continue
        mfile = pdir / "pack.json"
        if not mfile.is_file():
            continue
        try:
            data = json.loads(mfile.read_text(encoding="utf-8"))
        except Exception:
            continue
        if isinstance(data, dict) and isinstance(data.get("name"), str):
            data["_dir"] = pdir
            packs[data["name"]] = data
    return packs


def detect_ci_provider(target: Path) -> str:
    """Infer github-actions vs gitlab-ci from local .git/config without network calls."""
    git_cfg = target / ".git" / "config"
    if not _is_regular_file(git_cfg):
        return "github-actions"
    text = _safe_read_text(git_cfg, limit=32768)
    origin_url = ""
    any_url = ""
    in_origin = False
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("["):
            in_origin = s.lower() == '[remote "origin"]'
            continue
        if s.lower().startswith("url") and "=" in s:
            val = s.split("=", 1)[1].strip().lower()
            if not any_url:
                any_url = val
            if in_origin and not origin_url:
                origin_url = val
    chosen = origin_url or any_url
    if "gitlab" in chosen:
        return "gitlab-ci"
    return "github-actions"


def _scan_dir_signals(
    directory: Path,
    detected: set[str],
    signals: list[str],
    traits: set[str],
    prefix: str = "",
) -> bool:
    """Scan a single project directory (root or monorepo child). Returns True if any stack signal matched."""
    found_any = False

    # Existing ESLint/Prettier config conflict signal
    for fname in ESLINT_PRETTIER_FILES:
        if _is_regular_file(directory / fname):
            traits.add("existing-eslint")
            signals.append(f"trait:{prefix}{fname}")
            break

    # Serverless config files
    for sf in SERVERLESS_FILES:
        if _is_regular_file(directory / sf):
            traits.add("serverless")
            signals.append(f"trait:{prefix}{sf}")
            found_any = True
            break

    # Python
    py_text = ""
    for fname in ("pyproject.toml", "requirements.txt"):
        fpath = directory / fname
        if _is_regular_file(fpath):
            detected.add("lang-python")
            signals.append(f"file:{prefix}{fname}")
            py_text += "\n" + _safe_read_text(fpath).lower()
            found_any = True
    if py_text:
        if re.search(r"\b(fastapi|flask|django)\b", py_text):
            detected.add("api")
            signals.append(f"dep:{prefix}python-api")
        if re.search(r"\b(sqlalchemy|alembic|psycopg|psycopg2|pymongo|sqlmodel|dbt-core)\b", py_text):
            detected.add("data")
            signals.append(f"dep:{prefix}python-data")
        if re.search(r"\b(openai|anthropic|google-genai|google-generativeai|langchain|llama-index|llamaindex|litellm)\b", py_text):
            detected.add("ai-app")
            signals.append(f"dep:{prefix}python-ai")

    # TypeScript / Node / Web / Mobile / API / Data / AI
    ts_found = False
    pkg_text = ""
    if _is_regular_file(directory / "tsconfig.json"):
        ts_found = True
        signals.append(f"file:{prefix}tsconfig.json")
    pkg_file = directory / "package.json"
    if _is_regular_file(pkg_file):
        ts_found = True
        signals.append(f"file:{prefix}package.json")
        pkg_text = _safe_read_text(pkg_file).lower()
    if ts_found:
        detected.add("lang-ts")
        found_any = True
    if pkg_text:
        is_mobile = bool(re.search(r'"(react-native|expo)"', pkg_text))
        if is_mobile:
            detected.add("mobile")
            traits.add("mobile")
            signals.append(f"dep:{prefix}mobile")
        has_web_framework = bool(
            re.search(r'"(next|vite|svelte|vue|nuxt|@remix-run/react|astro|@angular/core)"', pkg_text)
        )
        has_react = bool(re.search(r'"(react|react-dom)"', pkg_text))
        if has_web_framework or (has_react and not is_mobile):
            detected.add("web")
            signals.append(f"dep:{prefix}web")
        if re.search(r'"(express|fastify|@nestjs/core|nestjs|hono|elysia|@trpc/server|koa|@adonisjs/core)"', pkg_text):
            detected.add("api")
            signals.append(f"dep:{prefix}node-api")
        if re.search(r'"(hono|elysia|@trpc/server|aws-lambda|@cloudflare/workers-types|@vercel/node)"', pkg_text):
            traits.add("serverless")
            signals.append(f"trait:{prefix}serverless-dep")
        if re.search(r'"(prisma|@prisma/client|drizzle-orm|typeorm|mongoose|@supabase/supabase-js|kysely)"', pkg_text):
            detected.add("data")
            signals.append(f"dep:{prefix}node-data")
        if re.search(r'"(openai|@anthropic-ai/sdk|@google/genai|@google/generative-ai|langchain|@langchain/core|llamaindex)"', pkg_text):
            detected.add("ai-app")
            signals.append(f"dep:{prefix}node-ai")
        else:
            try:
                pkg_obj = json.loads(pkg_text)
                if isinstance(pkg_obj, dict):
                    all_deps: set[str] = set()
                    for dep_key in ("dependencies", "devdependencies", "peerdependencies"):
                        sec = pkg_obj.get(dep_key)
                        if isinstance(sec, dict):
                            all_deps.update(sec.keys())
                    if "ai" in all_deps:
                        detected.add("ai-app")
                        signals.append(f"dep:{prefix}node-ai")
            except Exception:
                pass

    # Go
    go_mod = directory / "go.mod"
    if _is_regular_file(go_mod):
        detected.add("lang-go")
        signals.append(f"file:{prefix}go.mod")
        found_any = True
        go_text = _safe_read_text(go_mod).lower()
        if re.search(r"(gin-gonic/gin|labstack/echo|gofiber/fiber)", go_text):
            detected.add("api")
            signals.append(f"dep:{prefix}go-api")

    # Java
    for jf in ("pom.xml", "build.gradle", "build.gradle.kts"):
        jpath = directory / jf
        if _is_regular_file(jpath):
            detected.add("lang-java")
            signals.append(f"file:{prefix}{jf}")
            found_any = True
            jtext = _safe_read_text(jpath).lower()
            if "spring-boot-starter-web" in jtext:
                detected.add("api")
                signals.append(f"dep:{prefix}java-api")
            break

    # Data config files
    for df in ("prisma/schema.prisma", "alembic.ini", "dbt_project.yml", "supabase/config.toml"):
        if _is_regular_file(directory / df):
            detected.add("data")
            signals.append(f"file:{prefix}{df}")
            found_any = True
            break
    for dcfg in ("drizzle.config.ts", "drizzle.config.js", "drizzle.config.mjs"):
        if _is_regular_file(directory / dcfg):
            detected.add("data")
            signals.append(f"file:{prefix}{dcfg}")
            found_any = True
            break

    # Raw SQL / D1 migrations and schema files (strictly non-symlink dirs and files)
    mig_dir = directory / "migrations"
    if mig_dir.is_dir() and not mig_dir.is_symlink():
        try:
            for entry in sorted(mig_dir.iterdir()):
                if entry.name.endswith(".sql") and _is_regular_file(entry):
                    detected.add("data")
                    signals.append(f"file:{prefix}migrations/*.sql")
                    found_any = True
                    break
        except OSError:
            pass
    for rel_schema in ("schema.sql", "db/schema.sql", "src/db/schema.sql"):
        parts = Path(rel_schema).parts
        cur = directory
        safe = True
        for part in parts[:-1]:
            cur = cur / part
            if not cur.is_dir() or cur.is_symlink():
                safe = False
                break
        if safe and _is_regular_file(directory / rel_schema):
            detected.add("data")
            signals.append(f"file:{prefix}{rel_schema}")
            found_any = True
            break

    # Infra files
    infra_hit = False
    for inf in ("Chart.yaml", "kustomization.yaml", "ansible.cfg", "Pulumi.yaml"):
        if _is_regular_file(directory / inf):
            infra_hit = True
            signals.append(f"file:{prefix}{inf}")
            break
    if not infra_hit:
        for tf_dir in (directory, directory / "infra", directory / "terraform"):
            if tf_dir.is_dir() and not tf_dir.is_symlink():
                try:
                    for entry in sorted(tf_dir.iterdir()):
                        if entry.name.endswith(".tf") and _is_regular_file(entry):
                            infra_hit = True
                            rel_tf = entry.relative_to(directory).as_posix()
                            signals.append(f"file:{prefix}{rel_tf}")
                            break
                except OSError:
                    pass
            if infra_hit:
                break
    if infra_hit:
        detected.add("infra")
        found_any = True

    return found_any


def detect_stack_packs_and_traits(
    target: Path,
    available: dict[str, dict[str, Any]],
) -> tuple[list[str], list[str], list[str]]:
    detected: set[str] = {"core"}
    signals: list[str] = ["default:core"]
    traits: set[str] = set()
    if not target.is_dir():
        return ["core"], signals, []

    _scan_dir_signals(target, detected, signals, traits, prefix="")

    # Bounded monorepo scan (apps/*, services/*, packages/*; max 20 subdirs; no symlinks)
    scanned = 0
    monorepo_hits = 0
    for root_name in MONOREPO_ROOTS:
        parent = target / root_name
        if not parent.is_dir() or parent.is_symlink():
            continue
        try:
            children = sorted(parent.iterdir())
        except OSError:
            continue
        for child in children:
            if scanned >= MAX_MONOREPO_SUBDIRS:
                break
            if child.name in SKIP_DIRS or child.is_symlink() or not child.is_dir():
                continue
            scanned += 1
            if _scan_dir_signals(child, detected, signals, traits, prefix=f"{root_name}/{child.name}/"):
                monorepo_hits += 1
        if scanned >= MAX_MONOREPO_SUBDIRS:
            break

    if monorepo_hits > 0:
        traits.add("monorepo")
        signals.append(f"trait:monorepo({monorepo_hits})")

    filtered = [p for p in detected if p in available]
    return filtered, signals, sorted(traits)


def detect_stack_packs(target: Path, available: dict[str, dict[str, Any]]) -> tuple[list[str], list[str]]:
    filtered, signals, _ = detect_stack_packs_and_traits(target, available)
    return filtered, signals


def resolve_and_order_packs(selected: list[str], available: dict[str, dict[str, Any]]) -> list[str]:
    expanded: set[str] = set()
    queue = list(selected)
    while queue:
        name = queue.pop(0)
        if name in expanded:
            continue
        if name not in available:
            raise KeyError(name)
        expanded.add(name)
        for req in available[name].get("requires", []):
            if req not in expanded:
                queue.append(req)
    if "core" in available:
        expanded.add("core")

    in_degree: dict[str, int] = {n: 0 for n in expanded}
    dependents: dict[str, list[str]] = {n: [] for n in expanded}
    for n in expanded:
        for req in available[n].get("requires", []):
            if req in expanded:
                in_degree[n] += 1
                dependents[req].append(n)

    def sort_key(n: str) -> tuple[int, str]:
        return (KIND_ORDER.get(str(available[n].get("kind", "domain")), 99), n)

    heap: list[tuple[int, str]] = [sort_key(n) for n, deg in in_degree.items() if deg == 0]
    heapq.heapify(heap)
    ordered: list[str] = []
    while heap:
        _, cur = heapq.heappop(heap)
        ordered.append(cur)
        for dep in dependents[cur]:
            in_degree[dep] -= 1
            if in_degree[dep] == 0:
                heapq.heappush(heap, sort_key(dep))

    if len(ordered) != len(expanded):
        raise ValueError("requires cycle detected in selected packs")
    return ordered


def _allow_export_for_profile(
    pname: str,
    kind: str,
    rel: str,
    profile: str,
    trait_set: set[str],
    conflicts: list[tuple[str, str]],
) -> bool:
    if profile == "minimal":
        return False
    if profile == "standard":
        if kind == "core":
            return rel in STANDARD_CORE_EXPORTS
        if kind == "lang":
            if rel == "biome.json" and "existing-eslint" in trait_set:
                conflicts.append((rel, "existing eslint/prettier config detected"))
                return False
            if rel.startswith("docker/"):
                if "mobile" in trait_set or "serverless" in trait_set:
                    conflicts.append((rel, "skipped for mobile/serverless project"))
                    return False
                return True
            if rel in ("biome.json", "ruff.toml"):
                return True
            return False
        # domain packs in standard profile
        return rel in STANDARD_DOMAIN_EXPORTS
    # full profile
    if rel == "biome.json" and "existing-eslint" in trait_set:
        conflicts.append((rel, "existing eslint/prettier config detected"))
        return False
    return True


def collect_pack_exports(
    ordered_packs: list[str],
    available: dict[str, dict[str, Any]],
    ci_provider: str = "both",
    profile: str = "full",
    traits: list[str] | set[str] | None = None,
    conflicts_out: list[tuple[str, str]] | None = None,
) -> list[tuple[str, str]]:
    """Return list of (abs_src_path, rel_dest_path) for pack files and copied skills."""
    entries: list[tuple[str, str]] = []
    seen_rel: set[str] = set()
    trait_set = set(traits or [])
    conflicts: list[tuple[str, str]] = conflicts_out if conflicts_out is not None else []

    for pname in ordered_packs:
        pinfo = available[pname]
        pdir: Path = pinfo["_dir"]
        kind = str(pinfo.get("kind", "domain"))
        files_root = pdir / "files"
        for exp in pinfo.get("exports", []):
            rel = exp.lstrip("/")
            if ci_provider == "github-actions" and rel == ".gitlab-ci.yml":
                continue
            if ci_provider == "gitlab-ci" and rel == ".github/workflows/ci.yml":
                continue
            if not _allow_export_for_profile(pname, kind, rel, profile, trait_set, conflicts):
                continue
            src = files_root / rel
            if src.is_file() and not src.is_symlink() and rel not in seen_rel:
                seen_rel.add(rel)
                entries.append((str(src.resolve()), rel))

        # Pack-scoped skills: in minimal profile, skip core CI/DevOps skill to keep footprint lean
        if profile == "minimal" and kind == "core":
            continue
        for sname in pinfo.get("skills", []):
            sdir = pdir / "skills" / sname
            if not sdir.is_dir() or sdir.is_symlink():
                continue
            for sfile in sorted(sdir.rglob("*")):
                if not sfile.is_file() or sfile.is_symlink():
                    continue
                sub_rel = sfile.relative_to(sdir).as_posix()
                for target_prefix in (f".agents/skills/{sname}", f".claude/skills/{sname}"):
                    dest_rel = f"{target_prefix}/{sub_rel}"
                    if dest_rel not in seen_rel:
                        seen_rel.add(dest_rel)
                        entries.append((str(sfile.resolve()), dest_rel))
    return entries


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Detect and resolve AI-Workflow packs.")
    parser.add_argument("target", nargs="?", default=".", help="Target repository directory")
    parser.add_argument("--packs", default="", help="Comma-separated pack names override")
    parser.add_argument("--packs-dir", default="", help="Override packs directory")
    parser.add_argument("--ci-provider", default="both", choices=("auto", "both", "github-actions", "gitlab-ci"))
    parser.add_argument("--profile", default="full", choices=("minimal", "standard", "full"))
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit JSON output")
    parser.add_argument("--list-files", action="store_true", help="Emit TAB-separated src<TAB>rel_dst lines")
    parser.add_argument("--with-conflicts", action="store_true", help="Emit SKIP_CONFLICT lines alongside --list-files")
    try:
        args = parser.parse_args(argv)
    except SystemExit as exc:
        return 2 if exc.code != 0 else 0

    default_root = Path(__file__).resolve().parent.parent.parent
    root = Path(os.environ.get("AI_WORKFLOW_ROOT", str(default_root)))
    packs_dir = Path(args.packs_dir) if args.packs_dir else Path(
        os.environ.get("AI_WORKFLOW_PACKS_DIR", str(root / "packs"))
    )
    available = load_packs(packs_dir)
    target_path = Path(args.target)

    detected_auto, auto_signals, traits = detect_stack_packs_and_traits(target_path, available)
    resolved_ci = detect_ci_provider(target_path) if args.ci_provider == "auto" else args.ci_provider

    if args.packs.strip():
        raw_req = [p.strip() for p in args.packs.split(",") if p.strip()]
        signals = [f"explicit:{p}" for p in raw_req]
        try:
            ordered = resolve_and_order_packs(raw_req, available)
        except KeyError as exc:
            print(f"PACK_NOT_FOUND: unknown pack '{exc.args[0]}'", file=sys.stderr)
            return 3
    else:
        signals = auto_signals
        ordered = resolve_and_order_packs(detected_auto, available)

    if args.list_files:
        conflicts: list[tuple[str, str]] = []
        for src, rel in collect_pack_exports(
            ordered,
            available,
            ci_provider=resolved_ci,
            profile=args.profile,
            traits=traits,
            conflicts_out=conflicts,
        ):
            print(f"{src}\t{rel}")
        if args.with_conflicts:
            for rel, reason in conflicts:
                print(f"SKIP_CONFLICT\t{rel}\t{reason}")
        return 0

    payload = {"packs": ordered, "signals": signals, "traits": traits, "ci_provider": resolved_ci}
    if args.as_json:
        print(json.dumps(payload, indent=2))
    else:
        print(",".join(ordered))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
