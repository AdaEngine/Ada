# Restore iPhone presentation cadence in Studio Play

- **Slug** — ios-play-overdraw
- **Fixed** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status**: applied

## Summary

Keep the editor mounted during fullscreen playback, stop work hidden by the
player, and spend the phone's frame budget on the game. Keep the project's
rendering settings, the host's point coordinates and the system's thermal
limits intact.

## Changes

| Area | Files | Behavior |
| --- | --- | --- |
| AdaUI | `FullScreenCoverModifier.swift`, `OffscreenViewport.swift` | Internal opt-in for content that fills the entire cover opaquely. Only a settled, single, full-size cover can suppress backdrop drawing. A preview that already opts out of inactive ticks cancels held input once and suspends the hosted world. Closing reveals the retained preview and resumes updates. |
| Mobile Studio | `MobileEditorPlayScreen.swift`, `AdaEditorPhoneApp.swift`, `EditorAdaScriptProjectRuntimeView.swift` | Only iPhone fullscreen Play with Core3D and platform-default rendering requests a perspective budget. The embedded preview and exported games receive no such settings. |
| Host window | `WindowGroup.swift`, `CameraComponent.swift`, `CameraPlugin.swift` | The UI window requests direct native presentation on the phone. Other cameras, including offscreen 2D effects, retain the global upscaling preference. Existing drawable, viewport, format and compositing checks still apply. |
| Scene views | `SceneViewCoordinator.swift` | Cap the texture density for ordinary live perspective cameras, set the texture's scale with its dimensions, and keep the layout and clip in the original window coordinate system. Publish one ready image per tick with up to two pending. |
| Mesh submission | `Model3DPlugin.swift` | Permit a plain opaque forward draw to sample a normal map inside a geometry group. Keep the backend checks, draw order, per-draw bindings, and exclusions for complex materials and other passes. |

The viewport checks the actual camera set between simulation updates.
Orthographic, mixed, pixel-perfect, temporal, foveated or post-effect cameras
take the native path. Instance cameras and level changes participate.
A ready image is published before a density change. When switching back to
perspective, allow two native presentations before shrinking the pool. This
prevents an intermittent 2D layer from repeatedly discarding every finished
image. Layout before asynchronous startup waits for camera setup before
allocating the first ring.

## Regression tests

- `PresentationTransitionTests` covers transitions, transparency, small covers,
  actual backdrop texture reads, single touch cancellation and input recovery.
- `OffscreenViewportTests` checks the far corner and the full 3× clip.
- `SceneViewTests` checks queued and latest-ready presentation with reversed
  completion order, startup allocation, target sizes, camera switches and
  publication progress while a second camera changes every tick.
- `WindowGroupFramePacingTests` and `MobileFramePacingTests` cover window
  isolation, device limits, opt-in and explicit project settings.
- `Model3DGroupingTests` covers eligibility and the conservative material
  exceptions. The on-device encoder comparison checks actual submission.

## Local verification

See [verification](test.md) for the controls, hardware, sampling windows and
limitations. Device instrumentation is confined to a separate signed QA
application. There are no test commands or counters in Studio.

## Deviations from assessment

The first density experiment modified the view environment and cropped a
3× drawable. The final implementation leaves AdaUI's display scale alone.
The camera policy moved into the coordinator after review found that an
entry-scene scan could miss nested cameras and scene navigation. The host
preference is now camera-local. Upstream #362 supplied the ECS import fix
needed by the original baseline. The pinned SAGA and Mado sources are
unchanged.

## Findings from the longer run

The control already contains #362. A separate change to `Query.swift`
addresses the cursor work found in the CPU profile. The end of a chunk and
the end of its archetype each reinitialized target state. A two-chunk
iteration built five states. Defer one refresh until another live chunk
needs a binding. `QueryCursorStateTests` checks the exact row IDs, bindings,
and setup counts for single-row and multi-chunk traversal.

Nine restarts on the phone revealed retained memory after closing Play.
The same project in a headless Mac test kept the world, camera and texture
alive after four updates. A reverse reference tree connected an expired
script context to a strong world reference through its dynamic access.
`AnnotatedGravityWorldContext.swift` now releases both dynamic and exclusive
access at the end of the callback, while keeping late operations invalid.
`AdaScriptWorldLifetimeTests` checks both variants with a live script
module retaining an expired handle.

## Follow-up

Monitor the interval between a scheduled game image and its publication
when changing queue depth. A steadier cadence can cost an extra display
interval. The phone's thermal limit can still reduce the display rate under
sustained load.
