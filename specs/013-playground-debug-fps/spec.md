# Playground debug frame-rate counter

- **Created** 2026-12-07
- **Status** Draft for approval
- **Scope** Local and developer builds of the browser Playground.

## User experience

When a scene is running in a debug Playground build, the existing Play
status badge shows an integer such as “58 FPS.” After the first complete
sampling interval the measurement replaces the loading value. The counter
uses the current play session and clears when Play stops, a project changes,
or the document becomes hidden. It resumes with a fresh sample on return.
The badge remains glanceable on a narrow viewport and does not intercept game input.

The normal release shell and standalone/public game keep their usual screen.
Use an explicit debug option on the Playground frontend build. The diagnostic
shell can pair with the optimized Web Player to measure normal Play performance.

## Measurement and ownership

Count real completed Play scene frames through the Player scene renderer
callback. This reports game-render cadence. Send the aggregate at most twice
per second across the existing origin- and revision-checked preview protocol.
The hot path increments a counter and keeps no per-frame sample history. The
shell requests sampling only in an explicitly debug build and ignores stale
revision measurements and invalid values.

Keep the feature off in the default build. Missing diagnostics from an older
Player leaves the status badge usable. The implementation and troubleshooting
example belong in [Studio Web](../../Editor/Documentation/StudioWeb.md), which
the editor guide and repository documentation already link. Verify the docs
and offline browser documentation snapshot where applicable.

## Acceptance

1. Build debug and release shells. Play a 3D starter in both. The debug shell
   shows FPS from the active scene and the release shell requests no FPS samples.
2. Walk, sprint, jump, turn the camera, and observe a deliberately slowed
   development fixture. The counter follows scene output and updates at most
   twice per second. It adds negligible frame overhead.
3. Stop, re-enter Play, change project, and tab away then back. The counter
   clears stale samples and shows no value while editing.
4. Verify desktop and narrow browser viewports in English and Russian. The
   counter remains readable and does not intercept game input.
5. The proposal uses the existing Studio status badge, type scale, and text
   colors. See the [rendered proposal](proposal.png).
