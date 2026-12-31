---
name: ada-studio-native-extensions
description: Package a signed Ada Studio protocol 5 worker, C or C++ library, opaque pointer, bounded memory view, or reviewed speech provider. Use for an independent extension with a native dependency, release verification or migration.
---

# Ship an extension for Windows x64 or Linux x64

Start from [Native Buffer](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools/NativeBuffer) in `Editor/Documentation/Examples/StudioTools/NativeBuffer/`. Use a developer-selected program and `ada-studio-system-plugins` if the developer already has the tool installed. For a signed release, keep the platform binaries, dependencies, entry script, protocol handling and optional Designer panel together. Report unsupported hosts without fallback.

## Pick the boundary

- For a bundled worker, declare a `programs` slot with the signed `file`, exact argument vectors, timeout and stdin budget. Use `editor.process.spawn` from an action or `run(editor)`. Drain both streams and track the exit. Reserve stdout for the protocol.
- For a native module, compile a C adapter against `Editor/Sources/CStudioSystem/include/AdaStudioNative.h`. Keep C++ exceptions, classes and allocation details inside it. Export `ada_studio_v1`. Match each name and signature in the immutable function table to the module declaration. List private libraries in dependency order.
- For dictation, read [TinyASR.ada](https://github.com/AdaEngine/TinyASR-Plugin/blob/main/TinyASR.ada). Use a reviewed publisher, `speech.transcribe`, `kind: speech` and exactly `speech` and `process`. Register languages and `f32le-16000-mono`. Handle start, audio, finish and cancel in `onSpeechEvent`, and worker replies in `onSystemEvent`. Keep previews in memory. Emit one final result after clean worker exit. The user selects a release, starts capture and sends the draft. A development signature alone cannot authorize speech.

## Keep pointer ownership explicit

Follow `NativeBuffer.ada`. Each step runs after the previous ticket completes.

1. Open `editor.native.open("clip")`. Call `editor.native.call("clip", "allocate", [8])` and keep the returned owner in a private script field.
2. Write four bytes at offset 4 with `editor.native.write`. Create a read-only window with `editor.native.subview(owner, 4, 4, false)`. Read four bytes at offset 0 in that window. An opaque pointer of unknown length allows only typed round trips.
3. Pass `[owner]` to `verifyBuffer`. Use `editor.native.release(owner)` exactly once. Discard every view on release, failure of the helper or revocation. Never serialize a handle or construct one from an integer.

## Build and update

Build on each target using a C++17 compiler, Python and `cryptography`. From the example folder run `python build.py --key <private-seed-path> --output NativeBuffer.zip` with a private file outside the project. Its `build.py` illustrates signing the exact `manifest.json` bytes and inventorying every payload with SHA-256. Use protocol 5, API 5, matching IDs and versions, and `studio.system` for an ordinary extension. Keep the signing identity across updates.

Inspect the ZIP without loading code. Compare the full publisher fingerprint, review program access and enable for the project. Code runs with the user's OS rights even in a helper. Click **Verify native buffer** and check **Verified**. Click **Keep a buffer** and **Release buffer**, then revoke. A changed dependency must block execution. Bump the version in the script and manifest together, sign again and review the new release. Keep protocol 4 packages on their compatibility path.
