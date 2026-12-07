# SupportFlow architecture

1. [Operating scope](#1-operating-scope)
2. [Source ownership and workflow](#2-source-ownership-and-workflow)
3. [Data and consistency](#3-data-and-consistency)
4. [Permissions, egress, and operations](#4-permissions-egress-and-operations)
5. [Decisions and applicable limits](#5-decisions-and-applicable-limits)
6. [Screens, entry points and role-only actions](#6-screens-entry-points-and-role-only-actions)
7. [Use-case map](#7-use-case-map)
8. [Write and recovery paths](#8-write-and-recovery-paths)
9. [Trust boundaries, keys and observation](#9-trust-boundaries-keys-and-observation)
10. [Guided walkthrough and extension exercise](#10-guided-walkthrough-and-extension-exercise)
11. [Capability status and requirements traceability](#11-capability-status-and-requirements-traceability)

## 1. Operating scope

An agent records a public reply and an internal note before handing a case to the supervisor. Staff with current access to that business and site see both entries and their linked corrections. The customer projection exposes only public replies and public corrections, without staff authorship. The SupportFlow service owns the thread and its receipts. Customer delivery and CommerceHub lookup require their own services. [Screens](SCREEN-DESIGN-SPEC.md) · [Traceability and backlog](REQUIREMENTS-TRACEABILITY.md)

Synthetic IT uses a loopback API and operator-issued passwords. A workforce build uses the system browser, an isolated Supabase issuer and the same Node service with verified TLS. The service resolves the verified issuer and subject to the existing staff UUID and authorizes current business, site and role inside each database transaction. [Workforce setup and operator linking](../README.md#configure-workforce-sign-in)

The existing CommerceHub `OrderController` handles synthetic customer/guest order access. Its IT V4/V6 migrations introduce verified customer order ownership and application-session state. They do not supply an authorized staff case API. The proposed CommerceHub C-08 owner and existing ten apps receive no writes from SupportFlow. The local model owns only its separately enrolled business namespace. [Integration decisions](#5-decisions-and-applicable-limits)

The supplied two-file handoff was read explicitly. Archive entry SHA-256 and byte lengths:

| Input | Version/bytes | SHA-256 |
| --- | --- | --- |
| [AGENTS.md](../AGENTS.md) | 2.6.2 / 69,680 | `ed3442d9bb56d176ccfb916477bd26950a78598ebdbbe1f8f6766be984136643` |
| [06_FLUTTER_SUPPORTFLOW.md](06_FLUTTER_SUPPORTFLOW.md) | V3 / 58,626 | `0eee4b86ba50569a5f54719f3dae56a56b437dba8ccb93ce3f7d0becfc9d3353` |

## 2. Source ownership and workflow

| Module | Owns and exposes | Storage/dependencies |
| --- | --- | --- |
| Flutter access | `AccessGate`, `AccessController`, `AccessRepository`, `WorkforceClient` | Device vault holds credentials and draft-key pointer. Workforce refresh is serialized and preserves the local session handle. Lifecycle access check every 30 seconds in foreground and on return. |
| Flutter cases | `Workspace`, `InboxController`, `CasesRepository`, `CaseWorkRepository`, `ThreadScreen` | Typed inbox and detail, one secure intake draft and one secure work slot per active actor/site. |
| Flutter foundation | `ApiClient`, `Content`, shared widgets | HTTPS to the configured origin in release builds, loopback HTTP in debug builds. Bundled versioned English/Arabic copy with generated fallback. |
| REST adapter | `route` in `backend/src/main.ts` | Admission, headers, bounded parsing, error mapping and safe logs. |
| Local identity | `readPrincipal`, `login`, `manageAgent` | Accounts/memberships, sessions and owner audit. |
| Workforce identity | `verifyWorkforceToken`, `readWorkforcePrincipal`, `manageWorkforceIdentity` | Issuer signature, audience, expiry and OAuth session checks. Migration 006 adds immutable issuer/subject links and session revocations. The API role reads links. Only the operator role writes them. |
| Case intake | `createCase`, `listCases`, `caseDetail` | Cases, create events and idempotency receipts. Uses a principal from identity. |
| Staff case work | `changeCase`, `appendMessage`, `threadPage` | Scoped command receipts, state transitions, audit history and immutable entries. |

```mermaid
flowchart LR
  Agent["Agent in Flutter"] --> Views["Access gate and case screens"]
  Views --> Providers["Riverpod controllers"]
  Providers --> Repositories["Typed repositories"]
  Repositories --> Vault["OS secure storage"]
  Repositories --> REST["SupportFlow REST"]
  Views --> Browser["System browser and Supabase Auth"]
  Owner["Workforce or synthetic IT operator"] --> CLI["Enrollment CLI"]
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

## 6. Screens, entry points and role-only actions

The app has no URL router. [`AccessGate`](../mobile/lib/main.dart) shows [`AccessScreen`](../mobile/lib/features/access/access_screen.dart) without a session and [`Workspace`](../mobile/lib/features/cases/workspace.dart) with one. `Workspace` keeps `_creating` and `_caseId` and decides the screen. At 840 logical pixels or wider, with text scale at most 21/16, the inbox (380 wide) sits beside the detail. Otherwise one screen shows at a time and the back button or system back returns to the inbox.

| Surface | Source | Reached by | Notes |
| --- | --- | --- | --- |
| Sign-in | `access_screen.dart` | No session, revoked session, sign-out | Synthetic IT uses username and password. Workforce builds show the configured Google, Microsoft, Apple and Facebook providers. An incomplete workforce profile displays a configuration error. |
| Owner notice | `workspace.dart` | Owner signs in | Owners cannot work cases. Their `canWorkCases` is false. |
| Inbox | `inbox_screen.dart` | Default for agents and supervisors | Filters panel: search (80 chars), priority, status, assignment (*mine*, *unassigned*). *Load more* continues the snapshot. |
| New case | `create_screen.dart` | **New case** button | Draft is saved in the vault. A saved operation key turns the button into *Retry save*. |
| Case, **Overview** tab | `detail_screen.dart` | Tap a case, or **Pending case** button | Facts, **Actions** panel, order-reference label, history with **Load earlier**. |
| Case, **Thread** tab | `thread_screen.dart` | Tab chip | Latest entries first view, **Earlier entries** / **More entries**, composer, **Correct entry N**. |
| Saved-work banner | `pending_work.dart` | Shown on every case while a slot exists | **Retry** (pending command) and **Discard**. A slot for another case only says so. |
| Dialogs | `work_dialog.dart`, `workspace.dart` | See below | Close when the session changes or the app is hidden. |

Dialogs: resolve (outcome and 8–240 character reason), reopen (reason), assign (searchable staff roster, 50 per page), set priority, **public reply confirmation**, **discard saved work** confirmation, **sign out with pending work** confirmation.

| Action | Who | Required state | Enforced in |
| --- | --- | --- | --- |
| Claim | Any agent or supervisor | `open` | `transition`, `claim` |
| Start, Resolve | Assignee or supervisor | `assigned`, `inProgress` | `canWorkAssigned` |
| Assign, Reopen, Set priority, list staff | Supervisor | not resolved / resolved / any | `requireSupervisor` |
| Add entry | Any agent or supervisor of the site | not resolved | `appendMessage` |
| Correct entry | Original author or supervisor | same case and same audience | `verifyCorrection` and the composite foreign key |
| Enroll, revoke, recover staff | Owner, local CLI only | n/a | `admin.ts` |

The panel hides actions the role cannot use, but the API checks every one again. A hidden control is not protection.

## 7. Use-case map

Owner of every durable result is PostgreSQL through the support API. Each result can be read by a second authorized staff session or, for the public entries, from the view. "Test" names a source file and subject.

| Use case | Actor and prerequisites | Screen chain | Data and result | Failure, retry and restart behavior | Test |
| --- | --- | --- | --- | --- | --- |
| Sign in | Enrolled staff, enabled | Sign-in | IT stores an eight-hour opaque session. Workforce stores issuer credentials in the device vault and reads the linked staff grant. | Restart restores only a current grant. Workforce cancellation leaves the sign-in page open. | `workforce-checks.mjs`, `workforce_test.dart`, `persistence.test.mjs` |
| Enroll or revoke | Owner on the operator machine | CLI | Account and audit row. Revoke retires sessions | Wrong owner password refused. Revocation is effective on the next request. | `persistence.test.mjs` enrollment |
| Browse inbox | Agent or supervisor | Inbox, filters, *Load more* | Page of case summaries and a signed cursor over a frozen membership snapshot | A cursor bound to another actor, site or filter is refused. Expired snapshot gives *cursor expired*. Revoked staff get 401 on the next page. | `persistence.test.mjs` inbox retains order; `handover-checks.mjs` filter isolation |
| Create case | Agent | New case | Case, `created` event and receipt in one transaction | Lost reply: the saved key replays the committed case. Reuse of the key with a different payload is 409. | `persistence.test.mjs` HTTP replay and rollback |
| Claim and work | Agent or supervisor | Overview, Actions | New revision, event with before/after, receipt | A stale revision is 409 and the saved action is dropped. A lost reply replays one event. | `work-checks.mjs` revisions |
| Assign, prioritize, reopen | Supervisor | Actions, roster dialog | Revision, event | Roster pages by username and id; an ineligible target is 422. | `deep-review-checks.mjs` roster |
| Public reply | Staff | Thread, audience chip, confirmation | Message with `public_sequence`; row appears in `sf.case_public_thread` | The entry is recorded, not delivered. Lost reply: same `clientMessageId` returns the original entry. | `handover-checks.mjs` exactly once |
| Staff note | Staff | Thread | Message with `public_sequence` null; never in the view | Same replay rules. A different payload under a used id is 409. | `work-checks.mjs` lost acknowledgement |
| Linked correction | Original author or supervisor | **Correct entry N** | New message with `corrects_message_id`; audience must equal the original | Cross-case or cross-audience is 422. Public view shows the link only between public entries. | `work-checks.mjs` corrections |
| Read thread | Staff | Thread, earlier/newer | Live pages by `sequence`, newest first on open | Window keeps 100 entries. A gap in sequences is an invalid response. | `deep-review-checks.mjs` 152 messages |
| Read history | Staff, supervisors included | Overview, **Load earlier** | 50 events per page by revision | Cursor retries after a failure. Reaches intake exactly once. | `work-checks.mjs` 55 revisions |
| Interrupted command | Staff | Saved-work banner | One vault slot per actor and site | Restart or reconnect shows **Retry**. Discard asks for confirmation. | `work_repository_test.dart`; `widget_test.dart` |
| Draft handover | Agent signing out | Sign-out confirmation | Draft and key discarded with the session | Warns before discarding; the new agent starts with an empty slot. | `widget_test.dart` account switch |
| Foreground revalidation | Any signed-in staff | Resume, every 30 s | Session profile re-read | Role or site change applies at once. Network failure keeps the view unless the device was locked. | `widget_test.dart` resume |
| Session or site loss | Staff whose grant is removed | Thread, Overview | 401 clears the session. 403 or 404 clears text, correction target and composer | A late response cannot restore the view: each read checks its originating session and generation. | `handover-checks.mjs` site change; `widget_test.dart` denied thread |
| Resolve and reopen | Assignee or supervisor; supervisor | Actions | Status, outcome and reason in history | Entries are refused on a resolved case. | `work-checks.mjs` |

## 8. Write and recovery paths

```mermaid
flowchart LR
  Agent --> Thread["Thread screen"]
  Thread --> Repo["CaseWorkRepository"]
  Repo --> Vault[("Secure storage: one work slot")]
  Repo --> API["Support API"]
  API --> PG[("PostgreSQL")]
  PG --> View["sf.case_public_thread"]
  PG --> Staff["Staff thread and history reads"]
  View -.-> Future["Future customer channel: not built"]
```

Public reply write path. The slot is written before the request so a lost reply can be replayed.

```mermaid
sequenceDiagram
  participant UI as ThreadScreen
  participant Repo as CaseWorkRepository
  participant API as appendMessage
  participant DB as PostgreSQL
  UI->>UI: Confirm "recorded, not sent"
  UI->>Repo: submit(message, expectedCaseRevision)
  Repo->>Repo: Store slot with clientMessageId
  Repo->>API: POST /v1/cases/{id}/messages
  API->>DB: Authorize staff, lock case row FOR UPDATE
  API->>DB: Receipt for this key? replay if same fingerprint
  API->>DB: Revision matches? else 409 stale_revision
  API->>DB: Insert message, update case, insert event and receipt
  DB-->>API: Commit
  API-->>Repo: 201 with messageId, sequence, caseRevision
  Repo->>Repo: Delete slot
```

Lost reply and restart. The same operation id replays, so there is one entry and one receipt.

```mermaid
sequenceDiagram
  participant Repo as CaseWorkRepository
  participant API as Support API
  participant DB as PostgreSQL
  Repo->>API: POST with clientMessageId K
  API->>DB: Commit
  Note over Repo,API: Reply lost, app restarted
  Repo->>Repo: Slot still pending, show Retry
  Repo->>API: POST with the same K
  API->>DB: Authorize again, find receipt, same fingerprint
  API-->>Repo: 200 original response
```

Read and revocation path. Every read re-authorizes; a response for an old session is discarded.

```mermaid
sequenceDiagram
  participant UI as ThreadScreen
  participant API as Support API
  participant DB as PostgreSQL
  UI->>API: GET messages (cursor)
  API->>DB: Read account, site, enabled; read case in that site
  alt grant removed
    DB-->>API: no case or no account
    API-->>UI: 404 or 401
    UI->>UI: Clear entries, composer, correction; bump generation
  else late reply from the old generation
    UI->>UI: Ignore
  end
```

An inbox page is a snapshot: the first page is current data, and the remaining case ids and their order are frozen for 15 minutes and shared by equivalent opens. The summaries inside it are current. A transcript is live: it pages by `sequence`, so new entries appear at the end and nothing earlier moves. A correction is a new row whose `corrects_message_id` points to the original; a composite foreign key forces the same case and audience.

## 9. Trust boundaries, keys and observation

| Boundary | Trust and storage |
| --- | --- |
| Phone to API | Bearer token and bounded JSON. The token is in the platform secure store. Drafts and the work slot are keyed by `business:site:account`. |
| API to PostgreSQL | Runtime role `supportflow_api` has no schema or membership rights. The owner role is used only by the CLI. |
| Public view | Columns are `business_id, site_id, case_id, id, public_sequence, plain_text, committed_at, corrects_message_id`. A test pins this list and that `PUBLIC` has no access. |
| Customer channel and CommerceHub | Not connected. Order references are unverified labels. |

| Value | Meaning |
| --- | --- |
| `revision` | Integer per case, +1 for each action or entry. Commands carry `expectedCaseRevision`. |
| `sequence`, `public_sequence` | Per-case entry number. The public one counts public entries only and has no gaps. |
| Operation key | `Idempotency-Key` for create and actions, `clientMessageId` for entries. Scoped to business, site, case and actor. |
| Cursors | HMAC-signed with `SF_CURSOR_SECRET`, bound to actor, site and filters. |
| Times | UTC with millisecond precision. |

Independent observation: read the thread as a second staff account, read history as a supervisor, and read the view with the API role; or count rows as the owner role (`case_messages`, `case_events`, `case_work_receipts`). `handover-checks.mjs` does all of these.

## 10. Guided walkthrough and extension exercise

Follow one public reply: [`_record`](../mobile/lib/features/cases/thread_screen.dart) builds the command and asks for confirmation. [`CaseWorkRepository.submit`](../mobile/lib/features/cases/work_repository.dart) stores the slot and calls the API. [`route`](../backend/src/main.ts) opens a transaction and authenticates; [`appendMessage`](../backend/src/case-commands.ts) validates, and `persistCommand` takes the row lock, replays or checks the revision, and writes message, event and receipt. [`threadPage`](../backend/src/thread.ts) reads it back for other staff.

**Exercise: add a category filter to the inbox.** Accept `category` in `listInput` ([`contracts.ts`](../backend/src/contracts.ts)), add it to the binding and the `eligible` query in [`cases.ts`](../backend/src/cases.ts), and send it from `CaseFilter.query` in the app. **Check:** extend the filter-isolation test in `backend/test/handover-checks.mjs` so that a cursor minted for one category is refused with 400 under another, and that opening the new filter leaves `sf.inbox_snapshot_cases` for the earlier snapshot unchanged.

## 11. Capability status and requirements traceability

| Capability | Acceptance | Owner | Status | Evidence | Risk |
| --- | --- | --- | --- | --- | --- |
| Case ownership and handover | Second staff session sees same case and history | `case-commands.ts` | Verified locally | [Release evidence](RELEASE-EVIDENCE.md) | Single writer, loopback |
| Public reply is a record | Entry only in the view, no delivery state | `003` migration, `case_public_thread` | Verified; delivery N/A | `handover-checks.mjs` | Delivery channel not built |
| Exactly-once commands | One entry, event and receipt after replay | `persistCommand` | Verified | `handover-checks.mjs` | None known |
| Site-grant loss | No text or write after the move | `readPrincipal`, `readCase` | Verified | `handover-checks.mjs` | Foreground poll interval 30 s |
| Managed sign-in (Google, Microsoft, Apple, Facebook) | Verified issuer and operator link | none | Missing | [Handback](RELEASE-EVIDENCE.md) | Needs owner-side provider setup |
| Managed PostgreSQL (Neon) | Provider-neutral recovery check, then hosted rehearsal | `db.ts` | Unverified; local checks only | [Infrastructure](INFRASTRUCTURE-AND-COST.md) | Pooled endpoints and startup parameters unproven |
| CommerceHub order context | Staff-scoped read bound to site and order reference | CommerceHub | Missing producer | [Handback](RELEASE-EVIDENCE.md) | Control stays unavailable |
