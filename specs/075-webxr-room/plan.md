# WebXRRoom implementation plan

## Context and constitution

Approved revision 48ad1715. Follow the [spec](spec.md), the contributor workflow and the SAGA browser boundary. Keep native loaders isolated. All changes stay in this topic worktree and its sibling SAGA checkout. No Studio UI or external deployment.

## Design

1. Use production Node tests for the exported host. Negotiate XR only in WebXRRoom. Keep preview and session ownership exclusive. Sample the live frame into numeric transforms and immediately present the most recent complete pair in the browser callback. At most one asynchronous Swift update may run. Reset invalidates outstanding work.
2. Share existing room, input state and AdaUI through the Swift package. Select a browser host for WASI. Reuse camera-based rendering, tracking conversion, trigger, pinch and cancellation. Simulate once and render the other eye through the render subworld. Scope presentation to the same SAGA device through an optional host hook. Stage completed images independently of the borrowed projection textures.
3. Package runtime assets via export-web. Deliver Sources/AdaEngine/AdaEngine.docc/Articles/Guides/WebXRRoom.md, AdaEngine.md and OpenXRVR.md navigation. Validate actual build instructions, guide links and offline navigation.

## Validation

Record Red, Green and Refactor for feature detection, projection, session lifetime and input. Run Node and Swift Testing, WASI export in WSL, desktop browser pixels, native OpenXRRoom build, normal web regression, GPU checks and DocC. Verify controller throws and reset, optical hands, occlusion, focus and exit twice in Quest 3 where available. Record PICO separately. Converge, run contribution gates and seek independent review. Missing hardware remains blocked.
