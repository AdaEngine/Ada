@_spi(AdaEngine) import AdaEngine
import Math

extension EditorSceneViewportModel {
    func pick2D(at screenPoint: Point) -> String? {
        guard let world else {
            return nil
        }

        let state = cameraState(for: viewportSize)
        let camera = SpritePickingCamera(
            entityID: cameraEntityID ?? 0,
            viewport: Rect(origin: .zero, size: viewportSize),
            projection: state.projection.makeClipView(),
            worldTransform: state.transform.matrix
        )
        guard let segment = camera.ray(at: screenPoint) else {
            return nil
        }

        if let owner = world.getResource(ScenePanelPicking.self)?.owner(at: segment.ray),
           let editorID = editorIDsByEntityID[owner] {
            return editorID
        }

        return world.getEntities()
            .compactMap { entity -> (editorID: String, sortZ: Float)? in
                guard
                    entity.id != cameraEntityID,
                    let editorID = editorIDsByEntityID[entity.id],
                    entity.isActive,
                    entity.components[Visibility.self] != .hidden,
                    let matrix = EditorPicking.worldMatrix(for: entity)
                else {
                    return nil
                }

                if let sprite = entity.components[Sprite.self] {
                    let candidate = SpritePickingCandidate(entityID: entity.id, sprite: sprite, worldTransform: matrix)
                    guard SpritePicker.hitTest(candidate, ray: segment.ray, maximumDistance: segment.maximumDistance, cameraID: camera.entityID) != nil else {
                        return nil
                    }
                } else {
                    // Keep camera/light/tile-map selection through the existing bounds fallback.
                    guard let distance = EditorPicking.intersectionDistance(ray: segment.ray, matrix: matrix, bounds: entity.components[BoundingComponent.self]),
                          distance <= segment.maximumDistance else {
                        return nil
                    }
                }
                return (editorID, matrix.origin.z)
            }
            .max { lhs, rhs in lhs.sortZ < rhs.sortZ }?
            .editorID
    }

    func pick3D(at screenPoint: Point) -> String? {
        guard let world else {
            return nil
        }

        let state = cameraState(for: viewportSize)
        guard let ray = EditorPicking.ray(
            point: screenPoint,
            viewportSize: viewportSize,
            cameraTransform: state.transform.matrix,
            projection: state.projection.makeClipView()
        ) else {
            return nil
        }

        return EditorMeshPicking.pick(
            ray: ray,
            world: world,
            authoredEntities: entitiesByEditorID,
            editorIDs: editorIDsByEntityID.merging(csgPreview.pickingIDs(in: self), uniquingKeysWith: { first, _ in first }),
            cameraID: cameraEntityID
        )
    }
}
