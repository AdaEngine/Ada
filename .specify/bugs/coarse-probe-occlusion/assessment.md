# Bug assessment — false probe occlusion on coarse open meshes

- **Slug**: coarse-probe-occlusion
- **Created**: 2026-12-15
- **Source**: local Atrio comparison, user report of intermittent dark areas
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Report

Windows Vulkan at 1920 × 1080 shows dark bands on the open faces of courtyard columns with dynamic GI. Retain the full quality settings and the 60 FPS target.

## Symptom

Bright columns turn black over part of their width. This is distinct from the still unconfirmed transient flashes during motion.

## Reproduction

Run the daylight entrance camera and inspect the nearest columns. Capture a control without GI. In a diagnostic shader, mark the blocked branch of the screen probe trace in red. The affected faces take this branch. Removing the near test removes the bands.

## Suspected Code Paths

The mesh field builder, scene field composition and facesNearSurface in global_illumination_trace_3d.wgsl.

## Root Cause Hypothesis

Open geometry gets thickness from its coarse local grid and from composition into the scene field. One voxel from a surface can still be inside the receiver. A negative sample alone does not demonstrate a second surface.

## Proposed Remediation

Test the outgoing distance along the receiver normal before rejecting the probe. Preserve checks for a nearby blocker. Reuse the origin across directions where possible.

## Risks & Considerations

Verify sky visibility on an exposed wall as well as a closed room and a sphere touching a thin slab. Validate GPU time and native images independently.

## Open Questions

Short-lived flashes need consecutive frames to quantify.
