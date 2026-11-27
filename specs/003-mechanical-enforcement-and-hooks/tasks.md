# Tasks: `003-mechanical-enforcement-and-hooks`

- **Spec:** `specs/003-mechanical-enforcement-and-hooks/spec.md` (`Status: Draft`)
- **Tier:** `Tier 3` (Requires cross-vendor Spec-Challenge + `Status: Approved` + cross-vendor adversarial review)
- **Max Slice Bound:** `<= 400` authored changed lines per commit

---

## Slice Order & Dependencies

- **T1a** (`hooks/pre-tool-guard.py` dual-agent native contracts, `shlex` evasion checks, `git push` ask, self-protection + `S3.1a`/`S3.1b`/`S3.4` tests in `tests/test_hooks.sh`) — *depends on `specs/001`*
  - **Commit:** `feat(hooks): add dual-agent PreToolUse command and self-protection guard`
  - **Verify:** `bash tests/test_hooks.sh`
  - **Risk:** `Risk: security (exact Claude/Antigravity JSON contracts and evasion resistance)`

- **T1b** (Surface-scoped `Status: Approved` spec gate in `hooks/pre-tool-guard.py` + `S3.2` tests) — *depends on T1a*
  - **Commit:** `feat(hooks): add surface-scoped Status: Approved spec gate to PreToolUse guard`
  - **Verify:** `bash tests/test_hooks.sh`
  - **Risk:** `Risk: security (must scope approval to matching Surfaces globs)`

- **T2** (`hooks/commit-guard.sh` + `templates-optional/lefthook.yml` + `hooks/ci-spec-gate.py` + `docs/enforcement-matrix.md` + `S3.3`/`S3.6` tests) — *depends on T1b*
  - **Commit:** `feat(hooks): add commit-guard, opt-in lefthook, CI spec gate, and enforcement matrix`
  - **Verify:** `bash tests/test_hooks.sh`
  - **Risk:** `Risk: delivery/env (exempt merge/revert/fixup commits and exclude lockfiles)`

- **T3** (`ai-workflow sync-links --with-hooks [--dry-run]` preserving Orca hooks + update `AGENTS.md` High-Risk Surfaces with `hooks.json` & `hooks/**` + register `tests/test_hooks.sh` in `tests/run_all.sh`) — *depends on T2, `specs/002`*
  - **Commit:** `feat(sync): wire dual-agent hooks with Orca preservation and run_all registration`
  - **Verify:** `bash tests/run_all.sh`
  - **Risk:** `Risk: security (Ask First action mutating settings.json and hooks.json; backup mandatory)`
