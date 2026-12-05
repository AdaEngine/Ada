import AdaAssets
import AdaECS
import AdaGeometry
@_spi(Internal) import AdaPhysics
@_spi(Internal) import AdaRender
import AdaTransform
import AdaUtils
import Math

/// A persistent transform within a group of placements sharing the same static model.
public struct SceneMeshPlacement: Codable, Equatable, Sendable {
    public var id: UInt64
    public var transform: Transform

    public init(id: UInt64, transform: Transform) {
        self.id = id
        self.transform = transform
    }
}

/// Collision generated for an individually placed model.
public enum SceneMeshStaticCollision: String, Codable, Equatable, Sendable {
    case none
    case box
    case meshTriangles
}

/// Model-local collision geometry on the authored owner, including in edit worlds without physics.
public struct SceneMeshCollisionGeometry: Component {
    public let surface: TriangleSurface
    let revision = RID()
    private let boxSize: Vector3?
    private let triangleSource: StaticTriangleMesh3DSource

    private init(surface: TriangleSurface, boxSize: Vector3? = nil) {
        self.surface = surface
        self.boxSize = boxSize
        self.triangleSource = StaticTriangleMesh3DSource(surface: surface)
    }

    static func prepare(
        model: ModelAsset3D,
        renderedRoot: Entity,
        mode: SceneMeshStaticCollision,
        boxSize: Vector3
    ) throws -> Self? {
        guard mode != .none else {
            return nil
        }
        if mode == .box {
            guard [boxSize.x, boxSize.y, boxSize.z].allSatisfy({ $0.isFinite && $0 > 0 }) else {
                throw AssetError.message("Static collision box dimensions must be finite and greater than zero.")
            }
            let unitBox = try CSGShape.box.surface(source: 0)
            return try Self(surface: unitBox.transformed(by: Transform3D(scale: boxSize)), boxSize: boxSize)
        }
        let prototype = try StaticSceneMesh.prototype(for: model)
        let surface = try StaticSceneMesh.collisionSurface(for: prototype, renderedRoot: renderedRoot)
        do {
            _ = try Shape3DResource.generateTriangleMesh(vertices: surface.positions, indices: surface.indices)
        } catch {
            throw AssetError.message("The model contains invalid or degenerate collision triangles.")
        }
        return Self(surface: surface)
    }

    static func install(_ geometry: Self?, on owner: Entity) {
        owner.components[Self.self] = geometry
        if geometry == nil, owner.components[SceneMeshCollisionStatus.self]?.colliderEntityID == nil {
            owner.components[SceneMeshCollisionStatus.self] = nil
        }
    }

    func physicsShape(at matrix: Transform3D) throws -> (shape: Shape3DResource, pose: Transform) {
        if let boxSize {
            try ScalarSolid.validateTransform(matrix)
            if let box = Self.orientedBox(size: boxSize, matrix: matrix) {
                return box
            }
        }
        // A sheared box cannot be described as a native oriented box. Its surface still represents it exactly.
        return (try triangleSource.makeShape(worldMatrix: matrix), Transform())
    }

    private static func orientedBox(size: Vector3, matrix: Transform3D) -> (Shape3DResource, Transform)? {
        let scale = Vector3(matrix.x.xyz.length, matrix.y.xyz.length, matrix.z.xyz.length)
        let dimensions = scale * size
        guard [dimensions.x, dimensions.y, dimensions.z].allSatisfy({ $0.isFinite && $0 > 0 }) else {
            return nil
        }
        let x = matrix.x.xyz / scale.x
        let y = matrix.y.xyz / scale.y
        let z = matrix.z.xyz / scale.z
        let tolerance: Float = 0.00001
        guard abs(x.dot(y)) < tolerance, abs(y.dot(z)) < tolerance, abs(z.dot(x)) < tolerance else {
            return nil
        }
        // A box is symmetric along each axis, so use a right-handed frame even under a reflected ancestor.
        let rotation = Transform3D(Vector4(x, 0), Vector4(y, 0), Vector4(x.cross(y), 0), [0, 0, 0, 1]).rotation.normalized
        let shape = Shape3DResource.generateBox(width: dimensions.x, height: dimensions.y, depth: dimensions.z)
        return (shape, Transform(rotation: rotation, position: matrix.origin))
    }
}

enum StaticSceneMesh {
    static func supportsCollision(_ model: ModelAsset3D) -> Bool {
        !model.meshes.isEmpty && model.animationClips.isEmpty && model.voxelTimeline == nil
            && !model.meshes.contains(where: \.hasMorphTargets)
            && !model.nodes.contains { $0.skinIndex != nil || $0.voxelAnimation != nil || $0.morphWeights?.isEmpty == false }
    }

    static func prototype(for model: ModelAsset3D) throws -> TerrainMeshPrototype {
        do {
            return try TerrainMeshPrototype(model: model)
        } catch TerrainMeshPrototypeError.unsupportedDeformation {
            throw AssetError.message("Choose a static model without animations, skinning, or morph targets.")
        } catch TerrainMeshPrototypeError.budgetExceeded {
            throw AssetError.message("The static model exceeds the supported geometry budget.")
        } catch TerrainMeshPrototypeError.unsupportedGeometry {
            throw AssetError.message("Static mesh tools require valid indexed triangle geometry with standard finite vertex attributes.")
        }
    }

    static func collisionSurface(for prototype: TerrainMeshPrototype, renderedRoot: Entity) throws -> TriangleSurface {
        let maximumIndices = 262_144 * 3
        let transforms = renderedNodeTransforms(in: renderedRoot)
        var result = TriangleSurface(positions: [], indices: [])
        for node in prototype.parts {
            guard let transform = transforms[node.nodeIndex] else {
                throw AssetError.message("The model's rendered node is unavailable for collision.")
            }
            for model in node.mesh.models {
                for part in model.parts where part.indexCount >= 3 {
                    try Task.checkCancellation()
                    guard part.indexCount <= maximumIndices - result.indices.count else {
                        throw AssetError.message("The model exceeds the triangle budget for static collision.")
                    }
                    let descriptor = part.meshDescriptor
                    let positions = descriptor.positions.elements
                    var source = TriangleSurface(positions: [], indices: [])
                    var remapped: [UInt32: UInt32] = [:]
                    for index in descriptor.indicies.prefix(part.indexCount) {
                        if let local = remapped[index] {
                            source.indices.append(local)
                        } else {
                            let local = UInt32(source.positions.count)
                            remapped[index] = local
                            source.positions.append(positions[Int(index)])
                            source.indices.append(local)
                        }
                    }
                    let placed = try source.transformed(by: transform)
                    let offset = UInt32(result.positions.count)
                    result.positions.append(contentsOf: placed.positions)
                    result.indices.append(contentsOf: placed.indices.map { $0 + offset })
                }
            }
        }
        return result
    }

    private static func renderedNodeTransforms(in root: Entity) -> [Int: Transform3D] {
        // Match ordinary model rendering even when its Transform cannot represent the raw GLB node matrix directly.
        var transforms: [Int: Transform3D] = [:]
        var pending = [(root, Transform3D.identity)]
        while let (entity, parent) = pending.popLast() {
            let matrix = parent * (entity.components[Transform.self]?.matrix ?? .identity)
            if let node = entity.components[ModelNode3DComponent.self] {
                transforms[node.nodeIndex] = matrix
            }
            pending.append(contentsOf: entity.children.map { ($0, matrix) })
        }
        return transforms
    }
}
