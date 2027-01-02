# Requirements and implementation coverage

- **Result**: ready

| ID | Category | Severity | Evidence | Resolution |
|---|---|---|---|---|
| A1 | Measurement | Informational | spec.md FR-001, FR-004, FR-005 and SC-002/003, plan.md Summary, tasks.md T001/T003/T006 | Preserve three variants, match word counts and retain hover diagnostics. |
| A2 | Correctness | Informational | spec.md US1/US2, Edge cases, FR-002/003 and SC-001, plan.md Technical context, tasks.md T002–T005 | Test stable identifiers with changing values, subscribed input, clipping, state and real GPU captures. |
| A3 | Delivery | Informational | spec.md US3, SC-004, plan.md Project structure, tasks.md T006–T008 | Verify the existing guide and both examples. Local host coverage and independent review remain to be established. |
| A4 | Retained content | Informational | FR-002, US1–2 and SC-001, plan.md Continuing engine work, T009–010 | Keep ordered observable commands, immutable snapshots, clip validation, updates and buffered frame ownership. Test actual mounted content and compare captures. |
| A5 | Attribution | Informational | FR-001 and FR-003–005, SC-002–004, plan.md Continuing engine work, T011 | Freeze both existing screens and distinguish diagnostic intervals from paired measurements. Recheck all comparable ratios and report the remaining gap. |
| A6 | Texture binding | Informational | FR-002–004, SC-001, plan.md Continuing engine work, T012 before T011 | Retain every logical draw, submitted frame, primitive, index and clip. Compare Vulkan results to the original per-run path and run the serialized GPU suite. |
| A7 | Layer ownership | Informational | FR-001–004, SC-001/004, plan.md Remaining work, T013 | Test previous and updated versions on Vulkan, validate inputs and compare exact ordered output. Keep leases until the last frame and retained owner retire. |
| A8 | Identity and composition | Informational | FR-002–005, SC-001–004, plan.md Remaining work, T014–015 | Preserve direct wrappers and measured dependencies. Keep both controls and their evidence separate from further screen experiments. |
| A9 | Submission | Informational | FR-001–004, SC-001/004, plan.md Remaining CPU, T016 | Validate original indices, native draw counts and unchanged pixels. Require the exact ordered fallback whenever a new order or scissor cannot be proven safe. |
| A10 | Text and layout | Informational | FR-001–005, SC-001–004, plan.md Remaining CPU, T017–018 | Bound reuse by font and mounted lifetimes. Retest hit targets, invalidation, Unicode and cache misses before recording control and paired results. |
| A11 | Visual equivalence | Informational | FR-001–004, SC-001/004, plan.md Remaining dispatch, T019 | Retain four physical image slots per draw and an ordered fallback. Check custom pipelines and hardware scissor decisions. |
| A12 | Measured costs | Informational | FR-001–005, SC-001–004, plan.md Remaining dispatch, T020–021 | Check actual mounted updates and layer inputs. Compare cycle readbacks, adaptive counts and isolated controls without changing the paired protocol. |
| A13 | Rendering | Informational | FR-001–004, SC-001/004, plan.md Remaining work, T022/025 | Inspect real command timings and ordered draws. Preserve original geometry, clipping, resource ownership and fallbacks in every affected backend. |
| A14 | CPU costs | Informational | FR-001–005, SC-001–004, plan.md Remaining work, T023/024 | Recheck actual text, layout, interaction and update costs with mounted tests and separate uninstrumented comparisons. |

The five requirements and four success criteria remain covered. Existing checklists
cover correctness, workload and repeated measurements. T009–025 continue the measured
work after the initial milestone under the same approved contract. No public API change,
different renderer, new workload or documentation surface is required. Platform evidence
and parity remain outstanding. Review requires both updated evidence and independent review.
