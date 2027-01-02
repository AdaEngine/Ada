# WebGPU particle stages and frame pacing

[Assessment](assessment.md) · [Browser evidence](test.md)

## Changes

- Added the two multiple-target combinations selected by `Particles3DRenderNode` to the AdaCorePipelines shader export. The base variant remains available for a color-only pass.
- Enabled the existing two-slot limit on the browser SAGA window. `CreateWindowSurfaces` awaits capacity before obtaining a drawable. `pacePendingPresentation()` returns immediately with fewer than two outstanding copies and uses the existing presentation completion and window retirement notifications otherwise.
- Added a manifest check to the browser golden-frame script. Bundles containing the Core3D particle shader must contain vertex and fragment stages for all three layouts, even when the smoke scene has no active particles.

## Scope

The changes use the existing SAGA interface and window lifecycle. The web build continues to run the simulation and render world serially. No delay or frame cap is added to the application clock.

## Verification

The repro used a Swift game built for WASI with the release configuration and Chrome's hardware WebGPU adapter. See [the captured observations](test.md). The repository-wide validation commands were not run for this change.
