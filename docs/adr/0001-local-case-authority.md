# ADR 0001 · Local case authority for P0

**Decision date:** November 24, 2026  
**Status:** Implemented for approved local development

CommerceHub is the proposed owner of the shared C-08 case contract. Its current order and customer identity paths lack an approved staff case API. The local intake must work without a change to CommerceHub or another Retail App.

SupportFlow uses a standalone Node REST module backed by an independent PostgreSQL cluster, a real local owner and agent enrollment, and a single local business namespace. The mobile UI uses a debug-only loopback endpoint. This adds a portable database prerequisite. It enables a genuine shared write, authorization checks and operator-controlled recovery without hosted cost.

The other design considered was embedding intake in the Spring CommerceHub service. It would use the future canonical owner directly, but would require a separate repository grant, tenancy contracts and staff entitlement, plus a release decision. A Flutter-only store would simplify setup and could keep private drafts, but it cannot meet the second-agent read through an authoritative shared service.

To transition to C-08, confirm the canonical API/staff identity and tenant mapping. Export a consistent local snapshot, preview and reconcile identifiers and case history, pause local writes, verify authorized new reads, and switch the writer. Keep existing data intact until the operator approves a verified transition. [Architecture and operations](../03-ARCHITECTURE.md)
