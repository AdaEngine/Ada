# A shared authoring dock for Terrain and Animation

**Desktop Ada Studio · Improvement 063 · Revision 1 · 2026-12-23 · Proposed**

## Purpose and scope

The current Terrain panel stacks above the Animation panel and can show creation controls, solid operations and scatter tools together even when the hierarchy selection is a camera. The two panels compete with the image the author needs to judge a brush stroke or a shot. This revision updates the desktop presentation and interaction contract of [scene authoring 062](../062-storm-pass-authoring/spec.md). Keep the existing editable scene, assets, per-document history, camera bindings and particle evaluation.

Review the [vegetation palette](veg.png), [camera timeline](cam.png) and [compact layout](narrow.png). The examples use rendered Storm Pass frames. The specimen thumbnails illustrate the desired presentation. Numeric values and key spacing are examples. The surrounding application chrome is context. No global menu, project browser or viewport toolbar redesign is proposed.

## User scenarios and testing

### 1. Keep the shot visible (P1)

Select Valley, open Vegetation, then select Wheel and open the timeline. Only one lower tool body occupies vertical space. The selected camera, current shot and time are clear. Switching back restores the terrain target and brush settings when still valid. No stroke can reach the ground from a camera selection.

### 2. Paint a recognizable plant (P1)

Select the moss thumbnail, set radius and density, paint, switch to erase and undo. Both the selected model and operation stay visible after pointer exit. The other species remain unchanged. Choose a fern with a similar name and verify its distinct resource path. Switch to Sculpt. Only compatible sculpt tools, presets, region actions and brush settings are shown.

### 3. Edit a wheel shot (P1)

Open Wheel from the camera inspector, locate the 24–30 second shot and scrub to 26 seconds. Select a key and edit its time, position, orientation, field of view or interpolation in the inspector. Verify the updated shot, undo and stop. Return to the stored editor view. Position follows FrontLeftHub and orientation follows the rover. Test the same controls on a camera in a blank project.

## Functional requirements

- **FR-01** Share a resizable bottom area between Terrain, Animation and existing bottom tools. Keep existing access to Output, Problems, other tabs and shortcuts. An active tab has a highlighted label and underline. Preserve tab state per scene during switching. Closing a tool or switching outside editing must release pointer capture, cancel unfinished brush gestures and restore viewport focus. Do not lose a committed edit. Finish returns to ordinary selection. Escape cancels the stroke first.
- **FR-02** Keep selection alone safe. Show Edit Terrain and Vegetation on the selected terrain. In an open terrain tool, show the target name, compatible modes and Finish. Changing away from that entity disarms painting. Restore it only on an explicit return to editing a valid target. If a target is missing, show a selection action. Create Terrain and its backend choice belong in the creation flow. Show solid operations only for compatible mesh tools. Preserve the existing Materials, Joining and Generator routes.
- **FR-03** Organize Vegetation into Models, Brush and Placement. Provide a scrollable thumbnail palette, selected mark, readable names, selected asset path, Add Model and mutually exclusive Paint and Erase buttons. Load local previews lazily with a stable icon fallback. Avoid blocking selection or generating geometry per frame. Missing or loading assets must not select a different prototype. Present an empty palette with Add Model. Preserve imported GLB and VOX workflows.
- **FR-04** Align labels, compact themed sliders and editable numeric fields. Retain the current units, bounds and precision for radius, strength, density, spacing, scale range and slope. Display seed and its change action separately. Respect locale on input. Commit valid values on Enter or focus loss, cancel on Escape and keep invalid input visible with a correction message. Disable settings that have no effect in the active mode.
- **FR-05** Give Animation one transport row with sequence, frame stepping, play or pause, stop, time, duration, key capture, zoom and render. Retain existing creation, cue, sound, render preset and editing commands in contextual controls or overflow. Use a time ruler, readable shot ranges, playhead across tracks and selectable key diamonds. Keep scale and offset synchronized while scrolling or zooming. Opening a clip reveals its range. Dense keys can be distinguished by zoom or previous and next navigation. Preserve keyboard access and exact numeric entry.
- **FR-06** Group camera clip range, follow targets and the selected key in the inspector. Show angles for convenient edits and preserve orientation precision until changed. Provide position and rotation rows for the existing pose data. Editing one property preserves the other channels. Keep camera cuts, particles, actions and audio reachable in the scrollable track list. Changing selection, previewing and zooming do not create keys. A stopped preview exposes Key from View.
- **FR-07** Use Studio theme surfaces, accent and focus roles, Open Sans, bundled Material Symbols and shared buttons, dropdowns and numeric controls. Use compact spacing with visible hit targets, selected checks, borders and focus rings. Localize labels, accessible names, shortcuts, tooltips and errors. A dark field has a white caret. Preserve active state through hover and keyboard navigation. Provide inline recovery for missing bindings and load errors. Never overwrite incomplete edits during async refresh.
- **FR-08** At compact widths collapse mode tabs into a dropdown. Placement can replace the brush options with a clear back action. Keep the selected prototype visible. Move secondary commands to overflow before reducing the scene or truncating numeric input. Allow scrolling within groups at larger font scales. A dock can be collapsed, resized and restored. Respect reduced motion.

## Success criteria

1. At 1600 × 940 and 1160 × 810 logical pixels in the illustrated layouts, at least half the editor client height remains available for the 3D image at the default dock height. Terrain and Animation never stack. On smaller windows all commands remain reachable.
2. Run all three scenarios in a regular project and the migrated example. Confirm the selected prototype, seed, playhead, undo history and follow targets survive tool switches. Check no document changes on pure navigation, including zoom, preview, collapse and reopen.
3. On Windows and macOS inspect English and Russian, normal and enlarged text, empty, loading, error, disabled, hover, pressed, selected and keyboard focus states. Test dropdown dismissal, caret contrast, long asset names, cancelled gestures, rapid selection changes, scene closing during loading and unsupported model previews. No clipped fields, overlapping controls or accidental painting.
4. Save, reopen and compare the terrain patch and the 26-second wheel shot. Confirm that a particle key remains editable, the preview stops cleanly and the player retains its authored result.

## AdaEngine design and assumptions

The native desktop workbench owns the shared dock and tab state. The terrain editor owns its target, previews and brush settings. The cinematic panel and inspector share the existing sequence and selected key. The inspector and hierarchy changes are limited to these authoring contexts. Keep the existing AdaUI theme and controls. This direction draws on Godot's compact bottom tools and track list and Unity's visual asset palette and property inspector. Styling both stacked panels individually would leave the vertical space problem intact. A floating tool window would obscure brush placement.

This is a desktop UI improvement for ordinary 3D scenes. No file migration, new animation format, engine rendering changes, mobile or web redesign, remote thumbnail service or redistribution of private models is included. Only local project files can provide previews. Keep private reference frames and screenshots local to the proposal.

## User documentation

Update the linked Studio guide in Sources/AdaEngine/AdaEngine.docc/Articles/Studio/SceneAuthoring3D.md. Verify navigation from AdaEngine.md and the Studio terrain article. Illustrate switching tools, planting and erasing a specimen, selecting a camera key and setting a follow target using redistributable examples. Check the offline guide catalog, DocC links and a fresh project example before independent review.

