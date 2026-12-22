# Studio Android camera and credential verification

- **Result**: partial

Android bq #417 compiled both `EditorSessionCameraOverlay.swift` and `EditorStudioPluginAuthentication.swift` after the changes. The full build exited with code 1 due to separate Float/Double diagnostics in `EditorAnimationTimelineInput.swift`, `EditorNodeCanvasInput.swift`, `EditorSceneViewportMeshTerrainSculpt.swift`, and `EditorSceneViewportTerrain.swift`. No APK was built.

All five tests in the isolated SwiftPM credential fixture passed. The fixture selected the real Android conditional implementations and replaced the JNI calls with sequenced MainActor-checking in-memory methods. Independent review confirmed the actor ordering, Float C signatures and unchanged non-Android branches.
