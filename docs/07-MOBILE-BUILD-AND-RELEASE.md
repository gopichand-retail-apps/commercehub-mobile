# Mobile build and release

[Local run steps](../README.md#run-locally-on-windows) · [Pinned build and verification results](RELEASE-EVIDENCE.md)

Use `flutter build apk --debug --target-platform android-x64 --no-pub` for the local Android debug package. The preview uses an emulator-specific `adb reverse` mapping. The app is independently launchable after install. The local verification run starts the APK directly and leaves no Flutter development server dependency.

An owner-approved release requires a permanent application/bundle ID, an owner-maintained signing key, a trusted HTTPS backend, a reproducible release build and a previous-to-current signed upgrade check. Configure these independently of local debug signing. On an eligible Mac, run `flutter build ios --simulator` for simulator verification and follow the applicable Xcode configuration for device signing. Record the actual build, simulator and device results separately. [Flutter iOS builds](https://docs.flutter.dev/deployment/ios) · [Android signing](https://developer.android.com/studio/publish/app-signing)
