# Security and permissions

| Risk | P0 control and evidence |
| --- | --- |
| Account or role spoofing | Argon2id password verification, revocable bearer, current account/business/site checks, separate owner and agent rights |
| Guessing a case identifier | Scope predicate in all case queries. Out-of-scope and absent IDs share a 404 response. |
| Accidental duplicate work | Transaction receipt and payload fingerprint. Revoked accounts lose replay access. |
| Two agents modify the same case | A case row lock and expected revision coordinate concurrent writes. Stale commands require review before retry with a fresh revision. |
| Private notes reveal staff activity | Public SQL projection has its own gap-free positions and excludes staff actor metadata, internal events and private text. Customer access is a separate authorization contract. |
| Browser-origin loopback request | Exact Host plus Origin and Fetch Metadata denial. Bearer still required for protected routes. |
| Shared Android device | OS secure storage, Android backup/transfer exclusions, draft/credential cleanup and authorization check on return |
| Unsafe operator or database access | Loopback PostgreSQL, separate owner and application roles, owner-only CLI, locally stored generated credentials |
| Sensitive output | Fixed error envelopes, bounded request bodies, and request logs without body, URL, token, password, or record ID |

The [architecture](03-ARCHITECTURE.md#4-permissions-egress-and-operations) owns the permission and egress matrices. The [test record](RELEASE-EVIDENCE.md) distinguishes installed Android evidence from widget and server checks. A deployed support product still needs an accepted identity provider, HTTPS, release-specific access and privacy review, key custody, retention and disaster recovery policy.
