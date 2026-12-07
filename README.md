# SupportFlow

**A staff support desk in your pocket: know who owns each customer case, what has been said, and what the next shift inherits.**

SupportFlow is a Flutter app for Android and iOS used by store support agents and their supervisors. It is the mobile desk for the CommerceHub retail portfolio ([web frontend](https://github.com/gopichand-retail-apps/commercehub-frontend), [API](https://github.com/gopichand-retail-apps/commercehub-backend)). Today it runs against its own small Node.js and PostgreSQL service in this repository. Reading CommerceHub order and customer context, and moving cases into CommerceHub, are planned and not live.

For production work read [AGENTS.override.md](AGENTS.override.md) with the specification and the shared standard. Everything below describes what the software does today.

## The problem it solves

A customer calls about a cracked display carton. Two agents on different shifts need to answer three questions without asking each other:

1. **Who owns this case?** Every case is open, assigned, in progress or resolved, with a named assignee.
2. **What can the customer see?** Each thread entry is an internal note (staff only) or a public reply. The audience is chosen explicitly and cannot be changed afterwards.
3. **What happens at handover?** An agent signing out is warned if an unsent draft or an uncertain submission is stored on the phone. A supervisor reassigns the case, and the incoming agent reads the same history, back to intake.

### Who can see a thread entry

Authorized agents and supervisors for the case's business and site can read its full thread. The separate read-only view `sf.case_public_thread` contains public replies and public corrections. Internal notes, internal corrections and staff authorship stay in the staff thread. Recording a reply commits it to the case. Contacting the customer by email, SMS or portal is a separate workflow outside SupportFlow.

## Your first task: take over a case

| Step | What you see |
| --- | --- |
| 1. Sign in with the staff account your organization gave you. | The inbox for your business and site. |
| 2. Open filters, choose *Unassigned* and *High* priority, apply. | Only matching cases. The order you started with is kept while you page. |
| 3. Open a case, choose **Actions → Claim**. | The status becomes *Assigned* and your name appears as owner. |
| 4. Open the **Thread** tab. Read the history, write an internal note, then a public reply. | The reply asks you to confirm that it is recorded, not sent. |
| 5. Spot a mistake? Choose **Correct entry**. | A new entry that links to the original and keeps its audience. The original stays. |
| 6. Start work, then **Resolve** with an outcome and a reason. | Status *Resolved*. A supervisor can reopen it. |

A second agent signing in at the same site sees the identical case, thread and history. That is the check that handover works.

| Inbox | New case | Thread with a linked correction | Same case, second agent |
| --- | --- | --- | --- |
| <img src="docs/screenshots/android-empty-inbox.png" alt="Empty case inbox with the business and site name, a refresh button and a New case button" width="170"> | <img src="docs/screenshots/android-create-case.png" alt="New case form with subject, category, priority and order reference fields" width="170"> | <img src="docs/screenshots/android-correction.png" alt="Case thread showing an internal note, a public reply and an internal correction labelled Corrects entry 1" width="170"> | <img src="docs/screenshots/android-restarted-case.png" alt="The same case opened by a second agent after the service was restarted" width="170"> |

*Captures are from the Android emulator with synthetic staff and cases. The inbox is empty before the first case. The form saves a draft and keeps one retry key, so a lost connection never creates two cases. Yellow cards with a lock are internal. The correction links to entry 1 and keeps its audience. The last capture shows the persisted case after the API and database were restarted.*

## What it is made of

| Part | Operator | Holds | How the app reaches it |
| --- | --- | --- | --- |
| **Mobile app** (`mobile/`, Flutter 3.50) | Each agent, on their own phone | Sign-in credentials, one case draft and one unsent entry or action in platform secure storage | On device |
| **Support API** (`backend/`, Node 24) | The organization's IT operator | Verifies identity and checks current permissions for every request | HTTPS in workforce builds, loopback HTTP in synthetic IT |
| **SupportFlow PostgreSQL** | The same operator | Cases, entries, corrections, history, receipts, staff accounts, grants and workforce links | API and operator CLI |
| **Supabase Auth** | The workforce identity operator | Pre-enrolled identities and issuer sessions | System browser and Auth HTTPS endpoints in configured workforce builds |

The owner account is for the operator only. It enrolls, revokes and recovers staff from a local command line and cannot work cases. All three parts are required; there is no hosted service in this repository.

**Offline behavior.** Nothing is queued silently. When the API cannot be reached the inbox shows a retry state, signed-in staff stay signed in, an interrupted new case keeps its draft and key, and an interrupted entry or action stays stored and is submitted only when the agent chooses *Retry*. Revocation takes effect on the next request: the thread, drafts and composer are cleared and cannot be restored by a late response.

## Run it on Windows (synthetic data, loopback only)

You need Node 24.15.0, PostgreSQL 18.7 binaries, Flutter 3.50.1 with Dart 3.14.0, JDK 17 and the Android SDK. Set `SF_PG_BIN` to the PostgreSQL `bin` folder.

Startup order: database, migrations, enrollment, API, then the app.

```powershell
Set-Location backend
npm.cmd ci
if (!(Test-Path ../.runtime/supportflow_local/profile.json)) { node tools/dev.mjs init }
node tools/dev.mjs start          # PostgreSQL on loopback
node tools/dev.mjs migrate        # prints {"version":6}
# Enroll the synthetic owner, agents and a supervisor: see docs/REAL-DATA-ONBOARDING.md
node tools/dev.mjs api            # leave running
```

In another shell, check health, then connect an emulator you own (replace the serial):

```powershell
Invoke-RestMethod http://127.0.0.1:54721/readyz       # {"status":"ok"} once PostgreSQL answers
adb -s emulator-5558 reverse tcp:54721 tcp:54721
Set-Location mobile
flutter pub get --enforce-lockfile
flutter run -d emulator-5558
```

Stop the API with Ctrl+C, run `node tools/dev.mjs stop`, then `adb -s emulator-5558 reverse --remove tcp:54721`. Data stays in `.runtime/supportflow_local`.

**Configuration names.** API: `SF_API_PORT`, `SF_DATABASE_URL`, `SF_CURSOR_SECRET` (64 hex characters), and for a TLS deployment `SF_API_PROFILE`, `SF_API_BIND`, `SF_API_ORIGIN`, `SF_TLS_CERT_FILE`, `SF_TLS_KEY_FILE`, `SF_DATABASE_PROFILE`, `SF_DATABASE_CA_FILE`. Node does not read `.env` automatically; see `backend/.env.example`. App: `--dart-define=SUPPORTFLOW_API_ORIGIN=https://…` for release builds and `SUPPORTFLOW_API_PORT` for the debug loopback port. The API refuses to start with a missing cursor secret, a non-loopback bind without the TLS profile, or an unverified remote database.

On a Mac, run the same loopback backend and `flutter run -d <simulator-id>`; iOS has not been built here ([device status](docs/DEVICE-COMPATIBILITY.md)).

## Configure workforce sign-in

Use a dedicated issuer per environment. In Supabase Auth, disable user sign-ups, anonymous access, manual identity linking and unused providers. Use asymmetric JWT signing keys and access tokens with a five-minute lifetime. Apply the [issuer enrollment guard](backend/issuer/closed-workforce.sql) to the issuer database before enabling social callbacks. The guard checks the issuer user UUID, provider and immutable provider subject before Supabase may add or update a social identity. The mobile client checks the public issuer settings before launching a browser. [Supabase Auth settings](https://supabase.com/docs/guides/auth/general-configuration) · [JWT signing keys](https://supabase.com/docs/guides/auth/signing-keys)

| Browser provider | Flutter provider ID | Register at the provider |
| --- | --- | --- |
| Google | `google` | Web OAuth client and the issuer callback URL. [Google setup](https://supabase.com/docs/guides/auth/social-sign-in/auth-google) |
| Microsoft Entra ID | `azure` | Web application callback in the approved tenant. The app requests the `email` scope required by the adapter. [Microsoft setup](https://supabase.com/docs/guides/auth/social-sign-in/auth-azure) |
| Apple | `apple` | Services ID and web return URL. The issuer operator owns the signing key and six-month secret rotation. [Apple setup](https://supabase.com/docs/guides/auth/social-sign-in/auth-apple) |
| Facebook | `facebook` | Valid OAuth Redirect URI and approved email permission for the intended testers or audience. [Facebook setup](https://supabase.com/docs/guides/auth/social-sign-in/auth-facebook) |

Every provider uses `https://<issuer-host>/auth/v1/callback`. The Supabase redirect allowlist for the environment contains exactly the corresponding app callback below. The browser returns an authorization code and Flutter exchanges it with the PKCE verifier. Google, Microsoft, Apple and Facebook credentials stay in Supabase, and SupportFlow holds the app session in the device vault. [Redirect allowlists](https://supabase.com/docs/guides/auth/redirect-urls) · [PKCE exchange](https://supabase.com/docs/guides/auth/sessions/pkce-flow)

| Environment | `SUPPORTFLOW_AUTH_CALLBACK` |
| --- | --- |
| Development fixture | `local.supportflow.supportflow.dev.workforce://callback/oauth` |
| Staging | `local.supportflow.supportflow.staging.workforce://callback/oauth` |
| Production | `local.supportflow.supportflow.workforce://callback/oauth` |

The Android manifest uses the callback selected for the build. For iOS, match `SUPPORTFLOW_CALLBACK_SCHEME` in the selected Xcode configuration to the scheme in the table. The repository supplies development and production defaults. iOS callback delivery requires separate device verification.

Supply these public Dart defines for the workforce build. Set `SUPPORTFLOW_AUTH_PROVIDERS` to the comma-separated IDs enabled and qualified in the selected issuer. This example enables Google and Microsoft in staging.

```text
SUPPORTFLOW_AUTH_MODE=workforce
SUPPORTFLOW_API_ORIGIN=https://staging-api.example.com
SUPPORTFLOW_AUTH_ISSUER=https://<issuer-host>/auth/v1
SUPPORTFLOW_AUTH_PUBLISHABLE_KEY=sb_publishable_<project-key>
SUPPORTFLOW_AUTH_CALLBACK=local.supportflow.supportflow.staging.workforce://callback/oauth
SUPPORTFLOW_AUTH_PROVIDERS=google,azure
```

### Link an existing staff account

1. The identity operator creates the Auth user with a verified email through the Supabase admin interface. Obtain the provider's immutable subject for the exact registration and the Supabase user's UUID through an approved administrative process. Insert the UUID, provider ID and provider subject into `supportflow_workforce.approved_identities`. A pre-enrolled person's OAuth callback still needs to satisfy the provider's verified-email and tenant requirements. Linking approval uses the immutable provider subject, even when the issuer proposes an email match.
2. With the protected `supportflow_owner` DSN, run `node src/setup.ts migrate` under `backend`. Set `SF_AUTH_ISSUER` to the exact issuer for that environment. Use the staff UUID returned by provisioning or verified against the roster. Pipe `{ "owner": { "username": "…", "password": "…" }, "staffId": "<staff-uuid>", "subject": "<supabase-user-uuid>" }` from a private operator shell to `node src/setup.ts link-workforce`. The command records an audit event and returns the existing staff UUID. It rejects a duplicate subject, a second subject for the same staff record, and an account outside the operator's business and site. [Protected CLI input](docs/REAL-DATA-ONBOARDING.md)
3. Start the Node service with `SF_API_PROFILE=tls`, `SF_AUTH_MODE=workforce` and the [protected environment configuration](backend/.env.example). Use `revoke` to remove the staff grant or `unlink-workforce` with the link input to retire just that issuer mapping. Both take effect on the next SupportFlow request. Sign-out clears the device credentials, records API revocation for the issuer session and requests issuer logout. An offline sign-out reports when remote revocation cannot be confirmed.

Qualify each enabled provider on the intended issuer. Sign in an enrolled tester, then try an unapproved provider identity with the same email and a first-time unapproved identity. Verify that neither unapproved attempt creates an account or gains a grant, and that the issuer denies the unapproved identity link. The owner must also verify cancellation, refresh, logout and current grant denial on the target device. [Local and live evidence](docs/RELEASE-EVIDENCE.md)

## Available now and proposed

| Capability | Status |
| --- | --- |
| Staff sign-in with operator-issued username and password; sessions last eight hours | **Available** |
| Create, claim, assign, prioritize, start, resolve, reopen; internal notes, public replies, linked corrections; paged inbox, thread and history | **Available** |
| Customer-visible entries kept in a separate allowlisted database view | **Available** (nothing reads it yet) |
| Email, SMS or portal delivery of a public reply | **Proposed.** Not built, no delivery state is stored |
| CommerceHub order and customer lookup | **Proposed.** Needs a staff-scoped CommerceHub read; order references are typed labels |
| Google, Microsoft, Apple or Facebook sign-in through Supabase Auth | **Implemented for a configured workforce build.** Live provider qualification is pending. |
| Hosted service on a managed PostgreSQL | **Proposed.** Estimate in [infrastructure and cost](docs/INFRASTRUCTURE-AND-COST.md) |

**Most valuable next improvement:** a staff-scoped CommerceHub order lookup, shown beside the case. Agents currently retype order references and cannot verify them. It would be proven by timing the same ten synthetic cases with and without the lookup and counting references that were wrong or unverified.

## Checks

- Backend, from `backend`: `npm.cmd run check`, `npm.cmd test`, `npm.cmd audit`. Tests start isolated PostgreSQL and API processes on probed loopback ports.
- Mobile, from `mobile`: `dart tool/generate_content.dart --check`, `flutter analyze --no-pub`, `flutter test --coverage --no-pub --concurrency=1`.
- Android debug build: `flutter build apk --debug --target-platform android-x64 --no-pub`. Installed-app runs are in [release evidence](docs/RELEASE-EVIDENCE.md).

## Limits

Synthetic data only. No customer sign-in, attachments, push notifications or iOS build. The API has process-local rate limits and one writer. Hosted staging, Play testing and production are not done. Measured results, coverage and open owner actions are in [release evidence](docs/RELEASE-EVIDENCE.md).

## Where to read next

[Architecture, routes, use cases and recovery](docs/03-ARCHITECTURE.md) · [Documentation index](docs/00-START-HERE.md) · [Requirements traceability](docs/REQUIREMENTS-TRACEABILITY.md) · [Approved V3 handoff](docs/06_FLUTTER_SUPPORTFLOW.md) · [Flutter learning roadmap](docs/learning/00-LEARNING-ROADMAP.md)

Third-party packages (Flutter, Material UI, Riverpod, flutter_secure_storage, node-postgres, node-argon2, PostgreSQL) keep their own licenses. Launcher artwork is project-local.
