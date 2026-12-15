# Bug assessment — redundant shading behind opaque contact depth

- **Slug**: hidden-fragment-cost
- **Created**: 2026-12-15
- **Source**: user-reported frame drops and Windows Vulkan measurements
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Report
The 1080p Atrio orbit intermittently fails the requested 60 FPS floor with SOLYARA. The main fragment pass shades surfaces even where a nearer opaque caster was already drawn into the same camera contact prepass.

## Symptom
The 52 s reference orbit dips to 58 displayed FPS. Main shading costs 3.63 ms median in a separate timestamp capture. Rejecting hidden samples before shading reduced it to 2.87 ms in an experiment, but using all prepass pixels could remove visible fragments near masked or parallax surfaces.

## Reproduction
Use an overlapping scene with contact shadows and expensive GI. Compare matched frames, command timing and rolling one-second displayed frame counts. Exercise opaque and alpha-tested foreground geometry separately.

## Suspected Code Paths
ContactDepth3DPipeline, directional_shadow_3d and flat3d. The main pass currently reads the contact texture for shadow rays only.

## Root Cause Hypothesis
Material grouping, fragment discard and multiple full shading layers make overdraw expensive. There is no distinction between reliable opaque depth and depth from a potentially different alpha evaluation.

## Proposed Remediation
Distinguish standard opaque contact depths from other depths without adding memory. Decode the same positive depths for shadow rays. Reject only fragments behind a known opaque surface of a matching full viewport. Keep existing shading on all other paths.

## Risks & Considerations
Sub-viewports, precision, masked surfaces, front-face conventions, sample counts, camera jitter, and alternate shader templates must preserve visibility. No new settings, assets or public API.

## Open Questions
Quantify impact on the slowest frames separately from median shader time.
