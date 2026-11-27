# Trace a case from form to database

1. Enter a subject in the Flutter create form. [CreateScreen._save](../../mobile/lib/features/cases/create_screen.dart) validates and awaits the repository.
2. [CasesRepository.submit](../../mobile/lib/features/cases/cases_repository.dart) persists the draft and operation ID. Compare with a React Native mutation hook that persists a replay key before fetch.
3. [ApiClient.request](../../mobile/lib/shared/api.dart) posts JSON with the current session token and the idempotency header.
4. [route](../../backend/src/main.ts) rechecks access. [createCase](../../backend/src/cases.ts) computes the normalized fingerprint and commits the case, event and receipt.
5. The repository validates the response and clears the draft. The workspace navigates to server detail and refreshes the inbox.
6. In the [integration test](../../backend/test/persistence.test.mjs) follow the new process, second sign-in and exact case-ID assertion.

If the response is lost, follow the saved operation ID into a second request. Observe that two responses can describe a single committed case. Check your explanation with [Lab B](06-HANDS-ON-LABS.md).

## Trace a transcript entry

1. [ThreadScreen](../../mobile/lib/features/cases/thread_screen.dart) selects an explicit audience and confirms a public reply.
2. [CaseWorkRepository.submit](../../mobile/lib/features/cases/work_repository.dart) stores the body, expected revision, and operation ID before dispatch.
3. [persistCommand](../../backend/src/case-commands.ts) locks the scoped case. An existing identical receipt returns before the current revision check. A new command with an old revision returns a conflict.
4. [appendMessage](../../backend/src/case-commands.ts) commits the row, audit event and receipt. A separate public sequence advances only on a public entry.
5. [threadPage](../../backend/src/thread.ts) advances a staff-only cursor. [The widget test](../../mobile/test/widget_test.dart) advances the clock, observes a peer message and leaves the thread to verify disposal. Compare this timer disposal to cancelling a React Native focus-effect subscription.
6. [The real database test](../../backend/test/work-checks.mjs) drops a response, replays the same ID and queries the public projection. Explain why exposing the staff sequence in that projection would reveal internal activity.
