# Coverage review

- **Result**: ready

| ID | Category | Severity | Requirement and evidence | Resolution |
| --- | --- | --- | --- | --- |
| A1 | Provider choice | Covered | US1, FR-001 and SC-004 map to plan 4 and T005, T008, T010 | Persist explicit selections, default to TinyASR and test both layouts. |
| A2 | Distribution | Covered | US2, FR-002–003 and SC-001–002 map to plan 1–2 and T002–T004, T006 | Check the scoped static build and reject untrusted Store bytes in the production installer. |
| A3 | Recording | Covered | US3, FR-004–006 and SC-003 map to plan 3–4 and T007–T010 | Test ordered conversion, cancellation, draft safety, Apple Speech and physical device offline behavior. |
| A4 | Delivery | Covered | Documentation, validation and constitution map to plan 5 and T009–T011 | Verify guides, signed IPA, exported artifacts, device behavior, release hashes and independent review. |

No unresolved design conflict. The existing iPad and Mirror products share a binary staging path. Separate signing-time selection and verification are mandatory. The Store ID, Mac toolchain, device checks and published model bytes remain release dependencies. The Windows host cannot establish iPad runtime evidence.
