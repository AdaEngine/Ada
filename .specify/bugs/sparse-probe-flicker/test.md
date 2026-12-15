# Tests — sparse screen probe flicker

Render thirteen slats of different widths in the existing halls fixture at 1280 × 720, with dynamic GI, no AO and no sun. Warm for 100 updates and capture 20 successive frames. Require contrast at the central slat and at most 20 displayed green levels of variation per pixel in the interior. This localized check catches changes a whole-frame average would hide.

The old shader varied by 133 levels. Both green and refactor runs passed. A prototype that handled lone probes but skipped reprojection for missing samples still varied by 136. Clamping only when coefficients differed failed the separate roof recovery test.

Windows, RTX 4070, SAGA Vulkan, focused release harness using SwiftPM build products and the workspace shader. Ten serialized tests passed, including the column silhouette, slats, opening edges, skylight, still camera, moving box, fast turn, roof recovery, sun visibility and camera cut. The complete package and other GPU backends were not validated by this run.
