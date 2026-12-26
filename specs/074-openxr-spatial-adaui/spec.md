# Spatial AdaUI for OpenXR games

Improvement to [OpenXR](../059-openxr-vr/spec.md), [Studio export](../061-studio-openxr/spec.md) and [world-space AdaUI](../057-scene-spatial-ui/spec.md) on Windows and standalone Android.

## User Scenarios & Testing

1. A Swift author adds a metre-sized AdaUI panel to OpenXRRoom. The player aims either controller at Reset and clicks with the trigger. Reset runs once on release inside. Squeeze still moves cubes. Dragging off the button cancels the click.
2. With optical hands available, the player pinches a nearby button and releases. A hand operating UI cannot also grab a cube. The other side remains independent. Controller-only runtimes keep working.
3. A Studio author exports an existing world-space UIComponent, including bound AdaScript content, and sees the same panel and actions in both eyes. No additional Studio control is needed.

## Requirements

- FR-01. Use the existing Swift SpatialView and Attachment declarations and retained scene panel sources in one session per OpenXRHost. Keep existing host calls source-compatible. Mount only once and stop on all exits.
- FR-02. Use the shared head pose and one update per stereo pair. Preserve the authored transform, billboard, depth, visibility, clipping and point mapping. Draw into both eye targets. Motion alone must not redraw panel content.
- FR-03. Route controller aim plus trigger and tracked fingertip pinch through the shared spatial capture rules before gameplay picking. Preserve grip and fist grabs away from controls. Never click through an occluder or reassign a captured press to another target.
- FR-04. Cancel on invalid tracking, source change, hidden or removed target, loss of focus, recenter or shutdown. Require release before a new press after interruption. Never persist pose history.

## Design and boundaries

AdaOpenXR owns input conversion and lifecycle. AdaEngine owns SpatialSession and scene sources. AdaUI and AdaSpatial retain rendering and hit testing. Reuse the camera render path to preserve depth and avoid maintaining a separate compositor quad path. No platform types enter shared UI. No new editor layout, file format, OS keyboard, gaze tracking or network service. Preserve ordinary desktop, phone and visionOS behavior.

## Success Criteria

- SC-01. Exercise both sides, trigger thresholds and pinch, release inside and outside, obstruction, concurrent grabs and every cancellation path. Each valid release invokes one command. Cancellation invokes none.
- SC-02. Verify one simulation and one UI update per pair, two eye draws, retained state across motion and no lingering captures on exit. Verify an existing scene component and a Swift attachment.
- SC-03. Build the Windows example and Android profiles. Record synthetic, GPU and actual SteamVR, Quest and PICO checks separately. Report unavailable hardware explicitly.

## User documentation

Extend Sources/AdaEngine/AdaEngine.docc/Articles/Guides/OpenXRVR.md with the runnable OpenXRRoom panel, controls, scene setup and limitations. Check navigation from AdaEngine.md, StudioAndroid.md and the offline guide. Run DocC and the guide checks.
