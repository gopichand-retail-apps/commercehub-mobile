# Data and API contracts

[Versioned OpenAPI](openapi.yaml) · [Schema and grants](../backend/migrations/001_initial.sql) · [ERD and transaction boundaries](03-ARCHITECTURE.md#3-data-and-consistency)

| Concept | Source of truth | Client treatment |
| --- | --- | --- |
| Business/site and staff membership | Local enrollment tables | Revalidated server session with read-only scope labels |
| Open case and audit event | PostgreSQL case and event rows | Render from returned DTO after durable commit |
| Retry receipt | PostgreSQL case receipt keyed by scope and operation | Cache one pending operation in secure storage for explicit replay |
| Optional order reference | User-entered case field | Display as unverified text |
| Session expiry and revocation | PostgreSQL session and current account state | Conceal when authorization fails and clear local token |

Times are persisted as UTC instants. Formatting uses the active device locale and local time zone. Inbox snapshot membership and order stay fixed for 15 minutes from the first page. The cursor binds actor, business, site, filters and page size. A refresh starts a new snapshot. After deploying version 4, pre-upgrade cursors require a refresh. Case detail returns `nextEventCursor` when a staff member can load an earlier page from `GET /v1/cases/{id}/history?before=…`. History pages contain up to 50 events in ascending revision order. Each continuation checks current authorization. [Migration and restore](03-ARCHITECTURE.md#3-data-and-consistency)
