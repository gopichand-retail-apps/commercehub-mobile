# SupportFlow

**A staff support desk in your pocket: know who owns each customer case, what has been said, and what the next shift inherits.**

SupportFlow is a Flutter app for Android and iOS used by store support agents and their supervisors. It is the mobile desk for the CommerceHub retail portfolio ([web frontend](https://github.com/gopichand-retail-apps/commercehub-frontend), [API](https://github.com/gopichand-retail-apps/commercehub-backend)). Today it runs against its own small Node.js and PostgreSQL service in this repository. Reading CommerceHub order and customer context, and moving cases into CommerceHub, are planned and not live.

For production work read [AGENTS.override.md](AGENTS.override.md) with the specification and the shared standard. Everything below describes what the software does today.

## The problem it solves

A customer calls about a cracked display carton. Two agents on different shifts need to answer three questions without asking each other:

1. **Who owns this case?** Every case is open, assigned, in progress or resolved, with a named assignee.
2. **What can the customer see?** Each thread entry is an internal note (staff only) or a public reply. The audience is chosen explicitly and cannot be changed afterwards.
3. **What happens at handover?** An agent signing out is warned if an unsent draft or an uncertain submission is stored on the phone. A supervisor reassigns the case, and the incoming agent reads the same history, back to intake.

### What "public reply" does and does not do

Recording a public reply **stores a customer-visible entry on the case**. SupportFlow then exposes exactly those entries, without sender, internal notes or staff metadata, in one read-only database view (`sf.case_public_thread`) that a future customer channel could read.

It does **not** send an email or SMS, push a notification, or publish to any customer portal. No customer-facing service reads that view today, and the app says so in its confirmation dialog: *"The reply will be recorded in the case. SupportFlow sends no customer notification."* The stored record carries no delivery state, so delivery is **unverified by design**: telling the customer still happens outside SupportFlow.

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
| **Mobile app** (`mobile/`, Flutter 3.50) | Each agent, on their own phone | Only the sign-in token, one case draft and one unsent entry or action, in the platform secure store | n/a |
| **Support API** (`backend/`, Node 24) | The organization's IT operator | Nothing durable; checks identity and permissions on every request | HTTPS in release builds; loopback HTTP in debug builds |
| **PostgreSQL 18** | The same operator | Cases, thread entries, corrections, history, receipts, staff accounts and sessions | Only from the API, never from phones |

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
node tools/dev.mjs migrate        # prints {"version":5}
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

## Available now and proposed

| Capability | Status |
| --- | --- |
| Staff sign-in with operator-issued username and password; sessions last eight hours | **Available** |
| Create, claim, assign, prioritize, start, resolve, reopen; internal notes, public replies, linked corrections; paged inbox, thread and history | **Available** |
| Customer-visible entries kept in a separate allowlisted database view | **Available** (nothing reads it yet) |
| Email, SMS or portal delivery of a public reply | **Proposed.** Not built, no delivery state is stored |
| CommerceHub order and customer lookup | **Proposed.** Needs a staff-scoped CommerceHub read; order references are typed labels |
| Google, Microsoft, Apple or Facebook sign-in through a managed issuer | **Proposed.** Not built; see [limits and handback](docs/RELEASE-EVIDENCE.md) |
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
