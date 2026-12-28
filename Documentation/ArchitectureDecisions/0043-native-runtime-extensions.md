# ADR-0043: Load native runtime extensions in the game process

- Status: Accepted
- Date: 2026-12-28
- Implementation: In progress

## Decision

An AdaScript project can install Windows x64 native packages under
`extensions/<id>/`. A project index pins exact content and activation.
The editor validates packages and records content approval separately on
each authoring computer. Static tooling uses the package API metadata.
The game player loads approved binaries through a versioned C interface.
Each API is represented as a typed, imported AdaScript namespace.

Window Play loads a validated package snapshot in the child. Windows
export stages only enabled extensions and the inventory the game verifies
at launch. Extension calls are serialized and game stop ends the runtime
session. The DLL remains resident for the process lifetime.

This decision extends the static-metadata model in
[ADR-0009](0009-adascript-runtime-configuration.md) and
[ADR-0010](0010-adascript-native-adaui-extension-registry.md) with an
independently distributed game-only ABI. The precompiled runtime preset and
the native AdaUI factory contracts retain their existing roles.

## Settings and ABI v2

The plugin manifest can declare portable integer settings and local sources for
private runtime dependencies. Studio renders the supported metadata and validates
the assembled payload before approval. The editor snapshots portable settings
and approved binaries for the player, and keeps authoring source paths local.

Existing v1 DLLs keep the original interface. A v2 DLL receives a borrowed,
package-scoped initialization context with validated values, private dependency
paths, and the launch mode. The player supplies an isolated working directory
for a Windows Play session with extensions. Vendor-specific setup and runtime
behavior belong to the separately distributed plugin.

## Acceptance

See the approved [native runtime extensions specification](../../specs/077-native-runtime-extensions/spec.md)
for the platform scope, author trust model and validation requirements.
