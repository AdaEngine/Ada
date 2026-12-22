# Linux development

Linux games and Ada Studio use Mado for Wayland and X11 windowing and SAGA for
Vulkan rendering. The app uses Wayland when the session advertises it and falls
back to X11 when Wayland initialization fails and an X11 display is available.

## Ubuntu 24.04 / WSL 2

Use Swift 6.3.2 (the pinned Linux toolchain). The
engine's package remains in Swift 6.2 language mode. Install the Linux toolchain
using [Swiftly](https://www.swift.org/install/linux/), then:

```sh
sudo apt-get update
sudo apt-get install -y clang cmake ninja-build pkg-config git python3 unzip \
  libx11-dev libx11-xcb-dev libxrandr-dev libxcb1-dev libxcb-randr0-dev libxi-dev libxext-dev libxcursor-dev \
  libwayland-dev libxkbcommon-dev libcairo2-dev libasound2-dev libpulse0 libvulkan-dev mesa-vulkan-drivers vulkan-tools \
  libcurl4-openssl-dev libicu-dev libxml2-dev libsqlite3-dev libncurses-dev \
  libedit-dev libblocksruntime-dev libpython3-dev zip gnupg2
```

Start a desktop session and check `WAYLAND_DISPLAY` or `DISPLAY`. WSLg supplies
both display types. `vulkaninfo --summary` identifies the GPU.
The llvmpipe software renderer works for correctness checks. Measure GPU performance on hardware.

Set `ADAENGINE_LINUX_WINDOW_BACKEND=x11` or `ADAENGINE_LINUX_WINDOW_BACKEND=wayland`
to select a backend explicitly. The default `auto` uses the session environment.

Use a Linux scratch directory rather than the Windows `.build` directory:

```sh
export ADAENGINE_SKIP_SWIFTLINT=1
export ADAENGINE_LINUX_SCRATCH="$HOME/adaengine-linux-build"
ADAENGINE_HEADLESS=1 swift build --scratch-path "$ADAENGINE_LINUX_SCRATCH" --target AdaPlatform -j 6
```

`ADAENGINE_SKIP_SWIFTLINT=1` bypasses the build-tool lint plugin only. It is useful
while diagnosing platform compilation when unrelated sources have existing lint
errors. Run lint separately on changed sources before submitting changes.

## SAGA Vulkan

Native rendering uses SAGA Vulkan. SwiftPM resolves the pinned SAGA revision from
`Package.swift`, which supplies X11 and Wayland presentation through
`makePresentableDevice`, `addSurface`, and `removeSurface`. Set
`ADAENGINE_SAGA_PACKAGE_PATH` to an absolute checkout path for local SAGA development.
Headless builds (`ADAENGINE_HEADLESS=1`) use SAGA's CPU shader compiler through
SwiftPM and run without a graphics device.

```sh
swift run --package-path /path/to/game --scratch-path "$ADAENGINE_LINUX_SCRATCH" -j 6 GameProduct
```

## Validation

```sh
ADAENGINE_LINUX_WINDOW_TESTS=1 swift test --scratch-path "$ADAENGINE_LINUX_SCRATCH" \
  --filter 'LinuxPlatformTests|LinuxRuntimeTests' -j 6
ADAENGINE_LINUX_WINDOW_BACKEND=x11 swift test --scratch-path "$ADAENGINE_LINUX_SCRATCH" \
  --filter standaloneMadoWindowLifecycle -j 6
ADAENGINE_LINUX_WINDOW_BACKEND=wayland swift test --scratch-path "$ADAENGINE_LINUX_SCRATCH" \
  --filter standaloneMadoWindowLifecycle -j 6
ADAENGINE_SWIFT_JOBS=4 bash script/validate_gpu.sh
```

The legacy test requires a working X11 display. Each Mado test requires a matching
display server and exercises app startup, window resizing and teardown. To verify
presentation, run a native SwiftPM app with SAGA Vulkan on both display servers.

Wayland compositor protocols determine which operations are available. For example,
absolute top-level window placement depends on the display backend. Linux alerts
appear in the engine log.

## Verified on 2026-11-15 with SAGA Vulkan

The relocated SAGA source BuildSDK was built in an Ubuntu 24.04 ARM64 Colima
guest using Swift 6.3.2, SAGA `e614dd1`, and Mesa 25.2.8 llvmpipe.

- The GPU validation package passed WESL linking and binding reflection,
  sprite layout, picking and tile occlusion, and the PBR sphere scene against
  its Vulkan reference frames. The Shader Graph sprite and 3D material tests
  also passed.
- A SwiftPM AdaUI app built from the same SDK presented a 320 × 220 X11 window
  under Xvfb. The captured frame showed a red background and white text.
- The app link list included `SAGAVulkan` and excluded the legacy
  `SPIRVCompiler`, `SPIRV-Cross`, and `glslang` targets.

This run covers ARM64 software Vulkan with Xvfb. Physical GPUs, XWayland and
WSLg still need separate validation.

## Verified on 2026-10-17 (before the SAGA cutover)

This was verified with the former Swan/Dawn renderer and is kept as history. Ubuntu 24.04 under WSL 2 / WSLg, Swift 6.3.2 and Mesa llvmpipe Vulkan:

- `AdaPlatform` and `LinuxSmoke` build successfully.
- All 5 focused Linux runtime/platform tests pass, including real X11 resize,
  keyboard/text delivery, focus-loss releases and `WM_DELETE_WINDOW` teardown.
- All 70 `AdaUtilsTests` / `AdaInputTests` tests pass.
- All 50 checks selected by the current WebGPU validation script pass, including
  fresh Tint conversion, sprite pixels, picking, tile occlusion, render graph
  diagnostics, visible-list equivalence and transient attachment lifetime. The 3D golden-frame cases are
  excluded by their Linux compile guards and are not covered by this result.
- Both Swan staging helper tests pass; the Windows package manifest still loads.
- The native demo displays its UI, accepts Latin and Cyrillic text, responds to
  button clicks, resizes and exits on a native close request.

This is software Vulkan validation. Hardware GPU behavior and a standalone Linux
desktop installation have not yet been verified. The complete engine test suite
has not been run; the module and platform checks above are the tested scope.

## Studio Standalone and games

Install `zenity` for the desktop file/folder chooser. Studio uses the shared AdaUI
workbench, Mado windows and the Linux run destination. Swift projects and
AdaScript Run in a separate game window are enabled in this Standalone distribution.

The compiler bundled under `Sources/gravity-lang` includes the UTF-8 source-length
and VM-owned string fixes. Use it for Studio and script games:

```sh
export ADAENGINE_GRAVITY_PACKAGE_PATH="$PWD/Sources/gravity-lang"
sudo apt-get install -y zenity
bash script/run_studio_linux.sh
```

Set `ADAENGINE_SAGA_PACKAGE_PATH` when developing against a local SAGA checkout.
The Studio launcher selects the bundled compiler by default; the environment
override is useful for running standalone sample builds with the same compiler.

The shared AdaScript lexer recognizes CRLF as one newline. This preserves
declarations after `//` comments in Windows-authored projects and keeps diagnostic
line positions correct for LF, CRLF and CR sources.

For a prebuilt distribution follow [Install a Studio release](doc:StudioCLI#Install-a-Studio-release).
Building the Linux package from source also needs Go with toolchain downloads
enabled or the version pinned in `Editor/scripts/studio-install/go.mod`.
Distribute the generated `adastudio-linux-<arch>` and its `.sha256` alongside
the tarball and its digest.

The launcher builds Release by default, then packages `AdaEditor`, `gravity-lsp`,
`AdaPackageTool`, resources, Swift runtime libraries, the AdaScript compiler
and a source `BuildSDK` containing the local SAGA checkout if
`ADAENGINE_SAGA_PACKAGE_PATH` was set. The resulting directory,
`.tar.gz` and checksum are under `~/.cache/adaengine/studio-linux/distributions`.
Run the extracted directory's `./ada-studio`; building Swift games additionally
requires the host Swift toolchain and development packages. Override
`ADA_STUDIO_SCRATCH_PATH`, `ADA_STUDIO_CONFIGURATION`, `ADA_STUDIO_VERSION` or
`ADAENGINE_SWIFT_JOBS` when needed. Use an ext4 scratch directory under WSL.

Studio offers Git or Lore during project creation and in Source Control. The
launcher prepares the pinned Lore SDK for Linux x86_64 or ARM64 through
`script/ensure_linux_lore.py`, and the distribution bundles `liblore.so` and its
license notices. Manual builds/tests must also export `LORE_LINUX_SDK_PATH`,
`ADAEDITOR_LORE_PACKAGE_PATH` and the SDK directory in `LD_LIBRARY_PATH`; see
[Source control](doc:StudioSourceControl). SDK staging and ELF
linking have been checked separately; a Linux Studio runtime check is still needed.

To run catalog games with the current engine without changing their upstream
checkout:

```sh
git clone https://github.com/AdaEngine/AdaExamples.git "$HOME/AdaExamples"
python3 script/run_example_linux.py "$HOME/AdaExamples/Samples/StarQuest" --product StarQuest
python3 script/run_example_linux.py "$HOME/AdaExamples/Samples/Fold" --product Fold
```

The helper makes a separate editable copy under `~/.cache/adaengine/examples-linux`,
selects this engine by local path and migrates Fold's older reflection API names.
Open AdaScript-only samples such as UnfoldTheWorld through Studio's Open Project
dialog. Under WSLg, `GDK_BACKEND=x11` can select X11 for Zenity as well.

The Linux Studio validation passes 13 focused tests serially across distribution, Linux
destination/SDK discovery, UTF-8/CRLF AdaScript compilation, localization, scene
script loading, hot reload and project input delivery. Another 23 compiler tests
pass in an isolated package built from the production compiler sources, including
newline positions and scriptable schema discovery after comments.
The rebased Studio executable and test product build successfully. SwiftPM's
post-build test invocation stalled under WSL; the compiled Swift Testing runner
completed these 13 checks with `--testing-library swift-testing --no-parallel`.
StarQuest and Fold render native windows; Fold's Jump and Turn controls execute
its AdaScript controller. A 45-second Fold run held shared graphics memory near
105 MiB after excluding transient render attachments from the persistent WebGPU
binding cache. This measurement is a short regression check, not a long-run
performance guarantee.

The packaged debug preview launches from `/tmp` with only `/usr/bin:/bin` in
`PATH`, opens UnfoldTheWorld and runs its scripts in a separate game window: the
drone moves to the closed airlock without UI binding errors. The inline scene
viewport's Play currently stays at the authored positions for this sample; use
the top toolbar's Run button. Inline simulation parity is still incomplete.

Linux scope remains limited: remote AdaPlayer, local ACP agents,
debugger, Cloud sign-in and Web/Android export parity have not been established.
The current MCP dependency logs HTTP startup on Linux but does not open its
listener there. Skeletal Garden's 3D preview reproduces a crash on a llvmpipe worker
inside Mesa's `libvulkan_lvp.so`; this sample is not validated as playable on this
software renderer. A hardware Vulkan desktop still needs separate verification.
