# ADR-0043: Load native runtime extensions in the game process

- Status: Accepted
- Date: 2026-12-28
- Implementation: In progress

## Decision

An AdaScript project can install native packages under `extensions/<id>/`.
One API and package identity can cover Windows x64, Linux x64 with glibc and
Android arm64. A project index pins exact content and activation.
The editor validates packages and records content approval separately on
each authoring computer. Static tooling uses the package API metadata.
The game player loads approved binaries through a versioned C interface.
Each API is represented as a typed, imported AdaScript namespace.

Window Play on Windows and Linux loads a validated package snapshot in the child.
Desktop export stages enabled extensions and the inventory the game verifies at
launch. Android packages the approved bytes under `lib/arm64-v8a/` and verifies
them against the signed inventory before loading from the installed native
library directory using the interpreter game path.
Extension calls are serialized and game stop ends the runtime session. Libraries
remain resident for the process lifetime.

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

Existing v1 libraries keep the original interface. A v2 library receives a borrowed,
package-scoped initialization context with validated values, private dependency
paths, and the launch mode. The player supplies an isolated working directory
for a desktop Play session with extensions. Vendor-specific setup and runtime
behavior belong to the separately distributed plugin.

## Acceptance

See the approved [native runtime extensions specification](../../specs/077-native-runtime-extensions/spec.md)
and [Linux and Android specification](../../specs/080-native-extensions-linux-android/spec.md)
for the platform scope, author trust model and validation requirements.
