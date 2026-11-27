# User flows

1. The local owner enrolls a business, site and two agents using the [operator flow](REAL-DATA-ONBOARDING.md).
2. An agent signs in. The server assigns the site. A scope check runs when the app returns from the background.
3. The inbox shows the current site, authorized records and filters.
4. New case opens the intake form. A recoverable validation error preserves input and focuses the field. The agent can also explicitly save an unsent draft.
5. A successful submission opens the confirmed detail and intake history. A disconnected request leaves a saved submission. Check submission retries with its original operation ID.
6. Another authorized agent signs in and finds the case. Sign-out clears local access and asks the operator to confirm when an uncertain receipt would be discarded.

The compact route uses system back and an app-bar affordance. Tablet keeps the inbox visible with a detail pane when available width and text scale allow it. [Annotated screens](SCREEN-DESIGN-SPEC.md) · [Native screenshots](RELEASE-EVIDENCE.md#native-verification-and-recovery)
