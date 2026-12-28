# Steamworks native extension implementation plan

[Approved specification](spec.md)

## Technical Context

- AdaEngine Swift 6.2 language mode and Windows x64 native extension ABI v1. Use MSVC to build an Ada-owned C adapter and Swift Testing for the Studio paths.
- Distinguish the downloaded package's immutable files, the machine-local SDK selection, and the complete player payload. Resolve and pin the approved Valve dependency into the same snapshot used for Window Play and export.
- Keep the App ID in the existing project setting. Pass its expected value inside the dedicated player process. Use the existing temporary developer working directory for Window Play. Let Steam establish release launch context.
- Preserve the legacy preview route and guard against enabling both integrations together. Make the native package available through both existing local ZIP commands.

## Constitution Check

The approved release version is 1.0.0. Use the separate preview and native package identities. Keep the 079 scope in this isolated worktree. Record focused Red, Green and Refactor results, then the platform and deployment evidence. Use the approved existing Studio controls and preserve editor package trust.

## Ownership and validation

- `Tools/Steamworks/Native` owns adapter source, metadata, packaging and fixture-driven Windows validation. Publish source under the existing AdaEngine/Steamworks repository with a reproducible build.
- `EditorNativeExtensions` owns the native manifest, approval and player snapshot. `EditorSteamworksAddon` retains legacy receipts and SDK selection. The Store local ZIP path reuses these owners. The Windows player and exporter own launch context and staged runtime payload.
- Update the discoverable Steamworks DocC article, the native extensions guide, offline catalog, package README and Store listing. Verify English and Russian diagnostics, the Windows example, scope and documentation checks.
- Check Windows installation and full store release with an authorized publisher and live achievement on a private Steam depot. Treat missing platform or publisher evidence as blocked.

[Research](research.md) · [Data model](data-model.md) · [Contract](contracts/steamworks-native.md) · [Quickstart](quickstart.md) · [Tasks](tasks.md)
