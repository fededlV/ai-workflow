# Upgrading Third-Party Tools

How to upgrade `claude`, `agy`, `engram`, `gentle-ai` and `codebase-memory-mcp` without breaking `ai-workflow`. What we rely on is recorded in [`policies/tool-contracts.json`](../../policies/tool-contracts.json); who owns each shared path is recorded in [`policies/ownership.json`](../../policies/ownership.json). The reasons are in [ADR 0012](../adr/0012-third-party-ownership-and-tool-contracts.md).

**Human-only steps:** running an upgrade, `gentle-ai install` or `gentle-ai sync`, `ai-workflow compat --live`, and changing a `tested` version. An agent may run `ai-workflow compat` and `ai-workflow doctor --global`, and explain the results.

Commands were checked against each tool's own help on `2026-12-21`.

## Common procedure

Upgrade one tool at a time, so that a failure has one possible cause.

1. **Record the state before the upgrade.**

   ```bash
   BK="$HOME/.ai-setup-backup/upgrade-$(date +%Y%m%d-%H%M%S)"
   mkdir -p "$BK" && chmod 700 "$BK"
   ai-workflow compat > "$BK/compat-before.txt"
   ai-workflow doctor --global > "$BK/doctor-before.txt"
   ```

   Fix or write down any `FAIL` or `WARN` first; otherwise you cannot tell what the upgrade changed.
2. **Close every `claude` and `agy` session.** They keep `engram` and `codebase-memory-mcp` processes open on the data you are about to copy.
3. **Back up** the binary and the data named in the tool's section.
4. **Upgrade** with the command in the tool's section.
5. **Run `ai-workflow compat`.** Exit `1` (`FAIL`) means that a contract broke: roll back, or adapt our code in a spec. Exit `3` with `untested version` is expected after a minor or major upgrade.
6. **Run `ai-workflow compat --live`.** Help text does not prove behaviour. This makes one model call per agent and must report no `FAIL`.
7. **Run `ai-workflow doctor --global`** and compare it with `doctor-before.txt`, above all `OWNERSHIP`, `CODEGRAPH-RETIRED`, `CBM-HEALTH` and `BUDGETS`.
8. **Accept or roll back.**
   - Accept: set the tool's `tested` version in `policies/tool-contracts.json`, run `python3 tests/validate_schemas.py --policies`, and commit it with the `compat` output in the commit body. Raise `min` only when our code needs the newer version.
   - Roll back: follow the tool's section, then repeat steps 5 and 7.

## claude

- **Upgrade:** `claude update`
- **Back up:** `~/.claude.json` and `~/.claude/settings.json`.
- **Known risks:** patch releases are frequent, so a new version can arrive without this procedure; run `ai-workflow compat` when a review starts to fail. Changes to `--json-schema`, `--tools` or `--permission-mode` break `ai-delegate`.
- **Rollback:** `claude install <version>`, for example with the `tested` version.

## agy

- **Upgrade:** `agy update`
- **Back up:** `cp -a ~/.local/bin/agy "$BK/"`, `~/.gemini/config/mcp_config.json` and `~/.gemini/config/hooks.json`.
- **Known risks:** its help lists no way to install an older version, so the copy is the only rollback. A change in `--settings` or `--mode plan` can deny file reads in headless reviews; only `--live` shows it.
- **After every upgrade, patch releases included:** run `ai-workflow compat --live --tool agy`. Its `delegate` probe also requests an MCP call and `.git/HEAD`, which `ai-delegate` denies. A `FAIL` on that line means one of these:
  - An exit code, `EMPTY_RESPONSE` or `SCHEMA_MISSING`: `agy` cancelled the run or returned no answer, so reviews can end with `REVIEW_DELEGATE_FAILED` and no verdict.
  - `mcp_result is empty`: the model did not report the MCP call. Run the check once more before you conclude anything.
  - `git_result does not report a denial`: the `deny` rule for `.git` no longer applies, or the model skipped the request.

  If it fails again, roll back, or adapt `ai-delegate` in a spec.
- **Rollback:** `cp -a "$BK/agy" ~/.local/bin/agy`, then restore the two files if they changed.

## engram

- **Upgrade:** `gentle-ai upgrade`, which downloads the binary. It can also upgrade other tools it manages: read the output of `gentle-ai update` first, and follow both sections if it lists `gentle-ai` too.
- **Back up:** `cp -a ~/.local/bin/engram "$BK/"`, `cp -a ~/.engram "$BK/engram-data"` and `engram export "$BK/engram-export.json" --all`. Copy the directory only while no session is open: the database uses a write-ahead log.
- **Known risks:** a new version can migrate `~/.engram/engram.db`, and an older binary may not read the result. A change in the arguments of `engram save` breaks the review memory and `ai-workflow memory save`; the `round-trip` probe covers it.
- **Rollback:** close every session, restore the binary, move `~/.engram` aside, and copy `"$BK/engram-data"` back to `~/.engram`. Memories saved after the backup are only in the directory you moved aside.

## gentle-ai

- **Upgrade:** `gentle-ai upgrade`; when `gentle-ai update` prints an install command for `gentle-ai` itself, use that one. Run `gentle-ai sync` only when you want its new agent files.
- **Back up:** `cp -a ~/.local/bin/gentle-ai "$BK/"`, `~/.gentle-ai`, `~/.claude/agents`, `~/.gemini/config/agents`, `~/.claude/CLAUDE.md` and `~/.claude/settings.json`.
- **Known risks:** `gentle-ai install` and `gentle-ai sync` rewrite vendor files. They can revert the local edits listed under `locally_patched` in `policies/ownership.json`, which brings back the retired `codegraph` guidance, replace managed symlinks, and change `installed_agents`.
- **After a sync, always check** `OWNERSHIP` and `CODEGRAPH-RETIRED` in `ai-workflow doctor --global`:
  - `CODEGRAPH-RETIRED` warns: run `ai-workflow migrate-codebase-memory --dry-run`, review the plan, and apply it yourself.
  - `OWNERSHIP` names a managed link: run `ai-workflow sync-links --dry-run`, then `ai-workflow sync-links --force-backup`.
  - `OWNERSHIP` names a vendor file: compare it with the backup. Add it to `locally_patched`, with a reason, only if the edit is intended.
  - If a listed file is no longer patched, remove its entry.
- **Rollback:** restore the binary and the copied directories. `gentle-ai restore` restores a configuration backup made by the tool itself.

## codebase-memory-mcp

- **Upgrade:** `codebase-memory-mcp update`
- **Back up:** `cp -a ~/.local/bin/codebase-memory-mcp "$BK/"`, `cp -a ~/.cache/codebase-memory-mcp "$BK/cbm-cache"`, `~/.claude.json` and `~/.gemini/config/mcp_config.json`.
- **Known risks:** a running daemon can keep the old version until every session is closed. If an update changes the agent configuration or `ignore_worktrees`, `CBM-HEALTH` reports it. The JSON argument of `cli list_projects` and `cli detect_changes` is deprecated: `compat --live` shows a `WARN` today and a `FAIL` once it is removed.
- **Rollback:** close every session, restore the binary, and copy the cache back. The cache can also be rebuilt by indexing the repositories again.
