# SupportFlow

For production implementation, read the [current work orders and release instructions](AGENTS.override.md) together with the existing app specification and universal standard.

**CommerceHub mobile — a staff support desk for customer cases on Android and iOS, built with Flutter.**

| Pairs with | Repository |
| --- | --- |
| CommerceHub web frontend | [commercehub-frontend](https://github.com/gopichand-retail-apps/commercehub-frontend) |
| CommerceHub API | [commercehub-backend](https://github.com/gopichand-retail-apps/commercehub-backend) |

SupportFlow is the mobile support desk for the CommerceHub system in the [gopichand-retail-apps](https://github.com/gopichand-retail-apps) portfolio. Today it runs against its own Node.js API and PostgreSQL database in this repository (`backend/`). Moving support cases into a CommerceHub support module, and reading CommerceHub customer and order context, are planned integrations, not live ones.

SupportFlow is a native Flutter support desk for Android and iOS. Enrolled staff can open, claim and work cases at their assigned site, write internal notes and public case replies, and review the history. Supervisors can assign staff, adjust priority, resolve or reopen cases. PostgreSQL owns the case, transcript, history, and retry receipts.

**Scope:** SupportFlow V3 P0–P1. Use synthetic staff and case data. The API and PostgreSQL listen on loopback. The Android development package uses an adapter on a dedicated emulator. See [release evidence](docs/RELEASE-EVIDENCE.md) for the current device and artifact results.

## Stack

- **Mobile (`mobile/`):** Flutter 3.50, Dart 3.14, Material UI, Riverpod 3, flutter_secure_storage
- **API (`backend/`):** Node.js 24 running TypeScript directly, node-postgres, argon2 password hashing
- **Database:** PostgreSQL 18
- **Tooling:** dart format, flutter analyze, flutter test, Node.js test runner

## Screenshots

| Empty inbox | Intake form | Case thread | Case after restart | Linked correction |
| --- | --- | --- | --- | --- |
| <img src="docs/screenshots/android-empty-inbox.png" alt="Empty case inbox" width="170"> | <img src="docs/screenshots/android-create-case.png" alt="Android intake form" width="170"> | <img src="docs/screenshots/android-p1-thread.png" alt="Case conversation thread" width="170"> | <img src="docs/screenshots/android-restarted-case.png" alt="Case opened by the second agent after restart" width="170"> | <img src="docs/screenshots/android-correction.png" alt="Linked staff correction" width="170"> |

## Run locally on Windows

Prerequisites are Flutter 3.50.1 with Dart 3.14.0, Node 24.15.0, PostgreSQL 18.7 portable binaries, JDK 17, and the Android SDK. Install Flutter and PostgreSQL from the official distributions. Set `SF_PG_BIN` to the portable PostgreSQL `bin` directory and ensure the selected Node and Flutter versions are on your session PATH. Flutter writes its normal SDK/Gradle caches. Dependency and SDK downloads need network access. [Flutter SDK archive](https://docs.flutter.dev/install/archive) · [PostgreSQL Windows downloads](https://www.postgresql.org/download/windows/)

From this folder, start with an empty installation:

```powershell
Set-Location backend
npm.cmd ci
if (!(Test-Path ../.runtime/supportflow_local/profile.json)) { node tools/dev.mjs init }
node tools/dev.mjs start
node tools/dev.mjs migrate
```

Run [local enrollment](docs/REAL-DATA-ONBOARDING.md) to create the synthetic owner, agents and a supervisor. The migrate command checks the existing schema and applies pending migrations before the API starts. Start the API in a separate terminal from `backend`.

```powershell
node tools/dev.mjs api
```

Run `Invoke-RestMethod http://127.0.0.1:54721/readyz` from another shell. On an authorized Android emulator, replace the example serial with its actual serial.

```powershell
adb -s emulator-5558 reverse tcp:54721 tcp:54721
Set-Location mobile
flutter pub get --enforce-lockfile
flutter run -d emulator-5558
```

Sign in with the first agent, create an intake case, and open its timeline. Sign out and sign in with the second agent to see it at the same site. Stop the API with Ctrl+C, stop PostgreSQL with `node tools/dev.mjs stop` from `backend`, then remove the reverse mapping you created with `adb -s emulator-5558 reverse --remove tcp:54721`. The database stays in `.runtime/supportflow_local`.

On a Mac, install a compatible Xcode, boot the simulator, start the same loopback backend locally, and use `flutter run -d <simulator-id>` from `mobile`. The iOS checkout is prepared for a simulator check. See [device compatibility](docs/DEVICE-COMPATIBILITY.md) for its verification status.

## Checks

- Backend from `backend`: `npm.cmd run check`, `npm.cmd test`, and `npm.cmd audit`. Tests launch and stop separate PostgreSQL and API processes on probed loopback ports.
- Flutter from `mobile`: `dart tool/generate_content.dart --check`, `dart format --output=none --set-exit-if-changed lib test tool`, `flutter analyze --no-pub`, and `flutter test --coverage --no-pub`.
- Android debug APK from `mobile`: `flutter build apk --debug --target-platform android-x64 --no-pub`. Use the [native verification instructions](docs/RELEASE-EVIDENCE.md) to run the installed flow with isolated test data.

## Code and scope

- [Architecture, interfaces, permissions, and recovery](docs/03-ARCHITECTURE.md)
- [Documentation index](docs/00-START-HERE.md)
- [Requirements and acceptance evidence](docs/REQUIREMENTS-TRACEABILITY.md)
- [Approved SupportFlow V3 handoff](docs/06_FLUTTER_SUPPORTFLOW.md)
- [Flutter learning roadmap](docs/learning/00-LEARNING-ROADMAP.md)

P1 covers staff case work and a polling transcript. The original author or a supervisor can add a linked correction under the original audience. A public reply stays in the case record. Customer access and delivery, attachments, and CommerceHub context require separate integration work. Order references remain user-entered labels. Production identity, HTTPS, managed device verification, and release signing require their own approval and evidence.

The app uses Flutter, Material UI and Riverpod, flutter_secure_storage, Node.js, node-postgres, node-argon2, and PostgreSQL. Package licenses are recorded by their distributions. SupportFlow launcher artwork is project-local.
