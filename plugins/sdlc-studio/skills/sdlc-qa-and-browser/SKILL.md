---
name: sdlc-qa-and-browser
description: Validate user-facing web applications end-to-end in a real browser, checking DOM state, console and network errors, responsive layout, and accessibility without bypassing human gates.
---

# SDLC QA & Browser Verification

Use this skill when validating frontend changes, interactive user flows, or full-stack web features against acceptance criteria (`S#`).

## 1. End-to-End Verification Checklist

1. **Interactive Flow Execution:** Exercise each user-visible acceptance criterion end-to-end in the browser (navigation, forms, state transitions, validation errors, and persistence across page reload).
2. **Runtime Telemetry:** Inspect browser console logs for uncaught exceptions or React/runtime warnings, and verify network responses for unexpected `4xx`/`5xx` failures.
3. **Layout & Accessibility:** Spot-check responsive viewports, form labels, focus order, keyboard navigation, and readable contrast.
4. **Prompt Alignment:** Pair delegated QA runs with `qa/browser-e2e` via `ai-delegate` when running cross-agent verification.

## 2. Hard Safety Boundaries

- Never bypass CAPTCHAs, anti-bot challenges, login MFA, or payment gates; pause immediately and report the block to the human.
- Capture concrete evidence (visited URLs, observed DOM states, and verified screenshots) for every `S#` verdict.
