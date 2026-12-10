# Mobile Quality & Release Checklist (React Native / Expo)

Use this checklist before shipping any React Native / Expo build or OTA update:

## Security & Privacy
- [ ] Store auth tokens, refresh tokens, and sensitive PII exclusively in `expo-secure-store` (iOS Keychain / Android Keystore)—never in `AsyncStorage` or unencrypted MMKV.
- [ ] Keep all private API keys and secrets off the client bundle (never expose secrets via `EXPO_PUBLIC_*` env vars).
- [ ] Request OS permissions just-in-time with clear rationale, handle denial with a Settings link, and keep `PrivacyInfo.xcprivacy` + Play Data Safety declarations accurate.

## Navigation, Deep Links & Resilience
- [ ] Validate all deep-link route params (`apple-app-site-association` / `assetlinks.json` / custom scheme) against strict allowlists and gate protected routes behind auth state.
- [ ] Handle offline state, background/foreground transitions, and idempotent retries without corrupting local cache or dropping mutations.
- [ ] Verify font scaling, accessible labels (`accessibilityLabel`, `accessibilityRole`), and minimum `44x44pt` touch targets.

## Build, OTA & Testing Gates
- [ ] Isolate EAS Build profiles (`development`, `preview`, `production`) with `appVersionSource: "remote"`, `autoIncrement: true`, and `runtimeVersion` (`fingerprint`) policy.
- [ ] Pass Jest + React Native Testing Library unit/component suites and Maestro/Detox E2E smoke flows before store submission.
