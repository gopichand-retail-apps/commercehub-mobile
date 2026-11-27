# SupportFlow local screens

| Screen | Compact composition | Wide/adaptive | Interaction and states |
| --- | --- | --- | --- |
| Access | Support icon, title, username/password, one primary button | Centered form, 520 dp max | Autofill hints and standard input. Shows rejected credentials, transport/storage error and progress. Scope is assigned by the server. |
| Inbox | App bar, site label, refresh/filter actions, cases or empty panel, New case | Inbox 380 dp plus adjacent detail at 840 dp when text scale permits | Search by subject, filter priority, refresh or page. Case rows show status, priority and assignment. |
| New case | Back, title, subject, category, priority, optional reference, create and draft actions | Centered scroll form | Subject 5–120 characters, reference up to 64. First invalid input gets focus. Store pending key before network, surface uncertainty and retry the same payload. |
| Case detail | Subject, accessible case facts, order context and audit history | Adjacent detail with up to 660 dp text width | Show confirmed server ID, open status and event. A reference remains unverified. Back preserves the inbox provider. |
| Case actions | Expand actions inside Overview, with a dialog for assignment, priority, resolution or reopening | Same controls in the detail pane | Show actions by role and case status. A stale revision refreshes case detail for review. |
| Thread | Separate scrollable tab. A locked amber treatment marks internal notes. | Adjacent thread in the detail pane | Sender and timestamp above plain text. Internal is the default. Public replies require confirmation. Pending submissions show retry and discard controls. |
| Locked / owner | Access-check panel or scoped denial | Centered status panel | Background presentation covers case data. Denied owner may sign out and switch accounts. |

```text
Compact                     Wide tablet
[SupportFlow      Account]  [SupportFlow                       Account]
[Inbox        Refresh ...]  [Inbox            | Case details           ]
[Site and business       ]  [Site             | Subject / ID / Priority]
[Case row or empty panel ]  [Case rows        | Order context          ]
[               New case ]  [                 | History                ]
```

The approved navy, teal, and light/dark surfaces are applied to Flutter Material 3 controls. Forms use 8/12/16/24 intervals and 48 dp interactive minimums where Material targets apply. Case title is 22 logical pixels. User-entered text wraps, and subject/detail never render as HTML. The bundled Arabic locale exercises right-to-left layout with directional alignment. Standard Flutter frames own motion and no custom animation is required. Device and scale evidence is recorded separately. [Device evidence](DEVICE-COMPATIBILITY.md)
