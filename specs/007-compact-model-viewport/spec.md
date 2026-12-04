# Feature Specification: Compact Model Viewport

**Work item** 007-compact-model-viewport
**Created** 2026-12-04
**Status** Draft

## User Scenarios & Testing

### User Story 1 — Use the full model workbench (P1)

A person opening a model can start using its preview immediately. The tab identifies the open asset, and the model workbench fills the area between the tab strip and the adjacent panels. The command to place the model in a scene is available in the viewport toolbar.

1. Given a GLB, glTF or VOX asset, when the preview opens, then the tab is followed by the Model panel and a single viewport toolbar, with no duplicated asset header or inset around the workbench.
2. Given one writable scene, when the user chooses **Add to Scene**, then the existing placement action runs. Given several writable scenes, the toolbar action opens a destination picker without reducing viewport size. Given none, the action is disabled. Existing asset, library and graph eligibility checks still apply.
3. Given an animation library, pose modifier or rig asset that shares the preview, when it opens, then the compact viewport controls are available without an inapplicable **Add to Scene** action.

### User Story 2 — Inspect a part of the model (P1)

A person looking for a bone or mesh can reach it from the hierarchy and focus the camera on it.

1. Given the Model panel is visible, when the user selects **All**, **Bones** or **Meshes**, then the active segment stays visibly selected, and the tree preserves the existing matching, ancestor and search behavior. The compact dropdown fallback remains available where labels cannot fit.
2. Given the viewport has a model, **Frame model** is available on its toolbar. Given the hierarchy has a selection, **Frame selection** is available next to it and frames the selected geometry. The buttons use different glyphs and localized accessible names and tooltips.
3. Given a model is open, the camera gesture instructions and hierarchy icon legend are absent. Tree icons and interactive tooltips remain available.

### User Story 3 — Manage pose modifiers (P2)

A person editing modifiers can open the existing Inspector and add a supported solver from a small control group.

1. Given a model with a source rig, a **Modifiers** row provides access to the existing Inspector. Its adjacent add button offers **Two-bone IK** and **FABRIK** through the existing commands. Existing modifiers remain reachable in the list and the add action respects the existing rig prerequisites.

## Requirements

- **FR-001**: The loaded model workbench MUST fill its assigned bounds on all four sides. The toolbar, tree and viewport MUST align under the document tabs. Parent workbench splits and the resize handle remain operable.
- **FR-002**: The toolbar MUST retain the existing preview, camera, projection, overlay and settings controls. It MUST show a single control per framing action and use distinct Material Symbols.
- **FR-003**: The Model hierarchy MUST have a joined, mutually exclusive filter on wide layouts and the existing dropdown fallback on narrow layouts. Labels, focus and selected state MUST remain readable in English and Russian. Localize the pose modifier row using a term specific to animation. On touch platforms, changed controls MUST keep 44 pt hit targets.
- **FR-004**: The workbench MUST remove the persistent navigation overlay and hierarchy legend. Existing renderer, preview player, camera input, model data and file formats retain their behavior. The change to overlays applies to the model authoring workspace.
- **FR-005**: The scene picker and add-modifier menu MUST open on demand, support ordinary dismissal and leave the viewport size unchanged. Essential controls MUST remain reachable when the toolbar overflows.

## Success Criteria

- **SC-001**: The full and narrow Windows layouts exhibit one toolbar row under the tabs and no exterior gutters. Opening a scene picker keeps the viewport bounds stable.
- **SC-002**: In a rigged test model, the three filters, hierarchy selection, both camera commands and both modifier menu options perform their existing actions. Verify the one-scene, multiple-scene and disabled placement states.
- **SC-003**: Inspect rendered Russian and English layout, dropdown labels, tooltips, selection, focus and empty/disabled states. Verify the shared native layout on other available targets and record any unavailable runtime checks.

## AdaEngine Design

This is a presentation improvement to the [existing animation authoring design](../../Documentation/Designs/animation-authoring.md). The shared AdaUI editor workbench owns the layout and commands. The renderer and plugin API stay outside the implementation scope. Existing Studio control styles and the compact dropdown supply responsive behavior. See the [rendered proposal](model-viewport-preview.png) for the normal English layout and the compact Russian layout with the modifier menu open.

Update the Model workspace section of [Animation Authoring](../../Editor/Documentation/AnimationAuthoring.md) and its offline catalog entry. Use a rigged GLB and a writable scene as the usage example. Verify the content and catalog through the existing Studio documentation checks.
