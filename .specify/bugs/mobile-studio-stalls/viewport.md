# Viewport concurrency assessment

- **Slug**: mobile-studio-stalls
- **Source**: full Editor regression run, isolated standalone viewport tests and Thread Sanitizer
- **Result**: in-contract

The existing frame ownership rule in [pipelined rendering, G4](../../../Documentation/Designs/pipelined-rendering.md) requires scene changes, resizing and shutdown to respect outstanding rendering work. The standalone fallback also allows one active update. These invariants matter when a user changes tabs, closes the preview or changes layout while an asynchronous frame runs.

The first full Editor run that passed the ACP fixtures hit a sparse entity location assertion during EditorWorkbenchSplitTests.retainedScenePresentation. The visibility system was enumerating entities while the UI was closing the second scene. The crash was intermittent. Six isolated runs of codeAndScene and retainedScenePresentation succeeded on both the candidate and the original revision.

Running those tests plus EditorFoldableTests.adaptiveContainerKeepsOneRuntimeAcrossLayoutChanges with Thread Sanitizer diagnosed five conflicting accesses. The UI read editing quality before checking for an active update, requested pointer release from the live resource table, and reapplied an edit camera on disappearance while systems were using the world. The camera path modified both resources and archetypes. The sanitizer demonstrates real races independently of the precise interleaving behind the earlier assertion.

Keep the last completed texture visible. Defer changes to a busy standalone viewport until the update completes, preserve input and pointer ownership, and perform editor detachment at an existing world access boundary. A stale detach must not clear a newly connected viewport. Test with an explicitly suspended frame and rerun the same Thread Sanitizer scenarios.

The separate layout timing assertion also failed on unmodified main in one of 16 fresh processes. All 16 isolated runs on the initial candidate passed. Under Thread Sanitizer and concurrent builds, the later candidate missed at least one callback in each of four fresh processes. No additional race was reported in these runs.

The callback runs before the frame has finished. A fixed delay after it does not ensure the previous frame has released its world. A standalone surface deliberately declines additional ticks while busy. The test now obtains the counter at a world access boundary before making its single request. It keeps the original iteration bound, runtime identity, camera and update assertions. It also checks the actual layout and exact update count when the frame has finished. All four fresh processes then passed for both camera modes.

Queuing all keys until the end of the frame exposed an ordering error in the first fix. Pressing Enter on a focused overlay button and immediately leaving it with Tab lost the activation and forwarded Enter to the game. The overlay window belongs to the main actor. Keep a weak reference from setup, handle focus and activation there in arrival order, and defer only the remaining gameplay events. This also keeps Tab handling out of the busy ECS resource table. The focused activation test reproduced both failures and passed after the routing change.
