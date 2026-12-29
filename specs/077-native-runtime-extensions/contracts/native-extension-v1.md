# Native extension package and ABI v1

The ZIP root contains `native-extension.json` and an API JSON file. The manifest declares `schemaVersion`, `id`, `name`, `version`, `abiVersion`, `api`, and `windowsX64` with `library` and `dependencies`. Binaries are package-relative and live together under `bin/windows-x64/`. An optional `README.md` and `LICENSE` can accompany the package.

Declare each private DLL in `dependencies`, including dependencies of another private DLL. The player verifies declared DLLs and makes them available to regular imports, delayed imports, and forwarded exports. Windows system libraries and Windows API sets are resolved by the operating system.

The API declares `revision`, `namespace`, and `methods` with `name`, optional `documentation`, named `parameters` and a `result`. Supported kinds are `bool`, `int`, `float`, and `string`, with `void` allowed as the result. Import the extension's declared namespace using `import { ScoreTools } from "@example.score-tools/api.ada";`. Invoke a method as `ScoreTools.value(5)`.

The reference header `Sources/CAdaNativeExtension/include/AdaNativeExtension.h` defines the ABI. A DLL exports `ada_plugin_init_v1` with C calling conventions. It returns an ABI version, struct size, context, package identity, API revision, and invoke and shutdown pointers. Tick is optional. Invoke receives the validated method name and typed input array. It writes one typed result with a bounded host-owned UTF-8 buffer. The host checks returned tags and result length. Pointers passed into an invocation are borrowed for that invocation. A nonzero result status is a runtime diagnostic. Normal stop calls shutdown exactly once.

The player loads an exact checked package payload. For local Window Play, the extension must be enabled and approved for the exact manifest and bytes on the current computer. A portable build includes the pinned inventory and validates that inventory before initialization.
