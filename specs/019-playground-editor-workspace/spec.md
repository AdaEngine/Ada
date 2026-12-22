# Feature Specification: Playground editor workspace

**Feature Branch**: `019-playground-editor-workspace`

**Created**: 2026-12-08

**Status**: Approved by the human in the project conversation on 2026-12-09

**Input**: User feedback after trying the local Playground: the assets panel covers the editor; project files are not
browsable; scene content can only be built through the assistant; assets have no previews; Ada AI credits are not
visible from the workspace; annotations cannot carry a drawing; only one scene can be opened.

**Visual proposal**: [mockups/editor.html](mockups/editor.html)

**Scope**: the browser editor in `Editor/WebUI` and the fixed AdaPlayer bridge it needs. Native Studio is unchanged.
The gizmo/camera synchronization defect reported in the same message is a bug fix within the existing contract and is
not part of this specification.

## User Scenarios & Testing

### User Story 1 - Project dock with all files (Priority: P1)

A creator opens a bottom dock with two tabs, Project and Console, in the place the console occupies today. The Project
tab shows a folder tree and a grid or list of every file in the project snapshot.

**Independent Test**: open a 3D Starter project, open the dock, reach a script, a model and the project metadata.

**Acceptance Scenarios**:

1. **Given** an open project, **When** the dock opens, **Then** scene panels and the viewport toolbar move above it
   and nothing is covered.
2. **Given** the dock, **When** the creator browses folders or searches by name, **Then** `Assets/`, `Sources/`,
   `Tests/`, `Docs/`, `.ada/` and root documents are all reachable.
3. **Given** a file, **When** it is double-clicked or activated with Enter, **Then** a scene opens in the viewport, a
   text file opens in the code view, and a binary asset opens a read-only preview.
4. **Given** the dock, **When** its top edge is dragged or the dock is reopened later, **Then** its height and selected
   tab are retained for the browser session.
5. **Given** a view-only session, **Then** browsing works and upload/add actions are absent.

### User Story 2 - Asset previews (Priority: P1)

Tiles show what the file is: image thumbnails, a rendered view for `.glb`/`.vox` models, a waveform and duration for
audio, the first lines for text files.

**Independent Test**: upload one file of each kind and compare the tiles and the preview view.

**Acceptance Scenarios**:

1. **Given** image, audio and text files, **Then** previews are produced in the browser without network requests.
2. **Given** a model file, **When** its tile becomes visible, **Then** the fixed Player renders a thumbnail outside
   the user's scene; the open scene, selection and Undo history do not change.
3. **Given** a preview that cannot be produced, **Then** the tile shows the type icon and the file stays usable.
4. **Given** many assets, **Then** previews are generated lazily and cached by content, and editing stays responsive.

### User Story 3 - Build the scene by hand (Priority: P1)

A creator adds objects, components and assets without asking the assistant.

**Independent Test**: with no AI provider, create a cube, add a point light, place an imported model, add a script
component to an object, remove it, and undo each step.

**Acceptance Scenarios**:

1. **Given** the hierarchy, **When** "+" is activated, **Then** a menu offers Empty, Cube, Sphere, Plane, Directional
   light, Point light, Camera, Audio source (2D projects offer sprite equivalents) and "From project asset".
2. **Given** a selected object, **When** "Add component" is used, **Then** a searchable list offers the components the
   web Player supports and the project's script components; present components are marked and cannot be added twice.
3. **Given** a component, **When** Remove is chosen, **Then** it is removed; Transform cannot be removed.
4. **Given** a model, image or audio file in the dock, **When** it is dragged onto the viewport or "Add to scene" is
   chosen, **Then** an object referencing it is created and selected.
5. Every operation is one Undo step and uses the same validated scene operations as the assistant.

### User Story 4 - Several scenes (Priority: P2)

A scene selector in the workspace header lists every `.ascn` file and opens the chosen one.

**Independent Test**: create a second scene, edit both, reload the project, run the startup scene.

**Acceptance Scenarios**:

1. **Given** two scenes, **When** the other one is chosen, **Then** hierarchy, inspector and viewport show it and
   unsaved edits of the previous scene are kept.
2. **Given** the selector, **When** "New scene" is used, **Then** a scene with a camera and light is created and opened.
3. **Given** an open non-startup scene, **When** Run is pressed, **Then** the open scene runs; "Set as startup scene"
   is the only action that changes the project's entry scene.
4. **Given** the assistant is working, **Then** its scene tools act on the open scene and the selector is disabled
   until the run finishes.

### User Story 5 - Ada AI credits in the header (Priority: P2)

When the selected provider is Ada AI, the header shows remaining and total credits next to Session.

**Acceptance Scenarios**:

1. **Given** Ada AI with a known balance, **Then** the header shows `available / allowance`, updated after each run.
2. **Given** the chip is activated, **Then** the existing usage details open.
3. **Given** another provider or a signed-out user, **Then** no chip is shown.

### User Story 6 - Draw on the frame (Priority: P2)

Annotate freezes the current frame; the creator draws on it and attaches the result to the chat draft.

**Independent Test**: draw a rectangle, an arrow and a label, attach, and check the image in the composer.

**Acceptance Scenarios**:

1. **Given** Annotate, **Then** pen, rectangle, arrow, text, three colors, undo, clear and cancel are available, and
   scene gestures are suppressed.
2. **Given** a drawing and an optional note, **When** "Attach to chat" is used, **Then** one numbered attachment
   holding the frame with the drawing appears in the composer; nothing is sent before Send.
3. **Given** the cursor tool, **When** an object or interface element is clicked, **Then** the existing targeted
   annotation works as today.
4. **Given** a model without vision input, **Then** the composer says the drawing will not be seen by that model.

### Edge Cases

- Windows narrower than the three-column layout: the dock takes the full width and side panels collapse above it.
- A scene file that fails to parse is listed, reports its error on open, and leaves the current scene in place.
- Deleting or renaming files is out of scope, so no reference repair is required.
- Long file names are truncated with the full path in a tooltip; all new labels exist in English and Russian.

## Requirements

- **FR-001**: The dock MUST replace both the floating assets panel and the standalone console panel.
- **FR-002**: All new controls MUST be keyboard operable, with visible focus and accessible names.
- **FR-003**: Scene authoring MUST reuse `applyOperations` and component defaults from `agent-contract.json`.
- **FR-004**: Drawn annotations MUST respect the existing attachment image size limits.
- **FR-005**: No new fonts, color palette or frontend framework.
- **FR-006**: A user guide update describing the dock, manual authoring, scenes and drawing ships with the feature.

## Out of Scope

Renaming, moving and deleting project files; prefabs; multi-selection; additive scene loading; touch-first layouts.

## Delivery order

1. Credits chip and scene selector.
2. Project dock with file browsing and image/audio/text previews.
3. Manual object, component and asset authoring.
4. Drawing annotations.
5. Model thumbnails rendered by the Player.

## Success Criteria

- A creator can assemble and run a scene with an imported model without any AI provider.
- Every project file is reachable from the dock in at most three clicks from its root.
- Opening the dock covers no other editor panel at 1280×800 and above.
