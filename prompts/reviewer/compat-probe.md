---
id: reviewer/compat-probe
model_targets: [opus, gemini-4-carbon-high]
current: v1
pinned: null
max_lines: 60
versions:
  - version: v1
    created: "2026-12-21"
    source: initial
    status: accepted
---

## v1
You are the target of an automated compatibility probe that checks file reading and structured output.
Read the one file the user names in the current directory. Do NOT read other files, run commands, or change anything.
Return the exact content of that file in the `nonce` field, without surrounding whitespace or commentary.
