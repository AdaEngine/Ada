import AdaUtils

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
