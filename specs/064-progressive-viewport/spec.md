# Feature Specification: Progressive scene loading in Ada Studio

**Feature Branch**: `codex/progressive-viewport`
**Created**: 2026-12-23
**Status**: Draft for human approval
**Input**: Show scene entities, gizmos and sizes early, reveal each model as it loads, keep progress at the bottom of the viewport and prevent editing until loading finishes.

## Clarifications

### Session 2026-12-23

- The request concerns opening a scene in the Studio editing viewport. The screenshot shows a large scene that is still empty at 168 of 177 imports.
- Proposed interpretation of read-only mode: allow local camera navigation, keep the current framing as assets arrive, and reject scene changes until the final frame is visible.
- Proposed interpretation of size: show trustworthy bounds immediately when available. Show a temporary, scale-aware origin marker when a model's size is still unknown. A collider describes a collision shape, not necessarily the mesh.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Recognize the scene immediately (Priority: P1)

As a level designer I can recognize the layout and inspect the scene before a slow model finishes importing.

**Why this priority**: An empty grid gives no scene feedback while resources load.

**Independent Test**: Hold a model import open while viewing a scene containing a camera, lights, a primitive and nested transformed objects.

**Acceptance Scenarios**:
1. Given the document is decoded, when a required file is still pending, then the first preview shows the scene's available geometry, camera and light gizmos and spatial extents. Respect authored visibility, parent transforms, viewport layers and existing gizmo settings.
2. Given a pending model has known local bounds, when it has a rotated or scaled parent, then its outline follows that transform. Unknown bounds use an origin marker without invented dimensions. Neither representation becomes authored content.

### User Story 2 - See models arrive (Priority: P1)

As each resource becomes usable, I see all its placements appear while unrelated files continue to load.

**Why this priority**: The user can detect a wrong model or misplaced instance without waiting for the slowest resource.

**Independent Test**: Use two independently delayed assets, repeated and nested references to the first, and one invalid file.

**Acceptance Scenarios**:
1. When the first asset finishes with the second still held, its instances replace their corresponding guides in the next available preview frames. Existing entities and camera pose remain stable. Releasing subsequent assets fills in the rest of the scene.
2. A failed asset produces the existing entity warning. Successful items remain visible. Missing assets cannot leave the document permanently locked.
3. Closing, replacing or refreshing a scene mid-load prevents previous results from changing the current scene, progress or edit permissions.

### User Story 3 - Follow progress without editing (Priority: P1)

As an author I see progress at the bottom of my viewport and know when I can edit again.

**Why this priority**: A partial preview must not be mistaken for an editable document.

**Independent Test**: Attempt edits during discovery, imports, finalization and the gap before the completed frame is shown.

**Acceptance Scenarios**:
1. The bottom status area shows the current phase, progress and read-only state. It replaces the regular viewport status while loading, leaving the view center clear. It restores normal status and any warnings after presentation.
2. Navigation and switching tabs remain possible. Gizmo drags, inspectors, hierarchy operations, tool strokes, drag and drop, keyboard commands, undo/redo and programmatic editing cannot mutate the loading scene. No deferred input replays when the scene unlocks.
3. After the first complete frame of this load, editing resumes only if the document's underlying permissions allow it. Other documents keep their own permissions.

### Edge Cases

Cover empty and cache-only scenes, failures, duplicate paths, nested scenes, optional LODs, changed resources, rapid reload, hidden tabs, a disconnected viewport, long filenames and a narrow viewport. Never present a late frame from a prior load as completion. A fatal error ends progress with a diagnostic and leaves no editable partial world.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001** Expose lightweight scene structure before waiting for slow imports. Include known primitive sizes, valid authored bounds, matching cached bounds and available low-cost model metadata. Resolve missing bounds as data becomes available.
- **FR-002** Publish each ready model independently, including shared placements. Coalesce arrivals within a frame and split large batches across frames. Preserve material, animation, lighting, hierarchy, selection identity and final scene behavior. Temporary guides are viewport-only and never enter saves, history, exports or Play.
- **FR-003** Preserve distinct-resource progress, cache reuse, fresh reloads and per-entity diagnostics. Count each success or terminal failure once. Unknown phases are indeterminate. A full import count does not mean editing is available.
- **FR-004** Keep one compact, themed, nonmodal bottom status strip with the phase, count, filename when space permits, lock icon and localized text. Reserve space for the count and lock before truncating the filename. Avoid covering tool docks or duplicating the normal status. Support English and Russian. Avoid animation when reduced motion is requested.
- **FR-005** Guard scene mutations at the document and command boundaries, in addition to visually disabling edit affordances. Do not start Play or export a partial scene. Retain the lock through final presentation. Keep unrelated workspaces, unsaved edits and pre-existing read-only permissions intact.
- **FR-006** Cancel obsolete work, invalidate stale callbacks and release temporary data. Never rebuild every scene entity for each individual resource or run synchronous fallback imports on the UI actor.

### Key Entities

A scene opening owns one document revision and its presentation state. Each unique resource has a pending, ready or failed outcome and may serve many entities. The visible preview and document edit permission are separate.

## Success Criteria *(mandatory)*

- **SC-001** With both test imports deliberately blocked, at least one frame shows the transformed hierarchy guides and available geometry. With only the first released, a frame shows all its placements before the second is released.
- **SC-002** Each distinct asset is imported at most once per opening, repeated references share the result, and unchanged cached assets require no reimport. A failed item leaves other models visible.
- **SC-003** During loading, edit attempts produce zero document, dirty-state or history changes. Editing returns exactly once after current completion. A stale completion never unlocks a newer load.
- **SC-004** Compare the fully loaded scene with the existing result. There are zero duplicate entities, pending guides or missing valid placements. A camera moved while loading retains its pose.
- **SC-005** On a large fixture comparable to 2,871 entities and 177 resources, record time to first useful frame, first visible model, final presentation and responsiveness against the same main baseline. Verify the bottom strip in narrow and wide layouts in both languages with no clipped primary status or overlap.

## Assumptions and boundaries

This improvement covers the normal Studio editing viewport, primarily desktop 3D. Preserve existing 2D and shared host behavior, collaboration barriers and per-session asset isolation. Ordinary live edits, project bootstrap, the immersive editor, standalone players and file formats keep their existing contracts. No change to global asset import concurrency is required. The exact Valley project is not bundled with this proposal.

## AdaEngine Design

### Ownership and tradeoffs

The current EditorSceneViewportModel waits for EditorSceneAssetCache.prepare before installing the scene under suspended hosted updates. Progress alone cannot make geometry visible. The viewport should present a coherent lightweight world and update only the owners of each completed resource. Keep bounded world changes safe for rendering, with preview updates allowed between batches. Avoid both the current all-resources barrier and repeated full-world replacement. Never substitute a default collision box for an unknown model size.

Keep the existing generation checks, cancellation cleanup and final presentation callback. Separate document decoding from a temporary per-document edit guard so the mounted viewport stays visible. Respect the existing live-edit contract in [Studio live scene edits](../../Documentation/Designs/studio-live-scene-edits.md).

### Visual proposal

[First preview](start.png) · [Partial load](preview.png) · [Ready](done.png) · [Resizable example](preview.html)

The illustration uses Studio fonts, Material Symbols and editor colors. Like the current Studio status area, the strip belongs inside the viewport above any dock. A thin blue line runs along its bottom edge. The reference scene is illustrative. At narrow widths preserve an accessible loading and lock description. Reuse AdaUI controls for production.

### Documentation and evidence

Update [Large scene loading](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSceneLoading.md) and retain its existing AdaEngine.md Topics link. Explain the early bounds, progress phases, camera access, warnings and edit lock using a two-model example. Check guide inventory, offline sync, DocC conversion and the example. Exercise cache, presentation, editor command, scene integration and localization tests with controlled delays. Inspect actual rendered frames separately from the proposal and report any unavailable platforms.
