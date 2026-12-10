import Foundation

struct EditorSessionHost: Sendable {
    private static let palette = ["#4fc3a1", "#e0a458", "#a48afd", "#e57c92", "#55b6da", "#b3c274", "#db90c9"]

    private let peer: UUID
    private let name: String
    private let expiry: TimeInterval
    private var revision = 1
    private var rosterVersion = 0
    private var project: EditorSessionProject
    private var snapshot: [Data]
    private var nextProject: EditorSessionProject?
    private var pose: EditorSessionPresence?
    private var rejected: Set<UUID> = []
    private var pacer = EditorSessionPacer()
    private var transfers: [UUID: (sent: Int, total: Int)] = [:]

    private(set) var waiting: [UUID: String] = [:]
    private(set) var participants: [UUID: EditorSessionParticipant] = [:]
    private(set) var endReason: EditorSessionEndReason?

    init(peer: UUID, name: String, expiresAt: TimeInterval, project: EditorSessionProject) throws {
        self.peer = peer
        self.name = EditorSessionGuest.cleanName(name) ?? "Studio"
        self.expiry = expiresAt
        self.project = project
        self.snapshot = try EditorSessionHostWire.files(project, previous: nil, revision: 1)
    }

    var hasOutgoing: Bool { pacer.hasOutgoing }

    func transferProgress(for participant: UUID) -> Double? {
        guard let progress = transfers[participant] else { return nil }
        return Double(progress.sent) / Double(progress.total)
    }

    mutating func receive(_ frame: Data, from source: UUID, at now: TimeInterval) {
        guard endReason == nil, source != peer, !rejected.contains(source),
              let input = EditorSessionHostWire.decodeGuest(frame) else { return }
        switch input {
        case let .hello(requestedName):
            guard participants[source] == nil, waiting[source] == nil else { return }
            if waiting.count + participants.count >= Self.palette.count {
                refuse(source, reason: "full", at: now)
            } else {
                waiting[source] = requestedName
            }
        case let .presence(update):
            guard var participant = participants[source], update.sequence > (participant.presence?.sequence ?? -1) else { return }
            participant.presence = update
            participants[source] = participant
            sendPresence(update, from: source, at: now)
        }
    }

    mutating func admit(_ guest: UUID, at now: TimeInterval) {
        guard endReason == nil, now < expiry, let requestedName = waiting.removeValue(forKey: guest),
              let color = Self.palette.first(where: { color in !participants.values.contains { $0.color == color } }) else { return }
        participants[guest] = EditorSessionParticipant(id: guest, name: requestedName, color: color, isHost: false)
        enqueue(EditorSessionHostWire.control("admit"), to: guest, at: now)
        sendRoster(at: now)
        if let pose {
            sendPresence(pose, from: peer, to: guest, at: now)
        }
        for participant in participants.values where participant.id != guest {
            if let pose = participant.presence {
                sendPresence(pose, from: participant.id, to: guest, at: now)
            }
        }
        enqueueSnapshot(snapshot, to: guest, at: now)
    }

    mutating func decline(_ guest: UUID, at now: TimeInterval) {
        guard endReason == nil, waiting.removeValue(forKey: guest) != nil else { return }
        refuse(guest, reason: "declined", at: now)
    }

    mutating func remove(_ guest: UUID, at now: TimeInterval) {
        guard endReason == nil, participants[guest] != nil else { return }
        drop(guest, at: now)
        rejected.insert(guest)
        enqueue(EditorSessionHostWire.control("remove"), to: guest, at: now)
    }

    mutating func disconnected(_ guest: UUID, at now: TimeInterval) {
        rejected.remove(guest)
        drop(guest, at: now)
    }

    mutating func publish(_ update: EditorSessionPresence, at now: TimeInterval) {
        guard endReason == nil, update.isValid, update.sequence > (pose?.sequence ?? -1) else { return }
        pose = update
        sendPresence(update, from: peer, at: now)
    }

    mutating func offer(_ savedProject: EditorSessionProject) {
        guard endReason == nil else { return }
        nextProject = savedProject
    }

    mutating func next(at now: TimeInterval) throws -> EditorSessionPacer.Outgoing? {
        if endReason == nil, now >= expiry { end(.expired, at: now) }
        if transfers.isEmpty, let nextProject {
            self.nextProject = nil
            try apply(nextProject, at: now)
        }
        guard let message = pacer.next(at: now) else { return nil }
        if message.kind == .data, var transfer = transfers[message.recipient] {
            transfer.sent += 1
            transfers[message.recipient] = transfer.sent < transfer.total ? transfer : nil
        }
        return message
    }

    mutating func end(_ reason: EditorSessionEndReason = .hostLeft, at now: TimeInterval) {
        guard endReason == nil else { return }
        endReason = reason
        let peers = Array(waiting.keys) + Array(participants.keys)
        for id in peers {
            pacer.drop(id)
            enqueue(EditorSessionHostWire.control("remove", reason: "ended"), to: id, at: now)
        }
        waiting.removeAll()
        participants.removeAll()
        transfers.removeAll()
        nextProject = nil
        pose = nil
        project.files.removeAll()
        snapshot.removeAll()
    }

    private mutating func apply(_ updated: EditorSessionProject, at now: TimeInterval) throws {
        guard updated != project, revision < EditorSessionMessage.maximumRevision else { return }
        let next = revision + 1
        let delta = try EditorSessionHostWire.files(updated, previous: project, revision: next)
        snapshot = try EditorSessionHostWire.files(updated, previous: nil, revision: next)
        revision = next
        project = updated
        for id in participants.keys { enqueueSnapshot(delta, to: id, at: now) }
    }

    private mutating func drop(_ guest: UUID, at now: TimeInterval) {
        waiting[guest] = nil
        pacer.drop(guest)
        transfers[guest] = nil
        if participants.removeValue(forKey: guest) != nil {
            sendRoster(at: now)
        }
    }

    private mutating func refuse(_ guest: UUID, reason: String, at now: TimeInterval) {
        rejected.insert(guest)
        enqueue(EditorSessionHostWire.control("decline", reason: reason), to: guest, at: now)
    }

    private mutating func sendRoster(at now: TimeInterval) {
        rosterVersion += 1
        let host = EditorSessionRosterEntry(id: peer.uuidString, name: name, color: "#3574f0", host: true)
        let guests = participants.values.map {
            EditorSessionRosterEntry(id: $0.id.uuidString, name: $0.name, color: $0.color, host: false)
        }
        let roster = EditorSessionHostWire.roster([host] + guests, version: rosterVersion)
        for id in participants.keys { enqueue(roster, to: id, at: now) }
    }

    private mutating func sendPresence(_ presence: EditorSessionPresence, from source: UUID, to target: UUID? = nil, at now: TimeInterval) {
        let frame = EditorSessionMessage.presenceData(presence, from: source)
        let recipients = target.map { [$0] } ?? participants.keys.filter { $0 != source }
        for id in recipients {
            pacer.enqueue(frame, to: id, kind: .presence, at: now, origin: source)
        }
    }

    private mutating func enqueueSnapshot(_ frames: [Data], to id: UUID, at now: TimeInterval) {
        transfers[id] = (0, frames.count)
        for frame in frames {
            pacer.enqueue(frame, to: id, kind: .data, at: now)
        }
    }

    private mutating func enqueue(_ frame: Data, to id: UUID, at now: TimeInterval) {
        pacer.enqueue(frame, to: id, kind: .control, at: now)
    }
}
