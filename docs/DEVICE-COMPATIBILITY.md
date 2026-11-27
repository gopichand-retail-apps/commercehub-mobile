# Device compatibility

| Target | Configuration | Evidence boundary |
| --- | --- | --- |
| Android development | Min API 24, target and compile API 36, `local.supportflow.supportflow.dev` | Installed P0 journey passed on the dedicated Android 15 API 35 x86-64 emulator. See [release evidence](RELEASE-EVIDENCE.md). |
| Compact phone UI | 320 logical pixels, Arabic, 200% scaling | Flutter widget test for sign-in flow. |
| Wide tablet UI | 1024×720 logical pixels | Flutter widget test covers inbox and adjacent detail. |
| Physical Android | Personal device or rugged tablet only with authorization | Pending. Camera and scanner workflows are outside P0. |
| iPhone or iPad | iOS 15.0 deployment target, iOS project and native secure storage source | Xcode, iOS simulator, device, VoiceOver and signing unverified on Windows. |

Pending device work includes full system screen-reader traversal, keyboard and orientation on physical targets, recents/acquisition policy, battery and constrained-memory behavior, and release upgrade. Android source declares backup and transfer exclusions. A manifest check applies to the built variant listed in [release evidence](RELEASE-EVIDENCE.md).
