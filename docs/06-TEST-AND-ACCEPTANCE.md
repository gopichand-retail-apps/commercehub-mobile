# Test and acceptance

| Claim | How to falsify it |
| --- | --- |
| The workflow persists | Create from an empty site, cold restart app/API/PostgreSQL and open the identical ID from a second account. |
| Intake writes atomically | Induce an event-writing failure in an isolated profile. Check case and receipt row counts before retry. |
| Replay returns the original result | Submit simultaneous identical operation keys and compare IDs. Then change one field and expect conflict. |
| Permissions apply after revocation | Verify a revoked or expired account cannot read or replay. Compare cross-site and cross-business unknown case responses. |
| Inbox results stay stable during case work | Load the first filtered page, update and reassign unread cases, then add a matching case. Verify all original IDs appear once in order and retry the cursor after restarting the API and database. Revoke the actor and verify continuation is denied. |
| Staff history reaches intake and preserves visibility | Create 55 revisions including private and public corrections. Load the latest 50, append another revision, then use Load earlier to reach intake once. Check the public projection for public links and contiguous positions. |
| An offline form can recover | Disconnect the native loopback mapping, submit a valid case, cold restart, reconnect and resume the saved operation. |
| The view adapts | Run narrow RTL/200% and wide-tablet widget tests and inspect the packaged Android workflow. |

[Commands and actual results](RELEASE-EVIDENCE.md) · [Traced requirements](REQUIREMENTS-TRACEABILITY.md)
