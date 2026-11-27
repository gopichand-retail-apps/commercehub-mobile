# Infrastructure and cost

| Component | Scope and official reference | Metered allocation | Fallback |
| --- | --- | --- | --- |
| PostgreSQL 18.7 | Local Windows process and independent app cluster. [PostgreSQL license](https://www.postgresql.org/about/licence/) | No provider account, billing or hosted egress | Keep data and backup local. |
| Flutter and Android SDK | Free installed tools, local Android build and emulator. [Flutter SDK archive](https://docs.flutter.dev/install/archive) | No hosted builds or store enrollment | Windows emulator for P0. Xcode required for iOS. |
| Node runtime | Local Node 24.15.0 and locked npm dependencies. [Node licensing](https://github.com/nodejs/node/blob/main/LICENSE) | No remote runtime requests | Local setup and verification. |
| Remote identity, hosting, telemetry, file storage, external messages | Outside the P0 configuration | Zero authorized allocation | Local enrollment, case record and logs. |

Checked November 24, 2026 for the local implementation. Existing hardware, disk, and network carry ordinary development costs. Incremental paid services and new billing allocations were zero. Remote provider plans and account capacities were not assumed. Any later activation requires an approved owner, verified terms and enforceable zero-overage controls.
