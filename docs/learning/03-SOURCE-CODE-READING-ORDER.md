# Source reading order

1. [main.dart](../../mobile/lib/main.dart), `main` and `AccessGate` load bundled content and gate access.
2. [access_controller.dart](../../mobile/lib/features/access/access_controller.dart), `revalidate` checks current membership after a lifecycle transition.
3. [workspace.dart](../../mobile/lib/features/cases/workspace.dart), `_body` chooses compact or split layout.
4. [create_screen.dart](../../mobile/lib/features/cases/create_screen.dart), `_save` coordinates validation and the form state.
5. [cases_repository.dart](../../mobile/lib/features/cases/cases_repository.dart), `submit` stores the draft and maps HTTP bytes to a DTO.
6. [main.ts](../../backend/src/main.ts), `route` opens a scoped transaction.
7. [cases.ts](../../backend/src/cases.ts), `createCase` commits case, history and receipt in the same transaction.
8. [persistence.test.mjs](../../backend/test/persistence.test.mjs) demonstrates what survives restart.

The source has no committed Git revision. Verify these symbols in the current SupportFlow tree. Follow [the workflow and diagrams](../03-ARCHITECTURE.md#2-source-ownership-and-workflow).
