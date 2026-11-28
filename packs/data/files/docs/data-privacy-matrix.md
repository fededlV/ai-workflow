# Data Privacy & PII Governance Matrix

## PII Classification
| Field / Entity | Classification | Storage Encryption | Log Redaction | Purpose / Legal Basis |
| :--- | :--- | :--- | :--- | :--- |
| Email / Phone | Direct PII | Encrypted at rest + TLS | Mandatory scrub | Account auth / notifications |
| IP Address / Device ID | Indirect PII | Encrypted at rest | Hash or truncate | Fraud / security audit |
| Payment / Gov ID | Restricted / Regulated | Tokenized / Vaulted | Never logged | Billing / compliance |

## Retention & Right-to-Erasure
- **Data Minimization:** Collect only fields strictly required by the feature spec; prohibit unindexed free-form PII dumps.
- **Retention Schedule:** Define explicit TTL per table (e.g., audit logs 365d, soft-deleted accounts 30d) with automated purge jobs.
- **Right-to-Erasure (GDPR/CCPA):** Document cascading delete or cryptographic anonymization across primary DB, read replicas, search indexes, caches, and analytics exports (backups age out per encrypted retention window).
