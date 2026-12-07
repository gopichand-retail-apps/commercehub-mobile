# SupportFlow verification

## V8 handover, visibility and documentation

December 4, 2026. Branch `supportflow/handover-visibility-walkthrough` from `66430c41c44475c217f8695726e0da68c5c4e0f9`. `origin/main` is `2ae04046bc8970aa8165cd00b45a8d45a9e50f27` and is an ancestor of that commit, so no merge was needed. Changes are uncommitted in the working tree. Windows 11, Node 24.15.0, TypeScript 6.0.3, PostgreSQL 18.7 on probed loopback ports, Flutter 3.50.1 and Dart 3.14.0. Synthetic staff and cases only. No cloud, provider, purchase or signing resource was used.

**Gap list and order.** (1) Reproduce the baseline gates. (2) Pin the handover and visibility invariants with real PostgreSQL. (3) Fix reproduced defects. (4) Rewrite the README and expand the architecture guide from source. (5) Record what is not built. The repository's `AGENTS.md` is standard 2.6.2 and the shared copy is 2.6.3; the repository copy was not changed.

| Finding | Reproduction and result |
| --- | --- |
| Baseline `npm.cmd test` is intermittent | First run failed: the restarted API process exited with Windows status `0xC0000409` before readiness, with no output. Two reruns passed 23 of 23. Sixty isolated start/stop cycles, four at a time, all passed, and no Windows fault record was written. The cause is **not found**. The persistence harness now starts the API with `--report-on-fatalerror` and a per-run report directory so a recurrence leaves evidence. Treat a single failure of this kind as unresolved, and rerun serially. |
| Critical advisory in a transitive package | `npm audit --omit=dev` reported `cross-spawn` 7.0.6 (range 7.0.0–7.1.0, Windows command injection) under argon2's `cross-env`. `npm update cross-spawn` moved the lockfile to 7.1.2. Audit then reported 0 vulnerabilities. Only `backend/package-lock.json` changed. |
| Garbled Arabic sign-out warning | `discardPending` in Arabic was nonsensical and missing its second sentence. It now matches the English meaning. The generated fallback was regenerated and `dart tool/generate_content.dart --check` passes. The wording needs review by a native reader. |

**New invariant checks** in [`handover-checks.mjs`](../backend/test/handover-checks.mjs), run inside the real PostgreSQL suite. They passed on the existing code, so they protect behavior rather than fix it.

| Invariant | Fault and independent oracle |
| --- | --- |
| A lost reply or concurrent duplicate creates one entry | Two concurrent identical public replies plus one reply whose response was dropped. The owner role counts 1 message, 1 `messageAdded` event and 1 receipt. |
| Public reply and internal note | A supervisor's staff read shows both in order. The API role reads only the reply from `sf.case_public_thread`. |
| Customer fields are an allowlist | The view's exact columns are asserted, `PUBLIC` has no `SELECT`, the visibility check constraint exists, and `case_messages` has no delivery, email, notification or portal column. External delivery is therefore **unverified and unbuilt**. |
| Site loss | A staff account in the case's site reads an internal note, then is moved to another site. Thread, case, history and a new entry all return 404, none repeats the note, and the row count stays 1. |
| New filter | A cursor is open on one filter. A supervisor reprioritizes a case already shown, and the agent opens a different filter that matches it. The open snapshot's stored positions are byte-identical, and the first filter returns each of four ids once. |

| Gate | Command and outcome |
| --- | --- |
| Backend types and tests | From `backend` with the pinned Node and `SF_PG_BIN`: `npm.cmd run check` passed. `npm.cmd test` passed 27 of 27 twice after the final change. The first run measured 97.07% lines, 90.43% branches and 95.15% functions. |
| Dependencies | `npm.cmd audit` reported 0 vulnerabilities after the lockfile update. |
| Flutter | From `mobile`: `flutter analyze --no-pub` passed. `flutter test --coverage --no-pub --concurrency=1` passed (24 passed, 1 skipped). LCOV recorded 1,707 of 2,061 lines (82.82%), below the 90% target. |
| Documentation | Local links and images in the README and architecture guide resolve. First-run commands `node tools/dev.mjs start`, `migrate` (reported version 5) and `api` were run, `/readyz` returned `{"status":"ok"}`, an unauthenticated `/v1/cases` returned 401, and the processes were stopped. Mermaid diagrams were **not parsed** by a tool. |

**Not run in this revision:** no emulator capture or installed-app run, no APK or bundle build, so no artifact hash; no physical device, TalkBack, iOS or hosted check. The README reuses the November 26 to 28 emulator captures after comparing them with the current screens. The Flutter toolchain was a task-owned clone of the Flutter 3.50.1 tag.

**Not implemented, with owner and the check that enables each**

| Item | Owner | Required shape | Acceptance check |
| --- | --- | --- | --- |
| Managed sign-in with Google, Microsoft (`azure`), Apple and Facebook | SupportFlow with the operator who owns the Supabase project | One issuer per environment with public sign-up closed; an `(issuer, subject)` to staff mapping created only by an operator link step; API verification of signature, issuer, audience and expiry | An unprovisioned identity gets no account and no grant; a revoked member is denied on the next read and on replay. A local token fixture cannot prove a live provider; each provider's callback must be run on a real device. |
| Neon PostgreSQL qualification | Operator | Direct (non-pooled) endpoint, verified TLS, separate owner and runtime roles. Pooled endpoints are unproven because `db.ts` sends `statement_timeout` and `lock_timeout` as startup parameters | Run `npm.cmd test` equivalent migration, restore and 20-open inbox checks against an owner-approved empty Neon database, with the pooled and direct endpoints compared |
| CommerceHub order context | CommerceHub backend owner | A staff-scoped, read-only order lookup keyed by business, site and opaque order reference, returning limited fields, a version and an observation time; shopper sessions are not accepted | Stale, denied, unmapped and unavailable responses are contract-tested; a staff member without the site grant gets no existence leak. Until then the control stays unavailable. |
| Public-reply delivery | Product owner | A channel that reads `sf.case_public_thread` only, with its own delivery record | A delivered reply is observed by the customer and its delivery state is stored. |

## V7 local Android rehearsal

November 29, 2026. Branch `supportflow/thread-roster-inbox`, base `741d9d6b1825bb3232d4bb439cce0b80781bfeca`. Fetched `origin/main` at `2ae04046bc8970aa8165cd00b45a8d45a9e50f27`. Git confirmed ancestry and reported the merge current. The local source checkpoint uses a separate Git index and preserves the reviewed V6 modified and untracked files. The branch and its main index were left in place.

The release path now uses a single DNS HTTPS origin, Android release signing and a TLS listener for the existing staff service. Flutter and the server keep their HTTP bounds. Android enables Internet for release, denies cleartext and excludes app-private state from OS backup and device transfer. Debug retains the loopback adapter. The release package uses the approved `local.supportflow.supportflow` ID and target SDK 36. The rehearsal advanced from `0.4.0+4` to `0.4.0+5`. Google documents API 36 as the current minimum target for new phone apps and updates. [Google Play target API](https://support.google.com/googleplay/android-developer/answer/11926878)

| Check | Result |
| --- | --- |
| Flutter 3.50.1 and Dart 3.14.0 | `flutter analyze --no-pub` and `flutter test --coverage --no-pub --concurrency=1 --dart-define=SUPPORTFLOW_API_ORIGIN=https://api.supportflow.test:54723` passed. All 25 tests passed. Coverage was 1,710 of 2,061 lines (82.97%), below the 90% target. The HTTPS fixture exercised the normal provider with an isolated trusted root and rejected the same server without that root. Tests also exercised roster member 68, bounded transcript navigation, draft recovery, temporary failures, concealment and the next user's vault. |
| Live Node TLS service | On Windows with Node 24.15.0 and PostgreSQL 18.7, the local TLS harness used the standard enrollment implementation and real `src/main.ts`. A fixture root let the client read readiness, sign in as enrolled staff, create a case and find the same ID in the inbox. The client rejected the server without the fixture CA. The API rejected a mismatched Host. `tsc --noEmit`, OpenAPI validation and `git diff --check` passed. |
| PostgreSQL and contract suite | From `backend`, `node --test --test-concurrency=1 --experimental-test-coverage test/contracts.test.ts test/work-contracts.test.ts test/persistence.test.mjs` passed all 23 tests on serial rerun after earlier host-contention/setup failures. Coverage was 97.07% lines, 90.45% branches and 96.12% functions. The run exercised the version 1 to 5 migration, retained case IDs and receipts, staff member 68, one event after a lost assignment reply, and scoped transcript paging across 152 messages. All 17 persistence checks passed again after serializing the inventory queries. The five encrypted restore inventories reconciled 10,073 cases, 235 events, 212 messages, 13 intake receipts and 72 work receipts. The final persistence run encrypted 659,769 bytes in 1,260 ms and restored and verified the recovered database in 5,951 ms. |
| Migration 005 and concurrent TLS instances | The synthetic local command `node .runtime/v7-candidate/tls-rehearsal.mjs --resume --hold --data-checks` ran two real Node TLS listeners over PostgreSQL with the applied migration. Six concurrent first-page requests over 10,000 eligible cases shared one 9,950-position snapshot. A second instance resumed the cursor and cleaned the expired positions. The other instance denied the expired cursor and a subsequent continuation after actor revocation. This sequence took 673 ms. |
| Encrypted recovery | The same run encrypted a 628,159-byte PostgreSQL snapshot in 622 ms and restored into a clean database in 1,634 ms. Counts and deterministic row digests matched for cases, events, messages and both receipt tables. The synthetic source was stable during capture. This proves no loss relative to that snapshot. Hosted recovery objectives, scheduling and key custody still require owner validation. |
| Release configuration | `gradlew.bat :app:verifyReleaseConfiguration` refused an absent origin, an HTTP origin and missing signing values when the HTTPS origin was valid. The local candidate uses a certificate and signing key dedicated to this rehearsal. |
| First rehearsal bundle | Bundletool 1.18.3 validated the preliminary bundle and reported `PAGE_ALIGNMENT_16K`. Every ELF load segment passed the static 16 KB check. Inspection found the JNI dependency also delivered an incomplete 32-bit ABI. The 64-bit release filter was added and the candidate rebuilt. |
| 16 KB runtime | Android SDK Manager failed to fetch the API 35 and API 36 experimental images. An 8 MiB ranged download from the official distribution timed out after 40 seconds. A separate standard-page API 35 emulator was prepared. [Android page-size guidance](https://developer.android.com/guide/practices/page-sizes) |
| Installed release 4 | The bundle-derived APK installed on `SupportFlow_V7_QA`, API 35 x86-64, 4,096-byte pages. Boot contention produced System UI and Messages dialogs before the successful run. With the fixture CA trusted inside the AVD, `node .runtime/v7-candidate/tls-rehearsal.mjs --resume --attach --android` signed in through the normal app, found the newly persisted case and returned to the same inbox after process death. The AVD used the emulator host route and no `adb reverse` mapping. The observed release sign-in screen prompted the version 5 copy correction. |
| Installed release 5 upgrade | The same fixture with `SF_REHEARSAL_UPGRADE_APK` pointing to the version 5 universal APK verified an in-place update from versionCode 4 to 5 under the same signing key. Relaunch preserved the signed-in account and existing case. The updated release also opened the inbox with 200% Android system font scale. A separate sign-out and sign-in run checked the release wording and retrieved the persisted case over HTTPS. |

Version 5 source tree `04d53dec292537b2748b3b93c2640dae5661aacd` is archived as `.runtime/v7-candidate/supportflow-source-04d53dec292537b2748b3b93c2640dae5661aacd.zip`, SHA-256 `af930f22497ddbab35baf6babaede476d2dd2f22eb0fffa017fb5d4bb418c834`. The rehearsal used the extracted source, JDK 17.0.19, Flutter 3.50.1, `flutter pub get --offline --enforce-lockfile`, and `flutter build appbundle --release --no-pub --target-platform android-arm64,android-x64 --dart-define=SUPPORTFLOW_API_ORIGIN=https://api.supportflow.test:54723`. The version 5 AAB is `.runtime/v7-candidate/SupportFlow-0.4.0-5-android-rehearsal.aab` at 35,846,821 bytes with SHA-256 `17d28b426bfd785e4109e3d56ec1a5e90ca9fd2dfd85600531ecb092b74eeea7`. Version 4 was built from tree `1146b512f46cab692b440f3b74dbb988dda1cb83` and has AAB SHA-256 `29d619aeba8c293cb1ea67868544e1d83fbbc7c068e4ff0d7cb820c484e6db86`.

Bundletool 1.18.3 validated both bundles and reported `PAGE_ALIGNMENT_16K`. The bundle contains only ARM64 and x86-64 native libraries. Each ABI contains `libapp.so`, `libflutter.so` and `libdartjni.so`. All native load segments meet 16 KB alignment and the universal APKs passed `zipalign -c -P 16 4`. `jarsigner` verified the AABs and reported the expected untrusted certificate chain for the self-signed rehearsal certificate. `apksigner verify --verbose --print-certs` verified v2 and v3 on the universal APK. The version 5 APK SHA-256 is `794f28457e04bb69a955f5ea80584f37c483e450077dd0bc0e881a9bf66e1936`. `CN=SupportFlow Local Rehearsal` signer SHA-256 is `e6c66b5100569c2fbb57a2e375bd7d2f186f532a70714567790b2c2c6b9f187d`. The merged release permissions are Internet and the app's signature-protected receiver permission. Compile and target API are 36 and minimum API is 24. The release dependency set includes Flutter, secure storage, JNI, AndroidX and Kotlin runtime components. The bundle and manifest verification details accompany the local artifact.

Hosted staging, Play test track and production remain pending. The local certificate, `.test` origin and temporary Android signer are for isolated rehearsal. The owner supplies an approved HTTPS service and public policy/support URLs, controls Play key custody and track selection, and must confirm the higher version code against the Play record. Physical ARM64 install and upgrade, ordinary-network operation, TalkBack, 16 KB runtime, alert delivery and hosted recovery still require evidence. [Build and store materials](07-MOBILE-BUILD-AND-RELEASE.md) · [Deployment and recovery](INFRASTRUCTURE-AND-COST.md)

## V6 local remediation

Validation date November 29, 2026. Local branch `supportflow/thread-roster-inbox` is based on the reviewed `741d9d6b1825bb3232d4bb439cce0b80781bfeca` and contains fetched `origin/main` at `2ae04046bc8970aa8165cd00b45a8d45a9e50f27`. Verification ran against the working tree. Windows, Node 24.15.0, TypeScript 6.0.3, PostgreSQL 18.7, Flutter 3.50.1, Dart 3.14.0 and JDK 17.0.19. The tests used synthetic staff and cases, a dedicated PostgreSQL profile, probed loopback ports and separate database roles. Incremental cost was $0.

| Finding | Failing behavior | Change and verified result |
| --- | --- | --- |
| SU1 denied thread | The new Flutter regression failed against the reviewed mobile flow because a synthetic private note remained rendered after a 404. | A current denial clears the thread, composer and correction target and replaces the case controls with a retry view. A transient foreground network failure or 503 retains the authorized contents. The next successful poll receives the new reply and keeps the unsent composer. The widget journeys exercise a role reduction on resume, a site change that retires the inaccessible draft and redirects the secure draft pointer, and an account switch during a pending read. The old 401 preserves the new token, draft pointer and draft in the vault double. [Access controller](../mobile/lib/features/access/access_controller.dart) · [Thread screen](../mobile/lib/features/cases/thread_screen.dart) · [Flutter regressions](../mobile/test/widget_test.dart) |
| SU2 staff picker | The reviewed API returned at most 50 entries with no continuation. | The normal supervisor dialog searches and pages the staff roster and shows the current assignee from case detail. Flutter chose staff member 68 by username. Real PostgreSQL covered 0, 1, 50, 51 and 68 matches, adjacent similar usernames at the page boundary, another site, disabled accounts, and an assignment request prepared before another assignment changed the case revision. The schema enforces unique usernames. The cursor orders by username and ID. An ineligible target was rejected and replay after a dropped HTTP reply produced one assignment event at revision 2. [Picker](../mobile/lib/features/cases/assignee_picker.dart) · [Roster and assignment](../backend/src/case-commands.ts) |
| SU3 transcript | Forward reads displaced older entries with no backward navigation. | The app opens at the newest entries and can page earlier and newer while retaining at most 100 entries and anchoring to a retained visible entry. Flutter navigated from entry 151 to entry 1 and back, with one new entry after polling. HTTP verified exact sequence in both directions, the link from 151 to 1 and entry 152 after the last cursor. PostgreSQL's public view exposed exactly 76 contiguous public entries with no private content or links. [Staff thread query](../backend/src/thread.ts) · [HTTP and SQL regressions](../backend/test/deep-review-checks.mjs) |
| SU4 inbox storage | Twenty identical first-page requests against 10,000 matching cases added 199,000 snapshot positions. This fixture also exposed a three-second continuation timeout. | Migration 5 allows equivalent opens to reuse the original ordered remainder. The updated test added 9,950 positions in 20 opens. Six concurrent opens shared one new snapshot after a case moved out of scope. The old cursor skipped the moved case and returned all 9,949 still-authorized remaining cases once in their original order. The existing replay test covers filter entry and exit, a case reordered by an update, API and PostgreSQL restart, revocation, expiry and cleanup. The migration test retains a version 4 cursor, the original IDs, and the saved version 2 receipt. [Inbox queries](../backend/src/cases.ts) · [Migration 5](../backend/migrations/005_inbox_snapshot_reuse.sql) · [Persistence regressions](../backend/test/persistence.test.mjs) |

### Inbox measurement

Each open returned 50 case summaries. Relation growth is the before/after delta of `pg_total_relation_size('sf.inbox_snapshot_cases')`, including the table and its indexes. Timing covers the loopback HTTP call and response decoding. The two runs used separate synthetic databases on the same workstation. These measurements do not estimate a provider invoice.

| 20 opens of the same 10,000-case view | Added positions | Allocated relation growth | p50 | p95 |
| --- | ---: | ---: | ---: | ---: |
| Before snapshot reuse | 199,000 | 28,090,368 bytes | 69.3 ms | 85.6 ms |
| With snapshot reuse | 9,950 | 1,097,728 bytes | 16.3 ms | 23.2 ms |

The updated page-two request returned 50 cases in 21.1 ms. PostgreSQL's plan for the timeout showed a site index scan for each frozen position. The new query resolves each case by primary key and checks current scope. On the separate 60-case fixture with three warm-ups and 25 samples, page one measured p50 4.8 ms and p95 5.5 ms.

### Commands and release gates

| Local check | Command and outcome |
| --- | --- |
| Backend types and test suite | From `backend` with the pinned Node and `SF_PG_BIN` set, `node node_modules/typescript/bin/tsc --noEmit` and `node --test --experimental-test-coverage test/contracts.test.ts test/work-contracts.test.ts test/persistence.test.mjs` passed. 23 tests passed. Node coverage measured 97.54% lines, 92.98% branches and 96.08% functions. One earlier run exited with Windows status `0xC0000409` during the isolated migration harness. The serial rerun passed. |
| Flutter | From `mobile`, `dart tool/generate_content.dart --check`, `flutter analyze --no-pub` and `flutter test --coverage --no-pub --concurrency=1` passed. 23 tests passed. LCOV recorded 1,682 of 2,031 lines or 82.82%, below the 90% target. Changed-code coverage and Flutter statement, branch and function metrics were unmeasured. |
| Contract and package advisories | `python -m openapi_spec_validator docs/openapi.yaml` with the locally installed validator passed. `npm.cmd audit --omit=dev` from `backend` reported zero vulnerabilities. `git diff --check` passed. |
| Android debug package | From `mobile`, `flutter build apk --debug --target-platform android-x64 --no-pub` passed. Android SDK build-tools 36.0.0 `apksigner verify --verbose --print-certs` verified the v2 Android Debug signer. `aapt dump badging` and `aapt dump xmltree <apk> AndroidManifest.xml` confirmed the package, SDK levels, permissions and backup settings. The bundled English and Arabic labels matched the source bytes. |

The installed Android denial check passed with `node tools/verify-android.mjs emulator-5608 ../mobile/build/app/outputs/flutter-apk/app-debug.apk --thread-denial-only` from `backend`, with `SF_PG_BIN` and `ANDROID_HOME` set. It ran on a read-only instance of the dedicated `SupportFlow_V3_QA` Android API 35 x86-64 emulator. An enrolled agent opened a synthetic internal note and entered unsent text. After a site change committed, the case-unavailable state appeared and the note, composer and record control were absent from the accessibility snapshot. Verification took 4,850 ms from commit, including accessibility snapshot collection. An earlier probe timed out locating the composer by its visual label. The successful run used the native editable field. Roster and long-transcript UI checks ran in Flutter widgets, with independent loopback HTTP and PostgreSQL coverage.

The 116,233,902-byte APK at `mobile/build/app/outputs/flutter-apk/app-debug.apk` has SHA-256 `5cf57556de774b27ff0080a98472740a572d7479a895124f724204ee6eb9488f` and debug signer fingerprint `added35138b7cf0c0f132d91c262e67bf2a765263c73dc1d1d027096ebb5c73f`. The development package is `local.supportflow.supportflow.dev` version `0.3.0+3`, min API 24 and target API 36. The manifest declares Internet and the package-specific nonexported receiver permission, with backup disabled and device-transfer exclusions configured.

Apply migration 5 before starting the updated API and promote the updated API before distributing the new client. Existing clients continue to use the original forward transcript contract. To roll back the API, retain the additive schema and pair the older API with the earlier client. Snapshot cleanup remains opportunistic on first-page reads.

Hosted staging, Play testing and production remain pending. The permanent ID is `local.supportflow.supportflow`. The owner controls hosted access, upload signing and publishing. Physical-device install and upgrade, TalkBack, iOS, approved HTTPS and recovery/operations rehearsal remain release gates. [Build and release gates](07-MOBILE-BUILD-AND-RELEASE.md) · [Hosted pilot dependencies](INFRASTRUCTURE-AND-COST.md)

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
