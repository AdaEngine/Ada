# Fix — UI overlays in scene Play and captured frames

**Assessment** [Overlays missing from Play and captures](assessment.md)

`ViewportUIOverlayPlugin` (AdaUI) hosts `UIComponent` overlays on a window-less surface the size of the game's largest
active texture-target camera, in that texture's points. It routes the world's `Input` to the overlay (events of any
window identifier, so a viewport, an automation driver or a scenario all reach it), blocks scene picking over
interactive elements, records the UI draw commands each frame they change, and a render node after `.cameraRender`
draws them over the camera output, so the displayed frame and every capture contain the overlay. The plugin is inert
in a world that already has `UIPlugin` and installs once.

`UIPlugin` shares its render-world registration (`installRenderResources`), `UIRenderNode` targets the surface's window
for texture-target cameras and creates the glass background texture for it, and `UIWindow.sendPendingInput` accepts a
surface that is the only destination of its input.

Studio: scene Play, the project Run window (and the scenario runtime built from it) and Movie Maker's scene path add the
plugin. `EditorSceneUIOverlaySession` (mounted views in the host window) is removed together with its test, which the
engine suite now covers.

Known limits, documented in `UIScenes.md`: keys also reach the game, the surface has no cursor or on-screen-keyboard
services, only the largest camera texture receives the overlay, `ui.get_tree` does not list game overlays, world-space
(`default`) components and the `@view` entry are unchanged.

Task-owned files: `Sources/AdaUI/Plugins/ViewportUIOverlay*.swift`, `Sources/AdaUI/Plugins/UIPlugin.swift`,
`Sources/AdaUI/Render/UIRenderNode.swift`, `Sources/AdaUI/CoreUI/UIWindow+InputEvents.swift`,
`Tests/AdaEngineTests/SceneViewUIOverlayTests.swift`, `Editor/Tests/AdaEditorTests/EditorPlayOverlayTests.swift`,
`script/validate_gpu.sh`, the three Studio runtime files, and the documentation and skill text listed in the diff.
