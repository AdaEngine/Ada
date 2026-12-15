import AdaRender
import AdaUtils

/// Persistent camera settings for a scene file. Runtime render targets, matrices
/// and computed viewport data are rebuilt by the renderer after scene loading.
public struct SceneCameraSettings: Codable, Sendable {
    public let projection: Projection
    public let isActive: Bool
    public let renderOrder: Int
    public let backgroundColor: Color
    public let clearFlags: CameraClearFlags
    private let postEffect: CameraEffectArtifact?
    private let overrides: [String: [Float]]?

    public init(camera: Camera) {
        postEffect = camera.postEffect?.artifact
        if let effect = camera.postEffect {
            var values: [String: [Float]] = [:]
            for uniform in effect.artifact.program.uniforms {
                values[uniform.name] = effect.value(for: uniform.name)
            }
            overrides = values
        } else {
            overrides = nil
        }
        projection = camera.projection
        isActive = camera.isActive
        renderOrder = camera.renderOrder
        backgroundColor = camera.backgroundColor
        clearFlags = camera.clearFlags
    }
    public func makeCamera() -> Camera {
        var camera = Camera()
        camera.projection = projection
        camera.isActive = isActive
        camera.renderOrder = renderOrder
        camera.backgroundColor = backgroundColor
        camera.clearFlags = clearFlags
        if let postEffect {
            do {
                let effect = try CameraPostEffect(artifact: postEffect)
                for (name, value) in overrides ?? [:] { try effect.setValue(value, for: name) }
                try camera.setPostEffect(effect)
            } catch {
                // Older scene callers expect nonthrowing reconstruction. Retain the original view on failure.
                return camera
            }
        }
        return camera
    }
}
