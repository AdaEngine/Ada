# Tasks — SAGA Metal rendering parity

- [x] T001 [P] [US2] Add fragment hit/miss and stage capability coverage in SAGA `Tests/SAGAFoundationTests/MetalFragmentRayQueryTests.swift`.
- [x] T002 [P] [US1] Add scaler and camera graph regression coverage in AdaEngine's `Tests/AdaRenderTests/` and `Tests/AdaEngineTests/`.
- [x] T003 [US2] Enable validated MSL render-stage acceleration structure binding in SAGA `Sources/SAGABackends/` and `Sources/SAGAMetal/`. Verify live Metal hit and miss.
- [x] T004 [US2] Use Metal render-stage capability in AdaRender and verify native traversal against the software reference through the same AdaEngine scene.
- [x] T005 [US1] Restore spatial and temporal reconstruction through SAGA native passes. Add camera method selection, target compatibility, history handling, and safe fallback.
- [ ] T006 Update `Documentation/SpatialUpscaling.md`, `Documentation/RenderingFoundation.md`, and the discoverable AdaEngine DocC guides. Resolve the matching SAGA pin for default builds.
- [ ] T007 Run focused and broad GPU checks, record Red/Green/Refactor evidence, and obtain independent review. Identify any blocked platform tests.

## Verification

- Apple M3 Pro ran five final AdaEngine GPU regressions covering spatial output, two temporal camera histories, resize and reset, hardware/software traversal parity, and both fallback paths.
- SAGA passed 34 focused tests, including Metal fragment hit/miss readback, existing compute ray queries, native passes, and shader translation checks. The default pinned AdaRender target also built without an override. The live hardware traversal tests used the local SAGA candidate.
- The updated DocC articles and task-owned offline catalog entries match the generator output. The SAGA patch remains local pending publication and a default dependency pin. Device, cross-platform runtime, and complete contributor validation remain open.
