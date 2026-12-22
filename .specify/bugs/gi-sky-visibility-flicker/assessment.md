# Sky visibility flickers near a skylight corner

- **Created**: 2026-12-10
- **Source**: GIWalk screenshots and contributor report
- **Severity**: medium
- **Result**: in-contract

With the camera and lights held still, broad patches of the wall change by one displayed level in Sky Visibility. The roof opening aligns exactly across the two supplied captures. About 22% of pixels in a left-wall crop change by one level. The existing outdoor check counts changes over two levels and does not cover this indoor camera.

Reproduce on the junction of the side wall, rear wall and ceiling by the skylight in Hall A. Disable ambient occlusion, settle the GI field and history, and compare consecutive Sky Visibility frames across the wall region. The same light and camera pose should produce stable visibility.

Probe placement and ray directions vary each frame. Near the corner, these variations change the samples reaching the narrow opening. The resolve continuously blends the new estimate and clamps history to the contributing probes. Give the sky coefficient history more weight when reprojection and the current data support it. Preserve rejection for geometry changes and measure response to an opening changing, plus the existing indirect-light and moving-camera paths.

The production scope is the screen-probe resolve. The GPU regression uses the room fixtures and a one-level metric. Changes to probe placement, public settings and lighting behavior are outside the fix.
