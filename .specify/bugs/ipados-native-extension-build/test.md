# Verify the iPadOS Studio build

- **Result**: verified
- **Test date** 2026-12-29

The [baseline iPad CI run](https://github.com/AdaEngine/Ada/actions/runs/52564263341/job/162639259508) reported `homeDirectoryForCurrentUser` as unavailable when compiling `EditorNativeExtensions.swift`. Xcode 26.6 compiled that file for `arm64` and built the `AdaEditor-iPadOS` Debug scheme for an iPad Pro Simulator on iOS 26.5. The build concluded with `** BUILD SUCCEEDED **`.

The contributor quick profile passed with SwiftLint. The contributor workflow, publication and Spec Kit suites passed 130 tests with two skips. The hosted recipe selects `projectPagesStayTopAligned` for this change and continues to select `EditorAppleDestinationTests` when the Apple destination menu is also changed.

The simulator smoke launched Studio and opened `ShaderGraphSmoke.adaproject` through its document URL. SAGA rendered the 2D scene’s shader graph after the document opened. The smoke check passed and saved screen and runtime logs and confirmed the Studio process was active. A separate screenshot of the fixture showed the rendered Shader Graph sprite.
