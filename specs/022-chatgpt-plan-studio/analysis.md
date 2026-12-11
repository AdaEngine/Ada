# Consistency analysis

| Requirements | Coverage | Finding |
| --- | --- | --- |
| FR-001, FR-007, SC-004 | T001, T002, T004 | Capability gating and approved placement cover both clients. |
| FR-002, FR-005, FR-006, SC-002 | T001–T003, T005 | Connection isolation is locally testable. Production persistence, verified-link associations and revocation require staging. |
| FR-003, FR-004, SC-001, SC-003 | T001–T003, T005 | Client-side admission and billing route are local. Eligible OpenAI inference and actual plan consumption require partner approval. |
| User documentation | T004 | Mobile, Web and navigation sources identified. |

The internal Cloud client contract does not define the unconfirmed OpenAI partner API. Local fixture coverage does not count as staging evidence.

- **Result**: ready
