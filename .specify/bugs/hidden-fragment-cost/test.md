# Tests — hidden fragments behind contact depth

Windows, SAGA Vulkan, RTX 4070. A focused Release harness compiled with SwiftPM build flags reads back the center of the camera contact target. The original implementation returned +0.9656138 for an opaque cube and failed the new assertion. The fix and refactor both passed the two focused tests. Opaque depth now has the opposite sign from the same cube with a masked material, with equal magnitude to within 0.00001. The other test verifies contact and PCSS behavior, including disabling the effect.

All six selected LightingFoundation tests passed in the serialized run. The full package and other GPU backends were not exercised. Real-scene validation uses local Atrio captures and PresentMon with a separate player process. No scene assets or captures are included in the repository.

Additional regression after independent review: replace the cube with an opaque atmosphere material. The first implementation incorrectly marked its shell as an occluder. Rebuilding both AdaCorePipelines and AdaScene and retaining the original shader for these shells passed the focused sign and magnitude checks. The web fallback is source-guarded and not runtime tested.
