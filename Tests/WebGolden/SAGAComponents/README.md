# SAGA components smoke scene

One scene that loads every component the Web Player supports without an asset, using the payload the browser's
**Add component** menu inserts (copied from `Editor/WebUI/assets/agent-contract.json`). Loading it proves that no
component in `StudioRuntimeCapabilities.components` is missing a Player decoder: an unsupported one fails the scene with
"Unsupported Web Player component". Components that need an asset (3D model, audio, tile map) are covered by their own
fixtures and tests. A red spot light shines on a white wall so the frame also shows the spot light cone.

1. Export the web player and pack this project into it, as described in the
   [3D smoke scene README](../SAGASmoke/README.md).
2. Run `node script/web_golden_saga.mjs <bundle> --components`. It requires a presented frame without page errors and a
   red-dominant disc on the wall, and no red-dominant pixels in the frame's lower-left and lower-right corners.
   Pass `--actual=<path.png>` to save the captured frame.
3. When a component is added to the supported set, regenerate `Main.ascn` from the contract (write the 64-bit `collisionBitMask` as a JSON number, not the decimal string the contract uses for tools) and run the check again.
