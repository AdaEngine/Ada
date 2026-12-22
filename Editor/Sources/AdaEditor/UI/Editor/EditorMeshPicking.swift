@_spi(AdaEngine) import AdaEngine
// swiftlint:disable:next duplicate_imports
@_spi(Internal) import AdaEngine
import Math

/// Broad-phase boxes only reject candidates. A static mesh is selected at its actual surface,
/// so merged city geometry and empty space inside its bounds cannot hide another model.
@MainActor
enum EditorMeshPicking {
    private struct Candidate {
        let editorID: String
        let ray: Ray
        let minimumDistance: Float
        let mesh: Mesh?
        let skin: [Transform3D]
        let usesBounds: Bool
        var isTerrain = false
    }

    static func pick(ray: Ray, world: World, authoredEntities: [String: Entity.ID], editorIDs: [Entity.ID: String], cameraID: Entity.ID?) -> String? {
        if let owner = world.getResource(ScenePanelPicking.self)?.owner(at: ray),
           let editorID = editorIDs[owner] {
            return editorID
        }
        var candidates: [Candidate] = []
        var animatedBounds = AnimatedBounds3D()
        for entity in world.getEntities() {
            guard entity.id != cameraID, let editorID = editorIDs[entity.id],
                let matrix = EditorPicking.worldMatrix(for: entity, requiringVisible: true),
                let localRay = EditorPicking.localRay(ray, matrix: matrix) else { continue }
            if entity.components[Terrain3DSource.self] != nil {
                if let queries = entity.components[MeshTerrain3DSourceSurface.self]?.queries ?? entity.components[Terrain3DSourceSurface.self]?.queries,
                    let distance = terrainDistance(ray: localRay, queries: queries) {
                    candidates.append(Candidate(editorID: editorID, ray: localRay, minimumDistance: distance, mesh: nil, skin: [], usesBounds: true, isTerrain: true))
                }
                // Generated chunks have no editor IDs; the authored source owns their query snapshot.
                continue
            }
            if let terrain = entity.components[Terrain3D.self] {
                // The authored terrain owns the surface; its generated tile children have no editor IDs.
                if let hit = EditorTerrainBrush.hit(ray: localRay, terrain: terrain) {
                    candidates.append(
                        Candidate(
                            editorID: editorID,
                            ray: localRay,
                            minimumDistance: hit.distance,
                            mesh: nil,
                            skin: [],
                            usesBounds: true,
                            isTerrain: true
                        )
                    )
                }
                continue
            }
            if let component = entity.components[Mesh3DComponent.self] {
                let mesh = component.mesh
                let skin = entity.components[SkinnedMesh3DComponent.self]?.matrices ?? []
                let weights = entity.components[MorphWeights3DComponent.self]?.weights ?? []
                let isMorphed = mesh.hasMorphTargets && weights.contains { $0.isFinite && $0 != 0 }
                let hasTriangles = mesh.models.contains { $0.parts.contains { $0.primitiveTopology == .triangleList || $0.primitiveTopology == .triangleStrip } }
                var bounds = skin.isEmpty ? mesh.bounds : animatedBounds.bounds(mesh: mesh, matrices: skin)
                if isMorphed, let current = bounds {
                    let displacement = mesh.models.reduce(Float(0)) { value, model in
                        model.parts.reduce(value) { max($0, $1.morphTargets?.maximumDisplacement(for: weights) ?? 0) }
                    }
                    let scale = skin.reduce(Float(1)) { max($0, $1.x.xyz.length, $1.y.xyz.length, $1.z.xyz.length) }
                    let growth = Vector3(displacement * scale)
                    bounds = AABB(min: current.min - growth, max: current.max + growth)
                }
                // An unbounded skin still needs a triangle test; it cannot be rejected using rest-pose bounds.
                let minimumDistance = bounds.flatMap { EditorPicking.rayAABBIntersectionDistance(ray: localRay, aabb: $0) }
                guard bounds == nil || minimumDistance != nil else { continue }
                candidates.append(
                    Candidate(
                        editorID: editorID,
                        ray: localRay,
                        minimumDistance: minimumDistance ?? 0,
                        mesh: mesh,
                        skin: skin,
                        usesBounds: (isMorphed && bounds != nil) || !hasTriangles
                    )
                )
            } else {
                // Imported roots and transform-only generated groups have no selectable surface.
                // Keep the small bounds fallback for authored cameras, lights and empty entities.
                guard authoredEntities[editorID] == entity.id, entity.components[Model3DSource.self] == nil,
                    let distance = EditorPicking.intersectionDistance(ray: ray, matrix: matrix, bounds: entity.components[BoundingComponent.self]) else { continue }
                candidates.append(Candidate(editorID: editorID, ray: localRay, minimumDistance: distance, mesh: nil, skin: [], usesBounds: true))
            }
        }
        candidates.sort { $0.minimumDistance < $1.minimumDistance }
        var selectedID: String?
        var selectedIsTerrain = false
        var nearest = Float.greatestFiniteMagnitude
        for candidate in candidates {
            if candidate.minimumDistance > nearest { break }
            let distance: Float?
            if let mesh = candidate.mesh, !candidate.usesBounds {
                distance = intersection(ray: candidate.ray, mesh: mesh, skin: candidate.skin, maximumDistance: nearest)?.distance
            } else {
                // Morph deltas currently live in a GPU texture. Preserve conservative picking for those poses.
                distance = candidate.minimumDistance
            }
            // The retained source owns selection at coincident joined triangles,
            // so the artist can pick and move it after its draw is replaced.
            if let distance, distance < nearest || (distance == nearest && selectedIsTerrain && !candidate.isTerrain) {
                nearest = distance
                selectedID = candidate.editorID
                selectedIsTerrain = candidate.isTerrain
            }
        }
        return selectedID
    }

    static func terrainDistance(ray: Ray, queries: TerrainSurfaceQueries) -> Float? {
        guard let hit = try? queries.raycast(ray) else {
            return nil
        }
        let direction = ray.direction
        let length = (Double(direction.x) * Double(direction.x) + Double(direction.y) * Double(direction.y) + Double(direction.z) * Double(direction.z)).squareRoot()
        guard length.isFinite, length > 0 else {
            return nil
        }
        // Source queries normalize local rays; other candidates retain the original world-ray parameter.
        let distance = hit.preciseDistance / length
        guard distance.isFinite, distance >= 0, distance <= Double(Float.greatestFiniteMagnitude) else {
            return nil
        }
        return Float(distance)
    }

    struct DecalHit {
        let editorID: String
        let matrix: Transform3D
        let node: Decal3DSource.ModelNode?
        let point: Vector3
        let normal: Vector3
    }

    static func staticSurface(ray: Ray, world: World) -> Vector3? {
        staticSurfaceDistance(ray: ray, world: world).map { ray.origin + ray.direction * $0 }
    }

    private static func staticSurfaceDistance(ray: Ray, world: World) -> Float? {
        var distance = Float.greatestFiniteMagnitude
        for entity in world.getEntities() {
            guard let mesh = entity.components[Mesh3DComponent.self]?.mesh, !mesh.hasMorphTargets,
                  entity.components[SkinnedMesh3DComponent.self] == nil,
                  let matrix = EditorPicking.worldMatrix(for: entity, requiringVisible: true),
                  let hit = staticMeshDistance(ray: ray, mesh: mesh, matrix: matrix, maximum: distance) else { continue }
            distance = hit
        }
        return distance < .greatestFiniteMagnitude ? distance : nil
    }

    static func instanceHit(ray: Ray, owner: Entity) -> UInt64? {
        guard let world = owner.world,
              let rootID = owner.components[Model3DSourceState.self]?.rootEntityID,
              let root = world.getEntityByID(rootID) else {
            return nil
        }
        var pending = [root]
        var distance = staticSurfaceDistance(ray: ray, world: world) ?? .greatestFiniteMagnitude
        var id: UInt64?
        while let entity = pending.popLast() {
            pending.append(contentsOf: entity.children)
            guard let batch = entity.components[Mesh3DInstancesComponent.self],
                  let matrix = EditorPicking.worldMatrix(for: entity, requiringVisible: true) else { continue }
            for instance in batch.instances {
                let worldMatrix = matrix * instance.transform
                if let hit = staticMeshDistance(ray: ray, mesh: batch.mesh, matrix: worldMatrix, maximum: distance) {
                    distance = hit
                    id = instance.id
                }
            }
        }
        return id
    }

    private static func staticMeshDistance(ray: Ray, mesh: Mesh, matrix: Transform3D, maximum: Float) -> Float? {
        guard let local = EditorPicking.localRay(ray, matrix: matrix) else {
            return nil
        }
        guard let minimum = EditorPicking.rayAABBIntersectionDistance(ray: local, aabb: mesh.bounds), minimum <= maximum else {
            return nil
        }
        return intersection(ray: local, mesh: mesh, skin: [], maximumDistance: maximum)?.distance
    }

    /// Intersects submitted mesh geometry without the editor's transform-only bounds fallback.
    static func renderedMeshDistance(
        ray: Ray, mesh: Mesh, matrix: Transform3D, skin: [Transform3D] = [], maximum: Float
    ) -> Float? {
        guard !skin.isEmpty else {
            return staticMeshDistance(ray: ray, mesh: mesh, matrix: matrix, maximum: maximum)
        }
        guard let local = EditorPicking.localRay(ray, matrix: matrix) else {
            return nil
        }
        var animatedBounds = AnimatedBounds3D()
        if let bounds = animatedBounds.bounds(mesh: mesh, matrices: skin) {
            guard let lowerBound = EditorPicking.rayAABBIntersectionDistance(ray: local, aabb: bounds), lowerBound <= maximum else {
                return nil
            }
        }
        return intersection(ray: local, mesh: mesh, skin: skin, maximumDistance: maximum)?.distance
    }

    static func decalHit(
        ray: Ray, world: World, authoredEntities: [String: Entity.ID], editorIDs: [Entity.ID: String], cameraID: Entity.ID?
    ) -> DecalHit? {
        // Include unsupported visible surfaces in the ordinary pick so a decal
        // cannot stamp a hidden wall through foreground geometry.
        guard let ownerID = pick(ray: ray, world: world, authoredEntities: authoredEntities, editorIDs: editorIDs, cameraID: cameraID),
              let entityID = authoredEntities[ownerID], let owner = world.getEntityByID(entityID),
              owner.components[Terrain3D.self] == nil, owner.components[Terrain3DSource.self] == nil else { return nil }
        var entities = [owner]
        var closest: (entity: Entity, matrix: Transform3D, triangle: TriangleHit)?
        while let entity = entities.popLast() {
            if entity.id == owner.id || editorIDs[entity.id] == ownerID {
                entities.append(contentsOf: entity.children)
                guard let mesh = entity.components[Mesh3DComponent.self],
                      let matrix = EditorPicking.worldMatrix(for: entity, requiringVisible: true),
                      let local = EditorPicking.localRay(ray, matrix: matrix),
                      let hit = intersection(
                        ray: local,
                        mesh: mesh.mesh,
                        skin: entity.components[SkinnedMesh3DComponent.self]?.matrices ?? [],
                        maximumDistance: closest?.triangle.distance ?? .greatestFiniteMagnitude
                      ) else { continue }
                closest = (entity, matrix, hit)
            }
        }
        guard let closest, let mesh = closest.entity.components[Mesh3DComponent.self],
              closest.entity.components[SkinnedMesh3DComponent.self] == nil, !mesh.mesh.hasMorphTargets,
              mesh.materials.indices.contains(closest.triangle.part.materialIndex),
              let material = mesh.materials[closest.triangle.part.materialIndex] as? PBRMaterial,
              material.effectiveAlphaMode == .opaque, material.graphMaterial == nil,
              closest.triangle.part.primitiveTopology == .triangleList else { return nil }

        let node: Decal3DSource.ModelNode?
        if closest.entity.id == owner.id {
            node = nil
        } else {
            guard let binding = closest.entity.components[ModelNode3DComponent.self],
                  let source = owner.components[Model3DSourceState.self], binding.modelRoot == source.rootEntityID else { return nil }
            node = .init(source: source.reference.source, index: binding.nodeIndex, name: closest.entity.name)
        }
        let normal = (closest.matrix.inverse.transpose * Vector4(closest.triangle.normal, 0)).xyz.normalized
        return DecalHit(editorID: ownerID, matrix: closest.matrix, node: node, point: ray.origin + ray.direction * closest.triangle.distance, normal: normal)
    }

    private struct TriangleHit {
        let distance: Float
        let part: Mesh.Part
        let normal: Vector3
    }

    private static func intersection(ray: Ray, mesh: Mesh, skin: [Transform3D], maximumDistance: Float) -> TriangleHit? {
        var nearest = maximumDistance
        var hit: TriangleHit?
        for model in mesh.models {
            for part in model.parts {
                let descriptor = part.meshDescriptor
                var positions = descriptor.positions.elements
                if !skin.isEmpty, let joints = descriptor[MeshDescriptor.jointIndices]?.elements,
                    let weights = descriptor[MeshDescriptor.jointWeights]?.elements,
                    joints.count == positions.count, weights.count == positions.count {
                    for index in positions.indices {
                        let point = Vector4(positions[index], 1)
                        var posed = Vector4.zero
                        for lane in 0..<4 where weights[index][lane] > 0 {
                            let joint = joints[index][lane]
                            guard joint.isFinite, joint >= 0, joint < Float(skin.count) else { continue }
                            posed += skin[Int(joint)] * point * weights[index][lane]
                        }
                        positions[index] = posed.xyz
                    }
                }
                let indices = descriptor.indicies
                let count = indices.isEmpty ? positions.count : indices.count
                let step: Int
                switch part.primitiveTopology {
                case .triangleList: step = 3
                case .triangleStrip: step = 1
                default: continue
                }
                guard count >= 3 else { continue }
                for offset in stride(from: 0, through: count - 3, by: step) {
                    let a = indices.isEmpty ? offset : Int(indices[offset])
                    let b = indices.isEmpty ? offset + 1 : Int(indices[offset + 1])
                    let c = indices.isEmpty ? offset + 2 : Int(indices[offset + 2])
                    guard positions.indices.contains(a), positions.indices.contains(b), positions.indices.contains(c),
                        let distance = triangleDistance(ray: ray, a: positions[a], b: positions[b], c: positions[c]), distance <= nearest else { continue }
                    nearest = distance
                    let normal = (positions[b] - positions[a]).cross(positions[c] - positions[a])
                    hit = TriangleHit(distance: distance, part: part, normal: normal)
                }
            }
        }
        return hit
    }

    nonisolated static func triangleDistance(ray: Ray, a: Vector3, b: Vector3, c: Vector3) -> Float? {
        let edge = b - a
        let secondEdge = c - a
        let cross = ray.direction.cross(secondEdge)
        let determinant = edge.dot(cross)
        // A relative tolerance works for both metre-sized and very small imported geometry.
        guard determinant.isFinite, abs(determinant) > Float.ulpOfOne * Math.sqrt(edge.squaredLength * cross.squaredLength) else {
            return nil
        }
        let inverse = 1 / determinant
        let offset = ray.origin - a
        let u = offset.dot(cross) * inverse
        guard u >= 0, u <= 1 else {
            return nil
        }
        let q = offset.cross(edge)
        let v = ray.direction.dot(q) * inverse
        guard v >= 0, u + v <= 1 else {
            return nil
        }
        let distance = secondEdge.dot(q) * inverse
        return distance.isFinite && distance >= 0 ? distance : nil
    }
}
