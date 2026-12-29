# Standalone Steamworks 1.0 contract

The native ABI is owned by AdaEngine. AdaEngine/Steamworks ships the package manifest, a Windows x64 adapter DLL, the AdaScript signatures and setup documentation. The version is 1.0.0. The package imports as `@adaengine.steamworks/api.ada`.

The adapter reads the package's positive 32-bit App ID from the ABI v2 launch context. The manifest declares a developer-supplied redistributable. Studio supplies the approved bytes through the generic package inventory. The adapter owns the SDK symbol checks, lifecycle and the development App ID hint.

See [the native extension author guide](../../../Tools/NativeExtensions/README.md) for the settings and launch context contracts.
