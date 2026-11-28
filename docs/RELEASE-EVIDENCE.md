# SupportFlow verification

## Stable inbox pagination and earlier case history

Validation date November 28, 2026. Worktree `supportflow-pagination` is based on `2ae04046bc8970aa8165cd00b45a8d45a9e50f27`. `git pull --ff-only origin main` returned up to date before edits, and `git merge-base --is-ancestor origin/main HEAD` passed. The implementation and verification use the working tree above that revision. The pre-existing README and instruction overlay were preserved.

### Local verification

Windows, Node 24.15.0, TypeScript 6.0.3, PostgreSQL 18.7, Flutter 3.50.1, Dart 3.14.0 and JDK 17.0.19. The backend harness uses isolated synthetic databases, probed loopback ports and separate PostgreSQL owner/runtime logins. No real staff, customer, order or contact data was used.

| Check | Command and observed result |
| --- | --- |
| Original inbox bug | From `backend`, `node --test test/persistence.test.mjs` with the new regression and the old inbox code reproduced the omission. Two of four original IDs were returned after two still-unread cases changed status or priority. |
| TypeScript and PostgreSQL | From `backend` with portable `SF_PG_BIN` and pinned Node, `node node_modules/typescript/bin/tsc --noEmit` and `node --test --experimental-test-coverage test/contracts.test.ts test/work-contracts.test.ts test/persistence.test.mjs` passed. All 20 tests passed. With 60 matching cases, three warm-ups and 25 HTTP samples, the 50-case first page measured p50 5.4 ms and p95 6.9 ms on loopback. |
| Inbox acceptance | Four original cases returned once and in the original order after case updates and restart of the API and PostgreSQL. Assignment and priority changed, one still-matching case moved ahead by update time, and a new case and a newly matching case stayed outside the original set. Scoped summaries reflected the current revisions. The test rejects altered cursors, filters, page size, a different actor or site, expired snapshots and revoked access. A subsequent first page purged the expired snapshot's positions. |
| History and privacy | A supervisor retrieved revisions 1–55 in order across two pages, including intake, even with revision 56 appended before the earlier request. Replay returned the same earlier page. Scope, case, cursor tampering and session revocation checks passed. The PostgreSQL public projection returned the public original and its correction at positions 1 and 2, with no internal entry, identifier or correction link in that projection. A cross-audience correction was rejected. |
| Migration and recovery | Existing synthetic version 1 data advanced through versions 2 and 3 to version 4, preserving case IDs, event history and receipt replay. The suite also restored a database backup into an empty target. Migration 4 adds disposable snapshot tables. Roll back the API with the additive schema left in place and start a fresh inbox if a cursor is rejected. [Migration 4](../backend/migrations/004_inbox_snapshots.sql) |
| Flutter | From `mobile`, `dart tool/generate_content.dart --check`, `flutter analyze --no-pub`, and `flutter test --coverage --no-pub --concurrency=1` passed. All 17 tests passed. The widget test verifies the accessible Load earlier label, retries the same cursor after a lost request, reaches intake once, and retains the loaded history on refresh when a new event arrives. An earlier run overlapping native and database checks timed out in two HTTP transport tests. The serial rerun passed both. |
| Contract and dependencies | `python -m openapi_spec_validator docs/openapi.yaml` passed with validator 0.7.2 on Python 3.13. `git diff --check` passed. `npm.cmd audit --omit=dev` reported zero vulnerabilities in the runtime dependencies. |
| Android debug artifact | From `mobile`, `flutter build apk --debug --target-platform android-x64 --no-pub` passed. `apksigner verify --verbose --print-certs` verified the v2 debug signer. `aapt dump badging` reported `local.supportflow.supportflow.dev`, version `0.3.0+3`, minimum API 24, target API 36, Internet and the package's receiver permission. The bundled content matched the source. The 116,214,896-byte APK at `mobile/build/app/outputs/flutter-apk/app-debug.apk` has SHA-256 `28484a53f7b3c28edce4eef5f01df960e63a75a842d89836bac5fed2a1141412`. |
| Installed Android history | From `backend` with `ANDROID_HOME` and `SF_PG_BIN` set, `node tools/verify-android.mjs emulator-5602 ../mobile/build/app/outputs/flutter-apk/app-debug.apk --history-only` passed. The dedicated `SupportFlow_V3_QA` API 35 x86-64 emulator reached intake on a 55-event case and exposed Load earlier as a clickable accessibility node. The first broader run was blocked by an Android System UI dialog. After dismissing it, the broader rerun verified intake and a second staff session after restart, then timed out waiting for Start work. Full staff workflow re-verification and manual TalkBack remain open for this artifact. |

The updated inbox keeps a 15-minute browsing snapshot. Refresh applies current filters and ordering, including after upgrading from an earlier cursor format. History continues from a signed revision boundary. Internal notes and linkage remain on the staff side of the existing audience rules.

Node coverage measured 97.42% lines, 92.37% branches and 95.96% functions. `cases.ts` measured 97.22% branches and `case-history.ts` measured 100% branches. Flutter LCOV measured 1,379 of 1,783 lines (77.34%), below the 90% target. Statements, changed-code coverage and Flutter branch/function metrics remain unmeasured.

### Hosted staging, Play test track and production

| Stage | Status and owner |
| --- | --- |
| Hosted staging | Pending owner-approved synthetic pilot. The API is a loopback Node process with a native Argon2 dependency, a local-only database/profile and process-local admission. The mobile release needs HTTPS configuration. Before selecting Workers, qualify a managed identity adapter with verified issuer and subject mapped to current staff grants, cache-free PostgreSQL transactions, revocation, CPU and quota behavior. A compatible Node host remains a deployment candidate for local-password authentication. The maintainer owns runtime proof, migration and recovery rehearsal. [Hosted pilot, estimate and rollout](INFRASTRUCTURE-AND-COST.md#hosted-pilot-assessment) |
| Play test track | The owner confirmed permanent ID `local.supportflow.supportflow` on November 28, 2026. Gradle retains the existing base ID and development suffix. Upload signing is not configured. Owner-controlled upload key and Play App Signing, a release ARM64 AAB with monotonic version code and checked manifest/fingerprint, target API and 16 KB checks, physical-phone install and upgrade from the track, and listing, privacy, support and Data safety review remain open. [Build and release gates](07-MOBILE-BUILD-AND-RELEASE.md) |
| Production | Pending approved hosting, authorization/recovery rehearsal, device and accessibility verification, support ownership and an approved rollout. iOS build/signing and physical Android verification remain open. CommerceHub case/order context and customer-facing delivery require separate authorized contracts. |

## 0.3.0 staff corrections and recovery

Validation date November 27, 2026. Staff can record a correction linked to an original note or reply. The original author or a supervisor at the same site can make the correction. PostgreSQL enforces the original audience and case, and both entries remain in the history.

| Check | Evidence |
| --- | --- |
| PostgreSQL and HTTP | `npm.cmd run check` and `npm.cmd test` from `backend`. All 19 tests passed on rerun. Checks cover author and supervisor permission, cross-case and changed-audience denial, replay of a correction, the public projection, populated schema upgrades from versions 1 and 2, and backup restore. An earlier run's restore API exited before readiness. |
| Session recovery | The PostgreSQL concurrency test confirms a password change can deny session issuance while the previous credentials are being checked. The Flutter regression confirms a late denial for an earlier session preserves the active session and its draft. |
| Flutter | `flutter analyze --no-pub` and `flutter test --coverage --no-pub` from `mobile`. All 16 tests passed. They cover existing case work and a linked public correction, including restoring the draft, explicit audience confirmation and the correction label in the semantics tree. |
| Contract and scanning | The OpenAPI 3.1 validator passed. `npm.cmd audit` reported zero vulnerabilities. Gitleaks reported zero findings in backend and Flutter source and test directories, including SQL migrations. |
| 50-case inbox page | p50 9.4 ms and p95 13.8 ms. The local HTTP check used 60 matching records, three warm-ups and 25 samples. |
| Android debug build | `flutter build apk --debug --target-platform android-x64 --no-pub`. `apksigner` verified the v2 signature of the development package `local.supportflow.supportflow.dev` version `0.3.0+3`, with min API 24 and target API 36. The bundled content matches the source. |
| Android in-place upgrade | With the previous APK installed, the harness created a case and saved an unsubmitted intake draft. `adb install -r` upgraded `0.2.0+2` to `0.3.0+3`. The upgraded app restored the existing session, the same case ID and the draft without clearing app data. |
| Android linked correction | The installed app kept the original internal note, displayed the correction label, and recorded the new entry. An independent API read confirmed the parent ID, parent sequence and unchanged internal audience. The peer reply appeared in 3,515 ms from commit response to accessibility snapshot in this run. |
| Android staff workflow | The final installed run passed intake, a second staff session after API and database restart, claim and start, resolution, offline submission recovery, foreground revocation, and supervisor reopening. Earlier attempts exposed a missing accessibility label, an expired harness request timeout, and a transient case detail load failure. |

The APK has 82,416,459 bytes and SHA-256 `3eafea01e8dac25f55b72069b7553835a1705247bcdc7b2cf4f38152a5c5a103`. The installed-build check uses the same debug certificate as the historical `0.2.0+2` package below.

Run the following from `backend` with `SF_PG_BIN` set and the dedicated QA emulator booted. The previous APK path points to the preserved local debug artifact. The harness clears application data at the start of this disposable emulator run, before creating the upgrade test data.

```powershell
node tools/verify-android.mjs emulator-5558 ../mobile/build/app/outputs/flutter-apk/app-debug.apk ../.runtime/supportflow-0.2.0-debug.apk
```

Node measured 97.44% lines, 91.67% branches and 95.70% functions. Branch coverage reached 95.45% for case commands and 100% for identity. The case read module measured 93.33% branch coverage. Flutter covered 1,294 of 1,695 lines (76.34%), below the 90% target. Statement coverage, changed-code coverage and Flutter branch and function coverage remain unmeasured.

Full screen-reader testing, iOS, physical Android devices and release signing remain open. Customer authentication and delivery, attachments and CommerceHub remain outside the verified workflow. [Installed correction](screenshots/android-correction.png) · [Requirements and remaining checks](REQUIREMENTS-TRACEABILITY.md)

## P1 staff workflow

Validation date November 26, 2026. Same Windows and pinned Node, PostgreSQL and Flutter toolchain as P0. This is a local development build with synthetic accounts and loopback access.

| Check | Evidence |
| --- | --- |
| PostgreSQL and HTTP | `npm.cmd run check` and `npm.cmd test` from `backend`. 17 tests passed. Real transactions cover a two-staff claim race, supervisor role and site scope, state transitions, replay of an intentionally dropped message response, and a public SQL projection with gap-free positions. They also verify upgrading a populated P0 schema. |
| Flutter | `flutter analyze --no-pub` and `flutter test --coverage --no-pub` from `mobile`. 13 tests passed. New checks cover committed assignment, audience confirmation, poll disposal, and preservation of a message key through a dropped acknowledgement. |
| API contract | `python -m openapi_spec_validator docs/openapi.yaml`. OpenAPI 3.1 validation passed. |
| Reported secrets | `gitleaks dir <source-root> --redact --no-banner --log-level error`. Source and tests had zero findings. |
| 50-case inbox page | p50 4.2 ms and p95 5.4 ms. 60 matching rows, three warm-ups and 25 samples on the Windows loopback API. Timings include request, query, response decoding and assertions. |
| Android package | `flutter build apk --debug --target-platform android-x64 --no-pub`. The debug-signed `0.2.0+2` APK installed on the dedicated API 35 x86-64 emulator. `apksigner` verified the v2 signature. |
| Android P0 and P1 | `node tools/verify-android.mjs emulator-5558 ../mobile/build/app/outputs/flutter-apk/app-debug.apk` from `backend`. Passed intake/restart, claim and start, internal note, peer reply, resolution, offline intake recovery, revocation and supervisor reopen. [Installed staff thread](screenshots/android-p1-thread.png) |
| Peer visibility | 5,683 ms from the peer commit response to the first Android accessibility snapshot containing the reply, at a five-second poll cadence. This is one local observation and includes UI snapshot delay. |

The Android development package is `local.supportflow.supportflow.dev`, min API 24 and target API 36, with 82,406,351 bytes and SHA-256 `3d8aa8f2d9b9a5d447921e7f41fefe791f8171cf26a65801c3ecaf2539ae48fb`. The debug certificate SHA-256 is the same as the P0 preview certificate recorded below. The package includes the source-matching bundled content model.

Node measured **97.21% lines, 90.39% branches, and 95.65% functions**. The case command module measured 94.55% branch coverage and the identity module 88.46%, below the 95% critical target. Flutter measured **1,170 of 1,608 lines (72.76%)**, below the 90% target. Statements, changed-code coverage, and Flutter branches/functions remain unmeasured. `npm.cmd audit` reported zero vulnerabilities. The signed release, physical-device and iOS checks remain open.

Local customer projection tests read the actual PostgreSQL view. The view returns public entries only. Customer authentication, a customer client and any external delivery remain outside this test.

## P0 intake baseline

Validation date November 24, 2026. Windows, Node 24.15.0, TypeScript 6.0.3, native PostgreSQL 18.7, Flutter 3.50.1 / Dart 3.14.0, Microsoft OpenJDK 17.0.19, Gradle 9.5.0, AGP 9.3.1, Android SDK 36 and NDK 28.2.13676358. Flutter SDK archive SHA-256 `33c1e3d4dd08f1136ddb9c7976cfd2b0ab20296f1565b78ba176a4cbb4e140eb` matched its release manifest. EDB PostgreSQL archive SHA-256 `ead0bbc27fb678fa24dcf86b738981323042abd073c744103bf7f3aed23f9a33` is the locally observed download digest. [Flutter archive](https://docs.flutter.dev/install/archive) · [EDB binaries](https://www.enterprisedb.com/download-postgresql-binaries)

| Check | Exact command from its component root | Observed |
| --- | --- | --- |
| Frozen backend dependency install | `npm.cmd ci --no-audit --no-fund` | Passed. |
| Backend static types | `npm.cmd run check` | Passed. |
| PostgreSQL and HTTP | `npm.cmd test` with portable `SF_PG_BIN` | Ten checks passed, including owner setup, role/scope denial, duplicate-create race, transaction rollback, pagination under insert, API and DB restart, session retirement and restore into an empty database. |
| Backend advisory scan | `npm.cmd audit` | Zero reported vulnerabilities. |
| Secret scan | `gitleaks dir <source-root> --redact --no-banner --log-level error` | No findings in backend src/test/tools and Flutter lib/test. Synthetic positive/negative controls passed. Git history unavailable. |
| Frozen Flutter deps | `flutter pub get --enforce-lockfile` | Passed. |
| Dart source and copy | `dart tool/generate_content.dart --check`, `flutter analyze --no-pub` | Passed. |
| Flutter transport, widget and content | `flutter test --coverage --no-pub` | Ten tests passed, including loopback transport, malformed/oversized responses, foreground session revocation, compact RTL and wide layout. |
| Android native compile | `flutter build apk --debug --target-platform android-x64 --no-pub` | Debug APK built. |
| Contract | `python -m openapi_spec_validator docs/openapi.yaml` | OpenAPI 3.1 validation passed. |
| Android native journey | `node tools/verify-android.mjs emulator-5558 ../mobile/build/app/outputs/flutter-apk/app-debug.apk` from `backend` | Passed on the installed debug APK. The first agent saw zero cases and created one. After force-stopping the app and restarting the API and database, Android restored the first session. The second enrolled agent signed in and opened the identical case ID and intake event. Disconnected submission created zero database rows, survived a cold launch, and committed one row after reconnect. Revoking the active agent while backgrounded cleared the case view on return. |

## Native verification and recovery

A dedicated `SupportFlow_V3_QA` AVD uses Android API 35, Google APIs x86-64, and an Android 15 image. The harness uses a new isolated PostgreSQL profile, installs the APK on this AVD, and clears only this application's data on it. It launches and cold starts the packaged Flutter app, checks the case ID via Android accessibility nodes, and restarts its owned API and PostgreSQL processes. The Android tunnel is the scoped `adb reverse tcp:54721 tcp:54721` mapping. The harness removes this mapping on exit.

Screenshots were captured on the 1080×2400, 420 dpi AVD during the installed run. [Empty inbox](screenshots/android-empty-inbox.png) · [Intake form](screenshots/android-create-case.png) · [Same case in the second agent session](screenshots/android-restarted-case.png)

The P0 preview was `local.supportflow.supportflow.dev`, version `0.1.0+1`. Its historical debug APK was 116,087,028 bytes with SHA-256 `b9049a9706618a0a7cc29bebd298d16ea00baa2f8f3cba340efabb2c257efcd4`. Android `apksigner` verified the v2 debug signature. Certificate SHA-256 was `added35138b7cf0c0f132d91c262e67bf2a765263c73dc1d1d027096ebb5c73f`. The packaged manifest declared min API 24, target API 36, backup and device-transfer restrictions, and the debug network config. The packaged engine targeted x86-64 and its bundled content resource matched the source bytes.

A user-owned release key, permanent namespace, HTTPS endpoint, two clean release builds, signed upgrade test and physical-device checks remain open. iOS source is present. Xcode building, signing, simulator testing and install are pending on an eligible Mac. [Device matrix](DEVICE-COMPATIBILITY.md)

## Test and operational limits

The 90% general and 95% critical coverage targets are unmet. Node reported 95.98% lines, 86.28% branches and 94.12% functions over the measured source and local PostgreSQL tooling. `identity.ts` measured 100% lines, 88.00% branches and 100% functions. `cases.ts` measured 100% lines, 90.70% branches and 100% functions. Flutter LCOV recorded 765 of 948 lines (80.70%). Statement coverage and changed-code coverage were unmeasured. Flutter branch and function coverage were unmeasured.

Signed-release and hosted CI checks were not run. Standalone message delivery, visibility projections, assignment races and P1 thread performance are outside P0. Backend HTTP load budgets, p50/p95, full device screen readers, and production RPO/RTO remain unmeasured. The environment used synthetic staff and case records on loopback with zero paid services.
