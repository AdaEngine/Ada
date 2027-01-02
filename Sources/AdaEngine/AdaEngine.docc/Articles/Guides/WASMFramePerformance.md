# Measuring frame rates in Swift WebAssembly games

Try a 2D swarm and a 3D turbine in a browser. Use the same input route to see whether a change brings more frames to the canvas or makes slow frames less frequent.

## Export and play

Use the repository's Swift 6.3.2 toolchain, matching WASM SDK and Node.js. On Windows run the export in the Ubuntu worker described in <doc:EngineTooling>. Start at the repository root and use fresh output directories for different builds.

```sh
export ADAENGINE_WEB_EXPORT=1 BUILD_WASM=1
swift package --disable-sandbox --scratch-path .build-tools/showcase-host \
  --allow-writing-to-package-directory --allow-network-connections all \
  export-web --product WASMShowcase --output .build-tools/showcase \
  --scratch-path .build-tools/showcase-wasm --swift-sdk swift-6.3.2-RELEASE_wasm --release
node Benchmarks/WASM/prepare.mjs .build-tools/showcase
python3 Tools/Windows/serve_web.py --directory .build-tools/showcase --port 8787
```

Open [Firefly Current](http://127.0.0.1:8787/?scene=fireflies) or [Orbital Foundry](http://127.0.0.1:8787/?scene=foundry) in a browser with hardware WebGPU. The server sets the isolation headers for WASM. After export the demos work offline.

- Move the pointer to steer the fireflies or orbit the turbine. Click the canvas to send a wave through the scene.
- Press **1** or **2** to change scenes, **S** to change load, **R** to reset the animation and **H** to hide or restore the display.
- Firefly Current animates 10,000 or 50,000 sprites in two translucent [ordered runs](doc:EngineSpriteInstancing#Ordered-sprite-runs). Orbital Foundry animates 1,024 or 4,096 metal tiles with a moving camera and directional shadows.
- Add `&auto=1` for repeatable input, `&stress=1` for the larger load or `&cap=30` or `&cap=60` to check an explicit frame limit. For a still image only, add `&auto=1&time=2.5` to sample 2.5 seconds into the route.

For a similar 2D effect in your game, group centered, axis-aligned sprites by texture and depth in painter order. On WASM, an instanced draw list made entirely of sprite runs shares four texture coordinates and one depth across each group. Each sprite then needs only its center, dimensions and tint (32 bytes). Mixing in individual sprites keeps the general 96-byte layout for the list. Keep the existing order when transparency matters.

For repeated 3D geometry, Orbital Foundry uses one `Mesh3DInstancesComponent` for the moving tiles. Keep each tile's ID stable as it moves. With strictly increasing IDs and unchanged colors, the engine can reuse the previous frame's array for motion history. Reordering or recoloring placements still works. The engine then matches previous transforms by ID. Within each pass, consecutive visible placements at the same level of detail reuse the mesh part and material selection. The engine still tests visibility and writes a transform and tint for each placement.

## Replay a workload

Use Node.js with `playwright-core` available, or point `SAGA_PLAYWRIGHT` to its absolute package directory. Set `SAGA_CHROMIUM` to a hardware-accelerated Chromium executable. In a separate terminal, keep the server running and the machine idle.

```sh
node --test Benchmarks/WASM/metrics.test.mjs
node --test Benchmarks/WASM/browser.test.mjs
WASM_WORKLOAD=fireflies-standard node Benchmarks/WASM/run.mjs .build-tools/sample http://127.0.0.1:8787/
WASM_WORKLOAD=foundry-stress node Benchmarks/WASM/run.mjs .build-tools/tiles http://127.0.0.1:8787/
```

Omit `WASM_WORKLOAD` to run all four loads. To compare two engine revisions, export **identical scene, HUD and sampling code** against each one. Serve the baseline on port 8788 and the candidate on port 8787. Record the GPU model and driver in `WASM_DRIVER` and the engine and dependency revisions in `WASM_REVISIONS`. Use a new results directory for each comparison.

```sh
node Benchmarks/WASM/verify.mjs .build-tools/verification http://127.0.0.1:8788/ http://127.0.0.1:8787/
node Benchmarks/WASM/run.mjs .build-tools/comparison http://127.0.0.1:8788/ http://127.0.0.1:8787/
```

The verification command uses Chromium to compare GPU readbacks at a fixed time, check pointer and keyboard input, test the two frame limits and exercise canvas removal and restoration. It drives the visibility handler with a synthetic event because headless Chromium can keep focus when minimized. Keep these probes separate from the timed run.

The driver alternates build order in three pairs per workload. Each page warms up for five seconds and samples at least 30 seconds at 1920 × 1080 with a device scale of one. A hidden tab, a canvas resize, a missing completion or a device error invalidates the run. Check the images at matching times, draw counts and input response separately from timing.

## Read the results

Each JSON file contains completion timestamps, elapsed time, frame count, FPS, interval percentiles and intervals longer than 50 ms. The summary gives medians and ranges. At 120 FPS the average frame budget is 8.33 ms. If the 95th percentile is 14 ms, at least 95% of observed intervals took at most 14 ms.

The counter advances after the GPU finishes copying the rendered image to the game canvas. The compositor may display fewer images. Compare this rate with simulation updates and browser animation callbacks (`rafHz`). A 60 Hz session cannot demonstrate 120 displayed frames per second. Near that limit, compare slow-frame intervals and try the stress load. Treat gains smaller than the spread of repeated baseline runs as inconclusive.
