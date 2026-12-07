# Mobile build and release

[Local run steps](../README.md#run-it-on-windows-synthetic-data-loopback-only) · [Pinned build and verification results](RELEASE-EVIDENCE.md)

Use `flutter build apk --debug --target-platform android-x64 --no-pub` for the local Android debug package. The preview uses an emulator-specific `adb reverse` mapping. The app is independently launchable after install. The local verification run starts the APK directly and leaves no Flutter development server dependency.

The owner confirmed `local.supportflow.supportflow` as the permanent Android application ID on November 28, 2026. Gradle uses `local.supportflow.supportflow.dev` for debug builds. The V7 source version is `0.4.0+5`. Compare the next version code against the actual Play record before assigning it to a track. The owner retains the upload key. Google uses the Play App Signing key for delivered installs. Compare both fingerprints with the expected records for their respective steps. [Android signing](https://developer.android.com/studio/publish/app-signing) · [Play target API](https://support.google.com/googleplay/android-developer/answer/11926878) · [16 KB compatibility](https://developer.android.com/guide/practices/page-sizes)

## Android bundle

From `mobile`, restore the locked dependencies and supply `SUPPORTFLOW_KEYSTORE_FILE`, `SUPPORTFLOW_KEYSTORE_PASSWORD`, `SUPPORTFLOW_KEY_ALIAS` and `SUPPORTFLOW_KEY_PASSWORD` through the protected signing environment. Keep the keystore outside the checkout. Put the reviewed public workforce settings in a local `workforce-public.json` file using the keys in the README and compare its issuer, callback and HTTPS API origin to the intended environment. The release task checks the signing input and configuration. The `local-rehearsal` build mode is reserved for the synthetic `api.supportflow.test` TLS fixture. [Workforce settings](../README.md#configure-workforce-sign-in)

```sh
flutter pub get --enforce-lockfile
flutter build appbundle --release --no-pub --target-platform android-arm64,android-x64 --dart-define-from-file=workforce-public.json
java -jar bundletool-all-1.18.3.jar validate --bundle=build/app/outputs/bundle/release/app-release.aab
```

Inspect the base manifest and bundle config with `bundletool dump`, verify the AAB upload signature with `jarsigner`, retain its SHA-256, and check every packaged native library's load-segment alignment. Generate and verify APK splits with `zipalign -c -P 16 -v 4`. Exercise fresh install and same-signer update on a 16 KB environment, then repeat the release journey on physical ARM64 hardware through the approved test track. Verify ordinary-network sign-in, TalkBack, larger fonts, process death, reconnect with a saved operation, and no data loss on update. Archive the exact source tree, package, verification output and test results together. Keep fixture-signed builds in isolated QA; the release reviewer needs the approved origin and upload signer. [Bundletool](https://developer.android.com/tools/bundletool)

## Store materials for owner review

**Name** SupportFlow

**Short description** Manage support cases and staff conversations in a shared inbox.

**Full description** SupportFlow gives enrolled support staff a shared inbox for opening, assigning and resolving customer support cases. Filter the queue, review case history, and read or add internal notes and public case replies. Public replies are stored in the case record. Staff can save draft work on their device and reconcile a pending submission when they reconnect. Access is limited to the business and site that enrolled the staff account.

| Listing promise | Journey to demonstrate |
| --- | --- |
| Shared queue and case history | Sign in as an enrolled agent, create a case, filter the inbox, and open earlier case history. |
| Assignment and resolution | As a supervisor search for staff member 68 and assign the case. Sign in as that agent, start work and resolve. |
| Staff notes and public replies | Add both audiences, review a transcript longer than 150 entries, and verify public projection and immediate concealment on authorization denial. |
| Draft and reconnect | Save or retain a pending record, lose the response after commit, restart, and retry. Confirm one durable receipt and one event. |

**Reviewer access** Provide dedicated synthetic supervisor and agent accounts for an approved issuer and callback, with sign-in and browser instructions in Play Console's restricted App access fields after hosted staging is approved. Include the assigned test site, the seeded long case, the staff-search fixture and the steps above. Use staff-only distribution if the owner and account qualify. Confirm audience, contact information, content rating, screenshots, track eligibility and any account-specific closed testing requirements in Console before rollout. [Play testing](https://support.google.com/googleplay/android-developer/answer/14151465)

### Privacy notice and support copy for publication

SupportFlow uses Supabase Auth and your organization's configured sign-in provider to authenticate enrolled staff through the system browser. Your organization links your verified account to your staff record and determines the business, site and permissions linked to it. The SupportFlow service stores case subjects, categories, priorities, optional order references, case and staff IDs, messages, revisions and submission receipts to operate the shared support desk and maintain an audit history. The app sends case records to the SupportFlow service over HTTPS. Internal notes are accessible to authorized staff. Public case replies are stored as part of the case record. The mobile app stores session information and saved work in protected device storage. Signing out removes the active local session and its saved work when the sign-out completes. Contact your organization's SupportFlow administrator for access, account, retention or data requests. Please omit case details and passwords from support requests.

Before publication the operator must supply the support contact, authorized privacy and support URLs, data controller and processor details, retention periods and any approved deletion process. The present app has staff enrollment by an administrator and no self-service creation. Recheck the account-deletion policy if onboarding changes. Prepare Data safety for off-device username and staff IDs, authentication, case text/messages and optional manually entered reference data, required for app functionality, account management or security as applicable. Confirm classifications, retention, sharing and processing exemptions against the deployed operator and providers. The local build uses Flutter, Riverpod, Material UI and secure storage with no advertising or analytics SDK in the app dependency lockfile. Validate these facts again against the store artifact and deployed service. [Data safety](https://support.google.com/googleplay/android-developer/answer/10787469) · [Account deletion](https://support.google.com/googleplay/android-developer/answer/13327111)

On an eligible Mac, run `flutter build ios --simulator` for simulator verification and follow the applicable Xcode configuration for device signing. Record the build, simulator and device results separately. [Flutter iOS builds](https://docs.flutter.dev/deployment/ios)
