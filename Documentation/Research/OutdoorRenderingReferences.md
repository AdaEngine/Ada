# Outdoor rendering references

Snapshot 2026-12-23. [Proposed decisions](../ArchitectureDecisions/README.md#outdoor-rendering-proposals).

Start with the alpine valley, Zephyr and the indirect-light room. The first reveals loss of distance contrast,
the second isolates blade motion, and the third separates direct light from bounce. Run one scene at a time.
The [catalogue template](OutdoorRenderingReferences.html) is served from the prepared directory below.

## Eight open-source scenes

The first seven examples use [Three.js r188, MIT](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/LICENSE).
Their scene geometry and textures are generated in code. The last uses its own locked Three.js dependency.
Each title links to the exact source revision. Each row describes an experiment, not a result for AdaEngine.

| Scene | Starting view and one change | Inspect | ADR |
| --- | --- | --- | --- |
| 01 [Alpine valley](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgpu_custom_fog.html) | Seed 1, eye (−50, 88, 230), aim (0, 5, −120), vertical FOV 45°, sun elevation 11°, azimuth 150°, exposure 0.62. Set haze from 0.0012 to 0 without moving the fog band. | Ridge separation and the boundary of the 500,000-tree population. Repeat separately with the forest cull range. | [0034](../ArchitectureDecisions/0034-outdoor-lighting-calibration.md), [0039](../ArchitectureDecisions/0039-vegetation-lod.md), [0040](../ArchitectureDecisions/0040-terrain-cover-variation.md) |
| 02 [Sky at sunset](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgl_shaders_sky.html) | Earth, eye (0, 100, 2000), FOV 60°, azimuth −150°, exposure 0.05. Change elevation from 3° to 35°. | Horizon hue, sun disc and sphere reflection at fixed exposure | [0034](../ArchitectureDecisions/0034-outdoor-lighting-calibration.md), [0042](../ArchitectureDecisions/0042-outdoor-environment-presets.md) |
| 03 [Height fog](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgpu_fog_height.html) | Eye (20, 10, 25), FOV 45°, height 2. Compare density 0.04 with 0.01. | Contrast between rows and attenuation along a column. Density units are shader-specific. | [0034](../ArchitectureDecisions/0034-outdoor-lighting-calibration.md) |
| 04 [Cascade shadows](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgl_shadowmap_csm.html) | Eye (60, 60, 0), FOV 70°, four cascades, practical splits. Toggle fade on the same page. | Transition bands and contact shadows. Box heights change on reload. | [0034](../ArchitectureDecisions/0034-outdoor-lighting-calibration.md), [0039](../ArchitectureDecisions/0039-vegetation-lod.md) |
| 05 [Volume cloud](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgl_volume_cloud.html) | Eye (0, 0, 1.5), FOV 60°, threshold 0.25, opacity 0.25. Compare 100 and 50 steps. | Density, edge noise and motion. No ground receiver here. | [0038](../ArchitectureDecisions/0038-cloud-shadows.md) |
| 06 [Heightfield](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgl_geometry_terrain.html) | Eye (100, 800, −800). Start with the pointer centred. Approach the same ridge. | Silhouette and loss of slope detail. This is a generated heightfield, not a layered terrain material. | [0040](../ArchitectureDecisions/0040-terrain-cover-variation.md) |
| 07 [Indirect light](https://github.com/mrdoob/three.js/blob/ef8cc6431ec0caea30aa9326dcf5d55d83f77391/examples/webgpu_postprocessing_ssgi.html) | Eye (0, 10, 30), aim (0, 7, 0), FOV 40°. Compare Direct, Combined, GI, AO and Coverage. | Colour bleed on the white blocks and history after a camera move. Screen-space GI cannot validate off-screen occluders. | [0037](../ArchitectureDecisions/0037-canopy-light-transport.md) |
| 08 [Zephyr](https://github.com/RetherSzu/zephyr/tree/bd74c81efa0c49a8f8acc6cab41550dd2f0d95b0) | Eye (10, 20, 10), FOV 60°. Change wave strength without reloading or randomizing colour. | Root stability, gust direction, clumping and glints | [0035](../ArchitectureDecisions/0035-foliage-lighting.md), [0036](../ArchitectureDecisions/0036-procedural-grass.md), [0041](../ArchitectureDecisions/0041-wind-and-seasons.md) |

Zephyr uses the [MIT license](https://github.com/RetherSzu/zephyr/blob/bd74c81efa0c49a8f8acc6cab41550dd2f0d95b0/LICENSE).
Preserve the [Ashima Arts noise attribution](https://github.com/RetherSzu/zephyr/blob/bd74c81efa0c49a8f8acc6cab41550dd2f0d95b0/src/shaders/noise2D.glsl)
and dependency notices when reusing source. The local build is for inspection. No third-party code or models
are vendored into AdaEngine.

### Additional references and missing controls

- [EZ Tree](https://github.com/dgreenheck/ez-tree/tree/dcf309bd86bd521083d9c70f01f2de45fdc7c457)
  has [MIT-licensed code](https://github.com/dgreenheck/ez-tree/blob/dcf309bd86bd521083d9c70f01f2de45fdc7c457/LICENSE).
  Study branch generation, leaf orientation and masking. Separate rights for all demo assets were not verified.
  Use an original masked leaf in a front-to-back light sweep for [0035](../ArchitectureDecisions/0035-foliage-lighting.md).
- [Chlorophyll](https://github.com/metaphorz/chlorophyll-engine/tree/1af88a3d085d59abfe04f0fabd626aa4ad64d991)
  is a visual reference only. No root license was found at this revision. Exclude its code, images and videos
  from the open set. With cloud cover and wind at zero, compare Forest Edge GI Walk at bounce 1.15 and 0,
  Stone Mountain & Valley Vista with proxies on and off, and Meadow & Cliff Overlook at density 1.55 and 0.25.
  Bounce zero leaves canopy filtering active. The volume spans 720 × 180 × 720 m, with a far-field approximation.
- Use an Ada-authored plane and raised platform for projected shadow alignment, a sparse and dense canopy
  over a grey card for sky visibility, and a fixed seasonal cycle for leaf loss. No upstream demo proves these
  behaviours. An old Green Valley frame or a custom Storm Pass shot can guide art direction only.

## Three shared control assets

Download the original GLBs from the pinned Khronos revision. Keep their attribution with any copies.
The linked READMEs describe each model. Their embedded viewer links may follow the upstream main branch.
Use the hashes below for a paired run. All three are unmodified and have no embedded camera.

| Asset and credit | Check | SHA-256 |
| --- | --- | --- |
| [MetalRoughSpheres](https://github.com/KhronosGroup/glTF-Sample-Assets/blob/6927e3f720516e33929f0361d564a2c075f4b3d2/Models/MetalRoughSpheres/README.md) · © 2017 Analytical Graphics, Inc., Ed Mackey, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | Metallic and roughness channels, highlight width | `450c05557b0823a10835e32c05caf77a7b175eba94516555c1c9bb084f563f01` |
| [AlphaBlendModeTest](https://github.com/KhronosGroup/glTF-Sample-Assets/blob/6927e3f720516e33929f0361d564a2c075f4b3d2/Models/AlphaBlendModeTest/README.md) · © 2018 Analytical Graphics, Inc., Ed Mackey, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | Opaque, mask, default cutoff and blend sorting | `37c3577d143071b42dd46e9d942b157837eb25c6340112171d7faecaa987b14e` |
| [Lantern](https://github.com/KhronosGroup/glTF-Sample-Assets/blob/6927e3f720516e33929f0361d564a2c075f4b3d2/Models/Lantern/README.md) · Microsoft (2017), Frank Galligan (2018), [CC0](https://creativecommons.org/publicdomain/zero/1.0/) | Texture colour space, normal response and emissive detail | `a79458c4b02d695187a952f23a63b8bf278e7bc3d316a3c2a314f2d6974181f1` |

## Reproduce the local set

From the repository root, use a fresh working directory with Python 3, Git, tar, Node.js 24 and npm 11.
The PowerShell recipe downloads third-party sources and builds Zephyr. Review the pinned sources before running.
The server exposes only the prepared public directory on loopback. The last command also restarts an existing set.

```powershell
$work = '.build-tools/outdoor-references'
$site = "$work/public"
New-Item -ItemType Directory -Force "$site/examples","$site/models" | Out-Null
Copy-Item Documentation/Research/OutdoorRenderingReferences.html "$site/index.html"
$three = 'https://raw.githubusercontent.com/mrdoob/three.js/ef8cc6431ec0caea30aa9326dcf5d55d83f77391'
$examples = @(
    'webgpu_custom_fog.html','webgl_shaders_sky.html','webgpu_fog_height.html',
    'webgl_shadowmap_csm.html','webgl_volume_cloud.html','webgl_geometry_terrain.html',
    'webgpu_postprocessing_ssgi.html','main.css','example.css'
)
foreach ($file in $examples) {
    Invoke-WebRequest "$three/examples/$file" -OutFile "$site/examples/$file" -ErrorAction Stop
}
npm.cmd pack three@0.188.0 --ignore-scripts --pack-destination $work
tar -xf "$work/three-0.188.0.tgz" -C $site --strip-components=1 package/build package/examples/jsm package/LICENSE
git clone https://github.com/RetherSzu/zephyr.git "$work/zephyr"
git -C "$work/zephyr" checkout --detach bd74c81efa0c49a8f8acc6cab41550dd2f0d95b0
Push-Location "$work/zephyr"
try {
    npm.cmd ci --ignore-scripts --no-audit --no-fund
    if ($LASTEXITCODE) { throw 'Zephyr install failed' }
    npm.cmd run build -- --base ./
    if ($LASTEXITCODE) { throw 'Zephyr build failed' }
} finally { Pop-Location }
Copy-Item "$work/zephyr/dist" "$site/zephyr" -Recurse
Copy-Item "$work/zephyr/LICENSE" "$site/zephyr/"
$models = 'https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/6927e3f720516e33929f0361d564a2c075f4b3d2/Models'
foreach ($name in 'MetalRoughSpheres','AlphaBlendModeTest','Lantern') {
    Invoke-WebRequest "$models/$name/README.md" -OutFile "$site/models/$name.md" -ErrorAction Stop
    Invoke-WebRequest "$models/$name/glTF-Binary/$name.glb" -OutFile "$site/models/$name.glb" -ErrorAction Stop
    Get-FileHash "$site/models/$name.glb" | Format-List Path,Hash
}
python -m http.server 5188 --bind 127.0.0.1 --directory .build-tools/outdoor-references/public
```

Open [the local catalogue](http://127.0.0.1:5188/). Stop a foreground server with Ctrl+C.
Use a browser with WebGL 2 and WebGPU support. The renderer requested in the source does not identify the
actual device backend. Record any fallback. Keep external downloads out of CI and the engine's golden frames.

## Paired capture protocol

1. **Choose the comparison.** A demo is a qualitative target. For a renderer comparison, load the same GLB bytes
   in both renderers, preserve glTF units, axes and transforms, and record any missing texture or material feature.
   For a landscape, export identical geometry, masks and placements first. A shared seed across different generators
   is insufficient.
2. **Fix the view.** For the GLBs compute the world bounds once from the source. Let C be the centre and R half
   the bounding-box diagonal. Look at C from C + (0, 0, 3.5R), up +Y, vertical FOV 40°, near 0.01R, far 20R.
   Save the exact view and projection matrices including handedness and depth convention. Use 1920 × 1080 physical
   pixels, pixel ratio 1, no dynamic resolution, jitter, upscaling or UI in the initial comparison.
3. **Fix the light.** Start with a white sun toward normalized (1, 2, 1) from the surface, black environment,
   no shadows, no fog, no GI and no grading. Match an 18% diffuse patch in linear HDR with fixed exposure.
   For metals, add the same environment texture, rotation, intensity and documented filtering on both sides.
   Record the texture hash. Compare linear values before the display transform, then compare sRGB output with
   a matched transfer function and tone curve. Check shader execution before relying on a tone mapper's name.
4. **Change one variable.** Keep a still pair and a motion sequence. Fix weather time, simulation tick, random
   inputs and history reset. Warm both renderers for the same number of frames. Capture at ticks 0, 60 and 120
   on a 60 Hz simulation. If the demo cannot lock time or randomization, label the result qualitative.
5. **Record evidence.** Save source revision, asset hashes, GPU, backend, driver, build, viewport, matrices,
   light settings, colour pipeline, tick, warm-up, quality and unavailable features next to both images.
   Compare alpha coverage, patch luminance, ridge contrast and temporal flicker in named regions. Reject a pair
   with mismatched inputs. Use independent per-backend Ada goldens and the repository benchmark for performance.
   Never compare the browser HUD to a native benchmark.

## Validation boundary

All eight local pages produced visible rendered content on Windows in the in-app browser. Zephyr built from its
lockfile. The three GLB headers, declared lengths and hashes were checked. No paired AdaEngine frames, other
platforms or performance measurements are claimed. Before implementing an ADR, include the appropriate DocC
article under `Sources/AdaEngine/AdaEngine.docc/Articles/3D/`, link it from the AdaEngine catalogue, verify its
example and build the documentation. Validate affected render paths using the repository GPU suite.
