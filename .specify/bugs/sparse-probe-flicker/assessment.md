# Bug assessment — sparse screen probe flicker

- **Slug**: sparse-probe-flicker
- **Created**: 2026-12-15
- **Source**: user report of brief dark flashes, reproduced in a private courtyard and in renderer experiments
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Report

A fixed view of thin geometry flashes between dark and bright states under dynamic global illumination. This violates specification 014's still camera stability requirement.

## Symptom

On Windows Vulkan, a pixel next to the easel varied from 14 to 74 in 18 static camera samples. Disabling GI while retaining AO, shadow settings, reflections, bloom and FXAA reduced the range to 21–22. Replacing the resolved indirect light with a constant while retaining directional visibility also removed this fluctuation.

## Reproduction

Warm the renderer with a still camera and sample the same thin receivers over multiple frames. Compare the range of displayed intensities with dynamic GI active and inactive. Use a self-contained synthetic fixture for regression coverage.

## Suspected Code Paths

Screen probe gather and reprojection in screen_probe_resolve_3d.wesl. The depth test optimization in the experimental Studio copy reproduced the same symptom without changing the affected area.

## Root Cause Hypothesis

One compatible probe supplies both bounds for temporal clipping. Those bounds move with the sample rather than describing the plausible range of lighting on this surface. On the next frame a different lone probe may constrain the same receiver to an incompatible range.

## Proposed Remediation

Treat single contributions as insufficient to bound the history. Retain the current contribution, reject invalid history by depth and normal, and keep the usual response when several probes agree.

## Risks & Considerations

Treating all equal coefficients as insufficient delayed the response to a roof change. Check disocclusion, camera cuts, rapid turns, a moving occluder, and the six-frame roof change requirement. No public controls or serialization change.

## Open Questions

How much of the user-reported flicker is associated with animated reflections rather than still geometry remains unquantified.
