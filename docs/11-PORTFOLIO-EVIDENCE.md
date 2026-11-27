# Portfolio evidence

SupportFlow is an independent portfolio project. Its local test data and results describe a development workflow.

| Skill | Implemented example | Verification | Explain in an interview |
| --- | --- | --- | --- |
| Native mobile workflow | Flutter/Riverpod case intake, responsive inbox, device vault | Widget tests and [device evidence](RELEASE-EVIDENCE.md) | Trace one operation from form through repository to PostgreSQL. |
| Multi-tenant backend | Local staff sessions and business/site predicates | PostgreSQL-backed denial tests | Explain why an out-of-scope ID receives the same response as an unknown ID. |
| Durable commands | Atomic case, history, receipt with normalized fingerprint | Concurrent replay and restart assertions | Explain a commit followed by a lost HTTP response. |
| Local recovery | Isolated PostgreSQL dump, restore and API read | Backup subtest | Explain why a screenshot cannot establish persistence. |

Example project description: Built a Flutter support-case intake app with local PostgreSQL persistence, revocable staff sessions, scoped queries, and idempotent case creation. Documented the Android and iOS verification boundaries.

Original questions and practice tasks are in the [learning roadmap](learning/00-LEARNING-ROADMAP.md). Owner practice hours and teach-back are pending.
