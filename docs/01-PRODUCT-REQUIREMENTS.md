# Product requirements

## P0 operating problem

Two agents at one small-business site need a shared intake record. The first agent starts with an empty inbox, records a standalone issue, and gives the next agent a durable starting point. The second agent can resume work with the same case ID and intake event after a restart.

A case takes a subject, category, priority and optional unverified order-reference label. The service determines staff identity, business and site. Creating the record opens it at revision 1. The create operation is complete when the service acknowledges the committed case and the detail view can read its event. The site inbox supports bounded search, priority and pagination. Local enrollment creates genuine standalone accounts for synthetic development.

| Slice boundary | Requirement owner |
| --- | --- |
| Current local workflow and acceptance | [Requirements map](REQUIREMENTS-TRACEABILITY.md) |
| Product-wide SU-01–05, P0/P1/P2 and proposed operating policy | [Approved V3 design](06_FLUTTER_SUPPORTFLOW.md) |
| Follow-on work and its dependency order | [Implementation backlog](09-IMPLEMENTATION-BACKLOG.md) |

The owner approved the V3 design on November 24, 2026. Local development is the approved operating mode for this implementation.
