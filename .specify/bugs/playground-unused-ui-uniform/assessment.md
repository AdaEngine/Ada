# Playground uploads UI projection data without UI draws

- **Result**: in-contract
- **Reported** 2026-12-07

## Expected behavior

Playing the bundled third-person starter should avoid GPU work for UI draws
that the render node does not encode. Normal UI, glass, pixel-perfect scene
presentation, and the published view projection must continue to work.

## Reproduction

Run the starter in an actual WebGPU browser and hold a movement key. Record
buffer creation, upload bytes, and draw bindings on the player's GPU host.
After warm-up there is about one new 192-byte buffer per submitted canvas
frame. The payload is two equal orthographic matrices and an identity view
matrix. Sampled buffers are never bound to a render draw. The first candidate
deferred the UI pass upload and still reproduced 25 unused uploads. The
centered orthographic projection identifies the window's 2D scene camera.
`Main2DRenderNode` calls `setVertexBuffer` with the uniform value even when
it only clears the target. That overload makes an immediate transient GPU
buffer through `setVertexBytes`.

An independent review identified a second cost in the empty UI path.
It commits an empty SAGA command buffer with no listeners. Under WebGPU,
that commit waits for ordered GPU retirement before discarding the submission.

At 1191 × 627, a separate local scene with combined grid geometry and disabled
sun shadows submits 53.6–58.3 canvas updates per second across the tested
walk and orbit samples. A 512-pixel sun shadow map submits 37.1–41.6 on the
same geometry. The sample does not establish a steady 60 FPS.

## Proposed remediation

Bind the 2D view uniform only when there are sprites or other transparent 2D
render items to draw. Keep the 2D clear and completion on a clear-only frame.
Keep computing and publishing the UI view projection as before. Defer the
GPU upload until the first matching item opens a UI render pass. Reuse that
buffer when a glass operation splits the pass. Continue to encode and commit
the optional pixel-perfect composition independently of whether a UI item
matches this view. Skip committing when neither the UI pass nor that
composition needs a submission.

## Files likely to change

- Sources/AdaCorePipelines/CorePipelines/RenderNodes2D/Main2DRenderNode.swift
- Sources/AdaUI/Render/UIRenderNode.swift

## Tests to add or update

Use a focused browser regression on the real starter and WebGPU host. Assert
there are no unbound per-frame orthographic projection uploads after warm-up.
Confirm sustained presentation and valid visible output independently. Retain
test and timing evidence in the local contribution runner output.

## Risks and considerations

The view projection resource is public. Keep its update in the old position.
The first pass must bind the constants even when a glass copy comes first.
GPU submissions measure rendering cadence, without proving display scanout.
