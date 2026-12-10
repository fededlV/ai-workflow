# Mobile Testing Pyramid & EAS Release Gates

Maintain fast local feedback loops and deterministic native builds across iOS and Android.

## 1. Testing Pyramid
- **Unit & Component (Jest + React Native Testing Library):** Test hooks, state transitions, offline reducers, and screen interactions using accessible queries (`getByRole`, `getByLabelText`) rather than brittle test IDs alone.
- **E2E Critical Flows (Maestro / Detox):** Keep declarative smoke flows under `e2e/maestro/` covering cold launch, auth/onboarding, core happy path, and offline/error recovery; run against preview builds in CI.

## 2. EAS Build & OTA Update Discipline
- **Profile Isolation (`eas.json`):** Maintain distinct `development` (dev client), `preview` (internal distribution), and `production` (store release with `autoIncrement: true`) profiles mapped to separate `channel` values.
- **Runtime Compatibility:** Use `runtimeVersion: { "policy": "fingerprint" }` (or explicit native-bump policy) so EAS Update OTA bundles never load onto incompatible native binaries.
- **Secrets Management:** Store signing credentials and build-time secrets in EAS Secrets / CI OIDC—never commit keystores, `.p8`, `.p12`, or `google-services` private keys.

## 3. Store Pre-Submission Gates
- Verify release build runs in Release mode (Hermes enabled, zero `__DEV__` branches leaking, zero redbox/console secrets).
- Confirm App Store (`PrivacyInfo.xcprivacy`, export compliance, review demo notes) and Google Play (target SDK level, Data Safety, 64-bit native libs) checks pass before promotion.
