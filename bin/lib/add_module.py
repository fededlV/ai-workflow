#!/usr/bin/env python3
"""On-demand optional module scaffolding for AI-Workflow (ai-workflow add <module>)."""

from __future__ import annotations

import os
import shutil
import sys
import tempfile
from datetime import datetime
from pathlib import Path

import yaml

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import detect_packs  # noqa: E402

VALID_MODULES = (
    "ci",
    "docker",
    "devcontainer",
    "sre",
    "docs",
    "api-contracts",
    "data-docs",
    "release",
    "templates",
    "k8s-gitops",
    "cloud-aws",
    "cloud-gcp",
    "toolchain",
    "ai-app",
    "mobile",
    "error-log",
)


def check_path_boundary(target_raw: Path, resolved_target: Path, rel_path: str) -> str | None:
    cur = target_raw
    for part in Path(rel_path).parts:
        cur = cur / part
        if cur.is_symlink():
            return f"symlink not allowed in destination path: {rel_path}"
    dest = target_raw / rel_path
    resolved_parent = dest.parent.resolve()
    if resolved_parent != resolved_target and resolved_target not in resolved_parent.parents:
        return f"resolved destination escapes target directory: {rel_path}"
    return None


def _resolve_target_lang_packs(target: Path, available: dict[str, dict]) -> list[str]:
    manifest = target / ".ai-workflow.yml"
    packs: list[str] = []
    if manifest.is_file() and not manifest.is_symlink():
        try:
            data = yaml.safe_load(manifest.read_text(encoding="utf-8"))
            if isinstance(data, dict) and isinstance(data.get("packs"), list):
                packs = [p for p in data["packs"] if isinstance(p, str) and p in available]
        except Exception:
            pass
    if not any(p.startswith("lang-") for p in packs):
        detected, _, _ = detect_packs.detect_stack_packs_and_traits(target, available)
        for p in detected:
            if p not in packs:
                packs.append(p)
    return [p for p in packs if p.startswith("lang-")]


def collect_module_files(
    module: str,
    root: Path,
    target: Path,
    ci_provider: str,
) -> list[tuple[Path, str]]:
    packs_dir = Path(os.environ.get("AI_WORKFLOW_PACKS_DIR", str(root / "packs")))
    templates_dir = root / "templates"
    available = detect_packs.load_packs(packs_dir)
    planned: list[tuple[Path, str]] = []

    def add_pack_rels(pack_name: str, rels: list[str]) -> None:
        pinfo = available.get(pack_name)
        if not pinfo:
            return
        files_root: Path = pinfo["_dir"] / "files"
        for rel in rels:
            src = files_root / rel
            if src.is_file() and not src.is_symlink():
                planned.append((src.resolve(), rel))

    if module == "ci":
        resolved_ci = detect_packs.detect_ci_provider(target) if ci_provider == "auto" else ci_provider
        ci_rels: list[str] = []
        if resolved_ci in ("both", "github-actions"):
            ci_rels.append(".github/workflows/ci.yml")
        if resolved_ci in ("both", "gitlab-ci"):
            ci_rels.append(".gitlab-ci.yml")
        add_pack_rels("core", ci_rels)
    elif module == "docker":
        lang_packs = _resolve_target_lang_packs(target, available)
        for lp in lang_packs:
            exports = [e for e in available[lp].get("exports", []) if e.startswith("docker/")]
            add_pack_rels(lp, exports)
    elif module == "devcontainer":
        lang_packs = _resolve_target_lang_packs(target, available)
        for lp in lang_packs:
            exports = [e for e in available[lp].get("exports", []) if e.startswith(".devcontainer/")]
            add_pack_rels(lp, exports)
    elif module == "sre":
        add_pack_rels(
            "api",
            [
                "docs/health-logging-contract.md",
                "docs/sre/slo-spec.md",
                "docs/sre/runbook.md",
                "docs/sre/postmortem-blameless.md",
                "docs/sre/incident-response.md",
                "perf/smoke-load.js",
            ],
        )
    elif module == "docs":
        add_pack_rels(
            "core",
            [
                "docs/tutorials/index.md",
                "docs/how-to/index.md",
                "docs/reference/index.md",
                "docs/explanation/index.md",
                "docs/maintenance-cadence.md",
                "docs/decommission-checklist.md",
            ],
        )
    elif module == "api-contracts":
        add_pack_rels(
            "api",
            [
                "docs/api-contract-checklist.md",
                "docs/api-versioning-sunset.md",
                "ci/openapi-diff.yml",
            ],
        )
    elif module == "data-docs":
        add_pack_rels(
            "data",
            [
                "docs/db-migration-plan.md",
                "docs/backup-restore-drill.md",
                "docs/data-privacy-matrix.md",
            ],
        )
    elif module == "release":
        add_pack_rels("core", ["release-please-config.json", ".release-please-manifest.json"])
    elif module == "templates":
        for rel in (
            "docs/adr/0000-template.md",
            "specs/_template/spec.md",
            "specs/_template/tasks.md",
            "specs/_template/handoff.md",
        ):
            src = templates_dir / rel
            if src.is_file() and not src.is_symlink():
                planned.append((src.resolve(), rel))
    elif module == "k8s-gitops":
        add_pack_rels(
            "infra",
            [
                "k8s/base/deployment.yaml",
                "k8s/base/service.yaml",
                "k8s/base/networkpolicy.yaml",
                "k8s/base/pdb.yaml",
                "k8s/base/kustomization.yaml",
                "k8s/policy/k8s_security.rego",
                "docs/sops-secrets-guide.md",
            ],
        )
    elif module == "cloud-aws":
        add_pack_rels(
            "infra",
            [
                "infra/overlays/aws/backend.tf.example",
                "infra/overlays/aws/oidc-provider.tf.example",
            ],
        )
    elif module == "cloud-gcp":
        add_pack_rels(
            "infra",
            [
                "infra/overlays/gcp/backend.tf.example",
            ],
        )
    elif module == "toolchain":
        add_pack_rels("core", ["mise.toml"])
    elif module == "error-log":
        add_pack_rels("core", ["docs/error-log.md"])
    elif module in ("ai-app", "mobile"):
        pinfo = available.get(module)
        if pinfo:
            add_pack_rels(module, [e.lstrip("/") for e in pinfo.get("exports", []) if isinstance(e, str)])

    return planned


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    module = ""
    target_arg = "."
    dry_run = False
    force = False
    ci_provider = "auto"
    pos: list[str] = []

    i = 0
    while i < len(args):
        tok = args[i]
        if tok == "--dry-run":
            dry_run = True
            i += 1
        elif tok in ("--force", "-f"):
            force = True
            i += 1
        elif tok == "--ci-provider":
            if i + 1 >= len(args):
                print("USAGE_ERROR: --ci-provider requires auto|both|github-actions|gitlab-ci", file=sys.stderr)
                return 2
            ci_provider = args[i + 1]
            i += 2
        elif tok.startswith("--ci-provider="):
            ci_provider = tok.split("=", 1)[1]
            i += 1
        elif tok.startswith("-"):
            print(f"USAGE_ERROR: unknown option '{tok}'", file=sys.stderr)
            return 2
        else:
            pos.append(tok)
            i += 1

    if not pos or len(pos) > 2:
        print(
            f"USAGE_ERROR: Usage: ai-workflow add <module> [path] [--dry-run] [--force] [--ci-provider auto|both|github-actions|gitlab-ci]\n"
            f"Valid modules: {', '.join(VALID_MODULES)}",
            file=sys.stderr,
        )
        return 2

    module = pos[0]
    if module not in VALID_MODULES:
        print(
            f"USAGE_ERROR: unknown module '{module}'. Valid modules: {', '.join(VALID_MODULES)}",
            file=sys.stderr,
        )
        return 2

    if ci_provider not in ("auto", "both", "github-actions", "gitlab-ci"):
        print(f"USAGE_ERROR: invalid --ci-provider '{ci_provider}'", file=sys.stderr)
        return 2

    if len(pos) == 2:
        target_arg = pos[1]

    target_str = target_arg.rstrip("/") if target_arg != "/" else "/"
    target_raw = Path(target_str)
    if target_raw.is_symlink():
        print(f"BOUNDARY_VIOLATION: target directory itself is a symlink: {target_raw}", file=sys.stderr)
        return 6
    if not target_raw.is_dir():
        print(f"USAGE_ERROR: target directory does not exist: {target_raw}", file=sys.stderr)
        return 2

    resolved_target = target_raw.resolve()
    default_root = SCRIPT_DIR.parent.parent
    root = Path(os.environ.get("AI_WORKFLOW_ROOT", str(default_root)))

    planned = collect_module_files(module, root, resolved_target, ci_provider)
    if not planned:
        print(f"INFO: no matching files for module '{module}' in {resolved_target}.")
        return 0

    # Phase 1: Preflight boundary checks (strictly zero writes)
    for _, rel in planned:
        err = check_path_boundary(target_raw, resolved_target, rel)
        if err:
            print(f"BOUNDARY_VIOLATION: {err}", file=sys.stderr)
            return 6

    print(f"Adding module '{module}' to: {resolved_target}")
    if dry_run:
        print("Mode: DRY-RUN (zero filesystem writes)")

    created = 0
    skipped = 0
    overwritten = 0
    backup_dir: Path | None = None

    for src, rel in planned:
        dst = target_raw / rel
        if dst.exists():
            if force:
                if dry_run:
                    print(f"  [OVERWRITE] {rel} (would backup first)")
                else:
                    if backup_dir is None:
                        broot = Path.home() / ".ai-setup-backup"
                        broot.mkdir(parents=True, exist_ok=True)
                        stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
                        backup_dir = Path(tempfile.mkdtemp(dir=str(broot), prefix=f"add-{module}-{stamp}-"))
                    bdest = backup_dir / rel
                    bdest.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(dst, bdest)
                    dst.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(src, dst)
                    print(f"  [OVERWRITE] {rel} (backup: {bdest})")
                overwritten += 1
            else:
                print(f"  [SKIP]      {rel} (already exists)")
                skipped += 1
        else:
            if dry_run:
                print(f"  [CREATE]    {rel}")
            else:
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(src, dst)
                print(f"  [CREATE]    {rel}")
            created += 1

    if dry_run:
        print(f"Dry-run summary: {created} to create, {overwritten} to overwrite, {skipped} to skip (0 files written).")
    else:
        print(f"Done: {created} created, {overwritten} overwritten, {skipped} preserved.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
