# Shadow contact verification

- **Slug**: starter-shadow-contact
- **Tested**: 2026-12-23
- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: partial

## Summary

The reproduction passed in the rebuilt local Playground. The previous player left the floor by the left boot completely lit. The new player shows connected shadows with planted feet and a separate shadow during a jump.

## Checks Performed

| Check | Command / Action | Result | Notes |
|---|---|---|---|
| WebGPU reproduction | Compare 1420 × 800 captures with directional shadows enabled and disabled | pass | 196 and 174 of 225 floor pixels darkened beside the boots on both green and refactor runs. The old player failed with 0 for the first boot. |
| Distance and contact | `node --test --test-reporter=tap Editor/WebUI/test/wasm-shadow-distance.mjs` | pass | Default, explicit distance and casting disabled cases retained |
| Local deployment | Compare HTTP response bytes for WASM and flat3d fragment shader on 8081 with tested build | pass | Both identical |
| Live camera and movement | `node .build-tools/contact-live.mjs` | pass | Chrome on Windows, editor close-up, default, distant view, Run, walking and jumping |
| Native GPU | `bash script/validate_gpu.sh` with shadow filter | blocked | Main tree SwiftLint rejected the unrelated 3632-line AdaUIHotReloadPlugin.swift before test execution |

## Evidence

Local screenshots under .build-tools/ include contact-baseline-3.png, contact-fixed-3.png, contact-fixed-off-3.png, contact-fixed-front-0.png, contact-fixed-55.png, contact-fixed-run-play.png and contact-jump.png. The test compares captured pixels in the player before browser compositing.

## Residual Risks

Native checks remain separate from the verified WebGPU reproduction. No native platform result is inferred from Chrome.
