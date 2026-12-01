# SupportFlow architecture

1. [Operating scope](#1-operating-scope)
2. [Source ownership and workflow](#2-source-ownership-and-workflow)
3. [Data and consistency](#3-data-and-consistency)
4. [Permissions, egress, and operations](#4-permissions-egress-and-operations)
5. [Decisions and applicable limits](#5-decisions-and-applicable-limits)

## 1. Operating scope

SupportFlow V3 P0–P1 serves enrolled synthetic agents and supervisors in one explicitly local business and site. A separate local operator uses the owner's account to enroll staff. The November 24, 2026 V3 design approval covers the operating model. [Screens](SCREEN-DESIGN-SPEC.md) · [Traceability and backlog](REQUIREMENTS-TRACEABILITY.md)

The existing CommerceHub `OrderController` handles synthetic customer/guest order access. Its IT V4/V6 migrations introduce verified customer order ownership and application-session state. They do not supply an authorized staff case API. The proposed CommerceHub C-08 owner and existing ten apps receive no writes from SupportFlow. The local model owns only its separately enrolled business namespace. [Integration decisions](#5-decisions-and-applicable-limits)

The supplied two-file handoff was read explicitly. Archive entry SHA-256 and byte lengths:

| Input | Version/bytes | SHA-256 |
| --- | --- | --- |
| [AGENTS.md](../AGENTS.md) | 2.6.2 / 69,680 | `ed3442d9bb56d176ccfb916477bd26950a78598ebdbbe1f8f6766be984136643` |
| [06_FLUTTER_SUPPORTFLOW.md](06_FLUTTER_SUPPORTFLOW.md) | V3 / 58,626 | `0eee4b86ba50569a5f54719f3dae56a56b437dba8ccb93ce3f7d0becfc9d3353` |

The SupportFlow destination and its enclosing mobile folder had no Git metadata at intake. No repository revision, branch, or remote main existed to synchronize. Nearby TeamFlow work stays outside this project. The local Codex config raises the documentation budget for this folder.

## 2. Source ownership and workflow

| Module | Owns and exposes | Storage/dependencies |
| --- | --- | --- |
| Flutter access | `AccessGate`, `AccessController`, `AccessRepository` | Device vault token and draft-key pointer. Lifecycle access check every 30 seconds in foreground and on return. |
| Flutter cases | `Workspace`, `InboxController`, `CasesRepository`, `CaseWorkRepository`, `ThreadScreen` | Typed inbox and detail, one secure intake draft and one secure work slot per active actor/site. |
| Flutter foundation | `ApiClient`, `Content`, shared widgets | Debug-only loopback HTTP. Bundled versioned English/Arabic copy with generated fallback. |
| REST adapter | `route` in `backend/src/main.ts` | Admission, headers, bounded parsing, error mapping and safe logs. |
| Local identity | `readPrincipal`, `login`, `manageAgent` | Accounts/memberships, sessions and owner audit. |
| Case intake | `createCase`, `listCases`, `caseDetail` | Cases, create events and idempotency receipts. Uses a principal from identity. |
| Staff case work | `changeCase`, `appendMessage`, `threadPage` | Scoped command receipts, state transitions, audit history and immutable entries. |

```mermaid
flowchart LR
  Agent["Agent in Flutter"] --> Views["Access gate and case screens"]
  Views --> Providers["Riverpod controllers"]
  Providers --> Repositories["Typed repositories"]
  Repositories --> Vault["OS secure storage"]
  Repositories --> REST["Loopback SupportFlow REST"]
  Owner["Local owner operator"] --> CLI["Enrollment CLI"]
  REST --> Identity["Account and session checks"]
  REST --> Cases["Case intake and scoped reads"]
  CLI --> DB[("SupportFlow PostgreSQL")]
  Identity --> DB
  Cases --> DB
```

```mermaid
sequenceDiagram
  participant UI as CreateScreen
  participant Repo as CasesRepository
  participant API as SupportFlow REST
  participant DB as PostgreSQL
  UI->>Repo: Submit validated case
  Repo->>Repo: Save draft with operation ID
  Repo->>API: POST /v1/cases
  API->>DB: Reauthorize, lock intake, insert case, event, receipt
  DB-->>API: Commit
  API-->>Repo: Return durable case DTO
  Repo-->>UI: Clear draft and open case
  Note over Repo,API: A lost response preserves the original operation ID
```

## 3. Data and consistency

[OpenAPI contract](openapi.yaml) · [Version 1 migration](../backend/migrations/001_initial.sql) · [Version 2 migration](../backend/migrations/002_case_work.sql) · [Version 3 migration](../backend/migrations/003_message_corrections.sql) · [Version 4 migration](../backend/migrations/004_inbox_snapshots.sql) · [Version 5 migration](../backend/migrations/005_inbox_snapshot_reuse.sql)

```mermaid
erDiagram
  BUSINESS ||--|{ SITE : contains
  SITE ||--o{ ACCOUNT : scopes
  ACCOUNT ||--o{ SESSION : authenticates
  ACCOUNT ||--o{ CASE : opens
  CASE ||--|{ CASE_EVENT : records
  CASE ||--|| CASE_RECEIPT : confirms
  CASE ||--o{ CASE_WORK_RECEIPT : confirms
  CASE ||--o{ CASE_MESSAGE : includes
  ACCOUNT ||--o{ ACCESS_EVENT : authorizes
```

JWTs and external issuers are outside this standalone profile. A bearer token is random 256-bit material. PostgreSQL stores its SHA-256 digest and an eight-hour expiration. Passwords use Argon2id with 19 MiB, two passes and one lane. The API checks the current account and session inside each protected transaction. Shared account locks let reads/writes complete consistently with respect to the exclusive logout, recovery or revocation lock. The owner role is independent of the agent grant. The CLI creates one owner exactly once and never addresses the owner through the agent revoke/recovery routes.

Case creation validates subject, category, priority and optional text reference. The service derives creator, site and business. Case, history and receipt commit together. An unchanged command returns its original response. A different normalized command under the same operation ID returns 409. An intake lock serializes receipt checks within a site.

The first inbox query uses one PostgreSQL statement snapshot to capture matching IDs in descending update-time and ID order. When there are additional pages, PostgreSQL stores their positions for 15 minutes. Version 5 adds a lookup index and a SHA-256 digest of the ordered remaining IDs. Within the same actor, role, site, filters and page size, a transaction lock lets equivalent concurrent opens share one unexpired set. The first page always uses current data. Reuse preserves the original expiry. A change to the remaining membership or ordering creates a new set while earlier cursors remain valid.

Each continuation checks the current staff grant, resolves frozen IDs by primary key, and applies the current business and site before returning summaries. First-page requests reclaim expired snapshots in batches of 16. Restart preserves unexpired cursors when the database and signing secret are retained. Version 4 cursors continue through the update. Version 5 can stay in place during API rollback. [Measured storage and latency](RELEASE-EVIDENCE.md)

Version 2 widens P0 constraints and adds the assignment, audit details, and transcript structures. The runner records a checksum for each migration. A failed migration rolls back. A downgrade would need a restore into a separate profile because a P0 client cannot interpret the P1 case states. The upgrade test starts with version 1 and checks the preserved case, event and receipt. The backup check restores a custom dump into a separate, empty database and rechecks it over HTTP. A real installation needs validated retention, backup custody and a recovery objective. [PostgreSQL 18 dump documentation](https://www.postgresql.org/docs/18/app-pgdump.html)

### Case work and transcript

| Action | Actor | Required state and result |
| --- | --- | --- |
| Claim | Enabled agent or supervisor | Open becomes assigned to caller |
| Assign or reassign | Supervisor | Active case gets an enabled same-site assignee. In-progress status is retained. |
| Start and resolve | Assigned agent or supervisor | Assigned becomes in progress. Resolving requires an outcome and 8–240 character summary. |
| Reopen | Supervisor | Resolved becomes open/unassigned. Previous assignment and reason remain in history. |
| Override priority | Supervisor | Update with before/after priority and current revision. |
| Record entry | Enabled staff in the case site | Active case, 1–800 characters, explicit audience and expected revision. |

`persistCommand` takes a scoped case row lock. It checks actor and receipt before checking the expected revision, then commits a change, audit event, and receipt in the same transaction. A stale revision requires review. Replaying the identical key and payload returns the original receipt even when a later revision has committed. The secure device work slot holds one pending command or private draft and never submits automatically. [PostgreSQL 18 row locks](https://www.postgresql.org/docs/18/explicit-locking.html#LOCKING-ROWS)

The supervisor assignment dialog searches usernames and pages eligible staff in username and ID order. A search starts at page one, and the current assignee is shown using the case summary. The API checks the current supervisor grant on every page. Assignment rechecks the chosen account under the existing transaction lock and commits once per operation key.

The staff transcript opens on the latest page and exposes earlier and newer navigation. Signed cursors bind the actor, case and site to a sequence boundary. All pages render in ascending order. The client keeps at most 100 entries, evicts whole pages at the opposite end, and preserves the position of a visible entry when it stays in the window. Foreground polling checks access while browsing earlier entries and appends new entries at the latest end. Legacy forward reads still begin at the oldest entry. The SQL `sf.case_public_thread` view excludes internal rows and staff metadata. Its sequence advances only on public entries. Staff history and case revision remain outside that projection. Customer access requires its own authorized case linkage.

Case details return the latest 50 staff history events and a continuation when older events exist. The continuation checks current staff access and the case scope, then uses a strict revision boundary to retrieve older entries. Flutter prepends each page in revision order and retains the cursor after a recoverable request failure.

Version 3 adds a nullable `corrects_message_id`. Corrections append a new row, retain the original author and text, and have a separate receipt. A composite foreign key binds the correction target to the same business, site, case, and visibility. The service permits the original author or a site supervisor. Staff see the target's entry number. The public view includes a correction link only when both entries are public. Saved corrections retain the link and audience in the secure local work slot and require explicit submission. [PostgreSQL foreign keys](https://www.postgresql.org/docs/18/ddl-constraints.html#DDL-CONSTRAINTS-FK) · [PostgreSQL view replacement](https://www.postgresql.org/docs/18/sql-createview.html)

## 4. Permissions, egress, and operations

### V7 Android release transport

| Capability | Owner | Acceptance and evidence |
| --- | --- | --- |
| Release HTTPS | Flutter `apiProvider`, Android Gradle, Node `main.ts` | The build provides one public DNS HTTPS origin. The release client uses standard certificate and hostname verification, sends the bearer and operation key to that origin, rejects redirects, and keeps the existing time and response bounds. Android release denies cleartext. Debug defaults to its existing loopback adapter. |
| Staff and database authority | Node `identity.ts`, `db.ts`, migrations | TLS ingress retains the staff-only Argon2 enrollment and scoped PostgreSQL session model. Operator migration and API roles are separate. Remote database configuration requires verified TLS. Current authorization is checked before cursor continuation or replay. |
| Recovery and outage | Flutter thread, operation stores, PostgreSQL | Temporary errors preserve recovery state and reduce polling until the next successful read. An authoritative denial conceals the private thread. Migration 005 is additive. Restore and restart evidence is in the release record. |

The Node TLS profile can run on a compatible host with explicit egress and protected signing, database and cursor settings. Internet-facing ingress limits, backup scheduling, hosted availability, and alert delivery remain operational gates. [Deployment and recovery](INFRASTRUCTURE-AND-COST.md) · [Verification](RELEASE-EVIDENCE.md)

| Actor | Sign in and see own session | Read/create/list cases | Enroll/recover/revoke |
| --- | --- | --- | --- |
| Anonymous | Sign in only | Denied | No access |
| Enabled agent | Yes | Own business/site only | Denied |
| Enabled supervisor | Yes | Own business/site, including assignment, priority, resolution and reopen | Denied |
| Local owner | Yes | Separate agent grant required | Agent administration from local CLI |
| Expired or revoked staff | Session denied | Denied | Denied |
| Customer | Outside P0 | Outside P0 | Outside P0 |

The service endpoint never returns case data across site/business boundaries. Unavailable details use the same 404 for unknown and out-of-scope IDs. The device clears its token and scoped draft at sign-out or detected revocation. The UI covers case content while backgrounded and revalidates the session and open transcript on return. A current thread denial removes entries, composer text, correction targets and case controls. A temporary foreground network or server failure retains the authorized view. Successful session refresh applies current roles and site scope. When the authenticated site changes, the app hides the old workspace, clears the inaccessible site's local draft and work slot, and moves the draft pointer to the current site before revealing it. Asynchronous results apply to their originating session, case and request generation. Local credential removal checks the expected token before clearing the vault. Offline sign-out can clear the device without confirming remote revocation. Pending create warnings explain that signing out discards the local retry key.

| Data | Destination | Retention/control |
| --- | --- | --- |
| Password and token | Platform vault/device and loopback API as applicable | Password travels on the local debug connection for authentication only. Hash in PostgreSQL, token in vault, digest in DB. No account credentials in the app bundle. |
| Case and scoped draft | App-owned database and device secure storage | Data is synthetic. Case/digest in DB. Draft cleared on completion/sign-out/revocation. |
| Operational request metadata | Local process stdout | Outcome, API version, correlation and duration. No case bodies, URL paths, credentials or identity values. |
| Native app backups | Device/cloud transfer | Android opt-out and exclusion rules; iOS vault accessibility tied to the current device, subject to simulator/device checks. |

Loopback Host and browser Origin/Fetch Metadata checks supplement identity. The runtime role cannot modify memberships or schema. PostgreSQL is not exposed to handsets. Controls include bounded JSON/headers/body and responses, a six-client pool, SQL lock/statement deadlines, process-local admission, a 24/minute login budget and two concurrent password checks. These budgets apply to the local single-process profile. Data retention, persistent rate limits, protected operator credentials and transport readiness remain requirements for employee operation.

The local operator checks `/readyz` first when a case command fails. Check the PostgreSQL profile log and API correlation/status, then restart only the SupportFlow service. Retry uncertain case commands using the same key. A restored profile is read and reconciled before its use. Monitoring and alert routing are not operated for the local slice.

## 5. Decisions and applicable limits

| Integration | Current owner and surface | Status and next prerequisite |
| --- | --- | --- |
| Local cases and agents | SupportFlow, REST v1 and the owner CLI | Approved local scope. See the independent persistence and authorization evidence. |
| Shared cases and customer visibility | Proposed CommerceHub C-08 | Pending separately approved staff entitlement, visibility contract, and single-writer cutover. |
| Customer and order context | CommerceHub order services | A verified, minimal staff read adapter needs its own authorization and ownership proof. |
| Release identity and transport | Owner-approved issuer and authenticated HTTPS | Pending issuer, redirect and namespace decisions and release authorization. |

- Use standalone PostgreSQL instead of wiring a synthetic CommerceHub session into support access. The local release boundary has one namespace and one case writer. Before any C-08 federation, authorize the shared module, export consistently, preview mappings for business/site/account/case IDs, reconcile counts/visibility, freeze local writes, verify new reads, then switch writers. Business export UI and cross-app migration are deferred.
- Use Riverpod view models and simple gated navigation. Compact shows one screen. At 840 logical pixels and compatible text size the detail sits beside the inbox. Session loss clears selection. Provider overrides permit widget tests without treating them as persistence proof. [Flutter app architecture](https://docs.flutter.dev/app-architecture/guide)
- Use foreground authorization checks, explicit inbox refresh, and five-second polling in the open P1 staff thread.
- Use local Android debug networking. Release transport remains unset pending an approved authenticated HTTPS endpoint. The iOS project targets native iPhone/iPad and requires separate Xcode evidence. [Flutter mobile network policy](https://docs.flutter.dev/release/breaking-changes/network-policy-ios-android)

[Local case authority ADR](adr/0001-local-case-authority.md) · [Device and release evidence](RELEASE-EVIDENCE.md) · [Infrastructure and cost](INFRASTRUCTURE-AND-COST.md)
