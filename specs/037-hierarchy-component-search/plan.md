# Scene hierarchy component search implementation

## Summary

Extend the native AdaUI Hierarchy with component-aware text filtering and a searchable single-type selector. Maintain the scene tree and Inspector selection routes.

## Technical Context

- Swift 6.2 language mode in the separate `Editor` SwiftPM package.
- Scene model supplies authored component type keys. Use the existing component registry and localization catalog for labels. Use each qualified type key as selection identity.
- The hierarchy model computes direct and context rows. The mounted hierarchy owns the selected type, search text, and picker state.
- AdaUI supplies real buttons, text fields, focus and scroll primitives. The shared `DropDown` hosts static system menu options. The searchable select uses existing AdaUI primitives with a bounded list in the panel, including touch rows and keyboard selection.
- Local checks use the Windows Editor toolchain. Validate other native surfaces when hardware and distribution tooling are available.

## Constitution Check

The approved specification covers behavior, visual states, native ownership, and scope. No new dependencies, runtime queries, serialized data, or cross-platform schemas are necessary. Run focused behavioral TDD, the full contribution profile, rendered interaction checks and independent review. Keep existing changes isolated.

## Project Structure

- `Editor/Sources/AdaEditor/EditorSceneHierarchyModel.swift` owns matching, type discovery, and ancestor results.
- `Editor/Sources/AdaEditor/UI/Editor/EditorSceneHierarchySidebar.swift` and a dedicated hierarchy search view own row and control presentation.
- `Editor/Tests/AdaEditorTests/EditorInspectorGroupTests.swift` holds existing hierarchy search coverage. Add cases through the same model entry point.
- `Editor/Sources/AdaEditor/Assets/Localization/{en,ru}.json` contains the added labels. `Editor/Documentation/AgentGuides/scenes.md` summarizes the shipped behavior.
- Update `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioInspectorGroups.md`, retain its existing Topics link in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`, and update the generated offline article in `Editor/Sources/AdaEditor/Assets/Documentation/catalog.json`.

## AdaEngine Validation

Use the [quickstart](quickstart.md) for the fixture and UI paths. Record test evidence in the runner, check Studio localization and the generated offline article, run the DocC guide check, and inspect the staged Windows Studio. Capture actual checked states and report unsupported hosts separately. Use the approved [design](spec.md), [interaction contract](contracts/hierarchy.md), and [proposal](proposal.png) for convergence and independent review.
