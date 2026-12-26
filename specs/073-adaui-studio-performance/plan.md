# Implementation plan for AdaUI and Studio responsiveness

**Branch** `codex/adaui-studio-performance` · **2026-12-26** · [Approved specification](spec.md)

## Summary

Measure the time from an input to an applied change, and from file open to a usable scene. Start with the narrowest owner that can avoid repeated work without changing a result. Compare identical inputs on the same host. Group measurements by workload so a fast model update cannot mask a slow frame.

## Technical context

Swift 6.2 language mode, SwiftPM, Windows Swift 6.3.1, Swift Testing, AdaUI, AdaEditor and existing engine services. Windows desktop is the first runtime. The shared code also targets Apple and Linux hosts and the existing shared web build. No new dependency or project format. Use the existing native renderer, production quality, scaling and scheduling.

## Constitution check

The user approved the English specification on 2026-12-26. The accepted UI and interaction design is unchanged. Before and after planning, the same gates apply. Run the contribution runner, record behavioral failures and passing reruns on real paths, check examples and review the final diff independently. Keep unreproduced symptoms and unavailable checks explicit. The offscreen-row regression has its own [assessment](../../.specify/bugs/offscreen-row-stalls/assessment.md).

## Project structure and phases

1. **Baseline**. Run the existing AdaUI and Studio suites and add focused Swift Testing workloads under `Tests/AdaUITests` and `Editor/Tests/AdaEditorTests`. Capture elapsed distributions, actual work counts, long events, camera and environment. Follow [quickstart](quickstart.md) for paired captures.
2. **Panels and layout, FR-1/4/5**. Inspect measurement and placement in `Sources/AdaUI/DSL` and panel sizing in `Editor/Sources/AdaEditor/UI/Editor`. Avoid child probes where a proposal already determines both dimensions. Preserve intrinsic and animated paths and keep measurement storage bounded. Correct lazy viewport behavior on filtering. Track actual mouse or touch translation through the final release.
3. **Animator, FR-2/4/5**. Keep row geometry and channel data together in `Editor/Sources/AdaEditor/Animation`. Reuse them only for the corresponding model inputs. Restrict key queries and selection to the requested row and time interval. Remove duplicate preview preparation and pose updates where verified with real clips, including imported and authored modes.
4. **Scene, FR-3/4/5**. Trace opening, progressive loading, selection, live drag, commit and history in `Editor/Sources/AdaEditor`. Share already prepared results and avoid processing unrelated entity blocks. Preserve guarded loading, original source, formatting and edit revisions. Change shared engine code only with evidence from these paths.
5. **Verification**. Compare three matched runs of each measured workload against [acceptance criteria](spec.md#success-criteria). Validate the Windows display and distinguish CPU from presentation. Check errors, replacement, cancellation, retained memory and other available platforms. Record limitations. Update [Studio scene loading](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioSceneLoading.md) and [animation authoring](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAnimationAuthoring.md) in the existing [DocC navigation](../../Sources/AdaEngine/AdaEngine.docc/AdaEngine.md). Exercise the documented edits, DocC links and offline documentation. Run the required profiles, converge and request independent review.

## Supporting documents

[Research](research.md) · [Data and ownership](data-model.md) · [Behavior and timing](contracts/performance.md) · [Tasks](tasks.md)
