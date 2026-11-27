# Data and API contracts

[Versioned OpenAPI](openapi.yaml) · [Schema and grants](../backend/migrations/001_initial.sql) · [ERD and transaction boundaries](03-ARCHITECTURE.md#3-data-and-consistency)

| Concept | Source of truth | Client treatment |
| --- | --- | --- |
| Business/site and staff membership | Local enrollment tables | Revalidated server session with read-only scope labels |
| Open case and audit event | PostgreSQL case and event rows | Render from returned DTO after durable commit |
| Retry receipt | PostgreSQL case receipt keyed by scope and operation | Cache one pending operation in secure storage for explicit replay |
| Optional order reference | User-entered case field | Display as unverified text |
| Session expiry and revocation | PostgreSQL session and current account state | Conceal when authorization fails and clear local token |

Times are persisted as UTC instants. Formatting uses the active device locale and local time zone. Inbox snapshot ordering uses millisecond update time plus case ID. A new filter or an expired cursor starts a fresh page. [Migration and restore](03-ARCHITECTURE.md#3-data-and-consistency)
