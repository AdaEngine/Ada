@_spi(AdaEngine) import AdaEngine
import Foundation

enum EditorGizmoOverlayModel {
    enum Glyph: String, CaseIterable {
        case directionalLight
        case pointLight
        case spotLight
        case camera
        case audio
        case transform
        case custom

        // The masks are filled silhouettes from the bundled Material Symbols
        // Rounded font. Its license is in Assets/Fonts.
        @MainActor private static let textures: [Self: Texture2D] = {
            var textures: [Self: Texture2D] = [:]
            for glyph in allCases {
                if let url = Bundle.editor.url(forResource: glyph.rawValue, withExtension: "png", subdirectory: "Assets/Icons/Viewport"),
                   let image = try? Image(contentsOf: url) {
                    textures[glyph] = Texture2D(image: image)
                }
            }
            return textures
        }()

        @MainActor func draw(in context: inout UIGraphicsContext, rect: Rect, tint: Color) {
            guard RenderEngine.shared != nil, let texture = Self.textures[self] else {
                return
            }
            context.drawRect(rect, texture: texture, color: tint)
        }
    }

    struct Icon: Equatable {
        var editorEntityID: String
        var kind: EditorGizmoKind
        var glyph: Glyph
        var name: String
        var position: Vector3
        var size: Float
        var color: Color?
        var isExplicit: Bool

        var sideLength: Float {
            size.isFinite ? max(24, min(72, size * 48)) : 48
        }
    }

    @MainActor
    static func icons(in world: World, editorIDsByEntityID: [Entity.ID: String]) -> [Icon] {
        // Bind only archetypes that can actually own an icon. Most authored entities
        // and imported mesh descendants have none of these components.
        let query = FilterQuery<Entity, Transform, Or<With<EditorGizmo>, With<Light2D>, With<SpotLightComponent>,
                                                      With<PointLightComponent>, With<DirectionalLightComponent>, With<Camera>, With<AudioComponent>>>(from: world)
        var icons: [Icon] = []
        query.batched().forEach { entity, transform in
            guard
                let editorID = editorIDsByEntityID[entity.id],
                let resolved = visibleGizmo(for: entity)
            else {
                return
            }

            icons.append(Icon(
                editorEntityID: editorID,
                kind: resolved.gizmo.kind,
                glyph: glyph(for: resolved.gizmo.kind, entity: entity),
                name: resolved.gizmo.name,
                // Projection expects world space, just like the transform handles.
                position: entity.components[GlobalTransform.self]?.matrix.origin ?? transform.position,
                size: resolved.gizmo.size,
                color: resolved.gizmo.color,
                isExplicit: resolved.isExplicit
            ))
        }
        return icons
    }

    @MainActor
    private static func glyph(for kind: EditorGizmoKind, entity: Entity) -> Glyph {
        switch kind {
        case .transform:
            return .transform
        case .camera:
            return .camera
        case .audio:
            return .audio
        case .custom:
            return .custom
        case .light:
            let light2D = entity.components[Light2D.self]
            if entity.components[DirectionalLightComponent.self] != nil || light2D?.kind == .directional {
                return .directionalLight
            }
            if entity.components[SpotLightComponent.self] != nil || (light2D?.spotAngle ?? 0) > 0 {
                return .spotLight
            }
            return .pointLight
        }
    }

    @MainActor
    static func visibleGizmo(for entity: Entity) -> (gizmo: EditorGizmo, isExplicit: Bool)? {
        if let gizmo = entity.components[EditorGizmo.self] {
            return gizmo.isEnabled ? (gizmo, true) : nil
        }

        if entity.components[Light2D.self] != nil || entity.components[SpotLightComponent.self] != nil || entity.components[PointLightComponent.self] != nil
            || entity.components[DirectionalLightComponent.self] != nil {
            return (EditorGizmo(name: entity.name, kind: .light), false)
        }

        if entity.components[Camera.self] != nil {
            return (EditorGizmo(name: entity.name, kind: .camera), false)
        }

        if entity.components[AudioComponent.self] != nil {
            return (EditorGizmo(name: entity.name, kind: .audio), false)
        }

        return nil
    }
}
