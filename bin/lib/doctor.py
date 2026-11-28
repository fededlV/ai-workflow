#!/usr/bin/env python3
"""Read-only environment and project health checker (Spec 002 / A-05 / D-03)."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent.parent
sys.path.insert(0, str(SCRIPT_DIR))
import secret_scan  # noqa: E402

CONFLICTING_PLUGINS = (
    "superpowers@anthropic-plugin-directory",
    "mattpocock-skills@claude-plugins-official",
)
REQUIRED_VERBS = (
    "setup",
    "lint",
    "fmt",
    "test",
    "test-diff",
    "build",
    "scan",
    "e2e",
    "release",
    "doctor",
)


def make_check(check_id: str, status: str, message: str, fix: str = "") -> dict[str, str]:
    item = {"id": check_id, "status": status, "message": message}
    if fix:
        item["remediation"] = fix
    return item


def load_json_checked(path: Path, check_id: str, optional: bool = False) -> tuple[dict | None, dict[str, str] | None]:
    if not path.exists():
        if optional:
            return None, make_check(check_id, "WARN", f"Optional config absent: {path}")
        return None, make_check(check_id, "FAIL", f"Required config missing: {path}")
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            return None, make_check(check_id, "FAIL", f"Config root is not a JSON object: {path}")
        return data, None
    except (OSError, json.JSONDecodeError) as exc:
        return None, make_check(check_id, "FAIL", f"Malformed JSON in {path}: {exc}")


def run_global_checks(home: Path, repo_root: Path) -> list[dict[str, str]]:
    checks: list[dict[str, str]] = []

    # 1. Fixed allowlist secret scan (D-03) — never walks transcripts/caches
    allowlisted_configs = [
        home / ".gemini" / "config" / "mcp_config.json",
        home / ".gemini" / "config" / "hooks.json",
        home / ".claude" / "settings.json",
        home / ".claude.json",
        home / ".gentle-ai" / "state.json",
        repo_root / "GLOBAL_RULES.md",
    ]
    rules_dir = repo_root / "rules"
    if rules_dir.is_dir():
        allowlisted_configs.extend(sorted(rules_dir.glob("*.md")))
    secret_hits: list[dict[str, object]] = []
    for cfg in allowlisted_configs:
        if cfg.is_file():
            secret_hits.extend(secret_scan.scan_file(cfg, display_path=str(cfg)))
    if secret_hits:
        locs = ", ".join(f"{h['file']}:{h['line']}({h['key']})" for h in secret_hits)
        checks.append(
            make_check(
                "D-03",
                "FAIL",
                f"Literal secret pattern(s) detected in agent config (values redacted): {locs}",
                "Move secrets to environment variables or a secret manager and rotate exposed keys.",
            )
        )
    else:
        checks.append(make_check("D-03", "PASS", "Zero literal secret patterns in allowlisted agent configs"))

    # 2. Validate JSON configs & routers (P-02)
    claude_settings, err = load_json_checked(home / ".claude" / "settings.json", "CFG-CLAUDE-SETTINGS", optional=True)
    if err:
        checks.append(err)
    elif claude_settings is not None:
        enabled = claude_settings.get("enabledPlugins", {})
        if not isinstance(enabled, dict):
            checks.append(make_check("P-02", "FAIL", "enabledPlugins in ~/.claude/settings.json is not a JSON object"))
        else:
            bad_routers = [p for p in CONFLICTING_PLUGINS if enabled.get(p) is True]
            if bad_routers:
                checks.append(
                    make_check(
                        "P-02",
                        "FAIL",
                        f"Conflicting Claude Code routers enabled: {', '.join(bad_routers)}",
                        "Disable conflicting plugins in ~/.claude/settings.json.",
                    )
                )
            else:
                checks.append(make_check("P-02", "PASS", "No conflicting Claude Code routers enabled"))

    ag_mcp, err = load_json_checked(home / ".gemini" / "config" / "mcp_config.json", "CFG-AG-MCP", optional=True)
    if err:
        checks.append(err)
    else:
        checks.append(make_check("CFG-AG-MCP", "PASS", "Antigravity mcp_config.json is valid JSON"))

    _, err = load_json_checked(home / ".gemini" / "config" / "hooks.json", "CFG-AG-HOOKS", optional=True)
    if err:
        checks.append(err)
    else:
        checks.append(make_check("CFG-AG-HOOKS", "PASS", "Antigravity hooks.json is valid JSON"))

    cl_json, err = load_json_checked(home / ".claude.json", "CFG-CLAUDE-JSON", optional=True)
    if err:
        checks.append(err)
    else:
        checks.append(make_check("CFG-CLAUDE-JSON", "PASS", "Claude ~/.claude.json is valid JSON"))

    _, err = load_json_checked(home / ".gentle-ai" / "state.json", "CFG-GENTLE-STATE", optional=True)
    if err:
        checks.append(err)
    else:
        checks.append(make_check("CFG-GENTLE-STATE", "PASS", "Gentle-AI state.json is valid JSON"))

    # 2b. True duplicate MCP server detection & MCP count (P-03)
    ag_servers: dict[str, list[str]] = {}
    cl_servers: dict[str, list[str]] = {}
    if isinstance(ag_mcp, dict) and isinstance(ag_mcp.get("mcpServers"), dict):
        for name in ag_mcp["mcpServers"]:
            ag_servers.setdefault(str(name), []).append("mcp_config.json")
    ag_plugins_dir = home / ".gemini" / "config" / "plugins"
    if ag_plugins_dir.is_dir():
        for mcp_file in sorted(ag_plugins_dir.glob("*/.mcp.json")):
            try:
                pdata = json.loads(mcp_file.read_text(encoding="utf-8"))
                servers = pdata.get("mcpServers", pdata) if isinstance(pdata, dict) else {}
                if isinstance(servers, dict):
                    for name in servers:
                        ag_servers.setdefault(str(name), []).append(f"plugin:{mcp_file.parent.name}")
            except (OSError, json.JSONDecodeError):
                pass
    if isinstance(cl_json, dict) and isinstance(cl_json.get("mcpServers"), dict):
        for name in cl_json["mcpServers"]:
            cl_servers.setdefault(str(name), []).append("~/.claude.json")
    if isinstance(claude_settings, dict) and isinstance(claude_settings.get("mcpServers"), dict):
        for name in claude_settings["mcpServers"]:
            cl_servers.setdefault(str(name), []).append("~/.claude/settings.json")
    dup_mcps = [f"antigravity:{k}({','.join(v)})" for k, v in sorted(ag_servers.items()) if len(v) > 1]
    dup_mcps.extend(f"claude:{k}({','.join(v)})" for k, v in sorted(cl_servers.items()) if len(v) > 1)
    mcp_total = len(ag_servers) + len(cl_servers)
    if dup_mcps:
        checks.append(
            make_check(
                "P-03",
                "WARN",
                f"True duplicate MCP server definition(s): {', '.join(dup_mcps)} (total MCPs={mcp_total})",
                "Keep a single MCP server definition per agent.",
            )
        )
    else:
        checks.append(make_check("P-03", "PASS", f"Zero duplicate MCP definitions (total MCPs={mcp_total})"))

    # 2c. MCP Allowlist & Version-Pinning check (D-01 / D-01-PIN) — never echoes env values
    allowlist_path = repo_root / "policies" / "mcp-allowlist.json"
    if allowlist_path.is_file():
        try:
            al_data = json.loads(allowlist_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            al_data = {}
        al_agents = al_data.get("agents") if isinstance(al_data, dict) else {}
        known_clis = set(al_data.get("known_local_clis") or []) if isinstance(al_data, dict) else set()

        def _is_pinned(cfg: dict) -> bool:
            if not isinstance(cfg, dict):
                return True
            if "url" in cfg and "command" not in cfg:
                return str(cfg.get("url", "")).startswith("https://")
            cmd = str(cfg.get("command", "")).strip()
            args = [str(a) for a in (cfg.get("args") or []) if isinstance(a, (str, int, float))]
            if not cmd:
                return True
            if cmd in ("npx", "pnpm", "bunx") or cmd.endswith("/npx"):
                return any(re.search(r"(^|[=/])[^@\s]+@\d[\w.\-]*$", a) for a in args)
            if cmd == "uvx" or cmd.endswith("/uvx"):
                return any(re.search(r"==\d[\w.\-]*$", a) for a in args)
            if cmd.startswith("/") or cmd in known_clis:
                return True
            return False

        unlisted: list[str] = []
        unpinned: list[str] = []

        def _check_server_map(agent_key: str, srv_map: object, src_label: str) -> None:
            if not isinstance(srv_map, dict):
                return
            allowed = set(al_agents.get(agent_key) or []) if isinstance(al_agents, dict) else set()
            for sname, scfg in sorted(srv_map.items()):
                if sname not in allowed:
                    unlisted.append(f"{agent_key}:{sname}({src_label})")
                if isinstance(scfg, dict) and not _is_pinned(scfg):
                    unpinned.append(f"{agent_key}:{sname}({src_label})")

        if isinstance(ag_mcp, dict):
            _check_server_map("antigravity", ag_mcp.get("mcpServers"), "mcp_config.json")
        if isinstance(cl_json, dict):
            _check_server_map("claude", cl_json.get("mcpServers"), "~/.claude.json")
            projects = cl_json.get("projects")
            if isinstance(projects, dict):
                for _, pcfg in sorted(projects.items()):
                    if isinstance(pcfg, dict):
                        _check_server_map("claude", pcfg.get("mcpServers"), "claude.projects")

        if unlisted:
            checks.append(
                make_check(
                    "D-01",
                    "WARN",
                    f"Unlisted MCP server(s) not in policies/mcp-allowlist.json: {', '.join(unlisted)}",
                    "Approve in policies/mcp-allowlist.json or remove unverified MCP server.",
                )
            )
        else:
            checks.append(make_check("D-01", "PASS", "All discovered MCP servers are allowlisted"))

        if unpinned:
            checks.append(
                make_check(
                    "D-01-PIN",
                    "WARN",
                    f"Unpinned MCP server launcher(s): {', '.join(unpinned)}",
                    "Pin npx packages with @<version>, uvx with ==<version>, or use absolute/known binary paths.",
                )
            )
        else:
            checks.append(make_check("D-01-PIN", "PASS", "All discovered MCP server launchers are pinned"))

    # 3. Dead symlinks under ~/.gemini/config and ~/.claude/skills
    dead_links: list[str] = []
    for base in (home / ".gemini" / "config", home / ".claude" / "skills"):
        if base.is_dir():
            for root, dirs, files in os.walk(base):
                dirs[:] = [d for d in dirs if d not in ("cache", "marketplaces", "store", "node_modules", ".git")]
                for name in list(dirs) + list(files):
                    p = Path(root) / name
                    if p.is_symlink() and not p.exists():
                        dead_links.append(str(p))
    if dead_links:
        checks.append(
            make_check(
                "SYMLINK-HEALTH",
                "FAIL",
                f"Dead symlink(s) detected: {', '.join(dead_links)}",
                "Remove dead symlinks or run 'ai-workflow sync-links --dry-run'.",
            )
        )
    else:
        checks.append(make_check("SYMLINK-HEALTH", "PASS", "Zero dead symlinks under agent config directories"))

    # 4. Skill footprint & overlap check (P-06 / E-03)
    skill_files: list[Path] = []
    for pattern_root in (home / ".gemini" / "config" / "skills", home / ".gemini" / "config" / "plugins"):
        if pattern_root.is_dir():
            skill_files.extend(pattern_root.rglob("SKILL.md"))
    skill_count = len(skill_files)
    seen_names: dict[str, int] = {}
    for sf in skill_files:
        sname = sf.parent.name
        seen_names[sname] = seen_names.get(sname, 0) + 1
    overlaps = sorted(k for k, cnt in seen_names.items() if cnt > 1)
    if skill_count > 25 or overlaps:
        parts = []
        if skill_count > 25:
            parts.append(f"count={skill_count} (>25)")
        if overlaps:
            parts.append(f"overlaps={','.join(overlaps)}")
        checks.append(
            make_check(
                "P-06",
                "WARN",
                f"Antigravity skill footprint warning ({'; '.join(parts)}; MCPs={mcp_total})",
                "Disable unused plugins or review overlapping skills in ~/.gemini/config/plugins/.",
            )
        )
    else:
        checks.append(make_check("P-06", "PASS", f"Antigravity skill footprint within threshold ({skill_count}/25, 0 overlaps, MCPs={mcp_total})"))

    # 5. Global rules budget & drift check
    verify_script = repo_root / "tests" / "verify_budgets.py"
    if verify_script.is_file():
        env = dict(os.environ, HOME=str(home))
        res = subprocess.run(
            [sys.executable, "-B", str(verify_script)],
            capture_output=True,
            text=True,
            env=env,
        )
        if res.returncode == 0:
            checks.append(make_check("BUDGETS", "PASS", "Global rule budgets and markers verified"))
        else:
            checks.append(
                make_check(
                    "BUDGETS",
                    "FAIL",
                    f"Budget/drift verification failed: {(res.stderr or res.stdout).strip()}",
                    "Run 'ai-workflow sync-links --dry-run' or inspect tests/verify_budgets.py.",
                )
            )

    # 6. Git global config (P-05)
    git_env = dict(os.environ, HOME=str(home))
    branch = subprocess.run(
        ["git", "config", "--global", "--get", "init.defaultBranch"],
        capture_output=True,
        text=True,
        env=git_env,
    )
    excludes = subprocess.run(
        ["git", "config", "--global", "--get", "core.excludesfile"],
        capture_output=True,
        text=True,
        env=git_env,
    )
    if branch.returncode == 0 and excludes.returncode == 0:
        checks.append(make_check("P-05", "PASS", "Git global init.defaultBranch and core.excludesfile configured"))
    else:
        checks.append(
            make_check(
                "P-05",
                "WARN",
                "Git global init.defaultBranch or core.excludesfile missing",
                "Configure git config --global init.defaultBranch main && core.excludesfile ~/.config/git/ignore",
            )
        )

    return checks


def run_project_checks(project_dir: Path) -> list[dict[str, str]]:
    checks: list[dict[str, str]] = []
    agents_md = project_dir / "AGENTS.md"
    if not agents_md.is_file():
        checks.append(
            make_check(
                "PROJ-AGENTS",
                "FAIL",
                f"Missing AGENTS.md in {project_dir}",
                "Run 'project-bootstrap' or 'ai-workflow init' in this repository.",
            )
        )
    else:
        txt = agents_md.read_text(encoding="utf-8", errors="ignore")
        if "## Commands" in txt and "## High-Risk Surfaces" in txt:
            checks.append(make_check("PROJ-AGENTS", "PASS", "AGENTS.md contains ## Commands and ## High-Risk Surfaces"))
        else:
            checks.append(
                make_check(
                    "PROJ-AGENTS",
                    "FAIL",
                    "AGENTS.md missing ## Commands or ## High-Risk Surfaces",
                    "Add required sections from ~/.config/ai-workflow/templates/AGENTS.md.",
                )
            )
        missing_verbs = [v for v in REQUIRED_VERBS if not re.search(rf"(^|[^a-zA-Z0-9_-]){re.escape(v)}([^a-zA-Z0-9_-]|$)", txt)]
        if missing_verbs:
            checks.append(
                make_check(
                    "PROJ-CONTRACT",
                    "WARN",
                    f"AGENTS.md missing Command Contract verbs: {', '.join(missing_verbs)}",
                    "Adopt the 10-verb Command Contract in AGENTS.md / justfile / Makefile.",
                )
            )
        else:
            checks.append(make_check("PROJ-CONTRACT", "PASS", "All 10 Command Contract verbs declared in AGENTS.md"))

    if (project_dir / "GLOSSARY.md").is_file():
        checks.append(make_check("PROJ-GLOSSARY", "PASS", "GLOSSARY.md present"))
    else:
        checks.append(make_check("PROJ-GLOSSARY", "WARN", "GLOSSARY.md missing", "Copy templates/GLOSSARY.md"))

    gitignore = project_dir / ".gitignore"
    if gitignore.is_file():
        gi_txt = gitignore.read_text(encoding="utf-8", errors="ignore")
        missing_gi = [pat for pat in (".env", "*.pem", "*.key") if pat not in gi_txt]
        if not missing_gi:
            checks.append(make_check("PROJ-GITIGNORE", "PASS", ".gitignore protects .env, *.pem, and *.key files"))
        else:
            checks.append(
                make_check(
                    "PROJ-GITIGNORE",
                    "WARN",
                    f".gitignore missing secret patterns: {', '.join(missing_gi)}",
                    "Add .env*, *.pem, *.key to .gitignore",
                )
            )
    else:
        checks.append(make_check("PROJ-GITIGNORE", "WARN", ".gitignore missing", "Add .gitignore with .env*, *.pem, *.key"))

    specs_dir = project_dir / "specs"
    if specs_dir.is_dir():
        invalid_specs: list[str] = []
        active_specs: list[str] = []
        for sf in sorted(specs_dir.glob("*/spec.md")):
            if sf.parent.name == "_template":
                continue
            stxt = sf.read_text(encoding="utf-8", errors="ignore")
            m = re.search(r"\*\*Status:\*\*\s*`?([A-Za-z]+)`?", stxt)
            if not m:
                invalid_specs.append(sf.parent.name)
            else:
                active_specs.append(f"{sf.parent.name}={m.group(1)}")
        if invalid_specs:
            checks.append(
                make_check(
                    "PROJ-SPECS",
                    "WARN",
                    f"Spec(s) missing Status header: {', '.join(invalid_specs)}",
                    "Add '- **Status:** `Draft`' or `Approved` to each specs/*/spec.md.",
                )
            )
        else:
            summary_txt = ", ".join(active_specs) if active_specs else "none"
            checks.append(make_check("PROJ-SPECS", "PASS", f"specs/ valid (active: {summary_txt})"))
    else:
        checks.append(make_check("PROJ-SPECS", "WARN", "specs/ directory missing", "Run 'ai-workflow init' or create specs/."))

    return checks


def main(argv: list[str]) -> int:
    as_json = False
    mode = ""
    project_path = Path.cwd()

    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg == "--json":
            as_json = True
        elif arg == "--global":
            mode = "global"
        elif arg == "--project":
            mode = "project"
            if i + 1 < len(argv) and not argv[i + 1].startswith("-"):
                project_path = Path(argv[i + 1]).resolve()
                i += 1
        else:
            print(f"Usage error: unknown option '{arg}'", file=sys.stderr)
            return 2
        i += 1

    if not mode:
        print("Usage: ai-workflow doctor (--global | --project [path]) [--json]", file=sys.stderr)
        return 2

    home = Path(os.environ.get("HOME", str(Path.home())))
    repo_root = Path(os.environ.get("AI_WORKFLOW_ROOT", str(REPO_ROOT)))

    checks = run_global_checks(home, repo_root) if mode == "global" else run_project_checks(project_path)
    summary = {
        "pass": sum(1 for c in checks if c["status"] == "PASS"),
        "warn": sum(1 for c in checks if c["status"] == "WARN"),
        "fail": sum(1 for c in checks if c["status"] == "FAIL"),
    }

    if as_json:
        print(json.dumps({"scope": mode, "summary": summary, "checks": checks}, indent=2))
    else:
        print(f"AI-Workflow Doctor ({mode}): {summary['pass']} pass, {summary['warn']} warn, {summary['fail']} fail")
        for c in checks:
            print(f"  [{c['status']}] {c['id']}: {c['message']}")
            if "remediation" in c:
                print(f"         Fix: {c['remediation']}")

    if summary["fail"] > 0:
        return 1
    if summary["warn"] > 0:
        return 3
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
