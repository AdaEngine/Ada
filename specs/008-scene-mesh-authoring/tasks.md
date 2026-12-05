# Tasks

- [x] T001 Capture focused Red evidence through the scene document path. Cover existing GLB payloads, group round-trip, and the authored collision setting. [FR-002, FR-004, FR-005]
- [x] T002 [P] Implement native runtime instance preparation and static model collision through the shared Model 3D path. Verify geometry, transforms, cleanup, and failure behavior. [FR-002–FR-005, SC-002–SC-004]
- [x] T003 [P] Integrate the independent viewport dock, grid/surface placement, decorative group editing and history, collider overlay, and native inspector. [FR-001–FR-006, SC-001–SC-004]
- [x] T004 [P] Deliver discoverable Studio documentation, offline catalog, and the warehouse walkthrough. [SC-001–SC-004]
- [ ] T005 Record Green and Refactor, validate native Play/export and terrain compatibility, check desktop and touch UI, converge, and obtain independent review. [FR-001–FR-006, SC-001–SC-004]

## Verification state

- The contribution runner recorded behavioral Red, Green and Refactor. The final lint-only assertion spelling was rerun with the other scene mesh tests and is documented in the runner evidence.
- Windows tests verify static collision on a ramp with a hole, inherited transforms and cleanup, failed rebuild retention, alignment with a matrix-authored render node, and shared batches for 1,000 placements. Editor tests cover nested scene loading, portable encoding, and the Inspector's recovery from an ineligible model source.
- Staged Windows Studio exercised the Meshes dock, keyboard model selection, individual placement, triangle collision selection, collider overlay, painting on an ordinary mesh, and Undo. Play displayed the ordinary and grouped copies. The attached Studio build and the scene had no terrain requirement.
- macOS native export reports that it requires a macOS host. The iOS simulator tool reports that `xcrun` is unavailable. Those runtime checks and the complete platform matrix remain open.
