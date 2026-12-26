# Play the throwing room in a WebXR browser

[Export and play WebXRRoom](https://docs.adaengine.org/adaengine/webxrroom/).

To exercise a local export with synthetic headset input, serve the bundle on loopback and run `node script/webxr_room_smoke.mjs http://127.0.0.1:8475/` from the engine root. Set `SAGA_CHROMIUM` to a WebGPU-capable Chrome executable and `SAGA_PLAYWRIGHT` to a local playwright-core package if it is outside the module search path. The test reads back two texture layers and compares cube motion and reset for controller and hand input. It writes captures to `.build-tools/webxr-captures`. Test a real headset separately.
