# Choose 3D editing quality

Control how much detail Studio renders while you navigate a 3D scene.

Open **Settings → General → Graphics** on Windows or macOS. Choose **Auto**, set **Target FPS**
to **60**, and click **Apply**. The preference applies to editing views on this computer,
including projects you open later. It does not modify the scene, 2D views, Play or exports.
Closing Settings without applying discards the new choice.

## Choose a mode

| Mode | Linear resolution | Behavior |
|---|---|---|
| Auto | 50–100% | Targets 60, 90 or 120 FPS while moving and restores full resolution at rest. |
| Performance | 50–75% | Targets 120 FPS and keeps a reduced image when stopped. |
| Balanced | 75–100% | Aims for 60–90 FPS and restores native resolution at rest. |
| Cinematic | 100% | Keeps native resolution throughout the move. |

The target picker is active only in Auto. Switching modes retains your last Auto target.
These numbers describe a rendering budget. The display, processor, graphics card and project
all affect actual frame rates. Halving each dimension reduces the pixel count to a quarter.
It has little effect on work such as simulation, asset decoding or processing editor input.

## Compare a moving and a still image

Fly over a detailed area such as the river bank in Storm Pass. Let the camera settle, then
choose **Cinematic** and click **Apply**. Check a distant silhouette and select a nearby object.
Selection and handles should remain aligned with the same geometry. For a useful comparison
keep the window size and camera fixed. Compare with Play at matching camera and scene time.

Previews that support progressive detail can show a coarse surface before finer geometry
and texture levels arrive. The first import can take longer while Studio builds a local
cache. In Storm Pass nearby grass is generated in patches. New patches can take several
frames to fill in after a camera jump. Wait for detail to settle before comparing stills.
Assets without compatible detail levels keep their existing rendering path.

For measured frame intervals and Windows presentation limits, see <doc:StudioWindowsPerformance>.
