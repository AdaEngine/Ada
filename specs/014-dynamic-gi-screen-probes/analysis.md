# Specification analysis: Dynamic Global Illumination, Milestone 3

Inspected: spec.md (approved revision `f5f6da5ce74b265192d537f82364317206c4d58395659b8c5f6090bd61587907`),
plan.md, tasks.md, research.md, data-model.md, contracts/public-api.md, quickstart.md and
checklists/requirements.md. Read by the author, not independently.

- **Result**: ready

Ready means implementation may start. A6 and A7 still block Done.

## Findings

| ID | Category | Severity | Location | Finding | Proposed resolution |
| --- | --- | --- | --- | --- | --- |
| A1 | Inconsistency | Resolved | spec SC-303, SC-304; research R12; plan Budgets | The spec describes Milestone 2 as 2.3 to 2.8 ms and 194 MiB; the committed Milestone 2 measures 2.86 to 3.53 ms and 237.6 MiB. | The criteria themselves are read literally: 4.5 ms in total, at most 64 MiB added. The human confirmed this reading on 2026-12-08 (plan, Human decisions). |
| A2 | Feasibility | Resolved | spec Assumptions; research R3; tasks T002 | Storage-buffer atomics must be proven first. | The path tracer already uses them on Vulkan; T002 proves them in a focused GPU test and gates all later work. |
| A3 | Underspecification | Resolved | spec Decision 2, FR-302; research R2 | Decision 2 says "geometric normal"; FR-302 asks for normals from rasterised geometry. | The prepass writes the interpolated vertex normal, which is rasterised geometry and avoids per-triangle facets; the shading normal is applied in the main pass. |
| A4 | Coverage | Resolved | spec Edge Cases (camera cuts, beyond the range) | Neither edge case had a task. | Added to T016 and T008. |
| A5 | Underspecification | Resolved | spec FR-307, Edge Cases (budget spent); research R7 | What a pixel takes when no probe lies on its surface and the extra budget is spent. | R7's fallback: the nearest probe in front or on its plane within four times the tolerance, else visible sky 1 and no bounce; never a probe behind the surface. |
| A6 | Validation availability | High, blocks Done | spec Decision 8, SC-301; plan Platform evidence | macOS and Linux GPU evidence is not available in this checkout. | Provide hardware or CI before Done, or return to the spec to narrow the first platforms. |
| A7 | Dependency | High, blocks Done | tasks T031 | Full DocC generation is blocked on Windows, as for Milestones 1 and 2; `docc convert --analyze` of the catalogue works. | Generate on macOS or in CI. |
| A8 | Coverage | Resolved | spec SC-309 | "Following only the user guide" had no explicit check. | T028 writes the article; the independent review (T032) follows it to enable the method, read the counters and open the probe view. |
| A9 | Scope | Resolved | spec Proposed ownership (AdaRender: no change) | `Tests/AdaRenderTests/SAGAComputeAtomicsTests.swift` lives in AdaRender's tests. | A test only, as Milestone 2's format proof; no AdaRender source change is planned. |

Requirements coverage: FR-301 T008 to T012; FR-302 T003 to T005, T011; FR-303 T008, T009; FR-304 T013, T014;
FR-305 T016, T018; FR-306 T015, T017; FR-307 T008, T011; FR-308 T019, T020; FR-309 T023, T024; FR-310 T021, T022;
FR-311 T027; FR-312 T025, T026; FR-313 the gate of every phase and T031. Success criteria: SC-301 T031; SC-302
T027; SC-303 and SC-304 T030; SC-305 T015; SC-306 T016; SC-307 and SC-308 T008; SC-309 T028, T032. User stories:
US1 T013 to T020; US2 T016, T018; US3 T003 to T012; US4 T023, T024; US5 T027; US6 T025, T026.
