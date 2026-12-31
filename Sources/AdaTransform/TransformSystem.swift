//
//  TransformSystem.swift
//  AdaEngine
//
//  Created by v.prusakov on 5/5/24.
//

#if canImport(Dispatch) && !os(WASI)
import Dispatch
#endif
@_spi(Internal) import AdaECS
import AdaUtils
import Math

/// A system that updates the global transform of the entity.
@PlainSystem
public struct TransformSystem {
    @Query<Transform, Ref<GlobalTransform>>
    private var query

    @FilterQuery<Transform, Ref<GlobalTransform>, Without<RelationshipComponent>>
    private var unparented

    public init(world _: World) {}

    public func update(context _: UpdateContext) async {
        if Scheduler.executingGraph?.containsSystem(ChildTransformSystem.self) == true {
            // The hierarchy pass owns both roots with children and their descendants.
            // Avoid publishing a temporary local matrix to global change observers.
            unparented.batched().updateChangedPairs(Transform.self, GlobalTransform.self) { transform in
                GlobalTransform(matrix: transform.matrix)
            }
        } else {
            // A standalone TransformSystem also handles entities with relationships.
            query.batched().updateChangedPairs(Transform.self, GlobalTransform.self) { transform in
                GlobalTransform(matrix: transform.matrix)
            }
        }
    }
}

/// A system that updates the global transform of the children of the entity.
@PlainSystem(dependencies: [
    .after(TransformSystem.self)
])
public struct ChildTransformSystem {
    private typealias ChangedNodes = FilterQuery<
        Transform, RelationshipComponent,
        Or<Changed<Transform>, Added<Transform>, Changed<RelationshipComponent>, Added<RelationshipComponent>, Added<GlobalTransform>>
    >

    @ChangedNodes
    private var query

    // Declare the writes performed by ID during traversal to the scheduler.
    @Query<Ref<GlobalTransform>> private var globalAccess
    @FilterQuery<Transform, RelationshipComponent, With<GlobalTransform>> private var hierarchy
    @Commands private var commands
    @Local private var forest: ForestPlan?

    public init(world _: World) {}

    public func update(context: UpdateContext) async {
        _ = globalAccess.wrappedValue
        let world = context.world
        if forest != nil {
            if forest?.apply(in: world, query: query, globals: globalAccess) == true {
                return
            }
            forest = nil
        }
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
    private struct Rows: Sendable {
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

    /// Only a complete, validated forest may reuse its traversal. The journal
    /// covers edits to links. Checking each chunk also catches unrelated migrations,
    /// removed transforms and missing globals, including moves between chunks.
    private struct ForestPlan: Sendable {
        let worldID: World.ID
        var cursor: UInt64
        var rows: QueryRowOrder
        let parents: [Int]
        let order: [Int]
        let spans: [Range<Int>]
        let spanForRow: [Int]

        // Resolve dirty rows to whole trees so descendants in other chunks
        // still follow their parents. Dense workloads use the original single pass.
        private static func selectedSpans(
            _ spans: [Range<Int>], spanForRow: [Int], rows: ChangedPairRows<Transform, GlobalTransform>
        ) -> [Range<Int>] {
            let chunks: [Int]
            switch unsafe rows.candidates {
            case nil: return spans
            case .groups(let groups): return groups.map { spans[$0] }
            case .chunks(let indices): chunks = indices
            }
            guard !chunks.isEmpty else { return [] }
            var selected = [Bool](repeating: false, count: spans.count)
            for index in chunks {
                let column = unsafe rows.columns[index]!
                for row in unsafe column.inputs.indices {
                    let i = column.start + row
                    let span = spanForRow[i]
                    if !selected[span], unsafe rows.needsUpdate(i) {
                        selected[span] = true
                    }
                }
            }
            return spans.indices.compactMap { selected[$0] ? spans[$0] : nil }
        }

        // Post-multiplying a pure translation changes only the last column.
        @inline(__always)
        private static func compose(_ parent: Transform3D, _ local: Transform) -> Transform3D {
            guard local.rotation == .identity, local.scale == .one else {
                return parent * local.matrix
            }
            var result = parent
            let t = local.position
            result.w = parent.x * t.x + parent.y * t.y + parent.z * t.z + parent.w
            return result
        }

        mutating func apply(in world: World, query: ChangedNodes, globals: Query<Ref<GlobalTransform>>) -> Bool {
            guard world.id == worldID else {
                return false
            }
            let changes = world.componentChanges.changedComponents(after: cursor)
            guard let components = changes.components, !components.contains(RelationshipComponent.identifier) else {
                return false
            }
            cursor = changes.cursor
            let parents = parents, order = order, spans = spans, spanForRow = spanForRow
            return unsafe query.batched().withChangedPairRows(
                Transform.self, RelationshipComponent.self, writing: globals.batched(), order: &rows
            ) { rows in
                let spans = unsafe Self.selectedSpans(spans, spanForRow: spanForRow, rows: rows)
                #if DEBUG
                ChildTransformSystem.forestSpanObserver.get()?(spans.count)
                #endif
                #if canImport(Dispatch) && !os(WASI)
                if spans.count > 1 {
                    DispatchQueue.concurrentPerform(iterations: spans.count) { i in
                        unsafe Self.propagate(spans[i], order: order, parents: parents, rows: rows)
                    }
                    return
                }
                #endif
                for span in spans {
                    unsafe Self.propagate(span, order: order, parents: parents, rows: rows)
                }
            }
        }

        // A span starts at a root and ends between trees. No ancestor or
        // mutable row can be shared by spans of a validated forest.
        private static func propagate(
            _ span: Range<Int>, order: [Int], parents: [Int], rows: ChangedPairRows<Transform, GlobalTransform>
        ) {
            for position in span {
                let index = order[position]
                let parent = parents[index]
                if parent >= 0, let result = unsafe rows.output(parent) {
                    unsafe rows.write(GlobalTransform(matrix: compose(result.matrix, rows.input(index))), at: index)
                } else if unsafe rows.needsUpdate(index) {
                    // A clean parent may carry a manually authored global. Match
                    // resolveGlobalTransform's order of multiplication from locals.
                    var matrix = unsafe rows.input(index).matrix
                    var ancestor = parent
                    while ancestor >= 0 {
                        matrix = unsafe rows.input(ancestor).matrix * matrix
                        ancestor = parents[ancestor]
                    }
                    unsafe rows.write(GlobalTransform(matrix: matrix), at: index)
                }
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
        var order: [Int] = []
        order.reserveCapacity(entries.count)
        var spans: [Range<Int>] = []
        var start = 0
        var parents = [Int](repeating: -1, count: entries.count)
        while let index = stack.popLast() {
            let entry = entries[index]
            if entry.parent == nil, order.count - start >= 4_096 {
                spans.append(start..<order.count)
                start = order.count
            }
            order.append(index)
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
                parents[next] = index
                stack.append(next)
            }
        }
        guard order.count == entries.count else {
            return false
        }
        spans.append(start..<order.count)
        let cursor = world.componentChanges.observe([RelationshipComponent.identifier])
        if world.componentChanges.changedComponents(after: cursor).components != nil {
            var spanForRow = [Int](repeating: 0, count: entries.count)
            for (index, span) in spans.enumerated() {
                for position in span { spanForRow[order[position]] = index }
            }
            forest = ForestPlan(
                worldID: world.id,
                cursor: cursor,
                rows: QueryRowOrder(entries.map(\.id), groupForRow: spanForRow, groupCount: spans.count),
                parents: parents,
                order: order,
                spans: spans,
                spanForRow: spanForRow
            )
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
    /// Number of independently schedulable groups of whole trees.
    static let forestSpanObserver = TaskLocal<(@Sendable (Int) -> Void)?>(wrappedValue: nil)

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

private extension ChangedPairRows where Input == Transform, Output == GlobalTransform {
    @inline(__always)
    func needsUpdate(_ index: Int) -> Bool {
        let c = unsafe columns[location[index]]!
        let row = index - c.start
        return unsafe c.local.changed[row].isNewerThan(lastTick: last, currentTick: current)
            || c.local.added[row].value == last.value
            || c.links.changed[row].isNewerThan(lastTick: last, currentTick: current)
            || c.links.added[row].value == last.value || c.global.added[row].value == last.value
    }

    @inline(__always)
    func input(_ index: Int) -> Input {
        let c = unsafe columns[location[index]]!
        return unsafe c.inputs[index - c.start]
    }

    @inline(__always)
    func output(_ index: Int) -> Output? {
        guard unsafe written[index] else {
            return nil
        }
        let c = unsafe columns[location[index]]!
        return unsafe c.outputs[index - c.start]
    }

    @inline(__always)
    func write(_ value: Output, at index: Int) {
        let c = unsafe columns[location[index]]!
        let row = index - c.start
        unsafe c.outputs[row] = value
        unsafe c.global.changed[row] = current
        unsafe written[index] = true
    }
}
