//
//  World.swift
//  AdaEngine
//
//  Created by v.prusakov on 6/26/22.
//

import AdaUtils
import Atomics
import Tracing

/// World syncronization actor.
@globalActor
public actor WorldActor {
    public static let shared = WorldActor()
}

/// Stores and exposes operations on ``Entity`` and ``Component``.
///
/// Each ``Entity`` has a set of components. Each component can have up to one instance of each
/// component type. Entity components can be created, updated, removed, and queried using a given World.
/// - Warning: Still work in progress.
public final class World: @unchecked Sendable, Codable {
    /// The unique identifier of the world.
    public typealias ID = RID

    /// The unique identifier of the world.
    public let id = ID()
    public let name: String?
    package let componentChanges = ComponentChangeJournal()

    public private(set) var changeTick = ManagedAtomic<Int>(1)
    public private(set) var lastTick: Tick = Tick(value: 0)

    public var currentTick: Tick {
        Tick(value: changeTick.load(ordering: .acquiring))
    }

    /// The archetypes of the world.
    public private(set) var entities: Entities = Entities()
    @usableFromInline
    internal private(set) var storageArchetypes = Archetypes()

    /// Provides live low-level storage. Chunk handles can mutate it outside
    /// the tracked World and Query APIs after this accessor returns.
    public var archetypes: Archetypes {
        componentChanges.disableSparseReads()
        return storageArchetypes
    }

    @usableFromInline
    func checkQueryWriter(_ target: any WorldQueryTarget.Type) {
        // A mutable pair binds two Ref targets on every chunk. Journaled
        // writers report their changes without building a fresh access set.
        if !(target is any JournaledQueryWriter.Type), target.access.hasComponentWrites {
            componentChanges.disableSparseReads()
        }
    }

    /// The removed entities of the world.
    internal private(set) var removedEntities: Set<Entity.ID> = []
    /// The added entities of the world.
    internal private(set) var addedEntities: Set<Entity.ID> = []
    /// The updated entities of the world.
    private var removedComponents: [Entity.ID: Set<ComponentId>] = [:]

    private var componentsStorage = ComponentsStorage()
    private var spawnPlans = SpawnPlanCache()
    var runtimeComponents = RuntimeComponentsStorage()
    public var commandQueue: WorldCommandQueue = WorldCommandQueue()

    var resources = Resources()

    public private(set) var eventManager: EventManager = EventManager.default

    // Scheduler registry and mapping from scheduler to systems
    public let schedulers = Schedulers(SchedulerName.default)

    /// Identity of this world's current registration with its simulation host.
    package private(set) var simulationLifetime = WorldLifetime()

    package func attachSimulation() {
        if !simulationLifetime.isActive { simulationLifetime = WorldLifetime() }
    }

    // MARK: - Methods

    public init(name: String? = nil) {
        self.name = name
    }

    private init(from world: borrowing World) {
        self.name = world.name
        self.storageArchetypes = world.archetypes
        componentChanges.disableSparseReads()
        self.entities = world.entities
        self.componentsStorage = world.componentsStorage
        self.runtimeComponents = world.runtimeComponents
    }

    /// Initialize a new world from a decoder.
    /// - Parameter decoder: The decoder to initialize the world from.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
        let entities = try container.decode([Entity].self, forKey: .entities)

        var identifiers: Set<Entity.ID> = []
        for entity in entities {
            guard entity.id >= 0, entity.id < Int.max, identifiers.insert(entity.id).inserted else {
                throw DecodingError.dataCorruptedError(forKey: .entities, in: container, debugDescription: "Invalid or duplicate entity identifier")
            }
        }
        self.entities.reserveRestoredIDs(through: identifiers.max() ?? 0)
        for entity in entities {
            self.addEntity(entity)
        }

        let resourcesContainer = try container.nestedContainer(keyedBy: CodingName.self, forKey: .resources)
        for resourceKey in resourcesContainer.allKeys {
            guard let resourceType = ResourceStorage.getRegisteredResource(for: resourceKey.stringValue) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .resources,
                    in: container,
                    debugDescription: "Resource \(resourceKey) not found"
                )
            }

            if let decodable = resourceType as? Decodable.Type {
                let resource = try decodable.init(from: resourcesContainer.superDecoder(forKey: resourceKey))
                self.insertTypeErasedResource(resource as! Resource)
            }
        }

        self.flush()
    }

    /// Encode the world to an encoder.
    /// - Parameter encoder: The encoder to encode the world to.
    public func encode(to encoder: Encoder) throws {
        self.flush()

        var container = encoder.container(keyedBy: CodingKeys.self)
        let entities = self.getEntities().sorted { $0.id < $1.id }
        var pending = entities.filter { $0.components.has(TransientEntity.self) }
        var excluded = Set(pending.map(\.id))
        while let entity = pending.popLast() {
            for child in entity.children where excluded.insert(child.id).inserted { pending.append(child) }
        }
        let savedEntities = entities.filter { !excluded.contains($0.id) }.map {
            WorldEncodedEntity(entity: $0, excludedEntities: excluded)
        }
        try container.encode(savedEntities, forKey: .entities)
        var unkeyedContainer = container.nestedContainer(keyedBy: CodingName.self, forKey: .resources)
        for resource in self.resources.getResources() {
            try unkeyedContainer.encode(AnyEncodable(resource), forKey: CodingName(stringValue: type(of: resource).swiftName))
        }
    }

    public func copy() -> World {
        World(from: self)
    }
}

// MARK: - Scheduler API

extension World {
    /// Set the order of schedulers for this world.
    /// - Parameter schedulers: The schedulers to set.
    public func setSchedulers(_ schedulers: [SchedulerName]) {
        self.schedulers.setSchedulers(schedulers)
    }

    /// Insert a scheduler before or after another scheduler.
    /// - Parameter scheduler: The scheduler to insert.
    /// - Parameter after: The scheduler after which to insert the new scheduler.
    public func insertScheduler(_ scheduler: Scheduler, after: SchedulerName) {
        schedulers.insert(scheduler, after: after)
    }

    /// Insert a scheduler before or before another scheduler.
    /// - Parameter scheduler: The scheduler to insert.
    /// - Parameter before: The scheduler before which to insert the new scheduler.
    public func insertScheduler(_ scheduler: Scheduler, before: SchedulerName) {
        schedulers.insert(scheduler, before: before)
    }

    /// Contains scheduler
    /// - Parameter scheduler: The scheduler to check.
    /// - Returns: True if the scheduler exists, otherwise false.
    public func containsScheduler(_ scheduler: SchedulerName) -> Bool {
        self.schedulers.contains(scheduler)
    }

    /// Add schedulers.
    /// - Parameter schedulers: The schedulers to add.
    public func addSchedulers(_ schedulers: SchedulerName...) {
        schedulers.forEach {
            self.schedulers.append(Scheduler(name: $0))
        }
    }

    /// Add scheduler
    /// - Parameter scheduler: The scheduler to add.
    public func addScheduler(_ scheduler: Scheduler) {
        self.schedulers.append(scheduler)
    }

    /// Runs a scheduler using its normal wall clock.
    /// - Parameter schedulerName: Scheduler to execute.
    public func runScheduler(_ schedulerName: SchedulerName) async {
        await runScheduler(schedulerName, deltaTime: nil)
    }

    /// Runs a scheduler with a fixed step for simulation, or wall time when nil.
    /// Invalid or negative steps are treated as zero.
    public func runScheduler(_ schedulerName: SchedulerName, deltaTime: AdaUtils.TimeInterval?) async {
        await AdaTrace.span(
            lazyName: "World.runScheduler.\(schedulerName.rawValue)",
            attributes: [
                "ada.profile.category": "scheduler",
                "ada.scheduler.name": .string(schedulerName.rawValue),
                "ada.world.name": .string(self.name ?? "UnknownWorld"),
            ]
        ) {
            await self.schedulers.run(schedulerName, world: self, deltaTime: deltaTime)
        }
    }
}

// MARK: - Systems API

extension World {
    /// Add new system to the world.
    /// - Parameter systemType: System type.
    /// Add a system to a specific scheduler.
    @discardableResult
    public func addSystem<T: System>(_ systemType: T.Type, on scheduler: SchedulerName = .update) -> Self {
        let system = systemType.init(world: self)
        self.schedulers.addSystem(
            system,
            for: scheduler
        )
        return self
    }

    /// Remove a system from the world.
    /// - Parameter systemType: System type.
    /// - Parameter scheduler: The scheduler to remove the system from.
    @discardableResult
    public func removeSystem<T: System>(_ systemType: T.Type, on scheduler: SchedulerName = .update) -> Self {
        self.schedulers.removeSystem(systemType, for: scheduler)
        return self
    }
}

// MARK: - Entities managment

extension World {
    /// Get all entities in world.
    /// - Complexity: O(n)
    /// - Returns: All entities in world.
    public func getEntities() -> [Entity] {
        return self.entities.entities
            .compactMap { location in
                let archetype = self.storageArchetypes.archetypes[location.archetypeId]
                return archetype.entities[location.archetypeRow]
            }
    }

    /// Get an entity by their id.
    /// - Parameter id: Entity identifier.
    /// - Complexity: O(1)
    /// - Returns: Returns nil if entity not registed in scene world.
    public func getEntityByID(_ entityID: Entity.ID) -> Entity? {
        guard let location = self.entities.entities[entityID] else {
            return nil
        }

        return self.storageArchetypes
            .archetypes[location.archetypeId]
            .entities[location.archetypeRow]
    }

    /// Find an entity by name.
    /// - Note: Not efficient way to find an entity.
    /// - Complexity: O(n)
    /// - Returns: An entity with matched name or nil if entity with given name not exists.
    public func getEntityByName(_ name: String) -> Entity? {
        for arch in storageArchetypes.archetypes {
            if let ent = arch.entities.first(where: { $0.name == name }) {
                return ent
            }
        }

        return nil
    }

    /// Add a new entity to the world.
    /// - Parameter entity: The entity to add.
    /// - Returns: A world instance.
    @discardableResult
    public func addEntity(_ entity: consuming Entity) -> Self {
        self.flush()

        if entity.id == Entity.notAllocatedId {
            entities.addNotAllocatedEntity(entity)
        }

        insertNewEntity(
            entity,
            components: Array(entity.components.notFlushedComponents)
        )
        return self
    }

    /// Remove entity from world.
    /// - Parameter recursively: also remove entity child.
    /// - Returns: A world instance.
    @discardableResult
    public func removeEntity(_ entity: borrowing Entity, recursively: Bool = false) -> Self {
        // Read the hierarchy while its component storage still exists.
        let children = recursively ? entity.children : []
        self.removeEntityRecord(entity.id)

        for child in children {
            self.removeEntity(child, recursively: true)
        }

        return self
    }

    /// Remove entity by id from world.
    /// - Parameter recursively: also remove entity child.
    /// - Returns: A world instance.
    @discardableResult
    public func removeEntity(_ entity: borrowing Entity.ID, recursively: Bool = false) -> Self {
        guard let entity = self.getEntityByID(entity) else {
            return self
        }

        return self.removeEntity(entity, recursively: recursively)
    }

    /// Remove entity from world.
    /// - Note: Entity will removed on next `update` call.
    /// - Parameter recursively: also remove entity child.
    public func removeEntityOnNextTick(_ entity: consuming Entity, recursively: Bool = false) {
        guard self.entities.entities[entity.id] != nil else {
            return
        }

        let entity = entity
        defer { eventManager.send(WorldEvents.WillRemoveEntity(entity: entity), source: self) }
        self.removedEntities.insert(entity.id)

        guard recursively && !entity.children.isEmpty else {
            return
        }

        for child in entity.children {
            self.removeEntityOnNextTick(child, recursively: recursively)
        }
    }
}

// MARK: - World utils

extension World {
    public func makeCommands() -> Commands {
        Commands(entities: entities, commandsQueue: self.commandQueue.copy())
    }

    public func flushCommands() {
        guard !commandQueue.isEmpty else {
            return
        }
        self.commandQueue.applyAndDrop(to: self)
    }

    /// Update all data in world.
    /// In this step we move entities to matched archetypes and remove pending in delition entities.
    public func flush() {
        self.flushCommands()

        for entityId in self.removedEntities {
            self.removeEntityRecord(entityId)
        }
    }

    /// Clear trackers for entities, components and resources.
    /// - Complexity: O(1)
    public func clearTrackers() {
        self.removedEntities.removeAll(keepingCapacity: true)
        self.addedEntities.removeAll(keepingCapacity: true)
        self.lastTick = self.incrementChangeTick()
    }

    package var hasRemovedEntities: Bool { !removedEntities.isEmpty }

    /// Remove all data from world exclude resources.
    /// - Complexity: O(n)
    public func clear() {
        componentChanges.invalidate()
        self.entities.clear()
        self.storageArchetypes.clear()
        self.spawnPlans.invalidate()
        self.removedEntities.removeAll(keepingCapacity: true)
        self.addedEntities.removeAll(keepingCapacity: true)
        self.commandQueue = WorldCommandQueue()
    }

    public func incrementChangeTick() -> Tick {
        let lastValue = self.changeTick.loadThenWrappingIncrement(
            ordering: .relaxed
        )
        return Tick(value: lastValue)
    }
}

// MARK: - Resource API

extension World {
    /// Insert a resource into the world.
    /// - Parameter resource: The resource to insert.
    /// - Returns: A world instance.
    @discardableResult
    public func insertResource<T: Resource>(_ resource: consuming T) -> Self {
        self.resources.insertResource(resource, tick: currentTick)
        return self
    }

    /// Insert a resource into the world.
    /// - Parameter resource: The resource to insert.
    /// - Returns: A world instance.
    @discardableResult
    private func insertTypeErasedResource(_ resource: consuming any Resource) -> Self {
        self.resources.insertResource(resource, tick: currentTick)
        return self
    }

    /// Create a resource from world.
    /// - Parameter type: The resource type.
    /// - Returns: A resource instance.
    public func createResource<T: Resource & WorldInitable>(of type: T.Type) -> T {
        let resource = type.init(from: self)
        self.resources.insertResource(resource, tick: currentTick)
        return resource
    }

    /// Create a resource from world.
    /// - Parameter type: The resource type.
    /// - Returns: A resource instance.
    @inlinable
    @discardableResult
    public func initResource<T: Resource & WorldInitable>(_ type: T.Type) -> Self {
        _ = self.createResource(of: type)
        return self
    }

    /// Remove a resource from the world.
    /// - Parameter resource: The resource to remove.
    public consuming func removeResource<T: Resource>(_ resource: T.Type) {
        self.resources.removeResource(resource)
    }

    /// Remove a resource when only its runtime type is known.
    public func removeResource(_ resource: any Resource.Type) {
        self.resources.removeResource(resource)
    }

    /// Get a resource from the world.
    /// - Parameter resource: The resource to get.
    /// - Complexity: O(1)
    /// - Returns: The resource if it exists, otherwise nil.
    public borrowing func getResource<T: Resource>(_ resource: T.Type) -> T? {
        return self.resources.getResource(resource)
    }

    /// Get a resource from the world or initialize it if it doesn't exist.
    /// - Parameter type: The type of the resource to get or initialize.
    /// - Complexity: O(1)
    /// - Returns: The resource if it exists, otherwise the initialized resource.
    public func getOrInitResource<T: Resource & WorldInitable>(of type: T.Type) -> T {
        if let resource = self.getResource(T.self) {
            return resource
        }
        let resource = type.init(from: self)
        resources.insertResource(resource, tick: currentTick)
        return resource
    }

    /// Get or create a resource and return a reference to its storage.
    /// The reference retains this resource allocation. Replacement, removal or
    /// World teardown does not retarget existing references to a new resource.
    /// - Parameter resource: The resource to get.
    /// - Complexity: O(1)
    /// - Returns: A reference to the existing or newly initialized resource.
    public func getOrInitRefResource<T: Resource>(_: T.Type, constructor: () -> T) -> Ref<T> {
        if !self.resources.contains(T.self) {
            self.insertResource(constructor())
        }
        let resource = unsafe self.resources.getResourceData(T.self)?.getWithTick(T.self)
        return unsafe Ref(
            pointer: resource?.pointer,
            changeTick: .init(
                context: resource?.ticks,
                lastTick: lastTick,
                currentTick: currentTick
            )
        )
    }

    /// Get a reference to a resource's storage.
    /// The reference retains this resource allocation until its last copy is
    /// released, including after replacement, removal or World teardown.
    /// - Parameter resource: The resource to get.
    /// - Complexity: O(1)
    /// - Returns: A reference to the resource. Accessing its wrapped value traps
    ///   if the resource was absent when this method was called.
    public func getRefResource<T: Resource>(_: T.Type) -> Ref<T> {
        let resource = unsafe self.resources.getResourceData(T.self)?.getWithTick(T.self)
        return unsafe Ref(
            pointer: resource?.pointer,
            changeTick: .init(
                context: resource?.ticks,
                lastTick: lastTick,
                currentTick: currentTick
            )
        )
    }

    /// Get all resources from the world.
    /// - Returns: All resources in world.
    public func getResources() -> [any Resource] {
        return self.resources.getResources()
    }

    /// Clear all resources from the world.
    /// Existing resource references keep their allocations alive until released.
    /// - Complexity: O(n), where n is the number of registered resources.
    public func clearResources() {
        self.resources.clear()
    }
}

// MARK: - Entities and Components

extension World {
    @discardableResult
    public func spawn(
        _ name: String = "",
        @ComponentsBuilder components: () -> ComponentsBundle
    ) -> Entity {
        self.spawn(name, bundle: components())
    }

    @discardableResult
    public func spawn<T: ComponentsBundle>(
        _ name: String = "",
        bundle: consuming T
    ) -> Entity {
        let entity = entities.allocate(with: name)
        insertNewEntity(entity, components: bundle.components)
        return entity
    }

    @discardableResult
    @inline(__always)
    public func spawn(_ name: String = "") -> Entity {
        let entity = entities.allocate(with: name)
        insertNewEntity(entity, components: [])
        return entity
    }

    public func get<T: Component>(from entity: Entity.ID) -> T? {
        guard let location = self.entities.entities[entity] else {
            return nil
        }
        return self.storageArchetypes
            .archetypes[location.archetypeId]
            .chunks
            .chunks[location.chunkIndex]
            .get(at: location.chunkRow)
    }

    @inline(__always)
    public func get<T: Component>(_: T.Type, from entity: Entity.ID) -> T? {
        return self.get(from: entity)
    }

    public func insert<T: Component>(_ component: consuming T, for entityId: Entity.ID) {
        // Runtime payloads are a concrete struct. Check the type before consuming the value
        // so native components can be forwarded without copying for a conditional cast.
        if T.self == RuntimeComponentPayload.self {
            let runtimeComponent = (consume component) as! RuntimeComponentPayload
            insertRuntimeComponent(consume runtimeComponent, for: entityId)
            return
        }
        guard let location = self.entities.entities[entityId] else {
            return
        }

        // We have component in archetype, just update
        if self.storageArchetypes.archetypes[location.archetypeId].componentLayout.maskSet.contains(T.identifier) {
            self.storageArchetypes
                .archetypes[location.archetypeId]
                .chunks
                .chunks[location.chunkIndex]
                .insert(consume component, at: location.chunkRow, lastTick: currentTick)
            componentChanges.record(entity: entityId, component: T.identifier)
            return
        }

        // Prepare new layout
        var newLayout = self.storageArchetypes.archetypes[location.archetypeId].componentLayout
        newLayout.insert(T.self)

        var components: [any Component] = []
        for requiredComponent in componentsStorage.getRequiredComponents(for: T.self) {
            guard !newLayout.maskSet.contains(requiredComponent.id) else {
                continue
            }
            let newComponent = requiredComponent.constructor()
            components.append(newComponent)
            newLayout.insert(type(of: newComponent))
        }
        for requiredComponent in T.requiredComponents.components {
            guard !newLayout.maskSet.contains(requiredComponent.identifier) else {
                continue
            }
            let newComponent = requiredComponent.defaultValue
            components.append(newComponent)
            newLayout.insert(type(of: newComponent))
        }

        // Move entity to new archetype
        if let newArchetype = self.storageArchetypes.archetypes[location.archetypeId].edges.getArchetypeAfterInsertion(for: newLayout) {
            self.moveEntityToArchetype(
                entityId,
                oldLocation: location,
                newArchetype: newArchetype
            )
        } else {
            let newArchetype = self.storageArchetypes.getOrCreate(for: newLayout)
            self.storageArchetypes.archetypes[location.archetypeId].edges.addArchetypeAfterInsertion(newArchetype, for: newLayout)
            self.moveEntityToArchetype(
                entityId,
                oldLocation: location,
                newArchetype: newArchetype
            )
        }

        // Insert components
        guard let newLocation = self.entities.entities[entityId] else {
            assertionFailure("Failed to insert component to entity")
            return
        }

        for component in components {
            self.storageArchetypes
                .archetypes[newLocation.archetypeId]
                .chunks
                .initialize(component, for: entityId, lastTick: currentTick)
        }

        self.storageArchetypes
            .archetypes[newLocation.archetypeId]
            .chunks
            .initialize(consume component, for: entityId, lastTick: currentTick)
    }

    /// Inserts or replaces a logical runtime component on an entity.
    public func insertRuntimeComponent(
        _ component: consuming RuntimeComponentPayload,
        for entityId: Entity.ID
    ) {
        guard let location = entities.entities[entityId] else {
            return
        }
        if storageArchetypes.archetypes[location.archetypeId].componentLayout.maskSet.contains(component.componentID) {
            let componentID = component.componentID
            storageArchetypes.archetypes[location.archetypeId]
                .chunks.chunks[location.chunkIndex]
                .insertRuntimeComponent(consume component, at: location.chunkRow, lastTick: currentTick)
            componentChanges.record(entity: entityId, component: componentID)
            return
        }

        var newLayout = storageArchetypes.archetypes[location.archetypeId].componentLayout
        newLayout.insert(runtime: component.componentID)
        var requiredComponents: [any Component] = []
        for required in componentsStorage.getRequiredComponents(for: component.componentID) {
            guard !newLayout.maskSet.contains(required.id) else {
                continue
            }
            let value = required.constructor()
            requiredComponents.append(value)
            newLayout.insert(type(of: value))
        }

        let newArchetype: Archetype.ID
        if let cached = storageArchetypes.archetypes[location.archetypeId].edges.getArchetypeAfterInsertion(for: newLayout) {
            newArchetype = cached
        } else {
            newArchetype = storageArchetypes.getOrCreate(for: newLayout)
            storageArchetypes.archetypes[location.archetypeId].edges.addArchetypeAfterInsertion(newArchetype, for: newLayout)
        }
        moveEntityToArchetype(entityId, oldLocation: location, newArchetype: newArchetype)
        guard let newLocation = entities.entities[entityId] else {
            assertionFailure("Failed to insert runtime component")
            return
        }
        for required in requiredComponents {
            storageArchetypes.archetypes[newLocation.archetypeId]
                .chunks.initialize(required, for: entityId, lastTick: currentTick)
        }
        storageArchetypes.archetypes[newLocation.archetypeId]
            .chunks.chunks[newLocation.chunkIndex]
            .initializeRuntimeComponent(consume component, at: newLocation.chunkRow, lastTick: currentTick)
    }

    /// Makes a native component an invariant of one logical runtime component.
    @discardableResult
    public func registerRequiredComponent<T: Component>(
        _ requiredComponent: T.Type,
        forRuntimeComponent componentID: ComponentId,
        constructor: @Sendable @escaping () -> T
    ) -> Self {
        componentsStorage.registerRequiredComponent(
            forRuntimeComponent: componentID,
            requiredComponentId: requiredComponent.identifier,
            constructor: constructor
        )
        spawnPlans.invalidate()
        return self
    }

    @inline(__always)
    public func remove<T: Component>(_: consuming T, for entity: Entity.ID) {
        self.remove(T.identifier, from: entity)
    }

    /// Remove a component of the specified type from an entity.
    /// - Parameter componentType: The type of component to remove.
    /// - Parameter entity: The entity ID to remove the component from.
    @inline(__always)
    public func remove<T: Component>(_: T.Type, from entityId: Entity.ID) {
        guard let location = entities.entities[entityId] else {
            return
        }
        let entity = self.storageArchetypes.archetypes[location.archetypeId].entities[location.archetypeRow]
        eventManager.send(ComponentEvents.WillRemove(componentType: T.self, entity: entity))
        self.remove(T.identifier, from: entityId)
    }

    public func remove(_ componentId: ComponentId, from entityId: Entity.ID) {
        // Get the entity's current location
        guard let location = self.entities.entities[entityId] else {
            return  // Entity doesn't exist in the world
        }

        // Get the entity from the archetype
        guard self.storageArchetypes.archetypes[location.archetypeId].componentLayout.maskSet.contains(componentId) else {
            return
        }
        var newLayout = self.storageArchetypes.archetypes[location.archetypeId].chunks.componentLayout
        newLayout.remove(componentId)
        if let newArchetype = self.storageArchetypes.archetypes[location.archetypeId].edges.getArchetypeAfterRemoval(for: newLayout) {
            self.moveEntityToArchetype(
                entityId,
                oldLocation: location,
                newArchetype: newArchetype
            )
        } else {
            let newArchetype = self.storageArchetypes.getOrCreate(for: newLayout)
            self.storageArchetypes.archetypes[location.archetypeId].edges.addArchetypeAfterRemoval(newArchetype, for: newLayout)
            self.moveEntityToArchetype(
                entityId,
                oldLocation: location,
                newArchetype: newArchetype
            )
        }
        self.removedComponents[entityId, default: []].insert(componentId)
    }

    @inline(__always)
    @discardableResult
    public func registerRequiredComponent<T: Component, R: Component & DefaultValue>(
        _ requiredComponent: R.Type,
        for component: T.Type
    ) -> Self {
        self.registerRequiredComponent(requiredComponent, for: component) {
            R.defaultValue
        }
    }

    @discardableResult
    public func registerRequiredComponent<T: Component, R: Component>(
        _ requiredComponent: R.Type,
        for component: T.Type,
        constructor: @Sendable @escaping () -> R
    ) -> Self {
        let componentId = self.componentsStorage.getOrRegisterComponent(component)
        let requiredComponentId = self.componentsStorage.getOrRegisterComponent(requiredComponent)
        self.componentsStorage.registerRequiredComponent(
            for: componentId,
            requiredComponentId: requiredComponentId,
            constructor: constructor
        )
        self.spawnPlans.invalidate()

        return self
    }

    @inline(__always)
    public func has<T: Component>(_: T.Type, in entity: Entity.ID) -> Bool {
        self.has(T.identifier, in: entity)
    }

    public func has(_ identifier: ComponentId, in entity: Entity.ID) -> Bool {
        guard let location = self.entities.entities[entity] else {
            return false
        }

        return self.storageArchetypes
            .archetypes[location.archetypeId]
            .componentLayout
            .maskSet
            .contains(identifier)
    }
}

// MARK: - Queries

extension World {
    /// Returns all entities of the scene which pass the ``QueryPredicate`` of the query.
    public func performQuery(_ query: EntityQuery) -> EntityQuery.Result {
        let state = query.state
        state.updateArchetypes(in: self)
        return QueryResult(state: state)
    }

    /// Returns all components of the scene which pass the ``FilterQuery``.
    public func performQuery<each T: QueryTarget, F: Filter>(
        _ query: FilterQuery<repeat (each T), F>
    ) -> QueryResult<FilterQuery<repeat (each T), F>.Builder, F> {
        let state = query.state
        state.updateArchetypes(in: self)
        return QueryResult(state: state)
    }
}

extension World: EventSource {
    /// Subscribe to an event.
    /// - Parameter event: The event to subscribe to.
    /// - Parameter eventSource: The event source to subscribe to.
    /// - Parameter completion: The completion handler to call when the event is triggered.
    /// - Returns: A cancellable object that can be used to unsubscribe from the event.
    public func subscribe<E: Event>(
        to event: E.Type,
        on eventSource: EventSource?,
        completion: @escaping @Sendable (E) -> Void
    ) -> Cancellable {
        self.eventManager.subscribe(to: event, on: eventSource, completion: completion)
    }
}

extension World {
    /// Insert entity to the world. Expect, that entity is already stored in `Entities`.
    func insertNewEntity(_ entity: Entity, components: [any Component]) {
        let (components, archetypeIndex) = prepareSpawnComponents(components)

        let row = self.storageArchetypes.archetypes[archetypeIndex].append(entity)
        let chunkLocation = self.storageArchetypes.archetypes[archetypeIndex].chunks.insertEntity(
            entity.id,
            components: components,
            tick: self.currentTick
        )
        self.entities.insert(
            EntityLocation(
                archetypeId: self.storageArchetypes.archetypes[archetypeIndex].id,
                archetypeRow: row,
                chunkIndex: chunkLocation.chunkIndex,
                chunkRow: chunkLocation.entityRow
            ),
            for: entity.id
        )
        entity.world = self
        addedEntities.insert(entity.id)
        componentChanges.recordMembership(
            entity: entity.id, before: nil, after: storageArchetypes.archetypes[archetypeIndex].componentLayout.maskSet
        )
        eventManager.send(WorldEvents.DidAddEntity(entity: entity), source: self)
    }

    func prepareSpawnComponents(_ inputs: [any Component]) -> ([any Component], Archetype.ID) {
        let revision = spawnPlans.revision
        let plan = spawnPlans.lookup(inputs)
        // Reuse the input array when no requirements are produced. Start an
        // expanded array lazily at the first generated component.
        var expanded: [any Component]?
        var outputCount = 0
        var requirements: [[ComponentsStorage.RequiredComponentInfo]] = []
        var matchesPlan = plan != nil

        func expand(beforeInput index: Int) {
            guard expanded == nil else {
                return
            }
            var components: [any Component] = []
            components.reserveCapacity(plan?.outputIDs.count ?? inputs.count)
            components.append(contentsOf: inputs.prefix(index))
            expanded = components
        }

        func append(_ component: any Component, knownID: ComponentId? = nil) {
            if matchesPlan, let plan {
                if outputCount >= plan.outputIDs.count || (knownID ?? componentIdentifier(of: component)) != plan.outputIDs[outputCount] {
                    matchesPlan = false
                }
            }
            outputCount += 1
            expanded?.append(component)
        }

        for (index, component) in inputs.enumerated() {
            let registeredRequirements: [ComponentsStorage.RequiredComponentInfo]
            // Factories may reenter the world and change requirements for later inputs.
            // Keep a value snapshot for this input, just as the uncached path does.
            if let plan, revision == spawnPlans.revision {
                registeredRequirements = plan.registeredRequirements[index]
            } else if let runtimeComponent = component as? RuntimeComponentPayload {
                registeredRequirements = componentsStorage.getRequiredComponents(for: runtimeComponent.componentID)
            } else {
                registeredRequirements = componentsStorage.getRequiredComponents(for: component)
            }
            if plan == nil {
                requirements.append(registeredRequirements)
            }
            if !registeredRequirements.isEmpty {
                expand(beforeInput: index)
            }
            for requiredComponent in registeredRequirements {
                append(requiredComponent.constructor())
            }
            // A computed getter may change its types or have side effects. Evaluate
            // it and every default factory at the same point on every spawn.
            let typeRequirements = type(of: component).requiredComponents.components
            if !typeRequirements.isEmpty {
                expand(beforeInput: index)
            }
            for requiredComponent in typeRequirements {
                append(requiredComponent.defaultValue)
            }
            append(component, knownID: plan?.inputIDs[index])
        }

        let components = expanded ?? inputs
        if matchesPlan, let plan,
           components.count == plan.outputIDs.count,
           storageArchetypes.archetypes.indices.contains(plan.archetypeIndex),
           storageArchetypes.archetypes[plan.archetypeIndex].componentLayout.maskSet == plan.layout.maskSet {
            return (components, plan.archetypeIndex)
        }

        let componentsLayout = ComponentLayout(components: components)
        let archetypeIndex = storageArchetypes.getOrCreate(for: componentsLayout)
        // Do not publish snapshots from a spawn that changed the registry while
        // running factories. The next spawn must resolve the current requirements.
        if revision == spawnPlans.revision {
            spawnPlans.store(SpawnPlan(
                inputIDs: plan?.inputIDs ?? inputs.map { componentIdentifier(of: $0) },
                registeredRequirements: plan?.registeredRequirements ?? requirements,
                outputIDs: componentsLayout.components.map(\.identifier),
                layout: componentsLayout,
                archetypeIndex: archetypeIndex
            ))
        }
        return (components, archetypeIndex)
    }

    func registerSpawnBatch(_ batch: [Entity], locations: [EntityLocation]) {
        entities.insertBatch(batch, locations: locations)
        addedEntities.reserveCapacity(addedEntities.count + batch.count)
        for (entity, location) in zip(batch, locations) {
            entity.world = self
            addedEntities.insert(entity.id)
            componentChanges.recordMembership(
                entity: entity.id, before: nil, after: storageArchetypes.archetypes[location.archetypeId].componentLayout.maskSet
            )
        }
    }

    /// Move entity to new archetype.
    private func moveEntityToArchetype(
        _ entityId: Entity.ID,
        oldLocation location: EntityLocation,
        newArchetype: Archetype.ID
    ) {
        let (row, result, moveResult) = self.storageArchetypes.withMutablePair(
            at: location.archetypeId,
            and: newArchetype
        ) { source, destination in
            let entity = source.entities[location.archetypeRow]
            let row = destination.append(entity)
            let result = source.swapRemove(at: location.archetypeRow)
            let moveResult = source.chunks.moveEntity(entityId, to: &destination.chunks)
            return (row, result, moveResult)
        }
        let newLocation = moveResult.newLocation

        var updatedLocations: [Entity.ID: EntityLocation] = [:]

        func updateLocation(
            for entity: Entity.ID,
            _ update: (EntityLocation) -> EntityLocation
        ) {
            guard let currentLocation = updatedLocations[entity] ?? entities.entities[entity] else {
                return
            }
            updatedLocations[entity] = update(currentLocation)
        }

        if let swappedEntity = result.swappedEntity {
            updateLocation(for: swappedEntity) { currentLocation in
                EntityLocation(
                    archetypeId: location.archetypeId,
                    archetypeRow: location.archetypeRow,
                    chunkIndex: currentLocation.chunkIndex,
                    chunkRow: currentLocation.chunkRow
                )
            }
        }

        if let swappedEntity = moveResult.swappedEntity {
            updateLocation(for: swappedEntity) { currentLocation in
                EntityLocation(
                    archetypeId: currentLocation.archetypeId,
                    archetypeRow: currentLocation.archetypeRow,
                    chunkIndex: location.chunkIndex,
                    chunkRow: location.chunkRow
                )
            }
        }

        for (entity, location) in updatedLocations {
            entities.insert(location, for: entity)
        }

        self.entities.insert(
            EntityLocation(
                archetypeId: newArchetype,
                archetypeRow: row,
                chunkIndex: newLocation.chunkIndex,
                chunkRow: newLocation.entityRow
            ),
            for: entityId
        )
        componentChanges.recordMembership(
            entity: entityId,
            before: storageArchetypes.archetypes[location.archetypeId].componentLayout.maskSet,
            after: storageArchetypes.archetypes[newArchetype].componentLayout.maskSet
        )
    }

    /// Remove entity record.
    /// - Parameter entity: The entity to remove.
    private func removeEntityRecord(_ entity: Entity.ID) {
        guard let record = self.entities.entities[entity] else {
            return
        }
        componentChanges.recordMembership(
            entity: entity, before: storageArchetypes.archetypes[record.archetypeId].componentLayout.maskSet, after: nil
        )
        self.entities.remove(entity)

        let removeResult = self.storageArchetypes.archetypes[record.archetypeId].swapRemove(at: record.archetypeRow)

        if let swappedEntity = removeResult.swappedEntity,
            let swappedLocation = entities.entities[swappedEntity] {
            entities.insert(
                EntityLocation(
                    archetypeId: swappedLocation.archetypeId,
                    archetypeRow: record.archetypeRow,
                    chunkIndex: swappedLocation.chunkIndex,
                    chunkRow: swappedLocation.chunkRow
                ),
                for: swappedEntity
            )
        }

        let removeChunkResult = self.storageArchetypes.archetypes[record.archetypeId].chunks.removeEntity(entity)
        if let removeChunkResult, let swappedEntity = removeChunkResult.swappedEntity {
            if let swappedLocation = entities.entities[swappedEntity] {
                entities.insert(
                    EntityLocation(
                        archetypeId: swappedLocation.archetypeId,
                        archetypeRow: swappedLocation.archetypeRow,
                        chunkIndex: removeChunkResult.newLocation.chunkIndex,
                        chunkRow: removeChunkResult.newLocation.entityRow
                    ),
                    for: swappedEntity
                )
            }
        }
    }
}

/// Events the world triggers.
public enum WorldEvents {
    /// Raised after an entity is added to the scene.
    public struct DidAddEntity: Event {
        public let entity: Entity
    }

    /// Raised before an entity is removed from the scene.
    public struct WillRemoveEntity: Event {
        public let entity: Entity
    }
}

extension World {
    private enum CodingKeys: String, CodingKey {
        case name
        case entities
        case resources
        case systems
        case plugins
    }
}

/// Shared once per resource allocation or observed column. Ordinary component
/// references need only borrowed tick addresses and have no context to retain.
@usableFromInline
final class TickContext: Sendable {
    struct Column: Sendable {
        let journal: ComponentChangeJournal
        let component: ComponentId
    }

    let added: UnsafeBox<Tick>?
    let change: UnsafeBox<Tick>?
    let column: Column?

    init(added: UnsafeBox<Tick>?, change: UnsafeBox<Tick>?, column: Column? = nil) {
        self.added = added
        self.change = change
        self.column = column
    }

    convenience init?(observing component: ComponentId, in world: World) {
        guard world.componentChanges.observes(component) else {
            return nil
        }
        self.init(added: nil, change: nil, column: Column(journal: world.componentChanges, component: component))
    }

    @usableFromInline
    func record(_ entity: Entity.ID) {
        if let column {
            column.journal.record(entity: entity, component: column.component)
        }
    }
}

@safe
public struct ChangeDetectionTick: Sendable {
    @usableFromInline nonisolated(unsafe) var rawAdded: UnsafeMutablePointer<Tick>?
    @usableFromInline nonisolated(unsafe) var rawChange: UnsafeMutablePointer<Tick>?
    public let lastTick: Tick
    public let currentTick: Tick
    @usableFromInline var context: TickContext?
    @usableFromInline var entity: Entity.ID

    public var added: UnsafeBox<Tick>? {
        get { unsafe context?.added ?? rawAdded?.unsafeBox() }
        set {
            unsafe rawAdded = newValue?.getPointer()
            context = TickContext(added: newValue, change: change, column: context?.column)
        }
    }

    public var change: UnsafeBox<Tick>? {
        get { unsafe context?.change ?? rawChange?.unsafeBox() }
        set {
            unsafe rawChange = newValue?.getPointer()
            context = TickContext(added: added, change: newValue, column: context?.column)
        }
    }

    public init(added: UnsafeBox<Tick>?, change: UnsafeBox<Tick>?, lastTick: Tick, currentTick: Tick) {
        let context = added == nil && change == nil ? nil : TickContext(added: added, change: change)
        self.init(context: context, lastTick: lastTick, currentTick: currentTick)
    }

    init(context: TickContext?, lastTick: Tick, currentTick: Tick) {
        unsafe self.init(
            borrowing: context?.added?.getPointer(),
            change: context?.change?.getPointer(),
            last: lastTick,
            current: currentTick,
            context: context
        )
    }

    @inlinable
    init(
        borrowing added: UnsafeMutablePointer<Tick>?,
        change: UnsafeMutablePointer<Tick>?,
        last: Tick,
        current: Tick,
        context: TickContext? = nil,
        entity: Entity.ID = 0
    ) {
        unsafe rawAdded = added
        unsafe rawChange = change
        self.lastTick = last
        self.currentTick = current
        self.context = context
        self.entity = entity
    }
}

public struct Tick: Sendable, Comparable {
    public let value: Int

    public init(value: Int) {
        self.value = value
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.value < rhs.value
    }

    @inlinable
    public func isNewerThan(lastTick: Self, currentTick: Self) -> Bool {
        let changeTickSince = currentTick.value &- self.value
        let lastTickSince = currentTick.value &- lastTick.value
        return lastTickSince > changeTickSince
    }
}

/// Encodes the authored entity using the ordinary scene schema, filtering generated relationship IDs.
private struct WorldEncodedEntity: Encodable {
    let entity: Entity
    let excludedEntities: Set<Entity.ID>

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Entity.CodingKeys.self)
        try container.encode(entity.name, forKey: .name)
        try container.encode(entity.id, forKey: .id)
        try entity.components.encode(to: container.superEncoder(forKey: .components), excludingEntities: excludedEntities)
    }
}
