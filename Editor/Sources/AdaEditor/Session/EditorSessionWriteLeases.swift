import Foundation

enum EditorSessionWriteLeaseRequest: Equatable, Sendable {
    case acquire(UUID, paths: [String])
    case renew(UUID, generation: Int)
    case release(UUID, generation: Int?)

    var id: UUID {
        switch self {
        case let .acquire(id, _), let .renew(id, _), let .release(id, _):
            id
        }
    }
}

enum EditorSessionWriteLeaseState: String, Codable, Sendable {
    case queued
    case granted
    case released
    case rejected

    var isTerminal: Bool { self == .released || self == .rejected }
}

enum EditorSessionWriteLeaseReason: String, Codable, Sendable {
    case invalid
    case busy
    case expired
    case waitTimeout = "wait-timeout"
    case canceled
}

struct EditorSessionWriteLeaseResult: Equatable, Sendable {
    let request: UUID
    let state: EditorSessionWriteLeaseState
    var generation: Int?
    var reason: EditorSessionWriteLeaseReason?
}

struct EditorSessionEditLock: Equatable, Sendable {
    let peer: UUID
    let paths: [String]
}

struct EditorSessionEditLocks: Equatable, Sendable {
    static let maximumLeases = 32

    let revision: Int
    let leases: [EditorSessionEditLock]
}

enum EditorSessionWriteLeasePaths {
    static let maximumPaths = 8
    private static let maximumBytes = 2_048

    static func keys(for paths: [String]) -> [String]? {
        guard !paths.isEmpty, paths.count <= maximumPaths,
              paths.reduce(0, { $0 + $1.utf8.count }) <= maximumBytes,
              paths.allSatisfy(isEditable),
              EditorSessionPath.hasDistinctFiles(paths) else {
            return nil
        }
        return paths.map { $0.lowercased() }
    }

    static func overlap(_ paths: [String], _ otherPaths: [String]) -> Bool {
        paths.contains { path in
            otherPaths.contains { other in
                path == other || path.hasPrefix(other + "/") || other.hasPrefix(path + "/")
            }
        }
    }

    private static func isEditable(_ path: String) -> Bool {
        guard EditorSessionPath.isValid(path) else {
            return false
        }
        let key = path.lowercased()
        if path.hasPrefix("Assets/") {
            return key.hasSuffix(".ascn")
        }
        // Attachments can appear in the portable file set, but are not shared authoring files.
        return !key.hasPrefix("docs/attachments/") && (key.hasSuffix(".ada") || key.hasSuffix(".md") || key.hasSuffix(".txt"))
    }
}

/// Host-owned lease state. All transitions receive the same monotonic time as session admission.
struct EditorSessionWriteLeases: Sendable {
    struct Delivery: Equatable, Sendable {
        let peer: UUID
        let result: EditorSessionWriteLeaseResult
    }

    private struct Key: Hashable, Sendable {
        let peer: UUID
        let id: UUID
    }

    private struct Waiting: Sendable {
        let key: Key
        let paths: [String]
        let pathKeys: [String]
        let expiresAt: TimeInterval
    }

    private struct Held: Sendable {
        let request: Waiting
        let generation: Int
        let hardDeadline: TimeInterval
        var expiresAt: TimeInterval
    }

    private static let renewableDuration: TimeInterval = 20
    private static let maximumDuration: TimeInterval = 120
    private static let maximumWait: TimeInterval = 300
    private static let maximumLivePerPeer = 4
    static let maximumKnownPerPeer = 4_096
    private static let maximumKnownInRoom = 32_768

    private var waiting: [Waiting] = []
    private var held: [Key: Held] = [:]
    private var results: [UUID: [UUID: EditorSessionWriteLeaseResult]] = [:]
    private var knownRequestCount = 0
    private var generation = 0
    private(set) var revision = 0

    var locks: EditorSessionEditLocks {
        let leases = held.values.sorted { $0.generation < $1.generation }.map {
            EditorSessionEditLock(peer: $0.request.key.peer, paths: $0.request.paths)
        }
        return EditorSessionEditLocks(revision: revision, leases: leases)
    }

    func result(for request: UUID, peer: UUID) -> EditorSessionWriteLeaseResult? {
        results[peer]?[request]
    }

    func authorizes(_ paths: [String], peer: UUID, request: UUID, generation: Int, at now: TimeInterval) -> Bool {
        guard let lease = held[Key(peer: peer, id: request)], lease.generation == generation,
              now < lease.expiresAt, let pathKeys = EditorSessionWriteLeasePaths.keys(for: paths) else {
            return false
        }
        return pathKeys.sorted() == lease.request.pathKeys.sorted()
    }

    mutating func receive(_ request: EditorSessionWriteLeaseRequest, from peer: UUID, at now: TimeInterval) -> [Delivery] {
        let key = Key(peer: peer, id: request.id)
        var deliveries = expire(at: now)
        var addedRequest = false
        switch request {
        case let .acquire(_, paths):
            if let reply = enqueue(paths, for: key, at: now) {
                deliveries.append(reply)
            } else {
                addedRequest = true
            }
        case let .renew(_, generation):
            if var lease = held[key], lease.generation == generation {
                lease.expiresAt = min(lease.hardDeadline, now + Self.renewableDuration)
                held[key] = lease
            }
            if let prior = result(for: key.id, peer: key.peer),
               prior.state == .released || prior.generation == generation {
                let delivery = Delivery(peer: key.peer, result: prior)
                if !deliveries.contains(delivery) { deliveries.append(delivery) }
            }
        case let .release(_, generation):
            if let reply = release(key, generation: generation), !deliveries.contains(reply) {
                deliveries.append(reply)
            }
        }
        deliveries.append(contentsOf: schedule(at: now))
        if addedRequest, held[key] == nil {
            deliveries.append(record(key, state: .queued))
        }
        return deliveries
    }

    mutating func tick(at now: TimeInterval) -> [Delivery] {
        let expired = expire(at: now)
        return expired + schedule(at: now)
    }

    private mutating func expire(at now: TimeInterval) -> [Delivery] {
        var deliveries: [Delivery] = []
        let expired = held.values.filter { now >= $0.expiresAt }.sorted { $0.generation < $1.generation }
        for lease in expired {
            deliveries.append(finish(lease, reason: .expired))
        }
        let timedOut = waiting.filter { now >= $0.expiresAt }
        waiting.removeAll { now >= $0.expiresAt }
        for request in timedOut {
            deliveries.append(record(request.key, state: .released, reason: .waitTimeout))
        }
        return deliveries
    }

    mutating func disconnect(_ peer: UUID, at now: TimeInterval) -> [Delivery] {
        let queued = waiting.filter { $0.key.peer == peer }
        waiting.removeAll { $0.key.peer == peer }
        for request in queued {
            _ = record(request.key, state: .released, reason: .canceled)
        }
        let active = held.values.filter { $0.request.key.peer == peer }
        for lease in active {
            _ = finish(lease, reason: .canceled)
        }
        return tick(at: now)
    }

    mutating func revoke(paths: [String], at now: TimeInterval) -> [Delivery] {
        let keys = paths.map { $0.lowercased() }
        let overlaps: ([String]) -> Bool = { EditorSessionWriteLeasePaths.overlap($0, keys) }
        let canceled = waiting.filter { overlaps($0.pathKeys) }
        waiting.removeAll { overlaps($0.pathKeys) }
        let active = held.values.filter { overlaps($0.request.pathKeys) }.sorted { $0.generation < $1.generation }
        let deliveries = canceled.map { record($0.key, state: .released, reason: .canceled) }
            + active.map { finish($0, reason: .canceled) }
        return deliveries + tick(at: now)
    }

    private mutating func enqueue(_ paths: [String], for key: Key, at now: TimeInterval) -> Delivery? {
        if let prior = result(for: key.id, peer: key.peer) {
            return Delivery(peer: key.peer, result: prior)
        }
        guard rememberNewRequest(for: key) else {
            return Delivery(peer: key.peer, result: EditorSessionWriteLeaseResult(request: key.id, state: .rejected, reason: .busy))
        }
        guard let pathKeys = EditorSessionWriteLeasePaths.keys(for: paths) else {
            return record(key, state: .rejected, reason: .invalid)
        }
        let liveCount = held.keys.lazy.filter { $0.peer == key.peer }.count
            + waiting.lazy.filter { $0.key.peer == key.peer }.count
        guard liveCount < Self.maximumLivePerPeer else {
            return record(key, state: .rejected, reason: .busy)
        }

        waiting.append(Waiting(key: key, paths: paths, pathKeys: pathKeys, expiresAt: now + Self.maximumWait))
        return nil
    }

    private mutating func release(_ key: Key, generation: Int?) -> Delivery? {
        if let lease = held[key] {
            guard generation == nil || generation == lease.generation else {
                return nil
            }
            return finish(lease, reason: .canceled)
        }
        if let index = waiting.firstIndex(where: { $0.key == key }) {
            guard generation == nil else {
                return nil
            }
            waiting.remove(at: index)
            return record(key, state: .released, reason: .canceled)
        }
        if let prior = result(for: key.id, peer: key.peer) {
            guard generation == nil || prior.generation == generation else {
                return nil
            }
            return Delivery(peer: key.peer, result: prior)
        }
        // The relay can deliver a cancellation before its corresponding acquire.
        guard generation == nil, rememberNewRequest(for: key) else {
            return nil
        }
        return record(key, state: .released, reason: .canceled)
    }

    private mutating func schedule(at now: TimeInterval) -> [Delivery] {
        guard !waiting.isEmpty else {
            return []
        }
        var deliveries: [Delivery] = []
        var remaining: [Waiting] = []
        var blockedPaths = held.values.flatMap { $0.request.pathKeys }

        for request in waiting {
            if EditorSessionWriteLeasePaths.overlap(request.pathKeys, blockedPaths) {
                remaining.append(request)
            } else {
                generation += 1
                revision += 1
                held[request.key] = Held(
                    request: request,
                    generation: generation,
                    hardDeadline: now + Self.maximumDuration,
                    expiresAt: now + Self.renewableDuration
                )
                deliveries.append(record(request.key, state: .granted, generation: generation))
            }
            // An earlier blocked request keeps its ordering on every declared path.
            blockedPaths.append(contentsOf: request.pathKeys)
        }
        waiting = remaining
        return deliveries
    }

    private mutating func rememberNewRequest(for key: Key) -> Bool {
        guard knownRequestCount < Self.maximumKnownInRoom,
              results[key.peer, default: [:]].count < Self.maximumKnownPerPeer else {
            return false
        }
        knownRequestCount += 1
        return true
    }

    private mutating func finish(_ lease: Held, reason: EditorSessionWriteLeaseReason) -> Delivery {
        held[lease.request.key] = nil
        revision += 1
        return record(lease.request.key, state: .released, generation: lease.generation, reason: reason)
    }

    private mutating func record(
        _ key: Key, state: EditorSessionWriteLeaseState, generation: Int? = nil, reason: EditorSessionWriteLeaseReason? = nil
    ) -> Delivery {
        let result = EditorSessionWriteLeaseResult(request: key.id, state: state, generation: generation, reason: reason)
        results[key.peer, default: [:]][key.id] = result
        return Delivery(peer: key.peer, result: result)
    }
}
