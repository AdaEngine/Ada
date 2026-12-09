import Foundation

/// Validated scalar fields of the `AdaPhysics.PhysicsBody3DComponent` scene component.
///
/// Shapes are decoded by the engine; this type checks that a body has at least one and that every number the
/// solver reads is finite, so a bad value cannot reach Box3D.
public struct AdaWebPlayerPhysicsBody3D: Equatable, Sendable {
    public enum Mode: String, Sendable { case `static`, dynamic, kinematic }

    /// A decoded shape's dimensions. Triangle meshes are checked by the engine's mesh decoder.
    public enum Shape: Equatable, Sendable {
        case box(halfExtents: [Double])
        case sphere(radius: Double)
        case other
    }

    public let mode: Mode

    /// - Parameters mirror Studio's payload; every `nil` uses Studio's default. `shapeCount` is the number of decoded shapes.
    /// - Throws: ``AdaWebPlayerProjectError`` for an unknown mode, no shapes, a non-finite gravity scale or velocity
    ///   component, a velocity without three components, or a negative or non-finite friction, restitution, density or mass.
    public init(
        mode: String?,
        gravityScale: Double?,
        linearVelocity: [Double]?,
        angularVelocity: [Double]?,
        friction: Double?,
        restitution: Double?,
        density: Double?,
        mass: Double?,
        shapeCount: Int
    ) throws {
        guard let parsed = Mode(rawValue: mode ?? Mode.dynamic.rawValue) else {
            throw AdaWebPlayerProjectError.invalid("Unsupported 3D body mode '\(mode ?? "")'; use static, dynamic or kinematic.")
        }
        guard shapeCount > 0 else { throw AdaWebPlayerProjectError.invalid("A 3D physics body needs at least one shape.") }
        guard (gravityScale ?? 1).isFinite else { throw AdaWebPlayerProjectError.invalid("3D body gravity scale must be finite.") }
        for (name, value) in [("linear velocity", linearVelocity), ("angular velocity", angularVelocity)] {
            if let value, value.count != 3 || !value.allSatisfy(\.isFinite) {
                throw AdaWebPlayerProjectError.invalid("3D body \(name) must be three finite numbers.")
            }
        }
        for (name, value) in [("friction", friction), ("restitution", restitution), ("density", density), ("mass", mass)] {
            if let value, !value.isFinite || value < 0 {
                throw AdaWebPlayerProjectError.invalid("3D body \(name) must be finite and not negative.")
            }
        }
        self.mode = parsed
    }

    /// Same as ``init(mode:gravityScale:linearVelocity:angularVelocity:friction:restitution:density:mass:shapeCount:)``,
    /// and also checks the shape dimensions. Box half extents and sphere radii must be finite and above 0.
    public init(
        mode: String?,
        gravityScale: Double?,
        linearVelocity: [Double]?,
        angularVelocity: [Double]?,
        friction: Double?,
        restitution: Double?,
        density: Double?,
        mass: Double?,
        shapes: [Shape]
    ) throws {
        try self.init(
            mode: mode,
            gravityScale: gravityScale,
            linearVelocity: linearVelocity,
            angularVelocity: angularVelocity,
            friction: friction,
            restitution: restitution,
            density: density,
            mass: mass,
            shapeCount: shapes.count
        )
        for shape in shapes {
            switch shape {
            case .box(let halfExtents):
                guard halfExtents.count == 3, halfExtents.allSatisfy({ $0.isFinite && $0 > 0 }) else {
                    throw AdaWebPlayerProjectError.invalid("3D body box half extents must be three finite numbers above 0.")
                }
            case .sphere(let radius):
                guard radius.isFinite, radius > 0 else {
                    throw AdaWebPlayerProjectError.invalid("3D body sphere radius must be a finite number above 0.")
                }
            case .other:
                break
            }
        }
    }
}
