# AI-Workflow

Spec-driven, multi-agent SDLC workflow for **Antigravity** and **Claude Code**. Provides profile-aware project scaffolding, 11 language/domain packs, on-demand modules, versioned prompts, context-budget enforcement, and opt-in `PreToolUse` safety guardrails.

---

## Prerequisites

- **OS:** Linux or macOS (**Bash >= 4** required; on macOS install via `brew install bash`)
- **Required:** `git`, `python3 >= 3.10`, and `PyYAML` (`python3 -m pip install --user pyyaml`)
- **Optional:** `just`, `make`, `jq`

---

## Quickstart

```bash
git clone <repo-url> ~/.config/ai-workflow
cd ~/.config/ai-workflow

# Preview planned symlinks and rule updates (zero writes)
./install.sh --dry-run

# Install CLI symlinks, skills, and rule blocks into $HOME
./install.sh

# Optional: also enable PreToolUse safety guardrails (IaC/Cloud/K8s/secret boundaries)
./install.sh --with-hooks
```

Ensure `~/.local/bin` is on your `PATH` (add `export PATH="$HOME/.local/bin:$PATH"` to `~/.bashrc` or `~/.zshrc` if prompted), then initialize any repository:

```bash
# Preview what will be scaffolded (zero writes)
ai-workflow init /path/to/repo --dry-run

# Apply non-destructively (defaults to minimal on existing repos, standard on greenfield)
ai-workflow init /path/to/repo
```

---

## Profiles & Entry Modes

`ai-workflow init` auto-detects the repository's entry mode (`greenfield`, `in-progress`, or `legacy`) and selects a noise-free profile by default:

| Profile | Default For | What Gets Scaffolded |
| :--- | :--- | :--- |
| `minimal` | `in-progress`, `legacy` | `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `GLOSSARY.md`, single task runner (`justfile` or `Makefile`, auto-wired), entry-mode doc, `.ai-workflow.yml`, and domain pack skills (`<= 10` files on single-domain repos). |
| `standard` | `greenfield` | `minimal` + `README.md`, ADR template, `.editorconfig`, single auto-detected CI workflow, core domain checklists, non-conflicting linter config, and language Dockerfiles (skipped on `mobile`/`serverless`). |
| `full` | Opt-in (`--profile full`) | `standard` + SRE docs, Diátaxis docs, `release-please*`, `.devcontainer/*`, `perf/*`, `specs/_template/*`, and all pack exports. |

---

## Packs & On-Demand Modules

### Auto-Detected Packs (11)

| Pack | Trigger / Scope |
| :--- | :--- |
| `core` | Always enabled (task runner, CI, security/SRE/lifecycle bases) |
| `lang-ts`, `lang-python`, `lang-go`, `lang-java` | Language lockfiles/manifests (`package.json`, `pyproject.toml`, `go.mod`, `pom.xml`/`build.gradle*`) |
| `api`, `web`, `mobile` | Backend APIs, web frameworks, and React Native / Expo apps |
| `data`, `infra`, `ai-app` | DB/ORM migrations, Terraform/OpenTofu/K8s/Ansible IaC, and LLM/GenAI SDKs |

### On-Demand Scaffolding (`ai-workflow add <module>`)

Start lean with `minimal` and add capabilities anytime without overwriting existing files:

```bash
ai-workflow add <module> [path] [--dry-run] [--force]
```

Supported modules (16): `ci`, `docker`, `devcontainer`, `sre`, `docs`, `api-contracts`, `data-docs`, `release`, `templates`, `k8s-gitops`, `cloud-aws`, `cloud-gcp`, `toolchain`, `ai-app`, `mobile`, `error-log`.

---

## Core CLI Commands

| Command | Purpose |
| :--- | :--- |
| `ai-workflow init [path] [--dry-run] [--profile ...] [--task-runner just\|make] [--ci-provider auto\|...]` | Non-destructive, profile-aware project bootstrap |
| `ai-workflow add <module> [path] [--dry-run] [--force]` | Add any of the 16 optional modules on demand |
| `ai-workflow upgrade [path] [--dry-run] [--packs <csv>]` | Non-destructively upgrade `.ai-workflow.yml` and additive pack files |
| `ai-workflow new-spec <slug> [--type feature\|refactor\|audit\|migration\|incident\|deprecation]` | Scaffold `specs/<slug>/{spec.md,tasks.md,handoff.md}` |
| `ai-workflow spec lint <slug> [--json]` | Check the structure of a spec, its task coverage and its handoff without an LLM |
| `ai-workflow spec phase <slug> <Phase>` | Move `Current Phase` when its preconditions are met (lint, approval, finished tasks, current receipts) |
| `ai-workflow review <challenge\|audit\|status> <slug> [--reviewer auto\|gemini\|claude]` | Run the Spec-Challenge or adversarial audit, or check whether their receipts are current |
| `ai-workflow review confirm <slug> --force-same-vendor` | Accept a Tier 3 audit made by the author's own vendor (human only) |
| `ai-workflow review audit <slug> --run-verify [--evidence <file>]` | Audit with evidence that the runner captures itself: the commands of `AGENTS.md` at the Baseline Commit |
| `ai-workflow memory save --topic <key> --title <title> [--type <type>]` | Save stdin to Engram when Claude Code auto mode refuses `mem_save` |
| `ai-workflow status [path]` | Inspect manifest, packs, and active specifications |
| `ai-workflow doctor (--global\|--project [path]) [--json]` | Read-only health, secret-hygiene, and context-budget check |
| `ai-workflow compat [--tool <name>] [--live] [--json]` | Check the installed third-party tools against `policies/tool-contracts.json` (see the [upgrade playbook](docs/playbooks/third-party-upgrades.md)); `--live` makes one model call per agent |
| `ai-workflow metrics [--project <path>] [--since <N>d] [--json]` | Local workflow telemetry and DORA summary |
| `ai-workflow prompts <resolve\|review\|eval\|check-boundary>` | Manage versioned prompts under `prompts/` |
| `ai-workflow sync-links [--dry-run] [--force-backup] [--backup-dir <dir>] [--with-hooks]` | Sync repo binaries, skills, rule blocks, and hooks into `$HOME` |
| `ai-workflow version` / `ai-workflow help` | Print installed version (`--version`/`-v`) or full CLI usage |

---

## Guardrails, Rollback & Verification

- **Opt-in `PreToolUse` guardrails:** Run `./install.sh --with-hooks` to register `hooks/pre-tool-guard.py` for Claude Code and Antigravity (blocks destructive `terraform`/`tofu`/`kubectl`/`helm`/`ansible`/`aws`/`gcloud`/`az` mutations and secret reads while allowing read-only/plan commands).
- **Automated loops (Claude Code and Antigravity, `--with-hooks`):** A `Stop` hook (`bin/lib/review_gate.py`) asks the agent for the work that is due on specs with `Review Gate: auto`, which `new-spec` adds by default. It reads `Current Phase` in `handoff.md`:
  - `Challenge` (Tier 3, `Draft`): `ai-workflow review challenge <slug>`, with fixes until `READY`.
  - `Build` (Tier 2/3, `Approved`): the next pending task in `tasks.md`, then `Verify`. `blocked` and `Route: human-only` tasks are left to you.
  - `Verify` (Tier 2/3, `Approved`): `ai-workflow review audit <slug> --run-verify`, or `--evidence <file>` when the commands cannot run in the checkout, with fixes until `PASS`.
  - `Complete`: requires an audit with `PASS`.
  - No reviewer is called while `spec lint` or a verification command fails (exit `8`). Each command may run for `AI_WORKFLOW_VERIFY_TIMEOUT` seconds (default `1800`).
  - The reviewer is the vendor that is not the `Author Agent` in `handoff.md`, or the author's own vendor when the first has no quota (`--reviewer auto`, the default). A Tier 3 audit by the author's own vendor cannot close the spec until you run `ai-workflow review confirm <slug> --force-same-vendor`.
  - An audit runs up to two specialists (`security`, `data`, `iac`, `devops`, `perf`) before the general auditor, chosen by the changed paths (`policies/review-specialists.json`). Doubtful blocking findings get one more call at `high` effort, so an audit makes at most four calls.
  - Two optional header lines in `spec.md` change this: `- **Review Specialists:** <id>[, <id>]` names specialists, and `- **Review Effort:** high` raises the effort of the general auditor.
  - Build and fix requests go only to the session that last edited the spec files. A turn ends when nothing changed, after 8 continuations, or after 3 failed rounds, and you can always ask the agent to pause.
  - Reviews send the spec and its diff to the reviewer (Gemini or Claude) after a secret scan. Human approval is never automated. Set `Review Gate: manual` to opt a spec out, or set `AI_WORKFLOW_REVIEW_GATE=off` to disable the hook.
- **Automatic Engram saves:** Each review verdict and each completed spec is saved to the repository's Engram project. Claude is also reminded once per session when it commits without saving anything. Set `AI_WORKFLOW_ENGRAM=off` to disable both.
- **Optional Claude Code permissions:** These rules let an approved build run without prompts. `sync-links` never adds them; copy them into `~/.claude/settings.json` yourself:

```json
{
  "permissions": {
    "allow": [
      "Bash(ai-workflow review challenge:*)", "Bash(ai-workflow review audit:*)", "Bash(ai-workflow review status:*)",
      "Bash(ai-workflow prompts resolve:*)", "Bash(ai-delegate:*)", "Bash(git add:*)", "Bash(git commit:*)"
    ],
    "ask": ["Bash(git push:*)", "Bash(ai-workflow sync-links:*)", "Bash(ai-workflow review *--force*)"]
  }
}
```

- **Manual `$HOME` rollback:** When running `./install.sh --force-backup`, replaced items are backed up under `~/.ai-setup-backup/sync-links-<timestamp>/` (or `--backup-dir`). To restore manually, remove the managed symlink at `<dst>` and restore by item type:
  - **Regular files:** `cp -P <backup>/<name> <dst>`
  - **Directories (e.g., skill folders):** `cp -RP <backup>/<name> <dst>`
  - **Symlinks (saved as target-path text):** `ln -s "$(cat <backup>/<name>)" <dst>`
- **Hooks rollback (`--with-hooks`):** `sync_hooks.py` always backs up modified hook configs under `~/.ai-setup-backup/sync-links-<timestamp>/` (or `--backup-dir`), even without `--force-backup`. Restore `antigravity-hooks.json` → `~/.gemini/config/hooks.json` and `claude-settings.json` → `~/.claude/settings.json`.
- **Verification suite:** Run the full offline test suite (zero side effects on repo or host `$HOME`):

```bash
bash tests/run_all.sh
```

See [GLOBAL_RULES.md](GLOBAL_RULES.md), [AGENTS.md](AGENTS.md), [GLOSSARY.md](GLOSSARY.md), and [CHANGELOG.md](CHANGELOG.md) for governance and release history.
