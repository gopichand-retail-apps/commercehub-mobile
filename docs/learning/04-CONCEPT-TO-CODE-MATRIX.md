# Concepts and verification

Source references refer to SupportFlow P0 source, November 24, 2026. The project has no Git revision.

| Concept and prerequisite | Ownership and tradeoff | Test or exercise |
| --- | --- | --- |
| Dart classes, enums, collections and null safety | [CaseSummary](../../mobile/lib/features/cases/case_models.dart) uses immutable values and typed filters. A nullable reference is a valid domain value. | Find a missing-field parser failure. Lab A. |
| Generics and error handling | [field](../../mobile/lib/shared/api.dart) checks a Dart runtime type. Unlike a TS assertion it can reject a malformed server field. | Step into a wrong-type value in a test. |
| Futures, Streams and lifecycle | [AccessGate](../../mobile/lib/main.dart) rechecks via a Future and disposes its timer/listener. Streams belong in a separate lab. | Lab C cancels a StreamSubscription and observes the event count. |
| Widgets, element identity, layout, navigation and themes | [Workspace](../../mobile/lib/features/cases/workspace.dart) scopes selected route state to the authorized view. [supportTheme](../../mobile/lib/shared/widgets.dart) sets Material state/colors. | Tablet and compact RTL tests. |
| Riverpod, DI, repositories and serialization | [InboxController](../../mobile/lib/features/cases/inbox_controller.dart) owns result generation and paginator. [CasesRepository](../../mobile/lib/features/cases/cases_repository.dart) translates API and storage. | Override the vault/API in [widget_test.dart](../../mobile/test/widget_test.dart). Lab B adds a filter. |
| Auth and persistence | [readPrincipal](../../backend/src/identity.ts) checks server access. [createCase](../../backend/src/cases.ts) owns commit. | Restart and fresh-agent read in [persistence.test.mjs](../../backend/test/persistence.test.mjs). |
| Foreground polling and immutable revisions | [ThreadScreen](../../mobile/lib/features/cases/thread_screen.dart) owns a disposable five-second timer. [persistCommand](../../backend/src/case-commands.ts) owns revision conflicts and receipts. A Riverpod override replaces the transport in a widget test. | [Flutter thread tests](../../mobile/test/widget_test.dart) and [PostgreSQL command tests](../../backend/test/work-checks.mjs). |
| Accessibility, testing and debugging | [Content](../../mobile/lib/shared/content.dart) checks locale parity. Widget tests expose narrow RTL/text-scale behavior. | Use Inspector, semantics and test error output. |
| Performance and release | Request duration and correlation are measured locally. Device budgets require a dedicated profile. | Record a repeatable dataset and release boundary. [Device matrix](../DEVICE-COMPATIBILITY.md). |
| Native interop | [NativeVault](../../mobile/lib/features/access/access_repository.dart) wraps the platform plugin. | Android native key restoration is separately tested; iOS tests require Xcode. |

[Debugging](08-DEBUGGING-AND-DEVTOOLS.md) · [Labs](06-HANDS-ON-LABS.md) · [Checkpoints](10-LEARNING-CHECKPOINTS.md)
