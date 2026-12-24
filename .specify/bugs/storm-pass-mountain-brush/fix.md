# Bug Fix: Missing mountain brush

- **Slug**: storm-pass-mountain-brush
- **Fixed**: 2026-12-24
- **Assessment**: ./assessment.md
- **Status**: applied

## Changes
The local demo now includes 120 regions in a working copy called BrushCheck Mountains. ExtendValley samples the triangulated Valley grid at one metre spacing in scene coordinates, including the film origin of −42 m. It retains all previous region samples, instances and palette entries, completes the old boundary tiles, and writes a new manifest. ValleyEdits reads the extra baselines in both the project and the linked Studio preview. This keeps fine procedural relief separate from sculpting changes.

## Scope
All demo paths below are local to .build-tools/terrain-hover. OpenStudio.cmd opens Mountain with Studio/AdaEditor-Ridge.exe. OpenAtRidge.cmd opens the same project in Studio/AdaEditor-MountainView.exe, compiled with a local initial view pose matching the mountain screenshot. OpenOriginal.cmd opens the unchanged Storm project. Mountain/Tools/ExtendValley.swift is the migration tool. New data is in Mountain/Assets/Models, referenced by Mountain/Assets/Scenes/Main.ascn. The two ValleyEdits.swift files are in Mountain/Sources/StormPass and ridge/preview. In the edit world EditorSceneViewportModel registers the preview camera for streaming, then removes its own resource at disconnect. Terrain3DSourceSystem uses this camera even when its render target is suspended. Worlds without the preview resource still follow active cameras. The editable area extends from X −1536 through 1535, Z −1280 through 1279. The procedural backdrop beyond these samples remains noneditable. The camera streaming radius stays at 112 m.


