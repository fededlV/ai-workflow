# Handoff Log: `021-automated-review-gates-and-engram-sync`

- **Current Phase:** `Complete` (T1–T9 done; T10, the human `$HOME` installation, is pending)
- **Risk Tier:** Tier 3 (Critical)
- **Author Vendor:** Claude Code
- **Reviewer:** Gemini (`architect/spec-challenge`, `reviewer/adversarial-diff-review`)

## Parent Evidence (2026-12-15)

- `agy` read probes in a throwaway repository, `plan` mode with `deny: ["command(*)"]`:
  - `869b6a5a-a9ba-42ef-a30f-36a32d2869c1`: root file plus `.git/` file, no allow rule: `SUCCESS`, empty response, `read_file` denied, exit `0`.
  - `31bd6863-663d-4958-9e26-fa9c20cc628a`: root file, no allow rule: content returned.
- Labelled sequential probes (`<G>` is the absolute `.git/ai-workflow` path):
  - `31e99586-52d4-41a0-9efc-bd5537a350ea`, `{"permissions":{"allow":[],"deny":["command(*)"]}}`, read `<G>/diff.patch`: `{"status":"SUCCESS","response":"",...,"denied_actions":[{"action":"read_file","display_name":"ReadFile"}]}`.
  - `72aa5abf-bb8b-4256-9a03-8b975d402f9a`, `{"permissions":{"allow":["read_file(<G>/diff.patch)","read_file(<G>/ev.txt)"],"deny":["command(*)"]}}`, read both: `{"status":"SUCCESS","response":"TOKEN_GITDIR_7741\nE_5520\n",...}` with no `denied_actions` key.
  - `18e01b4c-b2a1-490a-a862-6d4f008878ed`, shell attempt with `command(*)` denied: `response` is `DENIED`, with no `denied_actions` key.
- A 131,000-byte argv string passed; 131,072 bytes failed with `E2BIG`.
- `engram save` usage: `engram save <title> <content> [--type TYPE] [--project PROJECT] [--scope SCOPE] [--topic TOPIC_KEY] [--org ORG]`.
- `printf '{"cwd":"<repo>"}' | engram hook resolve-hook-project` printed `{"project":"ai-workflow","project_path":"<repo>","project_source":"git_remote"}`, exit `0`.
- Existing `Stop` entry in `~/.claude/settings.json`: `{"matcher":"","hooks":[{"type":"command","command":"gentle-ai review stop-hook --agent claude-code","timeout":60}]}`.
- The highest existing ADR is `0006`.
- Two `engram save --topic` calls with the same topic returned the same ID and left one observation.

## Build Notes

- **T3 correction to A5/S21.8 (after approval):** `resolve-hook-project` prints `{}` for a repository without memories (seen in throwaway repositories and one real one), so first saves would always have been skipped. The module now lets `engram save` detect the project from the working directory. The observable result in S21.8 is unchanged.

- **Live proof (S21.11), throwaway repository, `agy` 1.5.30, `adversarial-diff-review@v3`:**
  - `e4eaeeef-2b20-4baf-9747-34820d469404`: planted defect (`split(100, 3)` loses one cent). `FAIL`, exit `1`; it named the lost remainder and the missing test.
  - After the fix the receipt was `stale`.
  - `14a4b341-34a0-4035-a629-b2f32c16d530`: `PASS`, exit `0`; the receipt was `current`.
- **T7:** the hook patch passed `tests/test_hooks.sh` in a throwaway clone (7 of 7). The human applied it on 2026-12-15 (commit `c06ba18`).

## Audit Disposition

- **audit-r1 (Gemini): FAIL, 1 blocking, 4 non-blocking.**
  - Blocking, fixed: the runner's Engram save had no test. `tests/test_review_runner.sh` now covers saved content, both kinds, reviews without a verdict, and Engram failure.
  - Fixed: stray test output, tier forwarding assertion, unwritable session marker test.
  - Accepted: a commit whose own command text contains `engram save` suppresses the `S21.9` reminder. It fails open, and the module is now human-edited.

- **audit-r2 (Gemini): PASS, 0 blocking, 3 low-risk observations.** Accepted without changes.

- **audit-r3 (Gemini, after the fixes): PASS, 0 blocking, 3 low-risk observations.** Accepted without changes.

## Gentle AI Review Disposition

The full candidate exceeded the tool's context budget, so three slices and the resulting fixes were reviewed separately. All four were approved.

- **Slice 1, `509db1b` (`ai-delegate`):** fixed: edit mode no longer turns an empty response or a denied read into a retryable failure; the error names a denied read.
- **Slice 2, `6762cc3`..`ea04343` (Engram, runner, gate):** one blocking finding, fixed in `d43e36f`: a spec in `Verify` whose diff cannot be built blocked every stop. Also fixed: one-hour pause after an attempt without a verdict, exit `2` for filesystem errors, linear commit pattern, isolated closure saves, and the reason behind a `stale` status.
- **Slice 3, `c06ba18` (hooks):** fixed: a missing gate script blocked every stop (`python3` exits `2`), user handlers in a shared entry were dropped, and a final newline was added to existing files.
- **Accepted:** naming and test-style suggestions, and the pre-existing `CLAUDE_MARKER` mismatch when the repository path needs shell quoting.
- The human approved the resulting changes to `S21.2`, `S21.7` and `S21.10` on 2026-12-15.
- **Fixes, `9dafe20`:** approved with one warning and five suggestions, accepted as follow-ups. The warning: an `edit` delegation with an empty response or a denied read now exits `0` without a notice on stderr.

## Spec-Challenge Disposition

- **Round 1 (Gemini): NOT READY, 4 blocking, 5 important, 4 minor.** All accepted. Main changes: `Complete` no longer diffs or checks staleness; labelled permission probes recorded; repeatable and sanitized `--allow-read`; attempt IDs separated from round counts; a current `FAIL` no longer triggers a re-run; gate script protected; T4 and T6 split.
- **Round 2 (Gemini): NOT READY, 2 blocking, 5 important, 5 minor.** All accepted. Main changes: `Complete` requires an explicit `PASS`, locally or in `handoff.md`; diff markers are removed before secret scanning; global and per-spec exemptions separated; hook files validated before any write; closure saves run last with one shared budget; evidence kept outside the repository.
- **Round 3 (Gemini): READY FOR APPROVAL, 0 blocking, 2 important, 3 minor.** All folded in afterwards; these last edits were not re-challenged. Approved by the human on 2026-12-15.

## Delegation Sessions

| Task | Agent | Model | Session ID | Worktree | Updated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| T0 | gemini | - | 02e22844-38fb-4dca-adfb-3b98ecb2b811 | - | 2026-12-15 |
| T0-r2 | gemini | - | b9b928ee-5b93-4e9d-b0d1-3923e2b10724 | - | 2026-12-15 |
| T0-r3 | gemini | - | f1015294-1733-4bd6-b9c3-73da71e2cbef | - | 2026-12-15 |
| audit-r1 | gemini | - | 8ffc16d9-6dd9-4065-82f4-eaac34f955dd | - | 2026-12-15 |
| audit-r2 | gemini | - | 2bd7f0ce-0eaa-4a59-b7ac-3001d2a5fb6e | - | 2026-12-15 |
| audit-r3 | gemini | - | e3331cf7-93c2-4639-bad3-db9b88344fbd | - | 2026-12-15 |

## Prompt Versions

| Task | Prompt ID@Version | Builder Model | Verifier Model | RDD Receipt | Findings |
| :--- | :--- | :--- | :--- | :--- | :--- |
| T0 | architect/spec-challenge@v2 | - | - | - | - |
| T0-r2 | architect/spec-challenge@v2 | - | - | - | - |
| T0-r3 | architect/spec-challenge@v2 | - | - | - | - |
| audit-r1 | reviewer/adversarial-diff-review@v3 | - | - | - | FAIL |
| audit-r2 | reviewer/adversarial-diff-review@v3 | - | - | - | PASS |
| audit-r3 | reviewer/adversarial-diff-review@v3 | - | - | - | PASS |

## Durable Decisions & Rationale

| Date | Actor | Decision | Rationale / Tradeoff | Ref |
| :--- | :--- | :--- | :--- | :--- |
| 2026-12-15 | Claude Code (proposed) | The hook requests the review; it does not call Gemini | Reviews take minutes, need parent evidence, and must be visible | spec.md §1 |
| 2026-12-15 | Claude Code (proposed) | Opt-in through a spec field | Keeps existing approved specs silent and makes sending code to Gemini explicit | S21.1 |
