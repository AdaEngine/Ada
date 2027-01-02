import AdaAssets
import AdaECS
import AdaUtils
import Foundation

/// Errors raised by a scene navigation request.
public enum SceneNavigationError: Error, Sendable, LocalizedError {
    case noCurrentScene
    case superseded

    public var errorDescription: String? {
        switch self {
        case .noCurrentScene: "There is no active scene to reload."
        case .superseded: "A newer scene navigation request replaced this one."
        }
    }
}

/// Replaces the scene-owned part of one running world at a frame boundary.
/// Application resources that are not supplied by the scene remain in the world.
/// The lock protects request state shared with asset-loading tasks; world mutation runs only in setup or post-update.
public final class SceneNavigator: Resource, @unchecked Sendable {
    public struct LoadingProgress: Sendable {
        public let fraction: Double
        public let stage: String
        public init(fraction: Double, stage: String) {
            self.fraction = fraction
            self.stage = stage
        }
    }
    private enum Source: Sendable {
        case path(String)
        case factory(@MainActor @Sendable () throws -> Scene)
    }

    private struct PreviousResource: Sendable {
        let type: any Resource.Type
        let value: (any Resource)?
    }

    /// Two installations of the same asset have distinct identities. A request
    /// never receives an identity until its prepared scene is committed.
    package typealias Installation = WorldLifetime

    private struct ActiveScene: Sendable {
        let installation = Installation()
        let source: Source
        let root: Entity
        let previousResources: [PreviousResource]
        var spawnedEntityIDs: Set<Entity.ID>
    }

    private struct PreparedScene: Sendable {
        let generation: UInt64
        let scene: Scene
        let source: Source
    }

    // The world owns the navigator both as a resource and through the post-update
    // system. A navigator held by an async caller must not keep the world alive.
    private weak var world: World?
    private typealias Completion = CheckedContinuation<Void, any Error>
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var pendingCompletion: Completion?
    private var active: ActiveScene?
    private var prepared: PreparedScene?
    private var lastFailure: String?
    private var sceneLoader: (@Sendable (String, @escaping @Sendable (LoadingProgress) -> Void) async throws -> Scene)?
    private var progress = LoadingProgress(fraction: 0, stage: "idle")
    private var willReplaceHandlers: [@Sendable () -> Void] = []

    public init(world: World) {
        self.world = world
    }

    package var currentInstallation: Installation? {
        let installation = lock.withLock { active?.installation }
        return installation?.isActive == true ? installation : nil
    }

    /// Path of the active asset scene, if it was loaded from a path.
    public var currentScenePath: String? {
        lock.withLock {
            if case let .path(path) = active?.source { path } else { nil }
        }
    }

    /// The last loading error. The active scene is retained when loading fails.
    public var lastError: String? { lock.withLock { lastFailure } }
    public var loadingProgress: LoadingProgress { lock.withLock { progress } }

    /// Override path loading for a host that uses a project-specific scene format.
    public func setSceneLoader(_ loader: @escaping @Sendable (String) async throws -> Scene) {
        setSceneLoader { path, _ in try await loader(path) }
    }

    /// Progress belongs to one request; callbacks from superseded loads are ignored.
    public func setSceneLoader(_ loader: @escaping @Sendable (String, @escaping @Sendable (LoadingProgress) -> Void) async throws -> Scene) {
        lock.withLock { sceneLoader = loader }
    }

    /// Register cleanup that runs immediately before an active scene is removed.
    public func onSceneWillReplace(_ handler: @escaping @Sendable () -> Void) {
        lock.withLock { willReplaceHandlers.append(handler) }
    }

    /// Load a fresh scene asset and replace the active scene on the next post-update pass.
    public func replaceScene(with path: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            enqueue(.path(path), completion: continuation)
        }
    }

    /// Recreate the active scene from its original path or factory.
    public func reloadScene() async throws {
        guard let source = lock.withLock({ active?.source }) else {
            throw SceneNavigationError.noCurrentScene
        }
        try await withCheckedThrowingContinuation { continuation in
            enqueue(source, completion: continuation)
        }
    }

    /// Start a replacement without waiting for the next frame. Useful in synchronous callbacks.
    public func requestReplaceScene(
        with path: String,
        onFailure: (@Sendable (String) -> Void)? = nil
    ) {
        enqueue(.path(path), completion: nil, onFailure: onFailure)
    }

    /// Start a restart without waiting for the next frame. Returns false if no scene is active.
    @discardableResult
    public func requestReloadScene(onFailure: (@Sendable (String) -> Void)? = nil) -> Bool {
        guard world != nil, let source = lock.withLock({ active?.source }) else {
            return false
        }
        enqueue(source, completion: nil, onFailure: onFailure)
        return true
    }

    /// Mark a runtime-spawned entity as part of the active scene so reload removes it.
    public func trackSceneEntity(_ entityID: Entity.ID) {
        lock.withLock { _ = active?.spawnedEntityIDs.insert(entityID) }
    }

    /// Install the first scene during application setup. The factory must return fresh state on reload.
    @MainActor
    public func installInitialScene(
        _ scene: Scene,
        make: @escaping @MainActor @Sendable () throws -> Scene
    ) {
        guard let world else {
            return
        }
        install(scene, source: .factory(make), in: world)
    }

    // Called with the request lock held. Exactly one of frame delivery, load
    // failure, a newer request or world teardown owns the continuation.
    private func takePendingCompletion() -> Completion? {
        defer { pendingCompletion = nil }
        return pendingCompletion
    }

    func cancelIfWorldReleased() {
        guard world == nil else {
            return
        }
        let waiting = lock.withLock {
            generation &+= 1
            prepared = nil
            active = nil
            progress = LoadingProgress(fraction: 0, stage: "idle")
            return takePendingCompletion()
        }
        waiting?.resume(throwing: CancellationError())
    }

    @MainActor
    func applyPending(in world: World) {
        let ready = lock.withLock { () -> (PreparedScene, Completion?)? in
            guard let candidate = prepared else {
                return nil
            }
            prepared = nil
            return (candidate, takePendingCompletion())
        }
        guard let (candidate, waiting) = ready else {
            return
        }
        guard lock.withLock({ generation == candidate.generation }) else {
            waiting?.resume(throwing: SceneNavigationError.superseded)
            return
        }
        install(candidate.scene, source: candidate.source, in: world)
        lock.withLock {
            if generation == candidate.generation {
                progress = LoadingProgress(fraction: 1, stage: "ready")
            }
        }
        waiting?.resume()
    }

    private func enqueue(
        _ source: Source,
        completion: Completion?,
        onFailure: (@Sendable (String) -> Void)? = nil
    ) {
        guard let owner = world else {
            let error = CancellationError()
            completion?.resume(throwing: error)
            onFailure?(error.localizedDescription)
            return
        }
        // Register the waiter before the last owner can disappear. Do not
        // capture that owner in the asynchronous load below.
        let (request, displaced) = withExtendedLifetime(owner) {
            lock.withLock {
                generation &+= 1
                let displaced = pendingCompletion
                pendingCompletion = completion
                prepared = nil
                lastFailure = nil
                progress = LoadingProgress(fraction: 0, stage: "reading")
                return (generation, displaced)
            }
        }
        displaced?.resume(throwing: SceneNavigationError.superseded)
        Task {
            guard lock.withLock({ generation == request }) else {
                return
            }
            do {
                let scene: Scene
                switch source {
                case let .path(path):
                    if let sceneLoader = lock.withLock({ sceneLoader }) {
                        scene = try await sceneLoader(path) { [weak self] update in
                            self?.updateProgress(update, for: request)
                        }
                    } else {
                        scene = try unsafe await AssetsManager.loadFresh(Scene.self, at: path)
                    }
                case let .factory(make):
                    scene = try await MainActor.run { try make() }
                }
                lock.withLock {
                    guard generation == request else {
                        return
                    }
                    prepared = PreparedScene(generation: request, scene: scene, source: source)
                    progress = LoadingProgress(fraction: 0.99, stage: "installing")
                }
            } catch {
                let message = error.localizedDescription
                let (shouldReport, waiting) = lock.withLock { () -> (Bool, Completion?) in
                    guard generation == request else {
                        return (false, nil)
                    }
                    lastFailure = message
                    progress = LoadingProgress(fraction: progress.fraction, stage: "failed")
                    return (true, takePendingCompletion())
                }
                waiting?.resume(throwing: error)
                if shouldReport { onFailure?(message) }
            }
        }
    }

    private func updateProgress(_ update: LoadingProgress, for request: UInt64) {
        lock.withLock {
            guard generation == request, progress.stage != "failed", update.fraction.isFinite,
                  update.fraction >= progress.fraction else {
                return
            }
            progress = LoadingProgress(fraction: min(0.99, max(0, update.fraction)), stage: update.stage)
        }
    }

    @MainActor
    private func install(_ scene: Scene, source: Source, in world: World) {
        let outgoing = lock.withLock { active }
        if let outgoing {
            // Stop admitting work before callbacks can observe the handoff.
            outgoing.installation.finish()
            let handlers = lock.withLock { willReplaceHandlers }
            for handler in handlers { handler() }
            world.removeEntity(outgoing.root, recursively: true)
            for entityID in outgoing.spawnedEntityIDs {
                world.removeEntity(entityID, recursively: true)
            }
            world.flush()
            for resource in outgoing.previousResources {
                if let value = resource.value {
                    world.insertResource(value)
                } else {
                    world.removeResource(resource.type)
                }
            }
        }

        let root = world.spawn("Scene: \(scene.name)") {}
        let sceneEntities = scene.world.getEntities()
        var copies: [Entity.ID: Entity] = [:]
        copies.reserveCapacity(sceneEntities.count)
        for entity in sceneEntities where entity.parent == nil {
            copyHierarchy(from: entity, beneath: root, into: world, copies: &copies)
        }
        remapModelReferences(in: copies)

        let existingResources = Dictionary(uniqueKeysWithValues: world.getResources().map { (ObjectIdentifier(type(of: $0)), $0) })
        var previousResources: [PreviousResource] = []
        for resource in scene.world.getResources() {
            let type = type(of: resource)
            previousResources.append(PreviousResource(type: type, value: existingResources[ObjectIdentifier(type)]))
            world.insertResource(resource)
        }
        world.flush()
        lock.withLock {
            active = ActiveScene(source: source, root: root, previousResources: previousResources, spawnedEntityIDs: [])
            lastFailure = nil
        }
    }

    @MainActor
    private func copyHierarchy(from original: Entity, beneath parent: Entity, into world: World, copies: inout [Entity.ID: Entity]) {
        let copy = original.copy()
        copy.components[RelationshipComponent.self] = nil
        world.addEntity(copy)
        copies[original.id] = copy
        parent.addChild(copy)
        for child in original.children {
            copyHierarchy(from: child, beneath: copy, into: world, copies: &copies)
        }
    }

    @MainActor
    private func remapModelReferences(in copies: [Entity.ID: Entity]) {
        // Entity IDs belong to a world. Resolve references only after the whole
        // hierarchy has been copied, including roots visited after their owners.
        for copy in copies.values {
            if let state = copy.components[Model3DSourceState.self] {
                copy.components[Model3DSourceState.self] = Model3DSourceState(
                    reference: state.reference,
                    rootEntityID: state.rootEntityID.flatMap { copies[$0]?.id },
                    error: state.error
                )
            }
            if let node = copy.components[ModelNode3DComponent.self], let root = copies[node.modelRoot] {
                copy.components[ModelNode3DComponent.self] = ModelNode3DComponent(modelRoot: root.id, nodeIndex: node.nodeIndex)
            }
            if let skin = copy.components[SkinnedMesh3DComponent.self], let root = copies[skin.modelRoot] {
                copy.components[SkinnedMesh3DComponent.self] = skin.remapped(to: root.id)
            }
        }
    }
}

final class SceneNavigationSystem: System {
    private let navigator = Res<SceneNavigator>()
    private let installedNavigator: WeakBox<SceneNavigator>?

    // Replacing a scene changes archetypes and invalidates component pointers.
    // It must finish before another system starts traversing the world.
    var queries: SystemQueries {
        SystemQueries(queries: [navigator, ExclusiveWorldAccess()])
    }

    init(world: World) {
        // The scheduler can inspect access in an empty world. Leave the required
        // query to the normal frame binding. A real plugin installs its navigator
        // first, and can shut down before that first frame.
        installedNavigator = world.getResource(SceneNavigator.self).map { WeakBox($0) }
    }

    deinit {
        // A stopped world can no longer run the frame that would resume a waiter.
        installedNavigator?.value?.cancelIfWorldReleased()
    }

    @MainActor
    func update(context: UpdateContext) {
        navigator.wrappedValue.applyPending(in: context.world)
    }
}
