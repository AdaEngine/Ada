import AdaUtils
import Atomics

/// Sequential query traversal that keeps column bindings for the current chunk.
/// Structural mutations must be deferred until `forEach` returns. No component
/// pointer or chunk metadata is retained after the traversal.
public struct BatchedQueryResult<B: QuertyTargetBuilder, F: Filter>: Sendable {
    @usableFromInline let state: QueryState

    /// Mutate every component in an unfiltered single-column query in traversal order.
    /// Each visit counts as a write. As with forEach, defer structural changes until traversal ends.
    @inlinable
    public func updateEach<Value: Component>(_ operation: (inout Value) -> Void)
    where B == QueryBuilderTargets<Ref<Value>>, F == NoFilter {
        guard let world = state.world else {
            return
        }
        let component = Ref<Value>._initState(world: world)
        let tick = world.currentTick
        let base = Ref<Value>._initFetch(world: world, state: component, lastTick: state.lastTick, currentTick: tick)
        for index in state.archetypeIndecies {
            let archetype = world.storageArchetypes.archetypes[index]
            for chunk in archetype.chunks.chunks where !chunk.isEmpty {
                let fetch = Ref<Value>._setData(state: component, fetch: base, chunk: chunk, archetype: archetype)
                guard let values = unsafe fetch.data, let changes = unsafe fetch.change else { continue }
                if fetch.journal != nil {
                    for row in values.indices {
                        if let ref = Ref<Value>._queryFetch(for: Entity.queryPlaceholder, state: component, fetch: fetch, at: row) {
                            operation(&ref.wrappedValue)
                        }
                    }
                } else {
                    // Bound slices have the same count and only live for this chunk.
                    for row in values.indices {
                        unsafe operation(&values[row])
                        unsafe changes[row] = tick
                    }
                }
            }
        }
    }

    /// Visits matching rows in query order, preserving filters and `Ref` change ticks.
    @inlinable
    public func forEach(_ operation: (B.Components) throws -> Void) rethrows {
        guard let world = state.world else {
            return
        }
        let requiresEntity = B.requiresEntity
        let requiresRowEvaluation = F.requiresRowEvaluation
        for archetypeIndex in state.archetypeIndecies {
            let archetype = world.storageArchetypes.archetypes[archetypeIndex]
            for chunk in archetype.chunks.chunks where !chunk.isEmpty {
                // Match the ordinary iterator's per-chunk target/filter state lifetime.
                let states = B.initState(world: world)
                var fetches = B.initFetches(world: world, states: states, lastTick: state.lastTick)
                let filterState = F._initState(world: world)
                var filterFetch = F._initFetch(world: world, state: filterState, lastTick: state.lastTick, currentTick: world.currentTick)
                B.setChunk(states: states, fetches: &fetches, chunk: chunk, archetype: archetype)
                filterFetch = F._setData(state: filterState, fetch: filterFetch, chunk: chunk, archetype: archetype)
                for row in 0..<chunk.count {
                    if requiresRowEvaluation, !F.condition(state: filterState, fetch: filterFetch, at: row) { continue }
                    let entity: Entity
                    if requiresEntity {
                        guard let location = state.entities.entities[chunk.entities[row]] else { continue }
                        entity = archetype.entities[location.archetypeRow]
                    } else {
                        entity = Entity.queryPlaceholder
                    }
                    if let value = B.getQueryTargets(for: entity, states: states, fetches: fetches, at: row) {
                        try operation(value)
                    }
                }
            }
        }
    }
}

extension BatchedQueryResult {
    /// Avoid iterating a variadic filter pack per row when scanning for changed
    /// locals or relationships and newly installed global components. The same
    /// Changed and Added predicates still own the tick comparisons.
    @inlinable
    package func forEachChangedPair<First: Component, Second: Component, Third: Component>(
        _ first: First.Type,
        _ second: Second.Type,
        adding _: Third.Type,
        _ operation: (Entity.ID, First, Second) -> Void
    ) where B == QueryBuilderTargets<First, Second>,
            F == Or<Changed<First>, Added<First>, Changed<Second>, Added<Second>, Added<Third>> {
        forEachPair(
            first,
            second,
            matching: { _, fetch, row in
                let (left, newLeft, right, newRight, added) = fetch.fetches
                return Changed<First>.condition(state: (), fetch: left, at: row)
                    || Added<First>.condition(state: (), fetch: newLeft, at: row)
                    || Changed<Second>.condition(state: (), fetch: right, at: row)
                    || Added<Second>.condition(state: (), fetch: newRight, at: row)
                    || Added<Third>.condition(state: (), fetch: added, at: row)
            },
            operation
        )
    }

    /// Bind two read-only columns once per chunk. Only the ID is needed for joins.
    @inlinable
    package func forEachPair<First: Component, Second: Component>(
        _ first: First.Type, _ second: Second.Type, _ operation: (Entity.ID, First, Second) -> Void
    ) where B == QueryBuilderTargets<First, Second> {
        forEachPair(first, second, matching: F.condition, operation)
    }

    @inlinable
    internal func forEachPair<First: Component, Second: Component>(
        _ first: First.Type,
        _ second: Second.Type,
        matching: (F.State, F.Fetch, Int) -> Bool,
        _ operation: (Entity.ID, First, Second) -> Void
    ) where B == QueryBuilderTargets<First, Second> {
        guard let world = state.world else {
            return
        }
        world.checkQueryWriter(first)
        world.checkQueryWriter(second)
        let requiresFilter = F.requiresRowEvaluation
        for index in state.archetypeIndecies {
            let archetype = world.storageArchetypes.archetypes[index]
            for chunk in archetype.chunks.chunks where !chunk.isEmpty {
                guard let left = unsafe chunk.getComponentSlice(for: first),
                      let right = unsafe chunk.getComponentSlice(for: second) else { continue }
                let filter = F._initState(world: world)
                let initial = F._initFetch(world: world, state: filter, lastTick: state.lastTick, currentTick: world.currentTick)
                let fetch = F._setData(state: filter, fetch: initial, chunk: chunk, archetype: archetype)
                let ids = chunk.entities
                for row in 0..<chunk.count {
                    if requiresFilter, !matching(filter, fetch, row) { continue }
                    unsafe operation(ids[row], left[row], right[row])
                }
            }
        }
    }

    /// Replace only selected rows. A nil result leaves both change ticks and observers untouched.
    @inlinable
    package func replaceEach<Value: Component>(
        _ value: Value.Type, _ replacement: (Entity.ID) -> Value?
    ) where B == QueryBuilderTargets<Ref<Value>>, F == NoFilter {
        guard let world = state.world else {
            return
        }
        world.checkQueryWriter(Ref<Value>.self)
        let component = Ref<Value>._initState(world: world)
        let tick = world.currentTick
        let base = Ref<Value>._initFetch(world: world, state: component, lastTick: state.lastTick, currentTick: tick)
        var written: [Entity.ID] = []
        for index in state.archetypeIndecies {
            let archetype = world.storageArchetypes.archetypes[index]
            for chunk in archetype.chunks.chunks where !chunk.isEmpty {
                let fetch = Ref<Value>._setData(state: component, fetch: base, chunk: chunk, archetype: archetype)
                guard let values = unsafe fetch.data, let changes = unsafe fetch.change else { continue }
                let ids = chunk.entities
                for row in values.indices {
                    guard let next = replacement(ids[row]) else { continue }
                    unsafe values[row] = next
                    unsafe changes[row] = tick
                    if base.journal != nil { written.append(ids[row]) }
                }
                base.journal?.record(entities: written, component: component)
                written.removeAll(keepingCapacity: true)
            }
        }
    }
}

extension BatchedQueryResult {
    /// Publish the converted value for a changed or newly added input, or a new output.
    /// The query selects archetypes. Read the three tick columns once per chunk, using
    /// the same tick windows as Changed<Key>, Added<Key> and Added<Value>.
    @inlinable
    package func updateChangedPairs<Key: Component, Value: Component>(
        _ key: Key.Type, _ value: Value.Type, _ convert: (Key) -> Value
    ) where B == QueryBuilderTargets<Key, Ref<Value>> {
        precondition(!F.requiresRowEvaluation)
        guard let world = state.world else {
            return
        }
        world.checkQueryWriter(key)
        world.checkQueryWriter(Ref<Value>.self)
        let last = state.lastTick
        let tick = world.currentTick
        let component = Value.identifier
        let base = Ref<Value>._initFetch(world: world, state: component, lastTick: last, currentTick: tick)
        var written: [Entity.ID] = []
        for index in state.archetypeIndecies {
            let archetype = world.storageArchetypes.archetypes[index]
            for chunk in archetype.chunks.chunks where !chunk.isEmpty {
                let fetch = Ref<Value>._setData(state: component, fetch: base, chunk: chunk, archetype: archetype)
                guard let keys = unsafe chunk.getComponentSlice(for: key),
                      let input = chunk.getComponentTicksSlice(for: key),
                      let values = unsafe fetch.data, let changes = unsafe fetch.change,
                      let added = unsafe fetch.added else { continue }
                for row in keys.indices {
                    guard unsafe input.changed[row].isNewerThan(lastTick: last, currentTick: tick)
                        || input.added[row] == last || added[row] == last else { continue }
                    unsafe values[row] = convert(keys[row])
                    unsafe changes[row] = tick
                    if base.journal != nil { written.append(chunk.entities[row]) }
                }
                base.journal?.record(entities: written, component: component)
                written.removeAll(keepingCapacity: true)
            }
        }
    }

    /// Zip two columns of the same chunk. Only changed values are published.
    @inlinable
    package func updatePairs<Key: Component, Value: Component>(
        _ key: Key.Type, _ value: Value.Type, _ replacement: (Key, Value) -> Value?
    ) where B == QueryBuilderTargets<Key, Ref<Value>>, F == NoFilter {
        guard let world = state.world else {
            return
        }
        world.checkQueryWriter(key)
        world.checkQueryWriter(Ref<Value>.self)
        let component = Ref<Value>._initState(world: world)
        let tick = world.currentTick
        let base = Ref<Value>._initFetch(world: world, state: component, lastTick: state.lastTick, currentTick: tick)
        var written: [Entity.ID] = []
        for index in state.archetypeIndecies {
            let archetype = world.storageArchetypes.archetypes[index]
            for chunk in archetype.chunks.chunks where !chunk.isEmpty {
                let fetch = Ref<Value>._setData(state: component, fetch: base, chunk: chunk, archetype: archetype)
                guard let keys = unsafe chunk.getComponentSlice(for: key),
                      let values = unsafe fetch.data, let changes = unsafe fetch.change else { continue }
                for row in values.indices {
                    guard let next = unsafe replacement(keys[row], values[row]) else { continue }
                    unsafe values[row] = next
                    unsafe changes[row] = tick
                    if base.journal != nil { written.append(chunk.entities[row]) }
                }
                base.journal?.record(entities: written, component: component)
                written.removeAll(keepingCapacity: true)
            }
        }
    }

    /// Keep disjoint rows bound for one synchronous operation. No structural changes or
    /// escaping references. Observed columns use regular traversal to preserve write order.
    @inlinable
    package func withIndependentRows<Value: Component>(
        _ type: Value.Type, minimumCount: Int, _ operation: ([(Entity.ID, Ref<Value>)]) -> Bool
    ) -> Bool where B == QueryBuilderTargets<Entity, Ref<Value>>, F == NoFilter {
        guard let world = state.world else {
            return false
        }
        let count = state.archetypeIndecies.reduce(0) { $0 + world.storageArchetypes.archetypes[$1].entities.count }
        guard count >= minimumCount else {
            return false
        }
        world.checkQueryWriter(Ref<Value>.self)
        let component = Ref<Value>._initState(world: world)
        let base = Ref<Value>._initFetch(world: world, state: component, lastTick: state.lastTick, currentTick: world.currentTick)
        guard base.journal == nil else {
            return false
        }
        var rows: [(Entity.ID, Ref<Value>)] = []
        rows.reserveCapacity(count)
        for index in state.archetypeIndecies {
            let archetype = world.storageArchetypes.archetypes[index]
            for chunk in archetype.chunks.chunks where !chunk.isEmpty {
                let fetch = Ref<Value>._setData(state: component, fetch: base, chunk: chunk, archetype: archetype)
                guard unsafe fetch.data != nil else {
                    return false
                }
                let ids = chunk.entities
                for row in 0..<chunk.count {
                    guard let ref = Ref<Value>._queryFetch(for: Entity.queryPlaceholder, state: component, fetch: fetch, at: row) else {
                        return false
                    }
                    rows.append((ids[row], ref))
                }
            }
        }
        return operation(rows)
    }
}

extension BatchedQueryResult {
    /// Read by stable identity without resolving the Entity object or the other columns.
    @inlinable
    package func readByID<Value: Component>(
        _ type: Value.Type, _ operation: (Entity.ID, Value) -> Void
    ) where B == QueryBuilderTargets<Entity, Value>, F == NoFilter {
        guard let world = state.world else {
            return
        }
        for index in state.archetypeIndecies {
            let archetype = world.storageArchetypes.archetypes[index]
            for chunk in archetype.chunks.chunks where !chunk.isEmpty {
                guard let values = unsafe chunk.getComponentSlice(for: type) else { continue }
                let ids = chunk.entities
                for row in values.indices {
                    unsafe operation(ids[row], values[row])
                }
            }
        }
    }

    /// The first component still participates in archetype selection.
    @inlinable
    package func readByID<First: Component, Value: Component>(
        requiring _: First.Type, _ type: Value.Type, _ operation: (Entity.ID, Value) -> Void
    ) where B == QueryBuilderTargets<Entity, First, Value>, F == NoFilter {
        guard let world = state.world else {
            return
        }
        for index in state.archetypeIndecies {
            let archetype = world.storageArchetypes.archetypes[index]
            for chunk in archetype.chunks.chunks where !chunk.isEmpty {
                guard let values = unsafe chunk.getComponentSlice(for: type) else { continue }
                let ids = chunk.entities
                for row in values.indices {
                    unsafe operation(ids[row], values[row])
                }
            }
        }
    }
}

extension BatchedQueryResult {
    /// Bind one unfiltered column in query order for a synchronous, all-or-none update.
    /// No structural mutation or reference may escape. Returning false requires no writes.
    /// The caller checks the matching keys before dispatching disjoint rows. Publish the
    /// journal after joining workers so subscribers see the same order as serial traversal.
    @inlinable
    package func withOrderedWrites<Value: Component>(
        _ type: Value.Type, count: Int, _ update: ([Ref<Value>]) -> Bool
    ) -> Bool where B == QueryBuilderTargets<Ref<Value>>, F == NoFilter {
        guard let world = state.world else {
            return false
        }
        world.checkQueryWriter(Ref<Value>.self)
        let component = Ref<Value>._initState(world: world)
        var base = Ref<Value>._initFetch(world: world, state: component, lastTick: state.lastTick, currentTick: world.currentTick)
        let journal = base.journal
        base.context = nil
        var rows: [Ref<Value>] = []
        var ids: [Entity.ID] = []
        rows.reserveCapacity(count)
        if journal != nil { ids.reserveCapacity(count) }
        for index in state.archetypeIndecies {
            let archetype = world.storageArchetypes.archetypes[index]
            for chunk in archetype.chunks.chunks where !chunk.isEmpty {
                guard rows.count + chunk.count <= count else {
                    return false
                }
                let fetch = Ref<Value>._setData(state: component, fetch: base, chunk: chunk, archetype: archetype)
                guard unsafe fetch.data != nil else {
                    return false
                }
                if journal != nil { ids.append(contentsOf: chunk.entities) }
                for row in 0..<chunk.count {
                    guard let ref = Ref<Value>._queryFetch(for: Entity.queryPlaceholder, state: component, fetch: fetch, at: row) else {
                        return false
                    }
                    rows.append(ref)
                }
            }
        }
        guard rows.count == count, update(rows) else {
            return false
        }
        journal?.record(entities: ids, component: component)
        return true
    }
}

/// Row identities for a traversal whose dependency order survives across ticks.
/// Only identities, indices and revisions survive. Rebind all pointers on each call.
package struct QueryRowOrder: Sendable {
    private(set) var expected: [Entity.ID]
    private(set) var chunks: [ContiguousArray<Entity.ID>] = []
    private(set) var location: [Int] = []
    private let groupForRow: [Int]
    private var groupsByChunk: [[Int]] = []
    private var chunksByGroup: [[Int]]
    private var writes: [ManagedAtomic<UInt64>] = []
    private var revisions: [UInt64] = []
    private var firstTick: Tick?
    private var previousTick: Tick?

    package init(_ ids: [Entity.ID], groupForRow: [Int], groupCount: Int) {
        expected = ids
        self.groupForRow = groupForRow
        chunksByGroup = Array(repeating: [], count: groupCount)
    }

    // Only the revision counter is shared with the column. Incoming IDs
    // are still checked before reusing the dependency map on every pass.
    mutating func register(_ counter: ManagedAtomic<UInt64>, chunk index: Int, start: Int, count: Int) {
        guard index == writes.count else { return }
        writes.append(counter)
        revisions.append(counter.load(ordering: .relaxed))
        var groups: [Int] = []
        for group in groupForRow[start..<(start + count)] where chunksByGroup[group].last != index {
            groups.append(group)
            chunksByGroup[group].append(index)
        }
        groupsByChunk.append(groups)
    }

    package enum Candidates: Sendable {
        case chunks([Int])
        case groups([Int])
    }

    // A changed input can affect a whole group, including other chunks.
    // Added matches the following tick too. Repeating a tick without clearing
    // trackers must still see all the edits that matched its first run.
    mutating func selection(last: Tick, current: Tick) -> (candidates: Candidates, required: [Bool])? {
        defer { previousTick = current }
        guard let firstTick, let previousTick, current > last, current >= previousTick else {
            firstTick = current
            return nil
        }
        // Use the full parallel walk when most of the chunks changed.
        let limit = writes.count * 3 / 4
        var changed: [Int] = []
        for i in writes.indices {
            let revision = writes[i].load(ordering: .relaxed)
            if revision != revisions[i] {
                revisions[i] = revision
                if changed.count <= limit { changed.append(i) }
            }
        }
        guard last > firstTick, last >= previousTick, changed.count <= limit else {
            return nil
        }
        var required = [Bool](repeating: false, count: writes.count)
        var visited = [Bool](repeating: false, count: chunksByGroup.count)
        for i in changed {
            for group in groupsByChunk[i] where !visited[group] {
                visited[group] = true
                for column in chunksByGroup[group] { required[column] = true }
            }
        }
        // With many writers, let the parallel walk inspect row ticks.
        // For sparse edits, narrow down the groups before scheduling.
        if changed.count > writes.count / 8 {
            return (.groups(visited.indices.filter { visited[$0] }), required)
        }
        return (.chunks(changed), required)
    }

    mutating func matches(_ ids: ContiguousArray<Entity.ID>, chunk: Int) -> Bool {
        // Compare borrowed storage while both arrays are alive. Copy-on-write
        // detects a migration even when it restores exactly the same ID order.
        if chunk < chunks.count {
            return unsafe chunks[chunk].withUnsafeBufferPointer { previous in
                unsafe ids.withUnsafeBufferPointer { current in
                    unsafe previous.count == current.count && previous.baseAddress == current.baseAddress
                }
            }
        }
        let start = location.count
        let end = start + ids.count
        guard end <= expected.count, expected[start..<end].elementsEqual(ids) else {
            return false
        }
        if location.isEmpty { location.reserveCapacity(expected.count) }
        location.append(contentsOf: repeatElement(chunk, count: ids.count))
        chunks.append(ids)
        if end == expected.count { expected.removeAll() }
        return true
    }
}

/// A synchronous traversal over validated dependency groups. Each group owns
/// its rows, including all ancestors. The caller must join before returning.
@unsafe
package struct ChangedPairRows<Input: Component, Output: Component>: @unchecked Sendable {
    @safe package struct Columns {
        package let start: Int
        package let inputs: UnsafeBufferPointer<Input>
        package let outputs: UnsafeMutablePointer<Output>
        package let local: ChangeTickSlices
        package let links: ChangeTickSlices
        package let global: ChangeMutableTickSlices
    }

    package let columns: [Columns?]
    /// Nil requests a full traversal. An empty list means no possible writes.
    package let candidates: QueryRowOrder.Candidates?
    package let location: [Int]
    package let written: UnsafeMutableBufferPointer<Bool>
    package let last: Tick
    package let current: Tick
}

extension BatchedQueryResult {
    /// Bind a matching read pair and output for the duration of a synchronous
    /// operation. Finish every row check before allowing any writes. Structural
    /// mutations and escaping rows are forbidden. Publish only after joining.
    package func withChangedPairRows<First: Component, Second: Component, Value: Component>(
        _ first: First.Type,
        _ second: Second.Type,
        writing: BatchedQueryResult<QueryBuilderTargets<Ref<Value>>, NoFilter>,
        order: inout QueryRowOrder,
        _ operation: (ChangedPairRows<First, Value>) -> Void
    ) -> Bool where B == QueryBuilderTargets<First, Second>,
                  F == Or<Changed<First>, Added<First>, Changed<Second>, Added<Second>, Added<Value>> {
        guard let world = state.world, world === writing.state.world else {
            return false
        }
        world.checkQueryWriter(Ref<Value>.self)
        let component = Value.identifier
        var columns: [ChangedPairRows<First, Value>.Columns?] = []
        columns.reserveCapacity(order.chunks.count)
        let current = world.currentTick
        let selection = order.selection(last: state.lastTick, current: current)
        var count = 0
        let inputID = first.identifier, linkID = second.identifier
        for index in state.archetypeIndecies {
            let archetype = world.storageArchetypes.archetypes[index]
            // Chunks of one archetype normally have the same column order. Resolve
            // indices once, then verify every key before borrowing typed storage.
            guard let layout = archetype.chunks.chunks.first?.componentsData,
                  let input = layout.firstIndex(for: inputID),
                  let links = layout.firstIndex(for: linkID),
                  let output = layout.firstIndex(for: component) else {
                if archetype.chunks.chunks.allSatisfy({ $0.isEmpty }) { continue }
                return false
            }
            for chunk in archetype.chunks.chunks where !chunk.isEmpty {
                let number = columns.count
                guard order.matches(chunk.entities, chunk: number) else { return false }
                if let selection, !selection.required[number] {
                    columns.append(nil)
                    count += chunk.count
                    continue
                }
                let storage = chunk.componentsData.values
                guard storage.indices.contains(input), storage[input].key == inputID,
                      storage.indices.contains(links), storage[links].key == linkID,
                      storage.indices.contains(output), storage[output].key == component else {
                    return false
                }
                order.register(storage[input].value.writes, chunk: number, start: count, count: chunk.count)
                unsafe columns.append(.init(
                    start: count,
                    inputs: UnsafeBufferPointer(
                        start: storage[input].value.data.getMutablePointer(at: 0, as: First.self), count: chunk.count
                    ),
                    outputs: storage[output].value.data.getMutablePointer(at: 0, as: Value.self),
                    local: storage[input].value.ticks(count: chunk.count),
                    links: storage[links].value.ticks(count: chunk.count),
                    global: storage[output].value.mutableTicks()
                ))
                count += chunk.count
            }
        }
        guard order.expected.isEmpty, count == order.location.count, columns.count == order.chunks.count else {
            return false
        }
        var written = [Bool](repeating: false, count: count)
        unsafe written.withUnsafeMutableBufferPointer { flags in
            unsafe operation(ChangedPairRows(
                columns: columns, candidates: selection?.candidates, location: order.location,
                written: flags, last: state.lastTick, current: current
            ))
        }
        if world.componentChanges.observes(component) {
            var changes: [Entity.ID] = []
            for (index, ids) in order.chunks.enumerated() {
                guard let start = columns[index]?.start else { continue }
                for row in ids.indices where written[start + row] { changes.append(ids[row]) }
                world.componentChanges.record(entities: changes, component: component)
                changes.removeAll(keepingCapacity: true)
            }
        }
        return true
    }
}
