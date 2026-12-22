//
//  EditorSessionPacer.swift
//  AdaEditor
//
//  Token bucket in front of the relay transport. The relay disconnects a sender
//  above 1 MiB/s and `CloudWebSocketTransport` does not pace, so the host sends
//  every frame through this queue. Time is passed in; the pacer never sleeps.
//

import Foundation

struct EditorSessionPacer: Sendable {
    enum Kind: Equatable, Sendable {
        /// Session control (admission, roster, removal): always first.
        case control
        /// Project data: kept in order.
        case data
        /// Camera and selection: only the newest per recipient is worth sending.
        case presence
    }

    struct Outgoing: Equatable, Sendable {
        var recipient: UUID
        var frame: Data
        var kind: Kind
    }

    private struct PresenceKey: Hashable, Sendable {
        let recipient: UUID
        let origin: UUID?
    }

    private struct QueuedPresence: Sendable {
        let outgoing: Outgoing
        let interval: TimeInterval
    }

    private let rate: Double
    private let burst: Double
    private var tokens: Double
    private var refilledAt: TimeInterval?
    private var control: ArraySlice<Outgoing> = []
    private var data: ArraySlice<Outgoing> = []
    private var presence: [PresenceKey: QueuedPresence] = [:]
    private var lastPresence: [PresenceKey: TimeInterval] = [:]

    var hasOutgoing: Bool { !control.isEmpty || !data.isEmpty || !presence.isEmpty }

    /// Bytes charged for a frame on the wire: its base64 form plus the routing envelope.
    static func cost(of frame: Data) -> Int {
        4 * ((frame.count + 2) / 3) + 80
    }

    init(rate: Int = 512 * 1024, burst: Int = 192 * 1024) {
        self.rate = Double(rate)
        self.burst = Double(burst)
        self.tokens = Double(burst)
    }

    mutating func enqueue(_ frame: Data, to recipient: UUID, kind: Kind, at now: TimeInterval, origin: UUID? = nil) {
        refill(at: now)
        let outgoing = Outgoing(recipient: recipient, frame: frame, kind: kind)
        switch kind {
        case .control:
            control.append(outgoing)
        case .data:
            data.append(outgoing)
        case .presence:
            let key = PresenceKey(recipient: recipient, origin: origin)
            let interval: TimeInterval = data.isEmpty ? 1.0 / 15 : 0.25
            presence[key] = QueuedPresence(outgoing: outgoing, interval: interval)
        }
    }

    /// The next frame that may be sent at `now`, or nil when the bucket or the spacing says wait.
    mutating func next(at now: TimeInterval) -> Outgoing? {
        refill(at: now)
        if let message = control.first {
            guard charge(message) else { return nil }
            Self.popFirst(&control)
            return message
        }
        if let pose = presence.min(by: { readyAt($0) < readyAt($1) }), readyAt(pose) <= now {
            guard charge(pose.value.outgoing) else { return nil }
            lastPresence[pose.key] = now
            presence[pose.key] = nil
            return pose.value.outgoing
        }
        guard let message = data.first, charge(message) else { return nil }
        Self.popFirst(&data)
        return message
    }

    /// Seconds until `next` may return a frame, or nil when nothing is queued.
    func delay(at now: TimeInterval) -> TimeInterval? {
        let available = availableTokens(at: now)
        func tokenDelay(_ message: Outgoing) -> TimeInterval {
            max(0, min(Double(Self.cost(of: message.frame)), burst) - available) / rate
        }
        if let message = control.first {
            return tokenDelay(message)
        }
        if let pose = presence.min(by: { readyAt($0) < readyAt($1) }) {
            let spacingDelay = max(0, readyAt(pose) - now)
            let poseDelay = max(spacingDelay, tokenDelay(pose.value.outgoing))
            if spacingDelay > 0, let message = data.first, tokenDelay(message) < spacingDelay {
                return tokenDelay(message)
            }
            return poseDelay
        }
        return data.first.map(tokenDelay)
    }

    /// Forgets everything queued for a recipient that left.
    mutating func drop(_ recipient: UUID) {
        control = control.filter { $0.recipient != recipient }[...]
        data = data.filter { $0.recipient != recipient }[...]
        presence = presence.filter { $0.key.recipient != recipient && $0.key.origin != recipient }
        lastPresence = lastPresence.filter { $0.key.recipient != recipient && $0.key.origin != recipient }
    }

    private func readyAt(_ pose: Dictionary<PresenceKey, QueuedPresence>.Element) -> TimeInterval {
        (lastPresence[pose.key] ?? -.infinity) + pose.value.interval
    }

    private func availableTokens(at now: TimeInterval) -> Double {
        min(burst, tokens + max(0, now - (refilledAt ?? now)) * rate)
    }

    private mutating func refill(at now: TimeInterval) {
        tokens = availableTokens(at: now)
        refilledAt = max(now, refilledAt ?? now)
    }

    private mutating func charge(_ message: Outgoing) -> Bool {
        let cost = Double(Self.cost(of: message.frame))
        guard tokens >= min(cost, burst) else { return false }
        tokens -= cost
        return true
    }

    private static func popFirst(_ queue: inout ArraySlice<Outgoing>) {
        queue.removeFirst()
        if queue.isEmpty {
            queue = []
        } else if queue.startIndex >= 64 && queue.startIndex >= queue.count {
            queue = Array(queue)[...]
        }
    }
}
