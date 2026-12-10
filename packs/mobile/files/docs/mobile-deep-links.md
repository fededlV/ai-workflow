# Mobile Deep Links & Navigation Contract

Design deep links as untrusted external entrypoints into your navigation tree.

## 1. Link Verification Infrastructure
- **iOS Universal Links:** Serve `/.well-known/apple-app-site-association` over HTTPS (no redirects, `application/json`) listing exact Team ID + Bundle ID and allowed path prefixes.
- **Android App Links:** Serve `/.well-known/assetlinks.json` with production SHA-256 signing certificate fingerprints (both Play App Signing and upload/staging keys as needed).
- **Custom URI Schemes:** Reserve custom schemes (`myapp://`) for local dev and OAuth PKCE callbacks; prefer verified HTTPS Universal/App Links for user-facing links to prevent scheme hijacking.

## 2. Route Validation & Input Sanitization
- Validate every incoming path and query parameter with a strict schema (e.g., UUID/slug regex, numeric bounds) inside Expo Router / React Navigation linking config before rendering or fetching.
- Reject arbitrary redirect URLs (`next=`, `redirect=`) unless they match an explicit internal route allowlist—preventing open-redirect and phishing flows.

## 3. Auth-Gated & Deferred Deep Links
- When an unauthenticated user opens a protected deep link, store only the validated internal route target in memory/state, complete authentication, and resume navigation once.
- Test cold-start, warm-start, invalid-route fallback (404/home), and logged-out deep links on both iOS and Android before release.
