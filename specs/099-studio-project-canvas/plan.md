# Implementation Plan · Studio Project Canvas

**Work item** 099-studio-project-canvas

**Approved input** [Feature specification](spec.md), revision `cd3f3ea3def3d9e6fee03d78a0b29eaf712cf159ed1aa594c357e7244278421b`

**Target** Native Ada Studio on Windows and macOS

## Summary

Deliver the first useful slice as a native workbench document. A creator makes a named `.canvas` file from **New File**, edits it in its own tab and reopens it from the project navigator. Several boards can be open alongside scenes. Add media references and explicit Context links next, then connect first-run capability discovery, generation and scene authoring.

## Technical Context

- **Language and UI** Swift 6.2 in the existing Editor package. Use AdaUI controls, existing localized strings and workbench presentation. Board geometry, navigation and selection build on `EditorNodeCanvas`. Node content and behavior belong to the Canvas document editor.
- **Storage** Versioned JSON editor documents. The workbench owns document identity, dirty state, tabs and Save/Save All. Keep images, GLBs, text documents and saved scenes at normal project paths and refer to them from the board. See [data model](data-model.md).
- **Providers** Reuse the desktop agent catalog, image authorization, Codex/OpenAI routes and AdaScript generator. Resolve advertised capabilities and request-level inputs immediately before dispatch.
- **Scenes** Reuse scene validation and model import/placement. Prepare a previewable scene draft and publish through the normal `.ascn` document boundary. Existing scene mutations enter the original document's revision and undo path.
- **Testing** Swift Testing in the closest Editor test target. Use real project folders and real scene/resource paths. A controlled provider fixture exercises input routing reproducibly. Native visual and clipboard acceptance uses staged Windows and macOS Studio, with a separate live Codex check when configured.

## Constitution Check

The approved specification owns the contract. The plan applies existing native desktop components, generation and file boundaries. Testable slices require recorded Red, Green and Refactor evidence. The article, rendered acceptance and independent review are deliverables. Keep exact owned paths in the runner. No shared cache cleanup or unrelated source changes are needed.

## Implementation Sequence

1. **File and tab lifecycle**. Add Canvas to the workbench's new-file definitions, type routing, document presentation and project tree appearance. Save saves a single board. Save All visits dirty boards independently. Opening one already open file focuses its existing tab. Reuse normal conflict/close behavior and validate file version before binding a document model. Verify with two boards and a scene in a real project.
2. **Board editing**. Mount the native node surface for the selected document. Add typed nodes, editable text and table cells, linked document previews, typed Context links, project asset open/preview and clipboard/drop. Keep pan/zoom and selection keyed per open tab. Use the approved subdued grid and place linked inputs and prompt directly under the selected output. Resolve reference changes through the project file actions and make missing files relinkable.
3. **First-run capabilities and jobs**. Integrate skippable setup before the project list with resume through Settings. Reuse local discovery and readiness checks. Keep discovered, connectable and usable states distinct. Run Image and Model jobs from a resolved board snapshot. Persist validated result references only for the current result. Defer new external 3D, video, voice and music providers as specified.
4. **Scene handoff**. Route Scene jobs through validated authoring to a draft separate from existing open scenes. Load the draft with the normal scene preview and current project assets. Save to a unique valid `.ascn` destination, then open its ordinary document tab. Existing scene cards expose explicit model placement through the normal scene editor, with one undo record.
5. **Evidence and delivery**. Verify the cross-platform lighthouse walkthrough, including narrow windows, keyboard focus, Russian and English, clipboard, incompatible capabilities, cancellation, draft safety and normal placement undo. Publish the discoverable guide and complete the Ada Code, Review and Done gates.

## Project Structure

| Area | Source ownership |
|---|---|
| Documents | `Editor/Sources/AdaEditor/UI/Editor/EditorNewFileKind.swift`, `EditorViewModels.swift`, `EditorWorkbenchViewModel+Documents.swift`, `EditorCenterWorkbench.swift`, `EditorProjectFileAppearance.swift` and Canvas-specific types in the same Editor target |
| Board UI | Shared `EditorNodeCanvas.swift` and `EditorNodeCanvasInteraction.swift`, with Canvas-specific editing and platform clipboard adapters in the Editor target |
| Onboarding | `Editor/Sources/AdaEditor/UI/ProjectOpeningView.swift`, `ProjectOpeningViewModel.swift`, and the existing desktop catalog and image settings |
| Generation and scene authoring | `Editor/Sources/AdaEditor/Agent/EditorAgentImageToolService.swift`, `EditorAgentGeneratorToolService.swift`, `EditorAgentSceneToolService.swift` and their existing authoring/import routes |
| Tests | `Editor/Tests/AdaEditorTests/` and the existing staged Studio interaction verification |

Confirm exact production paths to touch at the start of each slice. The task list gives intended entry points and tests. Retain the approved requirements if repository changes move an entry point.

## Documentation and Validation

Author `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioProjectCanvas.md`, add its topic to `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`, and register the article in `Documentation/DocCTheme/guides.json` for offline help. Document the [lighthouse walkthrough](quickstart.md) and supported capability matrix. Validate DocC, the offline snapshot and the example through the production desktop entry points.

Follow the [task sequence](tasks.md). Use the pinned contribution tooling and the repo's build/launch workflow. Record Red, Green and Refactor before Review. Exercise the packaged app on Windows and macOS. Run Spec Kit converge, obtain independent Ada review, and retain the runner's review and done evidence.
