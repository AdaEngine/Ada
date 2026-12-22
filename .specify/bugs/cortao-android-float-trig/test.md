# CORTAO Android validation

- **Result**: partial

Android bq #408 compiled `CortaoOccluderTable.swift`, confirming that the Float trigonometry error from #407 was resolved. The full Studio APK build exited with code 1 after separate diagnostics in `EditorSessionCameraOverlay.swift` (Float overloads for `asin` and `exp`) and `EditorStudioPluginAuthentication.swift` (calls to MainActor credential methods). The expected APK output directory contains no APK from this build.

The macOS comparison matched all 16 ray vectors and 9,216 masks. The selected `script/validate_gpu.sh` runs for CORTAO contact occlusion and bent-normal lighting passed both tests. The initial focused test filter selected no tests and is excluded from the passing count. File lint and `git diff --check` passed. Independent review confirmed the Float dispatch and identical macOS ray trig bit patterns.
