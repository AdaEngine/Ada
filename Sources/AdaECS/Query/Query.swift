//
//  SystemQuery.swift
//  AdaEngine
//
//  Created by v.prusakov on 5/21/25.
//

import AdaUtils

/// A query that can fetch query targets like components or entities.
///
/// Use queries to efficiently access and iterate over entities and their components that match specific criteria.
///
/// ```swift
/// // Query for entities with both Position and Velocity components
/// @Query<Entity, Ref<Position>, Ref<Velocity>>
/// var movingEntities
///
/// // Query for just Position components
/// @Query<Position>
/// var positions
///
/// // Query with multiple component references
/// @Query<Position, Rotation>
/// var transforms
/// ```
public typealias Query<each T: QueryTarget> = FilterQuery<repeat (each T), NoFilter>

/// A query that can fetch query targets like components or entities with filters.
///
/// Use queries to efficiently access and iterate over entities and their components that match specific criteria.
///
/// ```swift
/// // Query for entities with Position or Velocity components
/// @FilterQuery<Entity, Ref<Position>, Or<Ref<Velocity>>>
/// var movingEntities
///
/// // Query for just Position components
/// @FilterQuery<Position, NoFilter>
/// var positions
///
/// // Query without Rotation component
/// @FilterQuery<Position, Without<Rotation>>
/// var transforms
/// ```
@propertyWrapper
public struct FilterQuery<each T: QueryTarget, F: Filter>: Sequence, Sendable {
    /// The element type of the query result.
    public typealias Element = Builder.Components

    /// The iterator type of the query result.
    public typealias Iterator = FilterQueryIterator<Builder, F>

    public typealias Builder = QueryBuilderTargets<repeat each T>

    public var wrappedValue: Self {
        _read { yield self }
    }

    @usableFromInline let state: QueryState

    /// Create a new query for specific predicate.
    /// - Parameter predicate: Describe what entity should contains to satisfy query.
    public init() {
        self.state = QueryState(
            predicate: .init(
                evaluate: { Builder.predicate(in: $0) && QueryBuilderTargets<F>.predicate(in: $0) }
            ),
            filter: .all
        )
    }

    public init(from world: World) {
        world.checkQueryWriter(F.self)
        self.state = QueryState(
            predicate: .init(
                evaluate: { Builder.predicate(in: $0) && QueryBuilderTargets<F>.predicate(in: $0) }
            ),
            filter: .all
        )
        self.state.updateArchetypes(in: world)
    }
}

/// Contains array of entities matched for the given EntityQuery request.
extension FilterQuery {
    /// Returns first element of collection.
    public var first: Element? {
        return self.first { _ in return true }
    }

    /// Calculate count of element in collection
    /// - Complexity: O(n)
    public var count: Int {
        return self.count { _ in return true }
    }

    /// A Boolean value indicating whether the collection is empty.
    public var isEmpty: Bool {
        return self.state.archetypeIndecies.isEmpty
    }

    public func makeIterator() -> Iterator {
        Iterator(state: self.state)
    }

    /// Returns a parallel query processor for concurrent iteration over chunks.
    ///
    /// Use this method to process query results in parallel across multiple threads.
    /// The batch size determines how many chunks are grouped together in a single task,
    /// which helps balance the workload across available CPU cores.
    ///
    /// ```swift
    /// // Process entities in parallel with custom batch size
    /// await query.parallel(batchSize: 8).forEach { position, velocity in
    ///     position.x += velocity.x * deltaTime
    ///     position.y += velocity.y * deltaTime
    /// }
    ///
    /// // Map entities in parallel and collect results
    /// let distances = await query.parallel().map { position in
    ///     return sqrt(position.x * position.x + position.y * position.y)
    /// }
    /// ```
    ///
    /// - Parameter batchSize: Number of chunks to process per task. Default is 4.
    ///   Larger values reduce task overhead but may cause load imbalance.
    ///   Smaller values provide better load distribution but increase task overhead.
    /// - Returns: A ``ParallelQueryResult`` instance for concurrent processing
    public func parallel(batchSize: Int = 4) -> ParallelQueryResult<Builder, F> {
        return ParallelQueryResult(state: self.state, batchSize: batchSize)
    }

    /// Iterates sequentially with component columns bound once per chunk.
    ///
    /// Component writes through `Ref` are supported. Defer spawning, removal and
    /// component insertion/removal with `Commands` until the traversal finishes:
    /// structural changes invalidate the bound columns. Use ordinary iteration
    /// when a callback needs to make immediate structural changes.
    public func batched() -> BatchedQueryResult<Builder, F> {
        BatchedQueryResult(state: state)
    }
}

extension FilterQuery: SystemParameter {
    public static var access: SystemAccessSet {
        Builder.access.union(QueryBuilderTargets<F>.access)
    }

    public func update(from world: World) {
        world.checkQueryWriter(F.self)
        self.state.updateArchetypes(in: world)
    }
}

@usableFromInline
final class QueryState: @unchecked Sendable {
    @usableFromInline
    private(set) var archetypeIndecies: [Int] = []

    @usableFromInline
    private(set) unowned var entities: Entities!

    @usableFromInline
    private(set) unowned var world: World!

    @usableFromInline
    private(set) var lastTick: Tick = Tick(value: 0)

    @usableFromInline
    let predicate: QueryPredicate

    @usableFromInline
    let filter: QueryFilter

    @usableFromInline
    internal init(predicate: QueryPredicate, filter: QueryFilter) {
        self.predicate = predicate
        self.filter = filter
    }

    @usableFromInline
    func updateArchetypes(in world: World) {
        self.entities = world.entities
        self.archetypeIndecies.removeAll(keepingCapacity: true)
        for (index, archetype) in world.storageArchetypes.archetypes.enumerated() where self.predicate.evaluate(archetype) {
            self.archetypeIndecies.append(index)
        }
        self.lastTick = world.lastTick
        self.world = world
    }
}

/// This iterator iterate by each entity in passed archetype array
public struct FilterQueryIterator<
    B: QuertyTargetBuilder,
    F: Filter
>: IteratorProtocol {
    public typealias Element = B.Components

    @usableFromInline
    struct Cursor {
        @usableFromInline
        var currentArchetypeIndex = 0

        @usableFromInline
        var currentChunkIndex = 0

        /// Current row in chunk
        @usableFromInline
        var currentRow = 0

        /// Current length in chunk
        @usableFromInline
        var currentLength = 0
    }

    @usableFromInline
    unowned let archetypes: Archetypes

    @usableFromInline
    let count: Int

    @usableFromInline
    let state: QueryState

    @usableFromInline
    var cursor: Cursor

    @usableFromInline
    var fetches: B.ComponentsFetches

    @usableFromInline
    var states: B.ComponentsStates

    @usableFromInline
    var filterState: F.State

    @usableFromInline
    var filterFetch: F.Fetch

    @usableFromInline
    let requiresRowEvaluation: Bool

    @usableFromInline
    let requiresEntity: Bool

    @usableFromInline
    var needsUpdateData = true

    // Both the end of a chunk and the end of its archetype advance the
    // cursor. Recreate fetch state only once, when a live chunk follows.
    @usableFromInline
    var needsStateRefresh = false

    // Observed Ref fetches bind the IDs next to a column. If a callback swaps,
    // appends or migrates rows the component addresses are stable, but the ID
    // array has changed. Rebind before constructing the next observed reference.
    @usableFromInline
    var boundIDs: ContiguousArray<Entity.ID>?

    @usableFromInline
    init(state: QueryState) {
        let world: World = state.world
        self.count = state.archetypeIndecies.count
        self.state = state
        self.cursor = Cursor()
        self.archetypes = world.storageArchetypes

        self.states = B.initState(world: world)
        self.fetches = B.initFetches(
            world: world,
            states: self.states,
            lastTick: state.lastTick
        )
        self.filterState = F._initState(world: world)
        self.filterFetch = F._initFetch(
            world: world,
            state: filterState,
            lastTick: state.lastTick,
            currentTick: world.currentTick
        )
        self.requiresRowEvaluation = F.requiresRowEvaluation
        self.requiresEntity = B.requiresEntity
    }

    @inlinable
    public mutating func next() -> Element? {
        // swiftlint:disable:next empty_count
        guard count > 0 else {
            return nil
        }
        let archetypes = self.archetypes
        guard !archetypes.archetypes.isEmpty else {
            return nil
        }

        while cursor.currentArchetypeIndex < self.count {
            let archetypeIndex = state.archetypeIndecies[cursor.currentArchetypeIndex]
            // Project only the fields needed for row iteration. Keeping a whole
            // Archetype value here retains all of its nested CoW metadata per row.
            if archetypes.archetypes[archetypeIndex].entities.isEmpty {
                cursor.currentArchetypeIndex += 1
                cursor.currentChunkIndex = 0
                needsUpdateData = true
                continue
            }

            let chunks = archetypes.archetypes[archetypeIndex].chunks.chunks
            if cursor.currentChunkIndex >= chunks.count {
                cursor.currentArchetypeIndex += 1
                cursor.currentChunkIndex = 0
                cursor.currentRow = 0
                needsUpdateData = true
                needsStateRefresh = true
                continue
            }

            let chunkIndex = cursor.currentChunkIndex
            if cursor.currentRow >= chunks[chunkIndex].count {
                cursor.currentChunkIndex += 1
                cursor.currentRow = 0
                needsUpdateData = true
                needsStateRefresh = true
                continue
            }

            if let boundIDs, boundIDs != chunks[chunkIndex].entities {
                needsUpdateData = true
            }
            if needsUpdateData {
                if needsStateRefresh {
                    updateStates()
                    needsStateRefresh = false
                }
                setChunkData(
                    chunk: chunks[chunkIndex],
                    archetype: archetypes.archetypes[archetypeIndex]
                )
            }

            let row = cursor.currentRow
            defer {
                cursor.currentRow += 1
            }

            if requiresRowEvaluation {
                guard F.condition(state: filterState, fetch: filterFetch, at: row) else {
                    continue
                }
            }

            // Resolving the entity costs a location lookup and a retain; only do it when a target reads it.
            let entity: Entity
            if requiresEntity {
                let entityId = chunks[chunkIndex].entities[row]
                guard let location = state.entities.entities[entityId] else {
                    continue
                }
                entity = archetypes.archetypes[archetypeIndex].entities[location.archetypeRow]
            } else {
                entity = Entity.queryPlaceholder
            }
            if let value = B.getQueryTargets(
                for: entity,
                states: states,
                fetches: fetches,
                at: cursor.currentRow
            ) {
                return value
            }
        }
        return nil
    }

    // Whole metadata values are needed only when binding a new chunk. Borrows
    // end before next() returns; no metadata snapshot is held between calls.
    @inlinable
    @inline(__always)
    mutating func setChunkData(chunk: borrowing Chunk, archetype: borrowing Archetype) {
        B.setChunk(
            states: states,
            fetches: &fetches,
            chunk: chunk,
            archetype: archetype
        )
        filterFetch = F._setData(
            state: filterState,
            fetch: filterFetch,
            chunk: chunk,
            archetype: archetype
        )
        if tracksEntityIDs() {
            boundIDs = chunk.entities
        } else {
            boundIDs = nil
        }
        needsUpdateData = false
    }

    @usableFromInline
    func tracksEntityIDs() -> Bool {
        state.world.componentChanges.isActive && B.access.hasComponentWrites
    }

    @usableFromInline
    mutating func updateStates() {
        let world: World = state.world
        states = B.initState(world: world)
        fetches = B.initFetches(
            world: world,
            states: states,
            lastTick: state.lastTick
        )
        filterState = F._initState(world: world)
        filterFetch = F._initFetch(
            world: world,
            state: filterState,
            lastTick: state.lastTick,
            currentTick: world.currentTick
        )
    }
}

extension QueryState {
    /// Ordinary queries allow immediate structural edits. A callback can change the
    /// length of the current chunk, append another one, or swap a new ID into a row.
    /// Keep only fixed-capacity column pointers across callbacks. Never pin a chunk.
    @inlinable
    @inline(__always)
    func forEachLiveChunk(_ visit: (World, Archetypes, Int, Int) throws -> Void) rethrows {
        guard let world else {
            return
        }
        let storage = world.storageArchetypes
        for index in archetypeIndecies {
            var chunk = 0
            while chunk < storage.archetypes[index].chunks.chunks.count {
                if !storage.archetypes[index].chunks.chunks[chunk].isEmpty {
                    try visit(world, storage, index, chunk)
                }
                chunk += 1
            }
        }
    }
}

// Constrain the complete query type here. Swift cannot yet constrain an individual
// parameter pack in a FilterQuery extension to a concrete mutable pair.
extension SystemParameter {
    /// Ordinary forEach for a mutable pair, without constructing variadic fetch tuples per row.
    @inlinable
    public func forEach<First: Component, Second: Component>(
        _ operation: (Ref<First>, Ref<Second>) throws -> Void
    ) rethrows where Self == Query<Ref<First>, Ref<Second>> {
        let query: Query<Ref<First>, Ref<Second>> = self
        let state = query.state
        try state.forEachLiveChunk { world, storage, index, chunk in
            let tick = world.currentTick
            let first = LiveColumn<First>(world, storage.archetypes[index].chunks.chunks[chunk], state.lastTick, tick)
            let second = LiveColumn<Second>(world, storage.archetypes[index].chunks.chunks[chunk], state.lastTick, tick)
            if first.context == nil, second.context == nil {
                try first.forEach(with: second, in: storage, index: index, chunk: chunk, operation)
                return
            }
            var row = 0
            while row < storage.archetypes[index].chunks.chunks[chunk].count {
                let left = first.ref(at: row, id: storage.archetypes[index].chunks.chunks[chunk].entities[row])
                let right = second.ref(at: row, id: storage.archetypes[index].chunks.chunks[chunk].entities[row])
                try operation(left, right)
                row += 1
            }
        }
    }
}

@usableFromInline
protocol DirectQuery {
    var directQueryState: QueryState? { get }
}

private protocol ArchetypeOnly {}
extension NoFilter: ArchetypeOnly {}
extension With: ArchetypeOnly {}
extension Without: ArchetypeOnly {}

extension FilterQuery: DirectQuery {
    @usableFromInline
    var directQueryState: QueryState? { F.self is any ArchetypeOnly.Type ? state : nil }
}

extension SystemParameter where Self: Sequence, Element: QueryTarget & ChangeDetectionable, Element.State == ComponentId {
    /// Avoid the variadic builder for one writable column. Tracked, custom and
    /// row-filtered queries use the iterator with full rebinding and filtering.
    @inlinable
    public func forEach(_ operation: (Element) throws -> Void) rethrows {
        guard Element.self is any JournaledQueryWriter.Type,
              let state = (self as? any DirectQuery)?.directQueryState,
              let world = state.world, state.canBind(Element.self) else {
            for value in self { try operation(value) }
            return
        }
        let target = Element._initState(world: world)
        try state.forEachLiveChunk { world, storage, index, chunk in
            let initial = Element._initFetch(world: world, state: target, lastTick: state.lastTick, currentTick: world.currentTick)
            let fetch = Element._setData(
                state: target,
                fetch: initial,
                chunk: storage.archetypes[index].chunks.chunks[chunk],
                archetype: storage.archetypes[index]
            )
            var row = 0
            while row < storage.archetypes[index].chunks.chunks[chunk].count {
                if let value = Element._queryFetch(for: Entity.queryPlaceholder, state: target, fetch: fetch, at: row) {
                    try operation(value)
                }
                row += 1
            }
        }
    }
}

extension QueryState {
    @usableFromInline
    func canBind<Value: QueryTarget>(_ type: Value.Type) -> Bool where Value.State == ComponentId {
        !world.componentChanges.observes(type._initState(world: world))
    }
}
