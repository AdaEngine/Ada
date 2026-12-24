# Storm Pass · One editable scene

## Scope and ownership

This improvement supersedes the static preview boundary in 052 Storm Pass Flight and the snapshot exclusions in 053–055. It keeps the approved film, free flight, Nordic scans and field wear. Today Studio opens six baked models, a camera and a sun. The player independently constructs the valley in StormRender and animates it from FilmFrame. An edit to the document cannot change those draws.

The active project's Assets/Scenes/Main.ascn owns the world and references project-relative assets. The editable copy is D:/Development/StormPass/Project. Showcases/StormPass is the maintained example. They are separate projects. Opening, updating or playing one must never rewrite the other. The standalone player must load the intended project or its packaged scene regardless of working directory. Running an existing binary in the parent directory must not silently show an unrelated frozen version.

## User scenarios and testing

1. **Dress the valley (P1).** Open the project in Ada Studio. Select an individual basalt rock beside the puddle, move it across the bank, duplicate a fern, delete a tuft and add a local model. Save, reopen and press Play. The changes remain visible in the viewport, film and free flight. Undo and redo work in the editor.
2. **Direct the look (P1).** Sculpt a ridge and change the coverage of moss, grass and exposed rock. Change a material, its shader or texture, move the sun, lower the fog bank, start rain and alter the river. Inspect the result from the same camera at the same time in Studio and Play.
3. **Direct the shot (P1).** Move the rover path around a rock, adjust a camera and a cut, and move or hide the ship. Preview the crossing. Wheels follow the edited ground. Tracks, splashes, the beacon, reflections and shadows follow the changed poses. Stop playback without writing simulated transforms into the scene.

## Functional requirements

- **FR-001.** Use the saved scene graph for Play, flight, stills, captures and builds. Resolve stable entity identity, hierarchy, transforms, visibility, additions, deletion, asset references and component values. Names are editable labels. Play must use the current edits through the normal Studio save flow or a temporary revision. Cancelled or failed saves must not launch stale content. Stop returns to the authored state. Opening a scene must not run arbitrary project code without the normal Studio trust and build controls.
- **FR-002.** Keep dense coverage procedural. Store generators, seeds, terrain edits, distribution masks and per-instance overrides as editable scene data. Support painting and erasing areas, selecting, moving, rotating, scaling, replacing, duplicating and deleting individual specimens. Stable placement identities preserve overrides across camera movement, detail changes, regeneration and reload. Avoid one serialized entity per blade. Keep explicit placements independent of automatic reseeding. Surface unresolved overrides instead of losing edits.
- **FR-003.** Make the terrain, river, bank, rocks, vegetation, ordinary imported models, rover, ship, birds, lighting, clouds, rain, fog and water properties accessible through existing Studio scene and asset workflows. Expose material and shader references and editable parameters. A bad shader or asset must identify the offending resource and preserve the author's edits. Keep the last valid preview clearly identifiable. Preserve the optional private scan pack and test the bundled fallback.
- **FR-004.** Store route control points, speed, suspension settings, shot cameras, lens, timing, weather and event cues in the scene or referenced editable resources. Support scrubbing the full minute including direct cuts, the bank close-up, wheel view, ford and contact. Separate editor navigation and temporary simulation state from authored cameras and initial transforms. Changes to path or terrain must also affect surface contact and dependent effects.
- **FR-005.** Studio's editable 3D viewport and the player use the same scene evaluation, materials, geometry and SAGA rendering at matching quality, camera, time and resolution. Editor selection and gizmos remain usable and are excluded from final output. Show unsaved edits in the viewport. No manual GLB export, source edit, package rebuild for ordinary scene edits, or foreground player window standing in for the viewport. Preserve existing controls and editor styling. This design adds no new editor layout. Any necessary new Studio controls require a rendered proposal under the editor guide.
- **FR-006.** Preserve the original scene and user changes through a reversible migration. Convert known snapshot roles once, retain unrelated entities and resources, avoid double rendering and report conflicts before replacement. Repeat migration without duplication. Protect unsaved work and back up files before conversion. Do not write to the user's Downloads or publish the local scans. Missing or corrupt scenes must produce an actionable diagnostic instead of rebuilding a different world from defaults.

## Boundaries and alternatives

Studio owns document editing, selection, history, viewport and Play lifecycle. The showcase owns Storm Pass procedural rules, animation and art. Shared runtime code consumes the same revision in both hosts. Keep game-specific logic out of generic editor code. Avoid parallel scene descriptions, copying only the eight top-level transforms or flattening the valley to GLBs. These lose individual edits or visual parity. Preserve compatibility for other projects. Target desktop Studio and player on Windows Vulkan and macOS Metal. Web and mobile editor ports are outside this change. Prioritize image quality. Measure responsiveness and report regressions without an FPS acceptance threshold.

## Success criteria

- **SC-001.** Exercise all three scenarios in a copy of the user's project. Verify save, close, reopen, undo, redo, Play, Stop and a relocated build. Check that the source project, backup and unrelated projects remain intact. Test invalid files, missing scans and repeated migration.
- **SC-002.** Compare viewport captures without overlays against matching player frames at 8, 16, 26, 36, 46 and 58 seconds, before and after edits. Check actual changed pixels, silhouette, picking, occlusion, lighting, water, fog and placement, including the opposite slope. Require matching scene state and no unexplained visible differences. Compare the migrated default film against the approved visual baseline.
- **SC-003.** Verify cut boundaries, repeatable seeks, animated contacts, all five flight presets, and edited state in both the packaged and development builds. Test the actual Studio Play command. Record platform gaps separately.

## User documentation

Update Showcases/StormPass/README.md and Sources/AdaEngine/AdaEngine.docc/Articles/3D/StormPass.md. Verify navigation from AdaEngine.md, build DocC and refresh the offline guide. Walk through opening the project, migrating safely, moving one rock, painting moss, editing a shot, previewing, saving and playing the result from the documented paths.
