# API Versioning, Deprecation & Sunset Policy

## Versioning Policy
- Use explicit major URI versioning (`/v1/...`, `/v2/...`) for public breaking changes; additive non-breaking fields do not require a major bump.
- Never remove fields, narrow accepted enums, or change response types inside an active major version (`oasdiff breaking` enforces this in CI).

## Deprecation & Sunset Headers
- Deprecated endpoints MUST emit RFC 8594 / RFC 9745 headers on every response:
  - `Deprecation: true` (or `@<unix-timestamp>`)
  - `Sunset: <HTTP-date>` (minimum 90-day consumer migration window for external APIs)
  - `Link: <https://docs.example.com/migrations/v2>; rel="deprecation"`
- Track active consumer traffic per deprecated route and notify remaining callers at 60, 30, and 7 days prior to sunset.
