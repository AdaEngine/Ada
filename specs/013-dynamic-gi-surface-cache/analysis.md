# Specification analysis: Dynamic Global Illumination, Milestone 2

Inspected: spec.md (approved revision `5d603d991e044fb969a2760b0a949e8fcaf2300cd50954eeebd9d27ea39e78ab`),
plan.md, tasks.md, research.md, data-model.md and contracts/public-api.md. Read by the author, not independently.

- **Result**: ready

Ready means implementation may start once Phase 0 of the plan (Milestone 1 committed, a stacked branch) is done.
A7 and A8 still block Done.

## Findings

| ID | Category | Severity | Location | Finding | Proposed resolution |
| --- | --- | --- | --- | --- | --- |
| A1 | Feasibility | Resolved | spec SC-004; data-model SurfaceCache; research R1 | The first data model summed to 243 MiB and left out the indirect target (about 12 MiB), giving about 255 MiB against the 256 MiB limit. | Numbers corrected in data-model.md and research.md. The margin is under 1%. Dropping the level 3 cache saves 48 MiB but contradicts FR-202, so if measurements need it, the human decides. |
| A2 | Coverage | Resolved | spec US3 scenario 3; tasks T017 | An emissive mesh leaving the range had no task. | Added to T017. |
| A3 | Coverage | Resolved | spec FR-212; tasks T022, T023 | Fallback reasons for a device that cannot run the cache had no task. | Added to T022 and T023. |
| A4 | Feasibility | Resolved | research R2; tasks T012 | Texture colour is not available on the CPU; `Texture2D` keeps only alpha. | A 16x16 thumbnail is captured at upload. A texture without one contributes its factor only and status reports it. |
| A5 | Underspecification | Resolved | spec FR-201; data-model Lights | FR-201 says directional lights; the plan limits field visibility and the cache to four. | Within the spec rule that over-budget lights are left out with a reason, reported in `leftOutLights`. |
| A6 | Sequencing | Resolved | plan Phase 0; tasks T001 | Milestone 1 is uncommitted, so a stacked branch cannot start. | T001 is a gate that needs the human to ask for the commit. Nothing else starts before it. |
| A7 | Validation availability | High, blocks Done | spec Decision 7, SC-201; plan Platform evidence | macOS and Linux GPU evidence is not available in this checkout. | Provide hardware or CI before Done, or return to the spec to narrow the first platforms. |
| A8 | Dependency | High, blocks Done | tasks T029 | DocC generation is blocked on Windows, as for Milestone 1. | Generate on macOS or in CI. |
| A9 | Coverage | Resolved | spec Edge Cases, first frame of the cache | The dark-until-filled behaviour had no explicit test. | Assert it with the camera travel check in T017. |

Requirements coverage: FR-201 T009, T010; FR-202 T016; FR-203 T011 to T015; FR-204 T017, T018; FR-205 T017, T018;
FR-206 T019, T020; FR-207 T014, T018; FR-208 T008; FR-209 T022, T023; FR-210 T024; FR-211 T002 to T005;
FR-212 T022, T023. Success criteria: SC-201 T017, T024; SC-202 T007; SC-203 and SC-204 T028; SC-205 T009, T017;
SC-206 T005; SC-207 T025, T026.
