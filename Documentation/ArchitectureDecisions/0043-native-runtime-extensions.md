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

## Acceptance

See the approved [native runtime extensions specification](../../specs/077-native-runtime-extensions/spec.md)
for the platform scope, author trust model and validation requirements.
