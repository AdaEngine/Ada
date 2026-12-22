# Browser frame pacing fix

`BrowserFrameLoop` now uses the existing `ApplicationFramePacing` limit when
it receives an animation-frame timestamp. The frame deadline advances on the
configured interval so a 60 Hz app can run at a consistent average rate on a
144 Hz display. Timestamp tolerance covers browser rounding. Long stalls and
changed limits reset the deadline. App-world updates remain serialized.

The baseline replay failed its existing-limit assertion at 126.3 main-world
updates per second. It used the real browser Player, the starter scene, held
movement keys and pointer orbit. The local browser test logs and frame-timing
samples are under `.build-tools/playground-starter-preview/`.

The local comparison copy with merged floor markings and disabled sun shadows
is a temporary playtest aid. It is separate from the browser fix and the
original project.
