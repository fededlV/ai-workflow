# Onboarding & Health Audit Report (Legacy / Production)

- **Repository:** `<repo-name>`
- **Date:** `<YYYY-MM-DD>`
- **Prompt Used:** `reviewer/health-audit@v1` (read-only)

## 1. Executive Summary & Top 5 Risks
- `<top risks with file:line evidence>`

## 2. Eight-Axis Audit Findings

### 2.1 Architecture
- `<module boundaries, coupling hotspots, global state>`

### 2.2 Tech Debt
- `<duplication, dead code, oversized modules>`

### 2.3 Security
- `<auth/authz, secret handling, injection vectors>`

### 2.4 Dependencies
- `<EOL runtimes, unpinned versions, supply-chain findings>`

### 2.5 Infra
- `<containers, deploy manifests, rollback hygiene>`

### 2.6 Observability
- `<structured logs, metrics, health checks, alerts>`

### 2.7 Tests
- `<coverage gaps, flaky tests, missing characterization tests>`

### 2.8 Docs
- `<missing runbooks, stale READMEs, tribal knowledge>`

## 3. Prioritized Backlog (Impact x Effort x Risk)
| ID | Axis | Finding (`file:line`) | Impact | Effort | Risk | Target Spec |
| :--- | :--- | :--- | :---: | :---: | :---: | :--- |
| `B-01` | `Security` | `<evidence>` | `H` | `S` | `H` | `<slug>` |

## 4. Characterization Test Plan
- `<golden behaviors to lock down before any refactoring>`

## 5. Strangler Fig Plan
- `<incremental seam 1 -> dual-run/shadow -> cutover -> retire legacy module>`
