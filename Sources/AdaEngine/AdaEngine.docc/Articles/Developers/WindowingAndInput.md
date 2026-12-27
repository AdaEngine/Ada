# Windowing and input

Use the same Ada window and input APIs on Windows, Linux, Android, and Web.
Mado handles standalone windows and sends their events to AdaEngine.

```swift
import AdaEngine

@main
struct WindowExample: App {
    var body: some AppScene {
        WindowGroup {
            Text("Hello from Ada")
                .foregroundColor(.white)
                .padding()
                .background(.black)
        }
        .windowMode(.windowed)
    }
}
```

Run the app on Windows or Linux with `swift run` from the app's package.
The window displays the text and follows the desktop window's resize and close
controls. Ada's input resources and AdaUI still receive window-specific
keyboard, pointer and text events.

On Linux, use `python ada_tool.py prepare studio` to install the native build
dependencies. An app launched in a Wayland session uses Wayland automatically.
If Wayland initialization fails and an X11 display is available, Ada reports the
failure and tries X11. Set `ADAENGINE_LINUX_WINDOW_BACKEND` to `wayland` or `x11`
to select a backend explicitly. The selected desktop and its compositor
determine capabilities such as absolute placement and pointer constraints.

Run Ada Studio with `python ada_tool.py run studio` after installing its
native distribution. It uses the same desktop backend selection as a game.

## Synchronized presentation on macOS

The default synchronized mode can render into a spare color buffer while SAGA
Metal presents the previous frame. Ada submits frames in order and keeps at most
two color buffers per window. If both are occupied, the window waits for a
buffer to become reusable. An extra BGRA8 buffer costs four bytes per physical
pixel and lets the renderer prepare one frame ahead of presentation. SAGA also
bounds the native Metal drawable pool to two for each attached macOS layer.

A partial camera viewport, a camera that loads existing color, or a window
without a full-frame camera can reuse the previous color buffer after it
retires. This preserves existing pixels. The synchronized-latest mode follows
its own presentation policy. The backend still paces delivery to the display.

## Android and Web

Build an Android APK with the usual `Tools/Android/android.py build` command.
Android's `NativeActivity` and system keyboard still control the activity
lifecycle and text input. Rendering resumes on the new surface when Android
recreates it.

Use the `export-web` SwiftPM plugin for a web game. Keep `mado-runtime.js` with
the exported files when deploying them. The browser host mounts the render
canvas in `ada-canvas-root`. Pointer lock and clipboard access depend on browser
permissions and a user gesture where the browser requires it.

## Developing against Mado

To try a local Mado checkout, set `ADAENGINE_MADO_PACKAGE_PATH` to its absolute
path before building the app. Ordinary builds resolve Mado from the pinned
SwiftPM dependency.
