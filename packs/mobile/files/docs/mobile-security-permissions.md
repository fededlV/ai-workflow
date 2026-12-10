# Mobile Security, Storage & OS Permissions (React Native / Expo)

Enforce defense-in-depth on untrusted client devices where binaries and local files can be inspected.

## 1. Secure Storage vs. Local Cache
- **Secrets & Tokens:** Always use `expo-secure-store` (backed by iOS Keychain and Android Keystore) with `AFTER_FIRST_UNLOCK` or stricter accessibility, and clear tokens on logout/account switch.
- **Prohibited Storage:** **Never** store access tokens, refresh tokens, PINs, or regulated PII in `AsyncStorage`, plain SQLite, or unencrypted MMKV.
- **Client Bundle Hygiene:** Treat every `EXPO_PUBLIC_*` variable as public. Private API keys, webhook secrets, and service-role tokens belong strictly on the backend.

## 2. Runtime OS Permissions & Store Privacy
- **Just-in-Time Requests:** Request camera, location, notifications, or biometrics only when the user triggers the feature—never on cold launch.
- **Graceful Denial:** Handle `denied` and `blocked` states cleanly with non-blocking UI and a direct `Linking.openSettings()` action.
- **Privacy Declarations:** Maintain iOS `PrivacyInfo.xcprivacy` (required reason APIs + tracking domains) and Android Play Console Data Safety forms in sync with every native SDK upgrade.

## 3. Transport & OTA Integrity
- Enforce HTTPS/TLS 1.2+ only; disable cleartext traffic in production Android manifests and iOS ATS exceptions.
- Enable `expo-updates` code signing when shipping production OTA updates so devices reject unsigned bundles.
- Redact tokens, emails, and device IDs from crash reports (Sentry/Crashlytics) and analytics events.
