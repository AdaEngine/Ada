import Synchronization

/// Bounded, priority ordered CPU preparation. Call update and consume on the
/// owning render thread. A replacement queue represents a new source revision.
public final class DetailResidency<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    private struct State: Sendable {
        var order: [Key] = []
        var running: [Key: Task<Void, Never>] = [:]
        var ready: [Key: Value] = [:]
    }

    private let state = Mutex(State())
    private let limit: Int
    private let concurrency: Int
    private let make: @Sendable (Key) -> Value

    public init(limit: Int, concurrency: Int = 2, make: @escaping @Sendable (Key) -> Value) {
        self.limit = max(1, limit)
        self.concurrency = min(16, max(1, concurrency))
        self.make = make
    }

    deinit {
        state.withLock { state in
            for task in state.running.values { task.cancel() }
        }
    }

    /// The caller orders unique keys nearest first and omits already resident items.
    public func update(_ keys: [Key]) {
        state.withLock { state in
            state.order = Array(keys.prefix(limit))
            let wanted = Set(state.order)
            state.ready = state.ready.filter { wanted.contains($0.key) }
            for (key, task) in state.running where !wanted.contains(key) { task.cancel() }
            schedule(&state)
        }
    }

    /// Pop one result for a bounded render-thread upload. Never wait for decoding.
    public func consume() -> (Key, Value)? {
        state.withLock { state in
            for (index, key) in state.order.enumerated() {
                if let value = state.ready.removeValue(forKey: key) {
                    state.order.remove(at: index)
                    schedule(&state)
                    return (key, value)
                }
            }
            return nil
        }
    }

    public var pendingCount: Int { state.withLock { $0.order.count } }

    private func schedule(_ state: inout State) {
        for key in state.order {
            guard state.running.count < concurrency, state.ready.count + state.running.count < min(limit, concurrency * 2) else { break }
            guard state.running[key] == nil, state.ready[key] == nil else { continue }
            state.running[key] = Task(priority: .utility) { [weak self, make] in
                let value = Task.isCancelled ? nil : make(key)
                self?.finish(key, value)
            }
        }
    }

    private func finish(_ key: Key, _ value: Value?) {
        state.withLock { state in
            state.running[key] = nil
            if !Task.isCancelled, state.order.contains(key) { state.ready[key] = value }
            schedule(&state)
        }
    }
}
