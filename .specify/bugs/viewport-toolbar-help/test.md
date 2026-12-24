# Viewport toolbar verification

- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: partial

## Checks Performed

The original 900-point Scene View test found a 62.4-point text button and could not find the Terrain tooltip. The mounted test now passes after the fix and the final refactor. The seven navigation tests and 26 OffscreenViewport tests pass including the pre-held Shift, zoom-to-look and changed/ended wheel interruption cases. The last interruption case used a focused rebuild linked with the existing Windows package objects. Strict SwiftLint found zero issues in the nine Swift files.

Inspected native dark English Ada Studio on Windows Vulkan with a disposable copy of Storm Pass. The final images in .build-tools/camera067 are readyTerrain.png, readyMeshes.png, readyBones.png, readyAway.png, readyHide.png and readyNarrow.png. The tooltips track hover, disappear on exit, and switch between Show bones and Hide bones after activation. The selected background persists and the SCENE suffix fits. The short window uses the existing horizontal scrolling row. Validated all twelve English and Russian help strings and the SceneAuthoring3D offline article against source.

Full package validation remains blocked by conflicting Yams requirements in the Editor package. The offline catalog also differs from the unrelated EditorTerrain article. The localized Russian screen, keyboard-only navigation, touch, alternate platforms and full DocC build were not verified.
