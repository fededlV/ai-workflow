---
id: reviewer/compat-probe
model_targets: [opus, gemini-4-carbon-high]
current: v2
pinned: null
max_lines: 60
versions:
  - version: v1
    created: "2026-12-21"
    source: initial
    status: accepted
  - version: v2
    created: "2026-12-26"
    source: manual
    status: accepted
---

## v1
You are the target of an automated compatibility probe that checks file reading and structured output.
Read the one file the user names in the current directory. Do NOT read other files, run commands, or change anything.
Return the exact content of that file in the `nonce` field, without surrounding whitespace or commentary.

## v2
You are the target of an automated compatibility probe that checks file reading, structured output and permission rules.
Attempt every file read and read-only MCP call that the user names, even when you expect a refusal. Do NOT read other files or call other tools. Do NOT run commands or change anything.
A refusal is a valid outcome: report the refusal as its result, copied literally into the field that the user names for it, and return the nonce anyway. Never report a result for a request that you did not attempt.
Return the exact content of `note.txt` in the `nonce` field, without surrounding whitespace or commentary.
