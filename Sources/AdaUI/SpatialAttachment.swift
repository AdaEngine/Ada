import AdaECS
import AdaText
import Math

/// Physical settings stored with a world-space UI component. Transform owns the pose.
public struct WorldSpaceUI: Sendable, Codable, Hashable {
    public enum Billboard: String, Codable, Sendable { case none, camera }

    public var width: Float = 0.2
    public var height: Float = 0.1
    public var pointsPerMeter: Float = 1000
    public var billboard: Billboard = .none
    public var depthTest = true
    public var interactive = true

    public init() {}

    public var isValid: Bool {
        [width, height, pointsPerMeter].allSatisfy { $0.isFinite && $0 > 0 }
            && (width * pointsPerMeter).isFinite && (height * pointsPerMeter).isFinite
    }

    private enum CodingKeys: String, CodingKey { case width, height, pointsPerMeter, billboard, depthTest, interactive }

    public init(from decoder: any Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        width = try values.decodeIfPresent(Float.self, forKey: .width) ?? width
        height = try values.decodeIfPresent(Float.self, forKey: .height) ?? height
        pointsPerMeter = try values.decodeIfPresent(Float.self, forKey: .pointsPerMeter) ?? pointsPerMeter
        billboard = try values.decodeIfPresent(Billboard.self, forKey: .billboard) ?? billboard
        depthTest = try values.decodeIfPresent(Bool.self, forKey: .depthTest) ?? depthTest
        interactive = try values.decodeIfPresent(Bool.self, forKey: .interactive) ?? interactive
        guard isValid else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Expected positive finite panel dimensions and density."))
        }
    }
}

/// A live AdaUI surface. Attachment placement is in metres, content layout is in points.
@MainActor
public struct Attachment {
    public enum Axis { case x, y, z }
    public package(set) var id: AnyHashable
    package var facing: WorldSpaceUI.Billboard = .none
    package var testsDepth = true
    package var interactive = true
    package var sourceID: ObjectIdentifier?
    package var generation: UInt64 = 0
    package var scriptIdentity: AnyObject?
    var supplied: UIView?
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

    public func billboard(_ mode: WorldSpaceUI.Billboard) -> Self {
        var result = self
        result.facing = mode
        return result
    }

    public func depthTest(_ enabled: Bool) -> Self {
        var result = self
        result.testsDepth = enabled
        return result
    }

    public func allowsHitTesting(_ enabled: Bool) -> Self {
        var result = self
        result.interactive = enabled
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

/// An AdaScript spatial root is expanded by its world-space owner, before ordinary layout.
package struct SpatialGroup: View {
    package let make: @MainActor () throws -> [Attachment]
    package init(make: @escaping @MainActor () throws -> [Attachment]) { self.make = make }
    package var body: some View { Text("SpatialView requires World Space") }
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
