# Mobile build and release

[Local run steps](../README.md#run-locally-on-windows) · [Pinned build and verification results](RELEASE-EVIDENCE.md)

Use `flutter build apk --debug --target-platform android-x64 --no-pub` for the local Android debug package. The preview uses an emulator-specific `adb reverse` mapping. The app is independently launchable after install. The local verification run starts the APK directly and leaves no Flutter development server dependency.

The owner confirmed `local.supportflow.supportflow` as the permanent Android application ID on November 28, 2026. Gradle uses `local.supportflow.supportflow.dev` for debug builds. Upload signing is not configured. A release requires a protected owner-maintained upload key, Play App Signing, a trusted HTTPS backend, a reproducible ARM64 AAB and a signed upgrade check. Verify the bundle ID, version code and signer fingerprint against the Play record, target API and 16 KB compatibility before an authorized upload. [Android signing](https://developer.android.com/studio/publish/app-signing) · [Play target API](https://support.google.com/googleplay/android-developer/answer/11926878) · [16 KB compatibility](https://developer.android.com/guide/practices/page-sizes)

On an eligible Mac, run `flutter build ios --simulator` for simulator verification and follow the applicable Xcode configuration for device signing. Record the build, simulator and device results separately. [Flutter iOS builds](https://docs.flutter.dev/deployment/ios)
