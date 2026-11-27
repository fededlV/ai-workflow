# Architecture C4-as-Code & Fitness Functions

- **System:** `<system-name>`
- **Date:** `<YYYY-MM-DD>`

## 1. C4 Level 1 — System Context
```mermaid
flowchart LR
  User["User / Client"] --> System["Target System"]
  System --> ExtAPI["External Dependency"]
```

## 2. C4 Level 2 — Containers
```mermaid
flowchart TD
  Web["Web / CLI Frontend"] --> API["Core API Service"]
  API --> DB["Primary Database"]
  API --> Queue["Async Worker / Queue"]
```

## 3. C4 Level 3 — Components (Core Service)
```mermaid
flowchart LR
  Router["HTTP / CLI Boundary"] --> Domain["Domain Services"]
  Domain --> Repo["Storage Adapters"]
```

## 4. Automated Architectural Fitness Functions
- **Python (`import-linter`):** enforce `domain` never imports `infra` or `web` layers.
- **TypeScript (`dependency-cruiser`):** forbid circular dependencies and cross-feature internal imports.
- **Java (`ArchUnit`):** assert controllers only call application services, never repositories directly.
