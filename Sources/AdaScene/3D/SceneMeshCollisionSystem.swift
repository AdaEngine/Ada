import AdaECS
@_spi(Internal) import AdaPhysics
import AdaTransform
import AdaUtils
import Foundation
import Math

/// Publication state for the native collider associated with a placed model.
public struct SceneMeshCollisionStatus: Component {
    public let colliderEntityID: Entity.ID?
    public let error: String?
    public var isStale: Bool { colliderEntityID != nil && error != nil }
    let revision: RID
    let matrix: Transform3D
}

private struct SceneMeshCollider: Component {
    let ownerID: Entity.ID
}

/// Publishes complete shapes before the physics step, after scene instance parents are connected.
@PlainSystem(dependencies: [.afterIfPresent(Physics3DSyncSystem.self)])
struct SceneMeshCollisionSystem {
    @Query<Entity, SceneMeshCollisionGeometry> private var sources
    @Query<Entity, SceneMeshCollider> private var bodies
    @Res<Physics3DWorldHolder?> private var physicsWorld
    @Commands private var commands

    init(world _: World) {}

    func update(context: UpdateContext) {
        guard physicsWorld != nil else {
            return
        }
        bodies.forEach { body, link in
            guard Self.owner(for: link, in: context.world) == nil else {
                return
            }
            let bodyID = body.id
            commands.queue.push { world in
                guard Self.owner(for: link, in: world) == nil, let obsolete = world.getEntityByID(bodyID) else {
                    return
                }
                if let owner = world.getEntityByID(link.ownerID), owner.components[SceneMeshCollisionStatus.self]?.colliderEntityID == bodyID {
                    owner.components[SceneMeshCollisionStatus.self] = nil
                }
                Self.remove(obsolete, in: world)
            }
        }
        sources.forEach { owner, geometry in
            guard owner.components[Model3DSource.self] != nil, let matrix = Self.matrix(for: owner) else {
                return
            }
            let status = owner.components[SceneMeshCollisionStatus.self]
            guard status?.revision != geometry.revision || status?.matrix != matrix else {
                return
            }
            let ownerID = owner.id
            let revision = geometry.revision
            commands.queue.push { world in
                guard let owner = world.getEntityByID(ownerID), owner.components[Model3DSource.self] != nil,
                    let current = owner.components[SceneMeshCollisionGeometry.self], current.revision == revision,
                    Self.matrix(for: owner) == matrix, let physics = world.getResource(Physics3DWorldHolder.self)?.world
                else { return }
                Self.publish(current, matrix: matrix, owner: owner, world: world, physics: physics)
            }
        }
    }

    private static func owner(for collider: SceneMeshCollider, in world: World) -> Entity? {
        guard let owner = world.getEntityByID(collider.ownerID), owner.components[Model3DSource.self] != nil,
            owner.components[SceneMeshCollisionGeometry.self] != nil, matrix(for: owner) != nil
        else { return nil }
        return owner
    }

    private static func matrix(for owner: Entity) -> Transform3D? {
        var current: Entity? = owner
        var seen: Set<Entity.ID> = []
        var matrix = Transform3D.identity
        var inheritsTransform = true
        while let entity = current {
            guard entity.isActive, seen.insert(entity.id).inserted else {
                return nil
            }
            if inheritsTransform, let transform = entity.components[Transform.self] {
                matrix = transform.matrix * matrix
            } else {
                inheritsTransform = false
            }
            current = entity.parent
        }
        return matrix
    }

    private static func publish(
        _ geometry: SceneMeshCollisionGeometry,
        matrix: Transform3D,
        owner: Entity,
        world: World,
        physics: PhysicsWorld3D
    ) {
        let previous = owner.components[SceneMeshCollisionStatus.self]?.colliderEntityID.flatMap { world.getEntityByID($0) }
        do {
            let (shape, pose) = try geometry.physicsShape(at: matrix)
            try shape.prepareStaticCollision(metrics: physics.collisionPreparationMetrics)
            // Box3D receives world units here. The authored entity still owns scene transforms and the collider link.
            let replacement = world.spawn("Static Mesh Collision") {
                pose
                PhysicsBody3DComponent(shapes: [shape], mode: .static)
                TransientEntity()
                SceneMeshCollider(ownerID: owner.id)
            }
            Physics3DSyncSystem.initializeImmediately(replacement, in: physics)
            if let previous { remove(previous, in: world) }
            owner.components[SceneMeshCollisionStatus.self] = .init(
                colliderEntityID: replacement.id, error: nil, revision: geometry.revision, matrix: matrix
            )
        } catch {
            owner.components[SceneMeshCollisionStatus.self] = .init(
                colliderEntityID: previous?.id,
                error: "Could not prepare static mesh collision: \(error.localizedDescription)",
                revision: geometry.revision,
                matrix: matrix
            )
        }
    }

    private static func remove(_ collider: Entity, in world: World) {
        _ = Physics3DSyncSystem.suspendImmediately(collider)
        world.removeEntity(collider)
    }
}
