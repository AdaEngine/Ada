<p align="center">
  <a href="https://adaengine.org">
    <img src="Assets/ae_github_logo.png" alt="Ada logo">
  </a>
</p>

[![License](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/AdaEngine/Ada/blob/main/LICENSE)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FAdaEngine%2FAda%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/AdaEngine/Ada)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FAdaEngine%2FAda%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/AdaEngine/Ada)
[![Ask DeepWiki](https://deepwiki.com/badge.svg)](https://deepwiki.com/AdaEngine/Ada)


## What is Ada?

AdaEngine is a game engine written in Swift for building 2D and 3D games and user interfaces. It combines a data-oriented ECS, rendering, physics, animation, and AdaUI. Build games in Swift, or use AdaScript with Ada Studio.

## Games made with AdaEngine

### Skeletal Garden

[Skeletal Garden](https://github.com/AdaEngine/AdaExamples/tree/main/Samples/SkeletalGarden) is a playable 3D demo with animated characters, textured props, lighting, shadows, and a landscape to explore.

<p align="center">
  <a href="https://github.com/AdaEngine/AdaExamples/tree/main/Samples/SkeletalGarden">
    <img src="Assets/Screenshots/garden.png" width="800" alt="Garden: animated yellow robots in a courtyard with trees, textured props, and shadows">
  </a>
</p>

<details>
  <summary>Explore the whole garden</summary>
  <p align="center">
    <img src="Assets/Screenshots/garden-overview.png" width="800" alt="Garden overview: wooded hills, paths, and a central courtyard">
  </p>
</details>

### 2D Demo

[Medieval Arena](https://github.com/AdaEngine/AdaExamples/tree/main/Samples/MedievalArena) is a pixel-art arena game with tile maps, movement, sword combat, and multiplayer gameplay written in AdaScript.

<p align="center">
  <a href="https://github.com/AdaEngine/AdaExamples/tree/main/Samples/MedievalArena">
    <img src="Assets/Screenshots/2d-demo.png" width="800" alt="2D Demo — Medieval Arena: a knight with three hearts inside a pixel-art arena">
  </a>
</p>

## Ada Studio

[Ada Studio](https://docs.adaengine.org/adaengine/studioguide/) is the companion editor for AdaEngine. Create projects, edit code and scenes, and run your games from a desktop or mobile workspace.

See the [editor guide](https://docs.adaengine.org/adaengine/studioguide/#Explore-and-edit) for workspace navigation and panel resizing.
For collaboration in the browser, see [Work together in Playground](https://docs.adaengine.org/adaengine/studioweb/#Work-together).
For optional plugins and their Ada AI actions, see [Studio Tools](https://docs.adaengine.org/adaengine/studiotools/)
and [Ada AI in Studio](https://docs.adaengine.org/adaengine/studiocloudai/).

See [Studio build targets and launch settings](https://docs.adaengine.org/adaengine/studiobuildexport/) to configure local runs and exports.

<table>
  <tr>
    <th>Ada Studio Desktop</th>
    <th>Ada Studio Mobile</th>
  </tr>
  <tr>
    <td align="center" width="75%">
      <a href="Assets/Screenshots/studio-desktop.png">
        <img src="Assets/Screenshots/studio-desktop.png" width="660" alt="Ada Studio Desktop in a MacBook frame, showing a live scene workspace, entity hierarchy, and component inspector">
      </a>
    </td>
    <td align="center" width="25%">
      <a href="Assets/Screenshots/studio-mobile.png">
        <img src="Assets/Screenshots/studio-mobile.png" width="220" alt="Ada Studio Mobile in an iPhone frame, showing the current project library and a preview captured from Medieval Arena Play">
      </a>
    </td>
  </tr>
</table>

Build and install Ada Studio from the repository root:

```powershell
# Windows: %LOCALAPPDATA%\Programs\Ada Studio, with a Start menu shortcut
./script/install_studio_windows.cmd
```

```bash
# macOS: /Applications/Ada Studio.app
bash script/install_studio_macos.sh
```

Windows uses the [Studio build prerequisites](https://docs.adaengine.org/adaengine/studiocli/#Windows-x64).
macOS requires Xcode, XcodeGen and the editor's build dependencies. Both scripts
build Release and install the complete standalone application. Close Studio before
updating. Add `-Launch` (Windows) or `--launch` (macOS) to open it after installation.

To install an existing build, pass `-SourcePath 'path/to/extracted-release'` on
Windows or `--source '/path/to/Ada Studio.app'` on macOS. Windows release ZIPs also
include `install_studio_windows.cmd` for installation by double-click after extraction.
Override the destination with `-InstallDirectory` (the app folder) on Windows or
`--destination` (the Applications folder) on macOS; for a per-user Mac install, use
`--destination "$HOME/Applications"`.

## Design Goals

* **Capable:** Offer a complete 2D feature set.
* **ECS:** Ada is based on the data-oriented paradigm using a self-written ECS. Ada has been inspired by Apple's RealityKit framework.
* **Simple:** Ada is easy to use, and our main goal is to enable a quick start and deliver quick results.

## 📕 Docs

* **[API Docs](https://docs.adaengine.org/adaengine/):** Ada's API docs, which are automatically generated from the doc comments in this repo.
* **[Tutorials](https://docs.adaengine.org/tutorials/adaengine/)**: Ada's official tutorials with how to start your first project.
* **Building & Contributing Guides:** [Building](https://docs.adaengine.org/adaengine/building/), [Contributing](https://docs.adaengine.org/adaengine/contributing/)
* **[Rendering Foundation](https://docs.adaengine.org/adaengine/enginerenderingfoundation/)** covers 3D lighting, ambient occlusion, and other rendering features.
* **[Spatial Upscaling](https://docs.adaengine.org/adaengine/enginespatialupscaling/)** covers rendering at a reduced resolution and presenting at native size.
* **[Audio](https://docs.adaengine.org/adaengine/engineaudio/)** covers loading sound assets, spatial playback and music.
* **[Architecture Decision Records](Documentation/ArchitectureDecisions/README.md):** Accepted architectural decisions and their implementation status.
* **[Playground Mascot](Documentation/Brand/PlaygroundMascot.md):** Character guide, turnaround views and detailed generation prompts.

## ⭐️ Examples

* **[Ada Awesome Projects](https://github.com/AdaEngine/AdaEngineAwesome)**: Ada's official Awesome Projects page. Feel free to explore.

* **[Ada Examples](https://adaengine.org/demos/)**: Ada's internal examples.

* **[Perihelion](Showcases/Perihelion/README.md)** is a Windows Vulkan showcase with a cinematic alpine scene, frame capture, and GPU profiling.
* **[Storm Pass](Showcases/StormPass/README.md)** follows a six-wheel rover from a coastal ridge through a braided river. Replay the two shots or measure each one independently.

## Getting started

We recommend checking out the **[Create your first project guide](https://docs.adaengine.org/tutorials/adaengine/createproject)** for a brief introduction.

To draw a plain window with standard functionality use:

```swift
import AdaEngine

@main
struct AdaEditorApp: App {
    var body: some AppScene {
        DefaultAppWindow()
            .windowMode(.windowed)
            .windowTitle("Ada")
    }
}
```

## 👥 Community

If you want to discuss this library or have a question about how to use it to solve a particular
problem, there are a number of places you can discuss with fellow

  * For long-form discussions, we recommend the
    [discussions](http://github.com/AdaEngine/Ada/discussions) tab of this
    repo.

## 👨‍💻 Contributing to Ada

You are welcome to contribute to Ada. Currently, it is under development, and we are working towards our roadmap goals. If you find a bug or have some improvements, we would be glad to see your pull request!
See [CONTRIBUTING.md](CONTRIBUTING.md) for details.

## 🛠️ How to build

See the [Building guide](https://docs.adaengine.org/adaengine/building/) for development and integration steps.

Quick start: open `Package.swift` in Xcode 26.3 or build from the command line with `swift build`.

For standalone Studio, toolchain setup and web builds, use the cross-platform Python CLI:

```sh
python ada_tool.py doctor
python ada_tool.py prepare
python ada_tool.py install studio          # Release Standalone
python ada_tool.py install studio --debug  # Debug alongside Release
```

Requires Python 3.9+ (`python3` on macOS/Linux if needed). See the
[CLI guide](https://docs.adaengine.org/adaengine/enginetooling/) for build, WASM, playground and preview commands.
For prebuilt desktop versions, see [Install a Studio release](https://docs.adaengine.org/adaengine/studiocli/#Install-a-Studio-release).
See the [Studio game CLI guide](https://docs.adaengine.org/adaengine/studiocli/) for project commands,
device deployment, tests, and editor and agent integration.

For editor interaction testing, see [Studio interaction flows](https://docs.adaengine.org/adaengine/studiointeractionflows/).
