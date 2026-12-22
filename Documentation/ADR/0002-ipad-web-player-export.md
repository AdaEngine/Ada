# Web Player — Exporting an AdaScript Project from iPad

The supported profiles are `views` (runtime API 1–2) and `scene` (runtime API 3).
The original API 1 prototype is documented below. See
[AdaExamples/WebPlayer/ShaderGallery](https://github.com/AdaEngine/AdaExamples/tree/main/Examples/EngineDemos/Demos/WebPlayer/ShaderGallery/README.md) for the expanded resource support.

## The scene profile and launching from AdaEditor

An AdaScript project with `runtime.entry.scene` is packaged with its `.ada` sources,
`.ascn` files, assets, and input settings. Web Player runs ECS systems and supports
the `Transform`, `Visibility`, and `TileMapComponent` scene components.
The editor rejects other scene components before export.

Multiplayer requires the `multiplayer` plugin. With the plugin enabled, the browser
offers to create a room, join by code, or play alone. A multiplayer room uses a
one-time AdaEngine Cloud ticket and `CloudWebSocketTransport`. Solo play works
without a Cloud account, ticket, or relay. The editor's local server receives tickets
in process memory and excludes them from the export.

Standard WGSL and BridgeJS can be reused from a verified cache when the source GLSL,
BridgeJS skeleton, and JavaScriptKit runtime hashes match.
If these inputs change, the exporter runs the normal Tint generation path.

On 2026-09-23, the full `export-web` and browser scene launch passed.
Counter launched without Cloud and handled a button press. Two browser clients
connected via a local mock relay, and Peer showed both players. Live AdaEngine
Cloud and shipping the completed template within the editor app still
required separate validation.

## Decision

The engine's Swift code and the AdaScript VM are compiled into `AdaWebPlayer.wasm`
when the template ships. The user project is loaded separately. The player reads
`/game/project.json` and its listed `.ada` files from the WASI virtual filesystem.
The JavaScript loader populates it using `ada-resource-manifest.json`.

`AdaWebPlayerBundle.assemble(template:project:output:)` uses Foundation and runs
without SwiftPM, shells, compilers, or network requests. The iPad editor can call
this code directly. `AdaWebPlayerPackager` is a desktop CLI wrapper that exercises
the same path before integration into the export UI.

The ZIP must contain `index.html` at the root and all output files. The published
game runs without Node.js or Vite. AdaScript sources are available to the archive
recipient. Cross-architecture bytecode portability is outside the contract.

## Reproduction

Run from the AdaEngine root with Swift 6.3.2 and the matching WASM SDK.

Use Tint **with the SPIR-V reader enabled**. Set `TINT_EXECUTABLE` to its path
if needed. The verified binary is `libexec/arm64-macos/tint` from the official
Defold 1.13.1 `bob.jar`. The Tint binary in the macOS Dawn release
`v20260911.162847` omits the SPIR-V reader.

```sh
ADAENGINE_WEB_EXPORT=1 swift package --disable-sandbox \
  --scratch-path /tmp/ada-web-player-host \
  --allow-writing-to-package-directory --allow-network-connections all \
  export-web --product AdaWebPlayer \
  --output dist/web-player-template \
  --scratch-path /tmp/ada-web-player-wasm \
  --swift-sdk swift-6.3.2-RELEASE_wasm

swift run --scratch-path /tmp/ada-web-player-packager AdaWebPlayerPackager \
  dist/web-player-template AdaExamples/Examples/EngineDemos/Demos/WebPlayer/Counter dist/pocket-counter

cd dist/pocket-counter
zip -r ../pocket-counter-itch.zip .
python3 -m http.server 8765 --bind 127.0.0.1
```

The outer SwiftPM command and nested WASM build require **separate** scratch
directories so the child process can acquire its own lock.
The packager requires a new output directory to preserve previous exports.

## First-version contract

This section records the historical contract. Source-backed AdaScript views
were disabled under the decision in
[ADR-0016](../ArchitectureDecisions/0016-temporarily-disable-adascript-adaui.md).

```json
{
  "schemaVersion": 1,
  "runtimeAPI": 1,
  "title": "My Game",
  "entryView": "MyView",
  "sources": ["Sources/Main.ada"]
}
```

The template contains `ada-web-player.json` with `runtimeAPI: 1` and `profile: "views"`.
Version 1 supports source-backed `@view` declarations, state, and AdaUI actions.
Packaging checks the entry view, paths, name collisions, and the API version.
The VM performs full AdaScript compilation and validation at game launch.

Packaging explicitly rejects ECS systems and native component and resource schemas.
Exporting arbitrary AdaEditor projects requires moving editor scenes, input actions,
ScriptableObject, game assets, and custom shaders to the next profile's shared
runtime. The iPad app still needs an export button, archive creation, and saving
to Files.

## WASI compatibility

- `Compatibility/AdaScriptWASI.h` includes `sys/time.h` for the VM timer and
  supplies a no-op `umask`. The host controls file permissions on WASI, which lacks
  a process file-creation mask. The header applies only under `__wasi__`.
- HarfBuzz uses `HB_NO_MT` only for WASI. This profile runs a single-threaded
  event loop, and its libc++ lacks `std::mutex`.
- The isolated web build checkout applies two temporary dependency fixes for
  portable decimal precision in Yams and UInt8 Foundation buffers in the AdaScript
  VM. Shared `.build/checkouts` are left untouched.
  Upstream these fixes, then remove them from the exporter.
- WASM uses the reactor ABI and the browser renderer requires WebGPU.

## Validation criteria

Open the output over HTTP, verify the AdaScript UI appears, and use the button
to change the counter. Change the external `.ada` file, rerun packaging only, and
verify the updated UI launches with the same `AdaWebPlayer.wasm` SHA-256.
Separately, test iframe launch, Safari on a physical iPad, and upload and launch
on itch.io. Each of these checks requires its own live run after the build and
local HTTP check.

Focused tests are in `AdaScriptCompilerCoreTests/AdaWebPlayerTests.swift`.
They verify real directories and output files. Stub template bytes exercise
packaging only. WASM execution requires a real template.

## Prototype validation on 2026-09-12

- The SwiftPM release build of `AdaWebPlayer` to WASM passed, and the reactor ABI was verified.
- Five Swift Testing packaging tests passed, including a path test with four parameterized cases.
  The actual CompilerCore sources and tests ran through a minimal standalone
  SwiftPM harness. The run covered the focused tests.
- The external `PocketCounter` rendered in the Codex browser on macOS. Its button
  updates `@state` and displays the new value. The same check passed in a local
  same-origin iframe. itch.io hosting and physical iPad Safari remained unverified.
- The label and background changed only in `.ada`, followed by packaging only.
  The updated UI appeared with the same WASM SHA-256 shown below.
  `24979988a775e711b386a3b2eb02695f1d3a3d492462614f8a4a19022aeb27ed`.
- The run exposed and fixed a `/tmp` versus `/private/tmp` WASI mount mismatch,
  a dropped subdirectory in generated WGSL URLs, and acceptance of 404s as assets.
  The packager checks that manifest files exist, and Web Player export stops when
  shader conversion fails.
- The standard browser AudioPlugin still returns `engineInitializationFailed`.
  This prototype runs without audio support.

Artifacts in `dist/web-player-prototype-20260912` include the template, game bundle,
ZIP, exact sizes and SHA-256 hashes in `validation.json`, and the build dependency
lockfile. The root `Package.resolved` was restored after validation.
