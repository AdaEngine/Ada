# Implementation Plan

Use existing desktop AdaUI scene hierarchy, inspector, Terrain dock, Cinematic and particle authoring. Keep ordinary projects independent of the private preview. Share serializable timed channels and stable bindings with the player. Preserve existing documents and avoid deserializing the entire scene on every seek. Bind the private renderer to scene values and terrain assets. Migrate from a checked backup into a staged copy, compare baseline and output, then install into the private project only when safe.

## Dependencies and validation

T001 protects the editable project. T002 establishes timeline and preview data for T003 and T005. T004 establishes terrain and layers for T005. T006 depends on all prior slices. Verify with Swift Testing, real scene serialization, production preview, layer strokes, animation sampling and the Windows native player. Compare camera paths and cut samples, save/reopen, stale references, cancellation, privacy and cross-platform behavior. Review visual states and document unavailable checks. Keep private assets separate.

## User documentation

Publish SceneAuthoring3D.md in the Studio DocC articles and link AdaEngine.md, Terrain and EngineParticles3D. Regenerate offline guides, validate the example, update private README, run DocC and independent review.
