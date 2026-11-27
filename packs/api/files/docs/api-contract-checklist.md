# API Contract Checklist

- Version all public endpoints (`/v1/...`) and document breaking-change deprecation windows.
- Validate request/response schemas against OpenAPI 3.1 (`Schemathesis` or `Pact` contract tests).
- Require idempotency keys on mutating payment/stateful POST endpoints and enforce explicit authz per route.
- Return RFC 9457 Problem Details JSON on 4xx/5xx without leaking stack traces or internal secrets.
