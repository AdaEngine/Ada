# Specification analysis: Dynamic Global Illumination, Milestone 1

Inspected: spec.md (approved revision), plan.md, tasks.md, research.md, data-model.md, contracts,
quickstart.md, both checklists and the Ada constitution.

- **Result**: ready

Ready means implementation may start. A2 still blocks Done.

Second pass, after the human approved spec revision
`072804a91553f215d149314eaad8877efe58cb8eb9fa1dc7e7e75709ef40951b`. It differs from the first approved
revision only by the blended surface edge case.

## Findings

| ID | Category | Severity | Location | Finding | Proposed resolution |
| --- | --- | --- | --- | --- | --- |
| A1 | Underspecification | Resolved | spec Edge Cases; research R4; tasks T017, T024 | The first approved revision did not say what blended surfaces receive. | The human accepted the limitation: "Blended surfaces keep unattenuated sky light in Milestone 1." T017 asserts it and T024 documents it. Glass in a closed room stays sky-lit in this milestone. |
| A2 | Validation availability | High, blocks Done | spec Decisions 1, SC-001; plan Platform evidence | macOS and Linux GPU evidence is not available in this checkout. | Provide hardware or CI before Done, or return to the spec to narrow first platforms. |
| A3 | Feasibility | Resolved | spec SC-003; research R1, R4; quickstart Recorded evidence | Manual field fetches cost about 2.5 ms, over the 2.0 ms budget. | Filtered sampling measured 1.55 to 1.90 ms added over three runs. Devices without 32-bit float filtering keep ordinary lighting with a reason. |
| A4 | Feasibility | Resolved | spec Assumptions; research R1 | Compute writes to volumes through AdaRender were unproven. | T002 and T003 passed on Vulkan. |
| A5 | Feasibility | Resolved | spec SC-004; data-model SceneDistanceField | Memory could be close to 128 MiB at full budgets. | The benchmark scene reports 50.8 MiB. |
| A6 | Requirements quality | Low | checklists/rendering.md CHK006 to CHK008 | The room reference surface, the meaning of "settled" and the benchmark scene are defined only by the tests to be written. | Define them in T017 and T027 and let the reviewer check them. |
| A7 | Consistency | Low | tasks T020; plan Project Structure | T020 names PBR3DPipeline and ShaderGraph3DPipeline; the variant needed Flat3DPipeline and PBRMaterial instead. | The plan structure lists the files actually changed. No behavior differs. |

## Coverage

| Requirement | Tasks |
| --- | --- |
| FR-001, FR-002 | T008, T009, T010, T011 |
| FR-003, FR-008 | T013, T014 |
| FR-004 | T004, T007, T015 |
| FR-005 | T013, T015 |
| FR-006, FR-011 | T004, T013, T016 |
| FR-007 | T017, T018, T020 |
| FR-009 | T021, T022 |
| FR-010 | T023 |
| US1 scenarios | T017, T027 |
| Blended surface edge case | T017, T024 |
| US2 scenarios | T001, T008, T012 |
| US3 scenarios | T021, T022, T023 |
| SC-001, SC-002 | T012, T017, T028 |
| SC-003, SC-004 | T027 |
| SC-005 | T004, T006 |
| SC-006, user documentation | T024, T025, T028 |
| Independent review | T029 |

SYS-001 to SYS-006 are system contract items verified by later specifications.

## Limits of this analysis

It was written by the author of the plan and tasks. It checks consistency only; it is not the
independent review, and no code or GPU behavior was exercised.


## Independent review (2026-12-06)

A separate reviewer found no correctness blocker in the shaders or Swift and asked for these changes. State at the
time of writing:

| # | Finding | State |
| --- | --- | --- |
| 1 | Per-frame CPU and upload cost scales with the whole scene (placements, assignment, full re-uploads), against FR-011 | **Open.** Documented as a limitation in the article. Fix needs a design (culling with hysteresis, change detection, incremental upload) and is proposed as a follow-up. |
| 2 | Thin walls leak on large meshes because a mesh field has at most 64 voxels per side | Documented in the article; design change would need approval. |
| 3 | The travel claim was not backed by a frame time measurement | Claim reworded in `quickstart.md`. |
| 4 | Test gaps (non-uniform scale on GPU, resource release assertions, two cameras and others) | Partly addressed, see `tasks.md`. |
| 5 | Red to Green evidence missing | False alarm: the reviewer read the main checkout. The records are in the worktree under `.build-tools/contribution/tasks/009-dynamic-global-illumination/tdd-*`. The spec still says `Status: Draft` and the requirements checklist is unticked. |
| 6 | Late `Main3DRenderNode.swift` edit not covered by the full run | Disclosed; the full suite and benchmark are repeated on the final tree. |
| 7 | macOS and Linux unverified but enabled | Unchanged and disclosed in the article. |
