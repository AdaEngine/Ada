# Scene spatial UI plan

Extend the retained surface from 053. Use a single world-space description on UIComponent and feed both the ordinary 3D camera and immersive presenter. Keep render resources transient. Derive camera-facing matrices at frame boundaries. Do not write into authored transforms. Preserve flat UI routing.

1. Establish scene coding and invalid value tests in AdaUITests using production decoding. Record Red, Green and Refactor. Preserve existing source and script contexts.
2. Resolve native AdaScript groups into local attachments with stable IDs. Exercise actions, field changes and invalid declarations through the real native evaluator. Work on compiler diagnostics can proceed independently from the inspector.
3. Use retained textures in the render world for ordinary cameras. Wire camera input to the same selection and cancellation rules as immersive input. Compare against a mesh and check for duplicate overlay mounts.
4. Read the same fields in Studio scene decoding, inspector and viewport. Use theme controls, English and Russian labels, existing undo and transform handling. Verify preview versus Play, edge cases and narrow panels.
5. Migrate Medival using source-controlled scene data and script content. Keep one gameplay session. Inspect on the simulator and separate real-device evidence.
6. Publish the Studio UI Scenes, Native Game UI and visionOS guide updates with navigation and offline snapshot. Run focused suites, document checks and review against the spec. Record any missing platform coverage.

Test panel rendering and binding independently before integrating the game. Keep changes in an engine PR stacked on 301 and the existing Medival PR.
