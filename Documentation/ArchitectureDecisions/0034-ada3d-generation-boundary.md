# ADR-0034 — Run Ada3D outside the game and transfer one portable model

- Status: Proposed
- Implementation: Planned
- Date: 2026-12-19
- Scope: [Ada3D local baseline](../../specs/047-ada3d/spec.md)

## Context

The [existing procedural generator](0026-scripted-asset-generation-and-autonomous-studio.md) runs AdaScript and produces repeatable geometry. Recovering a prop from a single image introduces GPU memory pressure, external weights and an experimental software stack. A game built from the prop should still open offline on another platform.

## Decision

Keep inference in a local process owned by [Ada3D](../../Ada3D/README.md). The researcher supplies one prepared image, pinned installed weights and an unused output location. Disable network access during execution. Preserve raw output and metadata separately from the deliverable. Publish a completed file only after validation. A failed or cancelled run must leave existing files intact.

Use one binary glTF 2.0 asset with embedded data, indexed triangles, finite normals and positions, Y up, metre units and a base-centred origin. Require nonzero height and at least one reachable triangle of nonzero area. Use a core material with linear vertex colours or a UV set and embedded PNG/JPEG. Declare whether metallic and roughness values are authored or defaults. Omit compression extensions, external URIs and active content. Never infer a hinge, collision shape or skeleton from appearance alone.

The creator imports explicitly. [NativeGLTFLoader](../../Sources/AdaAssets/GLTF/NativeGLTFLoader.swift) determines format support. [Studio model tools](../../Editor/Sources/AdaEditor/Agent/EditorAgentModelToolService.swift) own project import checks. [Model3DSource](../../Sources/AdaScene/3D/Model3DSource.swift) places the asset. A completed Play frame and visual inspection establish appearance.

## Alternatives and consequences

An in-process backend would share memory and failures with the renderer and complicate distribution. Hosted generation could reach smaller clients but introduces privacy, cost and availability decisions. Defer it. A file boundary costs extra disk space and makes progress reporting less direct, while allowing new providers without changes to the runtime.

Revisit when a measured local round trip works and a concrete Studio or Playground interaction requires background jobs. Any remote path needs separate consent, data retention and cost controls.
