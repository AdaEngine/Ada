# Realistic UI

Run the [Windows walkthrough](../../Sources/AdaEngine/AdaEngine.docc/Articles/Developers/RealisticUIBenchmark.md)
from the AdaEngine root. The optional target mounts a simulated editor in AdaUI. Its
offscreen frames pass through SAGA Vulkan. The reference uses GPUI's D3D11 renderer.

## Attribution

The workload, seeded generators, data, theme and interactions are adapted from
[GPUI Realistic UI](https://github.com/zed-industries/gpui/blob/e7aeb804605e8b220d0213e47617e23a5c258b3b/crates/gpui_platform/benches/realistic_ui.rs),
Copyright 2022–2025 Zed Industries, Inc., under the
[Apache License 2.0](https://github.com/zed-industries/gpui/blob/e7aeb804605e8b220d0213e47617e23a5c258b3b/LICENSE-APACHE).
Changes include a Python fixture generator, Swift views and actions, a Vulkan submission
harness and a paired sample report. The GPUI source and its measurements remain unmodified.

Keep the reference checkout and its LICENSE-APACHE together with generated assets.
IBM Plex Sans and Lilex are read from the checkout under the SIL Open Font License 1.1.
See `assets/fonts/ibm-plex-sans/license.txt` and `assets/fonts/lilex/OFL.txt` there.
The setup converts the reference SVG paths to white alpha masks for AdaUI and tints
them at draw time. No third-party fonts or pre-rendered scenes are stored here.

## Scope

Each editor has a 2,000-line generated buffer. AdaUI mounts only the visible rows plus
overscan and the last four chat messages. The project list is windowed by row height.
The workload exercises the simulated actions. It does not open files, talk to a model
or implement general-purpose editing. For regression checks, compare one backend against
itself using the same machine and toolchain.
