import AdaECS
import Math

/// A live AdaUI surface. Attachment placement is in metres, content layout is in points.
@MainActor
public struct Attachment {
    public enum Axis { case x, y, z }
    public let id: AnyHashable
    package var size = Size(width: 0.2, height: 0.1)
    package var position = Vector3.zero
    package var rotation = Quat(x: 0, y: 0, z: 0, w: 1)
    package var owner: Entity?
    package var density: Float = 1000
    var content: AnyView

    public init<ID: Hashable, Content: View>(id: ID, @ViewBuilder content: () -> Content) {
        self.id = id
        self.content = AnyView(content())
    }

    public func frame(width: Float, height: Float) -> Self {
        var result = self
        result.size = Size(width: width, height: height)
        return result
    }

    public func position(x: Float, y: Float, z: Float) -> Self {
        var result = self
        result.position = Vector3(x, y, z)
        return result
    }

    public func offset(z: Float) -> Self {
        var result = self
        result.position.z += z
        return result
    }

    public func rotation3DEffect(_ angle: Angle, axis: Axis) -> Self {
        let vector: Vector3 = switch axis {
        case .x: [1, 0, 0]
        case .y: [0, 1, 0]
        case .z: [0, 0, 1]
        }
        var result = self
        result.rotation = (Transform3D(quat: Quat(axis: vector, angle: angle.radians)) * Transform3D(quat: rotation)).rotation
        return result
    }

    public func parent(_ entity: Entity) -> Self {
        var result = self
        result.owner = entity
        return result
    }

    /// The number of logical AdaUI points in a metre of panel space.
    public func pointsPerMeter(_ value: Float) -> Self {
        var result = self
        result.density = value
        return result
    }

    package var isValid: Bool {
        size.width > 0 && size.height > 0 && density > 0 &&
            [
                size.width, size.height, density, position.x, position.y, position.z,
                rotation.x, rotation.y, rotation.z, rotation.w
            ].allSatisfy(\.isFinite)
    }
}

@resultBuilder
public enum AttachmentBuilder {
    public static func buildExpression(_ value: Attachment) -> [Attachment] { [value] }
    public static func buildExpression(_ values: [Attachment]) -> [Attachment] { values }
    public static func buildBlock(_ parts: [Attachment]...) -> [Attachment] { parts.flatMap { $0 } }
    public static func buildEither(first: [Attachment]) -> [Attachment] { first }
    public static func buildEither(second: [Attachment]) -> [Attachment] { second }
    public static func buildOptional(_ part: [Attachment]?) -> [Attachment] { part ?? [] }
    public static func buildArray(_ parts: [[Attachment]]) -> [Attachment] { parts.flatMap { $0 } }
}
