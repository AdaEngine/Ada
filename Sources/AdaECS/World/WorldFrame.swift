import Foundation

/// Shared completion semantics for one world, scheduler run or installed scene.
/// The owner marks the scope unavailable before releasing any participant.
package class WorldLifetime: @unchecked Sendable {
    package init() {}

    private let lock = NSLock()
    private var handlers: [ObjectIdentifier: @Sendable () -> Void]? = [:]

    package final var isActive: Bool { lock.withLock { handlers != nil } }

    /// Keep a participant alive through its one completion. Registration fails
    /// after the outer scheduler has finished, including in an inherited task.
    package final func onEnd<Owner: AnyObject & Sendable>(
        for owner: Owner,
        _ action: @escaping @Sendable () -> Void
    ) -> Bool {
        lock.withLock {
            guard handlers != nil else {
                return false
            }
            let key = ObjectIdentifier(owner)
            if handlers?[key] == nil {
                handlers?[key] = { withExtendedLifetime(owner) { action() } }
            }
            return true
        }
    }

    package final func finish() {
        let pending = lock.withLock {
            defer { handlers = nil }
            return handlers
        }
        guard let pending else {
            return
        }
        for action in pending.values { action() }
    }

    package final func removeObserver(_ owner: AnyObject) {
        let action = lock.withLock { handlers?.removeValue(forKey: ObjectIdentifier(owner)) }
        withExtendedLifetime(action) {}
    }

    deinit { finish() }
}

/// A task inherits the frame of the scheduler that started it. Keep a chain
/// so a nested world can run without replacing its caller's identity.
package final class WorldFrame: WorldLifetime, @unchecked Sendable {
    @TaskLocal static var current: WorldFrame?
    let world: ObjectIdentifier
    let parent: WorldFrame?
    init(_ world: World, parent: WorldFrame?) {
        self.world = ObjectIdentifier(world)
        self.parent = parent
    }
}

extension World {
    /// Identity of this world's outer scheduler run, only while it is active.
    package var currentFrame: WorldFrame? {
        var frame = WorldFrame.current
        while let candidate = frame {
            if candidate.world == ObjectIdentifier(self) {
                return candidate.isActive ? candidate : nil
            }
            frame = candidate.parent
        }
        return nil
    }

    /// Groups the schedulers that make up a single simulation step. A test host
    /// can use the same boundary for separately scheduled startup and update.
    package func withSimulationFrame<T>(
        isolation: isolated (any Actor)? = #isolation,
        _ work: () async throws -> T
    ) async rethrows -> T {
        if currentFrame != nil {
            return try await work()
        }
        let frame = WorldFrame(self, parent: WorldFrame.current)
        defer { frame.finish() }
        return try await WorldFrame.$current.withValue(frame, operation: work, isolation: isolation)
    }
}
