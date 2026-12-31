---
name: ada-plugin-authoring
description: Choose and implement the right Ada plugin type for a gameplay library, Swift engine plugin, Studio tool, Ada AI action, worker or native extension. Use when deciding what ships, which host runs the code, or how to avoid a Studio fork.
---

# Choose the host before writing the plugin

Locate the user's project and the installed Studio version. Identify the action that starts the feature, whether it must run in an exported game, its input and output, and any OS access. Use the smallest host in this table that can do the work.

| Requested behavior | Deliverable | First example to open |
| --- | --- | --- |
| Reusable gameplay in an exported project | Ordinary project AdaScript modules, relative imports and game data outside `Tools/` | A working game script from the project |
| Register Swift resources or systems during app startup | Swift target depending on the engine. Conform to `Plugin`, implement `setup(in app: borrowing AppWorlds)`, register with `app.addPlugin(...)` in the consuming app and rebuild it | `Sources/AdaEngine/Utils/EventsPlugin.swift` |
| Inspect or edit a scene in the editor | Project `@tool` and Designer `.ui`. Follow `ada-studio-panels` | `LevelHelper` |
| Expose a read-only question to Ada AI | Version 1 manifest, localized action metadata, schemas and synchronous read handler | `AIExample` |
| Call a model, handle external files or control a chosen local program | Desktop API 5 source package. Follow `ada-studio-system-plugins` | `ModelNotesChat`, `SystemProbe` |
| Ship a worker or adapt a C++ library | Signed protocol 5 release. Follow `ada-studio-native-extensions` | `NativeBuffer` |

Find the Studio examples in `Editor/Documentation/Examples/StudioTools/` in the [Ada checkout](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools). Start from the example matching the host. For an engine plugin keep Swift sources in the developer's package, register one system or resource and verify it runs exactly once in the consuming app. For Ada AI keep the effect `read`. AI authorization never enables files, sockets or native calls.

## Prove independence

1. Give the plugin a stable ID. Keep UI, behavior, provider protocol, configuration defaults and examples in the package. Ship the executable `.ada` source for every new Studio system package.
2. Keep credentials, absolute program paths and access decisions on the user's machine. Name supported platforms and report missing capabilities. API 5 is confined to desktop Studio. Signed binaries require Windows or Linux x64.
3. For a Studio plugin, install into a fresh project, review access, invoke the advertised action and observe the result. Change the action's result in the entry script, update the package and review again. Use the same Studio executable throughout.
4. Hand over the package tree, installation steps, access rationale, observed result and remaining host limitations. Only propose a new shared Studio capability if the required behavior is absent from the existing host.
