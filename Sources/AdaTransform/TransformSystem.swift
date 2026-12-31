//
//  TransformSystem.swift
//  AdaEngine
//
//  Created by v.prusakov on 5/5/24.
//

@_spi(Internal) import AdaECS
import AdaUtils
import Math

/// A system that updates the global transform of the entity.
@PlainSystem
public struct TransformSystem {
    private typealias LocalChange = Or<Changed<Transform>, Added<Transform>, Added<GlobalTransform>>

    @FilterQuery<Transform, Ref<GlobalTransform>, LocalChange>
    private var query

    @FilterQuery<Transform, Ref<GlobalTransform>, And<Without<RelationshipComponent>, LocalChange>>
    private var unparented

    public init(world _: World) {}

    public func update(context _: UpdateContext) async {
        if Scheduler.executingGraph?.containsSystem(ChildTransformSystem.self) == true {
            // The hierarchy pass owns both roots with children and their descendants.
            // Avoid publishing a temporary local matrix to global change observers.
            unparented.batched().forEach { transform, global in
                global.wrappedValue = GlobalTransform(matrix: transform.matrix)
            }
        } else {
            // A standalone TransformSystem also handles entities with relationships.
            query.batched().forEach { transform, global in
                global.wrappedValue = GlobalTransform(matrix: transform.matrix)
            }
        }
    }
}

/// A system that updates the global transform of the children of the entity.
@PlainSystem(dependencies: [
    .after(TransformSystem.self)
])
public struct ChildTransformSystem {
    @FilterQuery<
        Transform,
        RelationshipComponent,
        Or<
            Changed<Transform>,
            Added<Transform>,
            Changed<RelationshipComponent>,
            Added<RelationshipComponent>,
            Added<GlobalTransform>
        >
    >
    private var query

    // Declare the writes performed by ID during traversal to the scheduler.
    @Query<Ref<GlobalTransform>> private var globalAccess
    @FilterQuery<Transform, RelationshipComponent, With<GlobalTransform>> private var hierarchy
    @Commands private var commands

    public init(world _: World) {}

    public func update(context: UpdateContext) async {
        _ = globalAccess.wrappedValue
        let world = context.world
        let pending = sparseChanges(in: world)
        guard !pending.isEmpty else {
            return
        }
        let dirty = Set(pending.lazy.map { $0.id })
        var propagated: Set<Entity.ID> = []
        propagated.reserveCapacity(pending.count)
        func propagate(_ id: Entity.ID, transform: Transform, relationship: RelationshipComponent) {
            guard propagated.insert(id).inserted else {
                return
            }
            let global = resolveGlobalTransform(for: id, transform: transform, parent: relationship.parent, world: world)
            publish(global, for: id, world: world)
            updateChildren(relationship.children, world: world, parentTransform: global, propagated: &propagated)
        }
        for (id, transform, relationship) in pending {
            guard !propagated.contains(id),
                  !hasDirtyAncestor(id, relationship: relationship, dirty: dirty, world: world) else { continue }
            propagate(id, transform: transform, relationship: relationship)
        }
        // A cycle or incomplete list of children may have no reachable dirty root.
        for (id, transform, relationship) in pending where !propagated.contains(id) {
            propagate(id, transform: transform, relationship: relationship)
        }
    }

    private typealias Entry = (id: Entity.ID, transform: Transform, relationship: RelationshipComponent)

    /// Small edits can be applied directly from their snapshots. Once the number
    /// of dirty rows and immediate children warrants a forest walk, keep IDs only.
    private func sparseChanges(in world: World) -> [Entry] {
        let count = world.entities.entities.count
        let threshold = max(128, (count + 11) / 12)
        var touched = 0
        var pending: [Entry] = []
        var ids: [Entity.ID] = []
        let rows = query.batched()
        rows.forEachChangedPair(Transform.self, RelationshipComponent.self, adding: GlobalTransform.self) { id, local, links in
            if touched < threshold {
                touched += 1 + links.children.count
                if touched < threshold {
                    pending.append((id, local, links))
                    return
                }
                ids.reserveCapacity(count)
                ids.append(contentsOf: pending.lazy.map(\.id))
            }
            ids.append(id)
        }
        #if DEBUG
        Self.stagedEntryObserver.get()?(pending.count)
        #endif
        guard !ids.isEmpty else {
            return pending
        }
        if propagateForest(ids, world: world) {
            return []
        }
        // No writes have been issued. Replay the original filter for a sparse
        // traversal if the hierarchy cannot be validated as a complete forest.
        pending.removeAll(keepingCapacity: true)
        pending.reserveCapacity(ids.count)
        rows.forEachChangedPair(Transform.self, RelationshipComponent.self, adding: GlobalTransform.self) { id, local, links in
            pending.append((id, local, links))
        }
        return pending
    }

    // Bound the lookup table by the number of live entities, even if the ID
    // counter has advanced far past it. Gaps fall back to the sparse traversal.
    private struct Rows {
        let start: Int
        var rows: [Int]
        init(near id: Entity.ID, count: Int) {
            start = id &- count
            rows = Array(repeating: -1, count: count * 2 + 1)
        }

        subscript(_ id: Entity.ID) -> Int? {
            get {
                let offset = id &- start
                guard rows.indices.contains(offset), rows[offset] >= 0 else {
                    return nil
                }
                return rows[offset]
            }
            set {
                let offset = id &- start
                if rows.indices.contains(offset) { rows[offset] = newValue ?? -1 }
            }
        }
    }

    private struct ForestRow {
        let id: Entity.ID
        let transform: Transform
        let parent: Entity.ID?
        let children: Range<Int>
    }

    /// Large animated forests change many local transforms at once. Stage values only,
    /// then write the final matrices through bound ECS columns, never retaining row pointers.
    /// Any incomplete or cyclic hierarchy goes through the sparse path before the first write.
    private func propagateForest(_ pending: [Entity.ID], world: World) -> Bool {
        let count = world.entities.entities.count
        var entries: [ForestRow] = []
        var children: [Entity.ID] = []
        var indices = Rows(near: pending[0], count: count)
        var stack: [Int] = []
        entries.reserveCapacity(count)
        children.reserveCapacity(count)
        hierarchy.batched().forEachPair(Transform.self, RelationshipComponent.self) { id, transform, relationship in
            if relationship.parent == nil { stack.append(entries.count) }
            indices[id] = entries.count
            let start = children.count
            children.append(contentsOf: relationship.children)
            entries.append(ForestRow(id: id, transform: transform, parent: relationship.parent, children: start..<children.count))
        }
        var dirty = [Bool](repeating: false, count: entries.count)
        for id in pending {
            guard let index = indices[id] else {
                return false
            }
            dirty[index] = true
        }

        var globals = [Transform3D?](repeating: nil, count: entries.count)
        var visited = 0
        while let index = stack.popLast() {
            let entry = entries[index]
            visited += 1
            if let parent = entry.parent, let parentIndex = indices[parent],
               let global = globals[parentIndex] {
                globals[index] = global * entry.transform.matrix
            } else if dirty[index] {
                globals[index] = entry.parent == nil ? entry.transform.matrix : resolveGlobalTransform(
                    for: entry.id, transform: entry.transform, parent: entry.parent, world: world
                ).matrix
            }
            // Child IDs form an ordered set. Checking the reverse link makes the
            // walk single-parent. Disconnected cycles cannot be reached from a root.
            for child in children[entry.children] {
                guard let next = indices[child], entries[next].parent == entry.id else {
                    return false
                }
                stack.append(next)
            }
        }
        guard visited == entries.count else {
            return false
        }
        globalAccess.batched().replaceEach(GlobalTransform.self) { id in
            guard let index = indices[id], let matrix = globals[index] else {
                return nil
            }
            return GlobalTransform(matrix: matrix)
        }
        return true
    }

    #if DEBUG
    /// Number of complete relationship snapshots retained by the change scan.
    static let stagedEntryObserver = TaskLocal<(@Sendable (Int) -> Void)?>(wrappedValue: nil)

    /// Count individual publications when checking the sparse and batched traversal paths.
    static let scalarWriteObserver = TaskLocal<(@Sendable () -> Void)?>(wrappedValue: nil)
    #endif

    private func publish(_ global: GlobalTransform, for id: Entity.ID, world: World) {
        #if DEBUG
        Self.scalarWriteObserver.get()?()
        #endif
        // Transform normally requires this component. Replacing it in place also
        // records the current tick and notifies the component change journal.
        if world.has(GlobalTransform.self, in: id) {
            world.insert(global, for: id)
        } else {
            // A structural insert can move a row. Defer that exceptional case.
            commands.entity(id).insert(global)
        }
    }

    private func hasDirtyAncestor(
        _ entity: Entity.ID,
        relationship: RelationshipComponent,
        dirty: Set<Entity.ID>,
        world: World
    ) -> Bool {
        if let parent = relationship.parent, dirty.contains(parent) {
            return true
        }
        var parent = relationship.parent
        var visited: Set<Entity.ID> = [entity]
        while let id = parent, visited.insert(id).inserted {
            // Propagation stops at transformless nodes; descendants behind such
            // a gap must keep their own independent update.
            guard world.get(Transform.self, from: id) != nil else {
                return false
            }
            if dirty.contains(id) {
                return true
            }
            parent = world.get(RelationshipComponent.self, from: id)?.parent
        }
        return false
    }

    private func resolveGlobalTransform(
        for entity: Entity.ID,
        transform: Transform,
        parent: Entity.ID?,
        world: World
    ) -> GlobalTransform {
        var matrix = transform.matrix
        var parentId = parent
        var visited = Set([entity])

        while let currentParentId = parentId,
            visited.insert(currentParentId).inserted,
            let parentTransform = world.get(Transform.self, from: currentParentId) {
            matrix = parentTransform.matrix * matrix
            parentId = world.get(RelationshipComponent.self, from: currentParentId)?.parent
        }

        return GlobalTransform(matrix: matrix)
    }

    /// Update the children of the entity.
    ///
    /// - Parameter children: The children of the entity.
    /// - Parameter parentTransform: The parent transform of the entity.
    private func updateChildren(
        _ children: some Sequence<Entity.ID>,
        world: World,
        parentTransform: GlobalTransform,
        propagated: inout Set<Entity.ID>
    ) {
        for child in children {
            guard propagated.insert(child).inserted, let childTransform = world.get(Transform.self, from: child) else {
                continue
            }

            let newMatrix = parentTransform.matrix * childTransform.matrix
            publish(GlobalTransform(matrix: newMatrix), for: child, world: world)

            if let relationship = world.get(RelationshipComponent.self, from: child) {
                updateChildren(relationship.children, world: world, parentTransform: GlobalTransform(matrix: newMatrix), propagated: &propagated)
            }
        }
    }
}
