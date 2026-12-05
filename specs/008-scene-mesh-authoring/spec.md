# Feature Specification — Scene Mesh Authoring

**Created** 2026-12-04

**Status** Draft for approval

Give level designers a mesh placement workspace in an ordinary Ada Studio 3D scene, including scenes without terrain. A GLB supplies the geometry and materials. The scene owns placement and physics settings.

## User Scenarios & Testing

### Place and edit meshes (P1)

A designer opens `Warehouse.ascn`, chooses `Crate.glb` from project assets, and drops it onto the viewport grid or onto visible static geometry. They can select, move, rotate, scale, duplicate, or remove the object with the existing scene tools.

**Acceptance.** In an empty 3D scene with no terrain, place two copies of a static GLB. Edit each independently, undo and redo a placement, save, and reopen. Both transforms and the shared model reference round-trip. A placement preview shows the drop location. Escape cancels the gesture and restores the previous selection.

### Place repeated decoration (P1)

A designer places many identical props in an instance group through the Meshes tool. They can add individual placements to the group on the grid, paint and erase on static scene surfaces, and select and adjust an individual placement. A single paint or erase gesture forms one undo step.

**Acceptance.** In a scene with a GLB floor and no terrain, place one group manually, paint a second group on the floor, then adjust one placement and erase another. After undo, redo, save, and reopen, compare every placement with the expected transforms. In Play, the groups are visible and share source geometry and materials per compatible mesh part.

### Give a scene object static collision (P1)

A designer selects an individually authored static model and chooses whether it has a collider. A box works for simple props. A triangle shape generated from the model works for walkable floors, ramps, and other immobile geometry.

**Acceptance.** Use a GLB floor with a hole and a ramp. Select it, set **Static Collision** to **Mesh triangles**, turn on the collider overlay, and save. In Play and a native export, a dynamic body rests on the ramp and can fall through the hole. Reopen, change the setting to **None**, and confirm the collider is removed. Repeat with a box on a crate and check that the box is independently adjustable.

### Reuse a mesh-only scene (P2)

A designer saves an assembled room as an ordinary `.ascn` and places it twice in a larger scene through **Scene Instance**. The room geometry, instance groups, and authored collision follow each scene instance's supported transform. Editing the room asset updates both placements when their source is reloaded.

### Edge Cases

- An empty scene supports grid placement even with no surface under the pointer. While painting, missed surface samples add no placements.
- Missing or unsupported model references show an actionable error and preserve saved edits. A failed collision rebuild after a model replacement retains the last valid collider during the current session, with an explicit stale/error state until recovery. Opening an invalid reference from disk shows the error and attaches a collider only after a valid source is resolved.
- An animated or skinned source remains available through the existing model workflow. The new static group and triangle generation tools surface eligibility before committing changes.
- A group uses its model's material slots across its placements. For scripts, per-object material changes, or physics, the designer uses individually authored objects.

## Requirements

### Functional Requirements

- **FR-001.** Provide a separate **Meshes** tool in the 3D viewport with a project model picker, individual placement, instance groups, and surface paint/erase. Grid placement and editing are available without terrain.
- **FR-002.** Persist portable asset references, group membership, and editable transforms in `.ascn`. Existing scene history covers add, remove, transform, group placement gestures, and collision settings. Groups and placed objects work in nested scenes.
- **FR-003.** Use the full static GLB as the placeable model in the first version. Preserve its static node hierarchy, transforms, and material slots when rendering compatible mesh parts. Reimport or asset replacement keeps scene transforms and collision settings when the replacement is valid.
- **FR-004.** For separately authored objects, expose **None**, **Box**, and **Mesh triangles** as static collision choices and show a toggleable collider overlay. Prepare triangle collision from the placed model's static geometry, including supported parent/instance transforms. Surface empty or unusable geometry as an error. A grouped placement is decorative in the first version.
- **FR-005.** Consume the same saved scene definitions in the native editor, Play, and native scene export. Keep the existing terrain tool and its saved terrain placements compatible.
- **FR-006.** Keep grouping and editing responsive through the shared render batching path. Verify selection, empty/error states, keyboard focus, and undo/redo on a normal and a narrow desktop window in English and Russian. On touch, verify 44 pt targets and placement without pointer-only affordances.

### Key Entities

- **Model asset** — Source GLB geometry, materials, and hierarchy.
- **Mesh placement** — An independently editable scene object or a transform record in an instance group.
- **Instance group** — A shared model reference and a collection of editable placements.
- **Static collision setting** — Scene-owned shape choice and box dimensions where applicable.

## Success Criteria

- **SC-001.** Complete placement, two independent transform edits, and a save/reopen round trip in an empty scene with zero terrain entities.
- **SC-002.** Author a group of 1,000 decorative placements, paint/erase and undo one gesture, and confirm persisted transforms. Runtime inspection shows a shared batch representation for compatible geometry without 1,000 authored scene objects.
- **SC-003.** Confirm the ramp and hole collision example in both Play and native export, including after scene reopen and under a translated/rotated scene instance.
- **SC-004.** Place two instances of the reusable room, change its source, and observe the expected geometry and collision in both. Open an existing terrain project and confirm its content can still be edited and played.

## Assumptions

- This first version covers placement and static physics. Vertex editing, editing the source GLB, choosing individual GLB nodes as independently placeable assets, physics for painted instances, and browser authoring are outside its scope.
- The native Studio workflow is shared across desktop and iOS. The visual proposal shows desktop layout and a compact touch layout. Rendered implementation verification must cover affected native surfaces. Web remains on its current authoring workflow.
- `.ascn` already serves as a level and a reusable scene. A dedicated `.level` format would make sense if it gains separate requirements such as streaming or independently managed level sections. Saving placement and physics in GLB would couple authored gameplay data to re-export from a modeling tool.

## AdaEngine Design

- **Ownership.** Ada Studio owns the Meshes tool, preview, document edits, and feedback. AdaScene owns the portable placement and physics descriptions and runtime instantiation. Reuse the terrain-independent renderer batching contract and existing static triangle collision support. The existing terrain workflow retains its own saved placements and brush behavior.
- **Existing behavior.** `SceneInstance` already supports reusable `.ascn` scenes. `Mesh3DInstancesComponent` supplies runtime batches, while the current terrain brush requires a terrain surface and palette manifest. The new tool uses scene geometry and the viewport grid as placement targets.
- **Documentation.** Add a Meshes section to `Editor/Documentation/EditorGuide.md`, link it from the Studio documentation index or in-app guide where applicable, and link to it from the existing terrain mesh-instancing section so readers can find both workflows. Include the terrain-free warehouse example and check the guide, navigation, and example in Play and native export.
- **Visual proposal.** [Meshes tool and inspector](mesh-workspace.png) uses the existing viewport toolbar, dock layout, Inspector, theme colors, and fonts. The desktop frames show the tool and a selected object's collision setting. The compact frame shows a touch-sized sheet. Approval is pending.
