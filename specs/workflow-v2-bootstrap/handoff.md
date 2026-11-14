# Handoff Log: `AI-Workflow v2.5 Bootstrap & Multi-Agent SDLC Environment`

- **Spec:** `specs/workflow-v2-bootstrap/spec.md`
- **Tasks:** `specs/workflow-v2-bootstrap/tasks.md`
- **Current Phase:** `Align/Specify (Spec-Challenge Resolved — Ready for Claude Code Re-Audit & Human Sign-Off)`
- **Engram Topic Key:** `spec/workflow-v2-bootstrap/decisions`

---

## 1. Handoff Status

- **Spec Status:** `Draft`
- **Last Updated By:** `Antigravity (Gemini 4 Argon)`
- **Git Baseline Commit (`~/.config/ai-workflow`):** `9167de5` (`main`), active branch `feat/workflow-v2-bootstrap`
- **Completed Tasks:** `None`
- **Pending Tasks:** `T0`, `T1`, `T2`, `T3`, `T4` (`T4.1`–`T4.7`), `T5`

---

## 2. Spec-Challenge Notes & Resolutions

### 2a. Pre-Approval Refinements (`v2.2`–`v2.5`)
- **Tier 1 Fast Track:** Removed superior model call from Tier 1 default verification (`S5.1`).
- **Human Ownership of RDD Switch:** `gentle-ai review mode enable` is strictly manual (`S0.1`).
- **Git Repository Initialized:** `~/.config/ai-workflow` initialized with Git (`9167de5`) prior to `T0`.
- **`T4` Atomic Slicing:** Split `T4` into 7 atomic commits (`T4.1`–`T4.7`, `<= 400` lines each).

### 2b. Resolution of Claude Code (`Claude Opus 5.5`) Audit Findings (`2026-11-14`)

All **4 Blocking (`B1`–`B4`)**, **13 Important (`I1`–`I13`)**, and **7 Minor (`M1`–`M7`)** findings from Opus 5.5's audit at commit `a70a271` were verified against the local machine and resolved in `spec.md`, `tasks.md`, and `docs/adr/0001-workflow-v2-asymmetric-multi-agent-sdlc.md`:

- **`B1` Resolved (`~/.claude/CLAUDE.md` budget vs. Gentle-AI managed blocks):**
  - Adopted Option (a) + repo-tracked source (`rules/claude-workflow-block.md`): the human/workflow-owned section at the top of `~/.claude/CLAUDE.md` is delimited by `<!-- ai-workflow:start -->` and `<!-- ai-workflow:end -->`. `verify_budgets.py` enforces `<= 200` lines, `<= 24,000` bytes, and marker/legacy-string checks on `GLOBAL_RULES.md` (full), `~/.gemini/GEMINI.md` (full), and the `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` block of `~/.claude/CLAUDE.md`, leaving Gentle-AI's `~618` lines of `<!-- gentle-ai:... -->` blocks untouched.
- **`B2` Resolved (`S2.2` session resume symmetry for Gemini):**
  - Verified on machine that legacy `/home/fede/.nvm/versions/node/v20.19.6/bin/gemini` is dead (`IneligibleTierError: UNSUPPORTED_CLIENT`), whereas `/home/fede/.local/bin/agy` (**Antigravity CLI**) is installed, active, and supports `--conversation <id>` (resume by ID), `-p`, `--model`, `--effort`, and `--mode <plan|accept-edits|auto>`. `ai-delegate gemini` (alias `agy`) wraps `/home/fede/.local/bin/agy` and uses `--conversation <id>`, achieving 100% symmetric session resume with `claude --resume <id>`.
- **`B3` Resolved (Removed stale `gemini-cli` registration text):**
  - Purged all references to `gemini-cli` and the NVM wrapper from `spec.md`, `tasks.md`, `handoff.md`, and `docs/adr/0001-*.md`. `~/.gentle-ai/state.json` already has `["claude-code", "antigravity"]` and `"rdd_mode": "on"`.
- **`B4` Resolved (Single Git source of truth in `~/.config/ai-workflow`):**
  - All authored files now live inside `~/.config/ai-workflow` (`bin/ai-workflow`, `bin/ai-delegate`, `bin/project-bootstrap`, `plugins/sdlc-studio/`, `rules/GEMINI.md`, `rules/claude-workflow-block.md`) and are symlinked/synced to `~/.local/bin/`, `~/.gemini/`, and `~/.claude/` via `ai-workflow sync-links`. Every task `T0`–`T5` (including `T4.1`–`T4.7`) now commits real tracked files inside the Git repo.
- **`I1`–`I13` & `M1`–`M7` Resolved:**
  - **`I1` & `I2`:** Verified on machine that `--agent antigravity` returns `immutable_review_transport_unsupported` in `gentle-ai 4.5.0`, while `--agent claude-code` returns `managed_assets_outdated` (observable RED state!) until `gentle-ai sync --agent claude-code` runs in `T0`. `S0.2` now specifies an isolated `mktemp -d` repo with 1 commit + 1 modified file asserting `.next_transition.kind == "start"` for `--agent claude-code`.
  - **`I3`:** Pinned exact `env -i HOME="$HOME" PATH="/usr/bin:/bin:$HOME/.local/bin" bash -c ...` command in `S0.1`.
  - **`I4`:** Added `AI_WORKFLOW_PROMPTS_DIR` and `AI_WORKFLOW_SPECS_DIR` overrides so all `S1`/`S2` tests run in `mktemp -d`.
  - **`I5`:** Defined closed YAML frontmatter schema (`id`, `model_targets`, `current`, `pinned`, `max_lines`, `versions` fields and allowed `status`/`source` enums) and `^## (v[0-9]+)$` delimiter contract in `S1.1`.
  - **`I6`:** Made `--dry-run` strictly read-only and added `--record-only` (`--mock-session-id <id>`) in `S2.1`.
  - **`I7`:** Defined role-scoped permission flags (`--permission-mode plan` / `--mode plan` for `reviewer`/`architect`; `acceptEdits` / `accept-edits` for `builder`/`qa`) and forbade `--dangerously-skip-permissions` / `--yolo` in `S2.1`.
  - **`I8`:** Added `S2.3` for `--worktree <name>` creating `<repo-parent>/<repo-basename>-worktrees/<name>` on branch `wt/<name>`.
  - **`I9`:** Added `S1.3` and `S2.4` with exact exit codes (`2` `USAGE_ERROR`, `3` `PROMPT_NOT_FOUND`, `4` `VERSION_NOT_FOUND`, `5` `HANDOFF_INVALID`, `6` `BOUNDARY_VIOLATION`) and model-mismatch session reset in `S2.2`.
  - **`I10` & `I11`:** Required `tools: [Read, Grep, Glob]` and `disallowedTools: [Write, Edit, MultiEdit, Bash]` in `adversarial-verifier.md`, symlinked to `~/.claude/agents/adversarial-verifier.md`, and defined the `plugin.json` schema in `S4.1`–`S4.2`.
  - **`I12` & `I13`:** Pinned the 5 exact marker strings in `S5.1`.3 and added `ai-workflow prompts check-boundary <base-ref>` in `S1.4`.
  - **`M1`–`M7`:** Updated Claude version to `>= 2.1.323 (verified 2.1.325)`, included `templates/GLOSSARY.md` in `T3`, set `T3` dependency to `T0`, checked both `GEMINI.md` and `CLAUDE.md` in `T3`, added high-risk verification steps to `T0`/`T1`/`T2`/`T4`/`T5`, and added `scripts/restore-backup.sh` + pre-`T5` backup.
- **Resolution:** `All B1–B4, I1–I13, M1–M7 resolved — Ready for Claude Code delta re-audit and Human Sign-Off (Status: Approved)`

---

## 3. Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `-` | `-` | `-` | `-` | `-` | `-` |

---

## 4. Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `-` | `-` | `-` | `-` | `-` | `-` |

---

## 5. Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Engram / ADR Ref |
| :--- | :--- | :--- | :--- | :--- |
| `2026-11-14` | `Antigravity + Claude` | Track all scripts (`bin/`), plugin (`plugins/sdlc-studio/`), and rules (`rules/`) inside `~/.config/ai-workflow` and symlink out (`B4`) | Enables real Git commits, SHAs, and rollback for every slice `T0`–`T5` | `docs/adr/0001-workflow-v2-asymmetric-multi-agent-sdlc.md` |
| `2026-11-14` | `Antigravity + Claude` | Route `ai-delegate gemini` to `/home/fede/.local/bin/agy` with `--conversation <id>` (`B2`) | Legacy `@google/gemini-cli` fails with `UNSUPPORTED_CLIENT`; `agy` is active and supports symmetric session resume by ID | `specs/workflow-v2-bootstrap/spec.md` |
| `2026-11-14` | `Antigravity + Claude` | Scope `~/.claude/CLAUDE.md` budget (`<= 200` lines / `<= 24KB`) to `<!-- ai-workflow:start -->`...`<!-- ai-workflow:end -->` (`B1`) | Preserves Gentle-AI's `~618` lines of managed blocks across `gentle-ai sync` | `specs/workflow-v2-bootstrap/spec.md` |
| `2026-11-13` | `Human + Antigravity + Claude` | Split `T4` into 7 atomic commits (`T4.1`–`T4.7`) | Preserves the `<= 400` changed lines per commit rule across 6 skills + manifest | `specs/workflow-v2-bootstrap/tasks.md` |

---

## 6. Next Action

1. **Claude Code (Optional Re-Audit) or Human:** Verify the resolved sections in `spec.md` and `tasks.md` and grant `Status: Approved`.
2. **Build Agent:** Execute `T0` $\rightarrow$ `T5` in strict bottom-up TDD order on branch `feat/workflow-v2-bootstrap`.
