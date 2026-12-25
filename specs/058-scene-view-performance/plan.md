# Scene View performance implementation plan

## Context and constitution
Approved revision 604d6d99. Preserve the editable scene and existing Play on Windows Vulkan and macOS Metal. Swift 6.2, AdaUI, Swift Testing. Baseline the unmodified optimized Studio on an isolated project, retain a project backup, and leave the open Debug window untouched. Compare warm foreground runs and cold loads separately.

## Ownership and behavior
1. FR-001–003. General > Graphics uses localized shared controls and Apply. Publish an editing-only policy to the existing SceneViewFrameReuse path. Extend the existing 1.6 MP navigation heuristic with per-view discrete sizes and completed-frame timing. Keep logical camera dimensions independent of texture size. Preserve the legacy path for other clients.
2. FR-004–006. Use bounded, revision-keyed CPU work and immutable render uploads. Cache derived levels outside authored assets. Prioritize visible coarse coverage, preserve authored levels, discard obsolete jobs and reevaluate only affected revisions. Use project-owned generation for Storm Pass spatial batches and vegetation with reusable engine facilities. Retain the original path for unsupported content and playback.
3. FR-007. Collect fresh-frame publication and presentation intervals separately, validate camera motion, monitor cache and queue pressure and report missing metrics.

## Validation and guide
SC-001–003 require focused Red, Green and Refactor, editor settings and real asset tests, matched stills, foreground Vulkan and Metal runs, navigation traces, GPU and benchmark suites, DocC generation, contribution validation, convergence and independent review. Publish Sources/AdaEngine/AdaEngine.docc/Articles/Studio/SceneViewQuality.md through AdaEngine.md and StudioWindowsPerformance.md. Verify the approved Auto 60 to Cinematic flow with and without a loaded project.
