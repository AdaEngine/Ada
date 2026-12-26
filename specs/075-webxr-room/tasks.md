# WebXRRoom tasks

## Setup and foundations
- [x] T001 [US1] Record Red with Node tests in Plugins/AdaWebExportPlugin/Tests/webxr-room.test.mjs for the real browser driver and fallback. Register exact scope.
- [x] T002 [US1] Add opt-in WebXRRoom to Package.swift and Plugins/AdaWebExportPlugin/AdaWebExportPlugin.swift. Add compatible presentation to sibling SAGA web/webgpu.mjs and Sources/AdaRender/Backends/SAGA/SAGAWebXR.swift.

## User stories
- [x] T003 [US1] Implement exclusive frame scheduling, eye targets and preview in Plugins/AdaWebExportPlugin/Runtime/webxr-room.mjs and Sources/AdaOpenXR/WebXRHost.swift. Exercise stereo pair tests.
- [x] T004 [US2] Share Sources/OpenXRRoom/OpenXRRoom.swift, Sources/AdaOpenXR/OpenXRInput.swift and OpenXRHands.swift. Map poses, squeeze, trigger, velocity and joints through WebXRFrame.swift and test release and cancellation.
- [x] T005 [US3] Test session teardown, source and space loss, interruption and retry in the browser driver. Record Green and Refactor.

## Validation
- [ ] T006 Export WebXRRoom, serve and inspect browser pixels. Verify headset cycles, ordinary export, native OpenXRRoom, Swift and GPU regressions.
- [x] T007 Deliver Sources/AdaEngine/AdaEngine.docc/Articles/Guides/WebXRRoom.md, AdaEngine.md and OpenXRVR.md navigation. Verify examples, DocC and guide checks.
- [ ] T008 Converge, run contribution review checks, seek independent review, resolve findings and verify done.


## Evidence

- T001 through T005. Nine Node tests pass, including the SwiftPM product boundary, adapter selection, short trigger taps, loss during in-flight work, eye labels and order, layer coordinates, complete pair staging, hand joints and velocity. The Red, Green and Refactor logs are in the local contribution task.
- T006. Swift 6.3.2 WASM exported WebXRRoom and the ordinary AdaWebPlayer in Ubuntu under WSL. Windows Chrome rendered the preview. The [browser smoke test](../../script/webxr_room_smoke.mjs) used a real WebGPU device with simulated WebXR tracking and two texture layers. It checked refusal, both eyes, grab and move, release outside, trigger and hand reset, exit and re-entry for standing and seated heights. Windows OpenXRRoom built with Swift 6.3.1 and MSVC 14.44. The 16 focused Swift tests passed. Physical Quest and PICO checks and full GPU validation remain outstanding.
- T007. DocC generated the WebXRRoom article with an existing AdaEngine symbol graph. Inventory and offline checks passed for 94 classifications and 72 offline guides.
- T008. Independent review identified four functional findings. All four were addressed and rechecked. The full contribution profile remains blocked. Its default Windows toolchain used MSVC 14.52 with incompatible Clang, and the general Swift test invocation failed. Direct strict lint passed after formatting corrections.
