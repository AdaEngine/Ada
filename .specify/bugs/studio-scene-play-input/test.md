# Bug Verification: Scene Play input actions

- **Slug**: studio-scene-play-input
- **Tested**: 2026-12-17
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

The built Scene Play world converts raw keyboard and mouse events to game actions. Saved project bindings take precedence over the resolved runtime map, which is used when project metadata is absent.

| Check | Result | Evidence |
| --- | --- | --- |
| Red | Passed | Both fixture variants received raw keyboard and mouse events. All four action assertions failed as expected, and the action definitions were empty. |
| Green and Refactor | Passed | Both variants of the mounted Scene Play world test resolved the keyboard and mouse actions. |
| Relevant editor suites | Passed | All eight tests in EditorScenePlayNavigationTests, EditorInputBindingsTests and EditorPlayOverlayTests passed on Windows. |
| Windows x64 Release | Passed | AdaEditor built and the complete standalone distribution passed the packager smoke checks. |
| Native Scene Play | Passed | On a disposable Atrio project, switched from 3D inspection back to Input and focused the game image. The 2 key immediately moved the camera to the cat. The viewport remained in Input while the camera moved during an interactive check. The left-button binding was verified independently by the regression test. |
| Documentation and lint | Passed | Strict SwiftLint passed for the two changed Swift files. Both offline catalog and DocC topic checks passed. |

Local screenshots scene-play-keyboard.png and scene-play-camera.png record the Windows run. The native run was performed on the staged Release and the original Atrio project stayed separate from the QA copy. Native macOS and Linux were unavailable on this host.
