---
name: pack-mobile-rn
description: Enforce React Native and Expo secure storage, runtime permissions, validated deep links, EAS build/OTA discipline, and RNTL/Maestro testing gates.
---

# Mobile React Native / Expo Pack Skill

Apply whenever modifying React Native / Expo screens, native config, storage, deep links, or release files:
1. Store tokens and sensitive PII only in `expo-secure-store` (iOS Keychain / Android Keystore); never store secrets in `AsyncStorage` or expose private keys via `EXPO_PUBLIC_*`.
2. Request OS permissions just-in-time with denial/Settings fallbacks and keep `PrivacyInfo.xcprivacy` and Play Data Safety declarations accurate.
3. Treat deep-link URLs (`apple-app-site-association`, `assetlinks.json`, custom schemes) as untrusted input: validate route params and gate protected targets behind auth.
4. Keep EAS Build profiles (`development`, `preview`, `production`) isolated with `runtimeVersion` compatibility and zero committed signing secrets.
5. Verify changes with Jest + React Native Testing Library and keep `e2e/maestro/` smoke flows green before release.
