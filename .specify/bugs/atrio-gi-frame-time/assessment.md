# Bug assessment — excess work in dynamic lighting

- **Slug**: atrio-gi-frame-time
- **Created**: 2026-12-15
- **Source**: user report and local Windows profiling
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Report
Atrio drops to 8–9 FPS with dynamic lighting. The user requests at least 60 FPS with SOLYARA at the quality of the Unity reference and a comparison with GI off.

## Symptom
A stationary camera in a populated scene with two animated objects consumes much of the frame just scheduling light updates. Keeping the editor visible alongside the game incurs additional work.

## Reproduction
1. Run the private Atrio port in Release Ada Studio 679c192bc on Windows, RTX 4070, 1920 × 1080. Use the daylight courtyard view and leave the animated cat and globe active. Pause the Unity editor.
2. Collect separate per-swapchain PresentMon intervals and a 3500 ms AdaMCP frame capture. Compare the editor visible and minimized. Disable both dynamic illumination and SSGI for the control, retaining CORTAO, PCSS and SSR.
3. With the editor minimized, dynamic illumination took 10.56 ms mean CPU time, including roughly 1.7 ms assigning mesh placements, 3 ms finding changed light regions and 3 ms sorting priority candidates. 6,861 occupied bricks and 78–88 recomposed bricks leave only 40–50 nearest priority slots. The editor and game together dropped to about 10–12 FPS. Local traces live under the sibling Medival-God/.ada/workspace/atrio/Perf directory.

## Suspected Code Paths
- SceneDistanceField3D.assign scans all intersecting window bricks even for sparse selections.
- SurfaceCache3D.plan sorts thousands of candidates for a short prefix. markChanged repeatedly tests overlapping spheres.
- SurfaceCacheResources3D.encode and SceneDistanceField3DViews.update copy mutable collections out of dictionaries before mutating.
- Additional costs remain in viewport presentation, GPU passes and world updates. Profile each separately.

## Root Cause Hypothesis
High confidence in unnecessary CPU work from the per-phase measurements. Full-frame costs require follow-up measurements after each fix.

## Proposed Remediation
Keep the existing 013/014 rendering contract. Bound selection work by the chosen prefix, index spatial changes, reuse state in place and preserve exact dirty regions, budgets, view isolation and wrapping. Compare actual GPU and CPU traces before changing further paths. No decrease in image resolution, no disabled effects in the production profile.

## Risks & Considerations
Validate nearest-first ordering, ties, reassignment, deferred refresh and lighting history. GPU timing and achieved display FPS must be verified independently.

