# Play the throwing room in a WebXR browser

WebXRRoom shares the native <doc:OpenXRVR> example's room, three cubes and **Reset cubes** panel. A desktop with hardware WebGPU shows a flat preview. To play, open the exported page in a headset browser with immersive WebXR and WebGPU projection layers. This experimental example targets Meta Quest 3 first. Check each headset and browser version separately.

## Export the example

Use Swift 6.3.2 and its matching WASM SDK on Linux or in Ubuntu under WSL. Put AdaEngine and a matching SAGA development checkout side by side. The checkout needs the custom presentation option in `web/webgpu.mjs` supplied with the WebXR changes. The default SAGA pin lacks this option.

From the AdaEngine root, with the Linux toolchain on PATH, run the following commands.

```sh
export ADAENGINE_WEB_EXPORT=1 BUILD_WASM=1
export ADAENGINE_SAGA_PACKAGE_PATH="$(cd ../SAGA && pwd)"
swift package --disable-sandbox --scratch-path .build-tools/room-host \
  --allow-writing-to-package-directory --allow-network-connections all export-web \
  --product WebXRRoom --output "$PWD/.build-tools/room-site" \
  --scratch-path .build-tools/room-wasm --swift-sdk swift-6.3.2-RELEASE_wasm --debug
python3 Tools/Windows/serve_web.py --directory .build-tools/room-site --port 8475
```

Open [the local preview](http://127.0.0.1:8475/) on the serving machine. For a headset, serve the **whole output directory** on a trusted HTTPS origin. Keep the WASM MIME type `application/wasm`, JavaScript module MIME types and the isolation headers used by the local server. The loopback URL on a headset addresses the headset itself. No APK is needed.

## Enter and play

Face the play area and select **Enter VR**. Allow the browser's session request. If floor tracking is unavailable, the room assumes a local eye height of 1.6 metres.

- Reach into a cube, hold the controller squeeze, move and release to throw.
- Aim at **Reset cubes** and press and release the trigger over it. Free cubes return to the table. A held cube stays in your hand.
- With hand joints available, pinch at the panel and release. A pinch captured by the panel cannot also pick up a cube.
- Leaving the panel before release or losing tracking cancels a press. Release before trying again. Use the headset menu to exit and return to the preview.

The button is a Spatial AdaUI attachment rendered with the scene for each eye. Its Swift declaration is shared in `Sources/OpenXRRoom/OpenXRRoom.swift`. The browser owns presentation and permission prompts. The app keeps tracking samples local.

## If the preview stays flat

Check HTTPS, headset permissions and support for the [WebXR WebGPU binding](https://immersive-web.github.io/webxr-samples/webgpu/). A browser may support both APIs independently and still lack compatible projection layers. If entry fails, dismiss the browser prompt and retry. A lost graphics device requires reloading the page. A missing driver or presentation option requires re-exporting with the matching plugin and SAGA checkout. This example has no WebGL fallback.
