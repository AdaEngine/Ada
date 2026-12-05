@_spi(AdaEngine) import AdaEngine
import Math

extension EditorSceneViewportModel {
    func drawMeshCollisionOverlay(in context: inout UIGraphicsContext, viewProjection: Transform3D, size: Size, theme: Theme) {
        guard showsMeshColliders, displayMode == .threeD,
              let selectedEditorID, let entity = runtimeEntity(for: selectedEditorID), entity.isActive,
              let geometry = entity.components[SceneMeshCollisionGeometry.self],
              let matrix = gizmoWorldMatrix(for: selectedEditorID, respectingTransformGaps: true) else { return }

        let surface = geometry.surface
        let projected = surface.positions.map { project((matrix * Vector4($0, 1)).xyz, viewProjection: viewProjection, size: size) }
        var wire = Path()
        // The runtime surface is prevalidated. Each edge can be shown when both ends are in view.
        for offset in stride(from: 0, to: surface.indices.count, by: 3) {
            let a = projected[Int(surface.indices[offset])]
            let b = projected[Int(surface.indices[offset + 1])]
            let c = projected[Int(surface.indices[offset + 2])]
            appendCollisionEdge(a, b, to: &wire)
            appendCollisionEdge(b, c, to: &wire)
            appendCollisionEdge(c, a, to: &wire)
        }
        context.stroke(wire, with: theme.editorColors.blue, style: StrokeStyle(lineWidth: 1.5))
    }

    private func appendCollisionEdge(_ a: Vector2?, _ b: Vector2?, to wire: inout Path) {
        guard let a, let b else {
            return
        }
        wire.move(to: a)
        wire.addLine(to: b)
    }
}
