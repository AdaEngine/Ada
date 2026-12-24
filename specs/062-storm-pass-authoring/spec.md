# Scene authoring for terrain, cameras and 3D effects

**Revision 1 · 2026-12-23 · Proposed improvement to desktop Ada Studio**

## Purpose and clarification

Authors should be able to build a shot from a blank 3D scene, see how each object works by selecting it, and replay the result in the player. The author confirmed that the tools belong in all 3D scenes and the existing Storm Pass must be migrated. This extends the shared scene contract in local design 057 (Storm Pass live scene) with discoverable controls and ordinary editable assets.

## What exists today

The inspected Storm Pass scene has a Valley model referencing Valley.glb. Its render surface comes from the project generator. The Terrain dock already edits Terrain3DSource resources, materials and mesh instances. It cannot sculpt that generated valley through the model reference. Grow and Erase children paint a surface weight. Grass scales a separate distribution. Shore contains editable individual plants.

Studio already stores camera poses, cuts and cues in scene cinematics. Storm Pass uses a different path. Its six directed shot nodes have transforms only. Timeline.swift computes camera motion and LiveScene adds offsets, maps cut times and scales the lens. Project preview normally inspects a frozen instant at 29 seconds. Rain and wheel spray use project rendering code. The engine has ParticleEmitter3D. None of the three general editing paths fully drives this project today.

## Desktop proposal

[Terrain selection](selection.png) · [Terrain editing](terrain.png) · [Vegetation](plants.png) · [Camera clip](camera.png) · [3D particles](particles.png)

These are Russian design mockups at 1440 × 864 using existing Storm Pass renders. Numeric settings illustrate edits. The existing scene hierarchy, inspector, Terrain dock and Cinematic panel remain the entry points. The proposal follows Godot's selection-driven editing and Studio's CSG workflow. Use the existing localized Cinematic tab, shown with a Russian editing label here. Native AdaUI uses Studio colors, type roles, Material Symbols and shared controls. A focused button, active brush, current key and selected layer remain distinguishable. Use labeled controls with tooltips, keyboard focus, accessible names and disabled reasons. Preserve open tabs and focus on exit. At narrow widths wrap or scroll dock groups and keep the viewport usable. Keep English and Russian at normal and enlarged text sizes. No new permanent viewport toolbar.

## User stories and acceptance scenarios

### US1 – Edit a terrain object (P1)

- **FR-001.** Create Terrain from the 3D hierarchy or select a terrain in the scene. The object has its own icon, bounds, transform, visibility and resource. “Edit Terrain” in the inspector opens the current Terrain Editor with that target selected. Selection alone cannot paint. Finish or Escape returns to ordinary selection. Escape during a stroke first cancels the stroke. Changing selection cannot redirect an active stroke.
- **FR-002.** Reuse the current sculpt, materials, joining, mesh placement and height generator tools. Show brush footprint, radius, strength and falloff on the hit surface. Raise, lower, smooth, flatten and erase operations update the surface used by rendering, picking, collision when enabled, vegetation and wheel contact. A stroke is one undo operation. Explicitly identify shared resources and offer an independent copy before editing shared data. Ordinary models retain their model behavior.
- **Test.** Make two terrains, edit one under a vehicle, undo, redo and reopen. Only that terrain changes. Observe matching elevation, attached vegetation and vehicle contact at the same time in Scene View and Play.

### US2 – Paint or place vegetation (P1)

- **FR-003.** Show named layers in the selected terrain inspector. “Vegetation” opens the existing instancing workflow with plant presets and an Add Model action. Support moss, grass, fern and shrubs, plus author-supplied meshes. New scenes have a usable bundled option without private downloads. A moss layer can combine a surface material mask with near-field tufts. The same stroke controls both. Expose density, seed, scale range, slope limit, visibility and material or prototype as applicable.
- **FR-004.** Paint and erase only the chosen layer. Preserve the seed, masks and hand-placed overrides across reload, quality changes and streaming. Select an individual placement to move, rotate, resize, duplicate, replace or remove it. Expose its source layer. Detached specimens remain independent. Store dense cover by region and layer, avoiding one scene node per blade. Only dirty regions need rebuilding. Old async results cannot replace later edits.
- **Test.** Plant a fern manually, paint moss around it, scatter bushes, then erase part of the moss. The fern and bushes survive. Compare saved coverage and edited placements after reopening and switching quality.

### US3 – Animate a camera from its inspector (P1)

- **FR-005.** A real 3D camera offers Animation → Create clip or Select clip, duration and Open timeline. Creating the first clip creates a scene sequence when needed and binds a track to that camera by stable ID. A separate Animator entity is optional for other animation workflows and is never required here. The inspector and Cinematic timeline edit the same data. The active sequence owns playback time, camera cuts and cues. A clip has a local time range and a placement on the sequence.
- **FR-006.** Frame a view, choose a time and use “Key from view” to capture position, orientation and actual perspective field of view. Repeat at a second time and play or scrub. Support individual channels, key selection, move, replace, delete, undo, frame stepping and hold, linear and smooth interpolation. Re-keying at the same time updates that key. Changing clip duration offers an explicit retime and never silently discards keys. A cut switches cameras at its boundary without blending across shots or changing vehicle speed. Show camera path and key handles in edit mode. Free inspection never writes poses. Restore the editor view on stop.
- **FR-007.** Provide a reusable follow constraint on a scene object. Choose a target entity or named anchor for position and choose world, target or another entity for orientation. Preserve framing by default when binding and unbinding. Store keyed offsets in the selected reference frame. Show the frame and target in the inspector. Preserve existing keyed poses at their key times when changing frames. Reject cycles and ambiguous bindings. An unresolved binding gives a visible relink action and retains data.
- **Test.** A camera in a blank scene moves between two keyed views at 0 and 4 seconds. At 2 seconds linear position is the midpoint. For Storm Pass the Wheel clip spans 24–30 seconds by default. Position follows the left front hub after suspension has been evaluated. The chassis supplies orientation. Tyre spin cannot roll the camera. A local camera move at 26 seconds survives a route edit. Verify independently with a simple moving parent and spinning child.

### US4 – Place and time 3D particle effects (P1)

- **FR-008.** Add a 3D emitter from the hierarchy or as a component. Inspect a visible source shape and edit rate, count limit, lifetime, initial velocity, spread, size, color, gravity, wind, coordinate space and attachment. Offer simple rain, spray and dust presets and local preview, pause, restart and solo controls. Use the existing 3D particle system and its inspector. Preserve the separate 2D asset workflow.
- **FR-009.** Key emission rate and size on the same timeline, schedule bursts and gate emission by a bound contact signal. A source may follow the hub while emitted droplets stay in world space. Provide manual emission when no contact source is present. Show which signal is missing. Migrate rain, water spray and mud ejection controls. Existing specialist shading, distant rain veil and wetness may remain renderer implementations driven by authored settings. Never emit both the old and new effect.
- **Test.** Scrub through the ford, back before entry and forward again. Compare active emitters, deterministic particle state at the same fixed simulation time and absence of duplicate bursts. Moving the wheel over dry land stops water spray. A standalone scene can run an emitter without a rover.

## Ownership and migration

- **FR-010.** Studio owns editing, selection and undo. Shared engine scene resources own serialization and runtime evaluation. Use stable IDs and versioned, project-relative references. General code cannot depend on Storm Pass names, files or build flags. Evaluate terrain and authored motion, then surface contacts and anchors, then constraints, animated channels and effects against one clock. Preserve legacy Cinematic documents and existing scene animations. Never let a model clip and cinematic drive the same property silently.
- **FR-011.** The private project supplies the initial terrain, layer inputs, hub transforms and contact signals. Before migration, save a dated backup of the current scene and affected resources. Stage the conversion on a copy, respect still-unsaved edits and validate before replacing any file. Keep Valley's identity and create a real .aterrain source from the high-detail evaluated landscape. Consume edited terrain in the project renderer. Preserve the bank, river, all current stamps, masks, manual placements, private scan references and fallback assets. Preserve inactive stamps as inactive. Keep the GLB for rollback. No private scan data enters the engine repository.
- **FR-012.** Import the current six shots, poses, lenses, authored cuts, rover path, timing, weather and reveal cues into editable tracks. Preserve current edits and use 0, 6, 15, 18, 24, 30 and 60 seconds only as the unedited reference. Preserve motion by sampling within each shot and reducing redundant keys within tolerance. The route and event tracks retain any previous timing remap on import. The old formulas serve the importer and legacy files only. The new scene uses the same authored evaluation for unsaved preview, Play, captures and export. Keep free flight independent. A second migration does not duplicate content. Stop on invalid bindings or resource errors with the original intact.

## Success criteria

1. Complete US1–US4 in an ordinary project and in the migrated scene without manual transform encodings, script edits, GLB re-export or rebuilding for routine changes.
2. Compare the backed-up and migrated sequence at 30 samples per second and both sides of every cut. Require unchanged cut frames, camera position within 2 cm and orientation and vertical field of view within 0.2 degrees. Check framing, coverage, terrain silhouettes, rain and contact visually at matched quality. Record discrepancies before accepting migration.
3. Save, reopen, undo, redo, cancel, rapidly change targets and exercise missing assets, shared references and interrupted migration. No lost hand edits or duplicate effects. Measure input stalls and region work during brushing and scrubbing. No synchronous whole-valley rebuild per pointer event.
4. Verify rendered Windows and macOS desktop interactions in both languages, narrow and normal layouts, hover, pressed, disabled, focus, selection, missing-target and busy states. Record unavailable platforms separately. Web and mobile editor redesign, a replacement animation graph, and a new vehicle physics system are outside this improvement.

## Documentation

Add an illustrated guide at Sources/AdaEngine/AdaEngine.docc/Articles/Studio/SceneAuthoring3D.md. Link it from the Studio topics in AdaEngine.md and the offline guide catalog. Cross-link Terrain and EngineParticles3D. Walk through a new terrain, two keyframes, a hub constraint and a contact-driven splash using redistributable assets. Update the private project's README with migration, rollback, shortcuts and limitations. Check the example, DocC links and offline guide generation.
