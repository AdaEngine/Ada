# Implementation Plan — Scene Mesh Authoring

## Summary

Extend the existing portable Model 3D source with static collision settings and optional decorative placement records. Expose both through the native 3D viewport independent of terrain and use the same scene payload during editing, Play, and native export.

## Technical Context

- Swift 6.2 language mode. AdaUI provides the viewport and inspector. AdaScene and AdaRender own runtime model entities and batching. AdaPhysics owns static triangle shapes.
- `.ascn` owns settings and transforms. Model assets remain portable project references. Existing model payloads decode with ordinary rendering and collision disabled.
- Use Swift Testing against the editor document path and engine geometry/runtime. Validate native rendering and Play separately from tests.

## Constitution Check

The human approved the linked [specification](spec.md) and its [visual proposal](mesh-workspace.png). Preserve local unrelated changes. Register exact paths before touching production code. Report any unavailable evidence explicitly and obtain independent review.

## Project Structure

- AdaScene model source and static mesh preparation own runtime render/collision state, including rollback on failed preparation.
- AdaEditor Model 3D descriptor, native viewport, scene document, and project resource paths own persistence, authoring, and feedback.
- Tests use the editor's existing test target and an engine test when needed to exercise a runtime contract.
- [Data model](data-model.md), [research](research.md), [contract](contracts/scene-meshes.md), and [acceptance walkthrough](quickstart.md) describe the planned entry points.

## AdaEngine Validation

Run the focused `EditorSceneMeshAuthoringTests` through Red, Green and Refactor, then the relevant native package suites. Exercise the real viewport with an ordinary GLB and with a floor/ramp collision fixture. Use existing Studio light/dark support where applicable, normal and compact window sizes, English/Russian, keyboard, and touch. Check Play and native export use the same portable model definition. Capture Windows and other available native platforms, identify unavailable hosts, and submit the result for independent review.

Update `Editor/Documentation/EditorGuide.md` and the existing terrain section in `Sources/AdaEngine/AdaEngine.docc/Articles/3D/Terrain.md`. Link the new workflow from the Studio documentation navigation and refresh the maintained offline catalog when applicable.
