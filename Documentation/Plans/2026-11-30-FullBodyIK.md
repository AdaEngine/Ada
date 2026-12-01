# Full Body IK implementation and validation

The [approved design](../Designs/full-body-ik.md) defines the release contract.
The contributor approved that document in the project conversation on 2026-11-30.

## Implementation order

1. Add the versioned rig DTO, typed graph compilation, and stable bone resolution
   in `AdaAnimation`. Introduce the player integration at the base-to-final pose
   boundary. Test rejection without replacing a live rig and preservation of the
   existing modifier stack.
2. Implement simultaneous position and rotation goals with pinned priority and
   reusable bounded scratch. Test a branched skeleton with wrist and two sole
   contacts. Exercise movable and fixed roots, unreachable and singular goals,
   determinism, joint settings, and pose rollback. Benchmark a five-effector rig
   and 16 independent instances before fixing the worst-case compile budget.
3. Register the resource in `AdaAssets` and plug it into `Model3DSource`. Reuse
   the scene identity snapshot for transforms and cover save, reload, failed
   replacement, per-instance controls, pause, and final pose and skin agreement.
4. Extend the clip library and both playback evaluators with typed control
   tracks. Verify old versions, timeline seek, loop, graph blends and masks,
   additive diagnostics, transitions, LOD, and revision-safe key editing.
5. Add the Studio document and shared authoring operations, control panel and
   gizmos, rig canvas, inspector, and key rows. Use existing graph and timeline
   components and localized theme roles. Validate Undo/Redo, atomic binding,
   conflict recovery, and Tool and agent parity through the shared service.

Add exact owned files to the contributor task before each slice. For each
behavior, record a focused behavioral Red before the implementation fix, then
Green and Refactor through the runner. API scaffolding can establish a callable
boundary for the first behavior test. A compilation error cannot serve as Red.

## Validation and delivery

- Run the focused Swift Testing suites in `AdaAnimationTests`, `AdaAssetsTests`,
  `AdaSceneTests`, and `AdaEditorTests` as their respective slices land. Cover the
  production binding and preview path with a skinned biped fixture and exercise
  the existing two-bone and FABRIK regression suites.
- Verify real final joint transforms, skin matrices, and rendered deformation.
  Use installed Studio on Windows and macOS to exercise the approved mockup and
  the full create, drag, key, scrub, save, reopen, and Play sequence. Capture the
  viewport and graph in English and Russian at normal and narrow desktop widths.
  Exercise keyboard focus, dropdowns, error states, and text scaling. Use the
  shared runtime platform CI for additional target coverage.
- Ship `FullBodyIK.md` in the AdaEngine DocC developer articles, link it from
  AdaEngine Topics and `AnimationIK.md`, and update the Studio animation authoring
  guide. Run the working example, compile any included Swift snippet, and check
  the DocC build and generated Studio offline catalog.
- Run the contribution review profile with production runtime and platform
  evidence. Obtain an independent review of final code, documentation, and rendered
  evidence. Correct findings, refresh affected checks, and verify the done stage.
