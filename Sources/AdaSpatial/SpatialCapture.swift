import AdaECS
import AdaTransform
import Math

public enum SpatialPhase: Sendable { case began, changed, ended, cancelled }

/// Positions are in scene metres. Convert both endpoints with the same parent transform.
public struct SpatialDragEvent: Sendable {
    public let phase: SpatialPhase
    public let target: Entity
    public let interactor: SpatialInteractor
    public let start: Vector3
    public let location: Vector3
    public let ray: Ray?

    package init(phase: SpatialPhase, target: Entity, grip: SpatialGrip, start: Vector3, location: Vector3) {
        self.phase = phase
        self.target = target
        self.interactor = grip.interactor
        self.start = start
        self.location = location
        self.ray = grip.ray
    }

    public func convert(_ point: Vector3, relativeTo parent: Entity) -> Vector3 {
        (SpatialHit.matrix(parent).inverse * Vector4(point, 1)).xyz
    }
}

package enum SpatialHit {
    package static func matrix(_ entity: Entity) -> Transform3D {
        var result = Transform3D.identity
        var next: Entity? = entity
        while let current = next {
            result = (current.components[Transform.self]?.matrix ?? .identity) * result
            next = current.parent
        }
        return result
    }

    /// Intersect a centred, unit-width plane facing -Z. UV origin is at the top left.
    package static func panel(_ grip: SpatialGrip, matrix: Transform3D, captured: Bool = false)
        -> (uv: Vector2, distance: Float)? {
        guard abs(matrix.determinant) > 1e-10 else {
            return nil
        }
        let inverse = matrix.inverse
        let origin = (inverse * Vector4(grip.ray?.origin ?? grip.pose.origin, 1)).xyz
        let local: Vector3
        let distance: Float
        if let ray = grip.ray {
            let direction = (inverse * Vector4(ray.direction, 0)).xyz
            guard direction.z > 0.00001 else {
                return nil
            }
            distance = -origin.z / direction.z
            guard distance >= 0 else {
                return nil
            }
            local = origin + direction * distance
        } else {
            distance = abs(origin.z) * matrix.scale.z
            guard captured || (distance <= 0.035 && origin.z * matrix.scale.z <= 0.005) else {
                return nil
            }
            local = origin
        }
        guard distance.isFinite, local.x.isFinite, local.y.isFinite,
              captured || (abs(local.x) <= 0.5 && abs(local.y) <= 0.5) else {
                  return nil
              }
        return (Vector2(local.x + 0.5, 0.5 - local.y), distance)
    }
}
