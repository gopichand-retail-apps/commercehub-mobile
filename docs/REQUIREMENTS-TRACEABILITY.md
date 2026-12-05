# Requirements and verification map

| Requirement | Local implementation | Evidence and remaining scope |
| --- | --- | --- |
| SU-01 | Scoped accounts, expiring sessions, welcome flow, Android/iOS OS-vault adapter, owner-only audited administration | PostgreSQL integration tests verify restart, wrong credentials, expiry, recovery, revocation, last owner and tenant/site denial. A password change racing with login denies session issuance with the old password. A Flutter regression verifies that a delayed denial preserves a newer session and its draft. Shared identity and owner disaster recovery remain separate. |
| SU-02 | Intake, paginated search by subject, status, priority and assignment, scoped details, claim and supervisor assignment, resolution, reopening, and audit history | PostgreSQL tests verify that case changes and restart preserve inbox membership and order, that continuations deny revoked access, and that staff can page a 55-event history to intake. Flutter verifies the Load earlier action and retry. See [release evidence](RELEASE-EVIDENCE.md). |
| SU-03 | Immutable internal notes and public case replies, linked corrections under the original audience, explicit confirmation, foreground polling, scope-bound cursor, durable retry, and isolated public projection | PostgreSQL and HTTP tests verify correction author and site permissions, prevention of cross-case and cross-audience links, replay, pagination, and gap-free public positions. Flutter tests verify the correction draft, audience confirmation and polling lifecycle. Installed Android verified a peer reply and a persisted linked correction. Customer authentication and delivery are future integration work. |
| SU-04 | Optional manual reference with unavailable lookup status | Typed case DTO and detail view. Real CommerceHub context requires separately approved authentication and C-08 integration. |
| SU-05 | Search and applicable denied/loading/retry states | Widget and HTTP tests. Attachments and notifications are deferred. |

[Release commands and evidence](RELEASE-EVIDENCE.md) · [Approved requirements](06_FLUTTER_SUPPORTFLOW.md) · [Portfolio evidence](11-PORTFOLIO-EVIDENCE.md)
