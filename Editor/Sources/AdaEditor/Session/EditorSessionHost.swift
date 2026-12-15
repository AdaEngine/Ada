import Foundation

struct EditorSessionHost: Sendable {
    private static let palette = ["#4fc3a1", "#e0a458", "#a48afd", "#e57c92", "#55b6da", "#b3c274", "#db90c9"]

    private let peer: UUID
    private let name: String
    private let expiry: TimeInterval
    private let editing: Bool
    private var revision = 1
    private var rosterVersion = 0
    private var project: EditorSessionProject
    private var snapshot: [Data]
    private var nextProject: EditorSessionProject?
    private var pose: EditorSessionPresence?
    private var rejected: Set<UUID> = []
    private var pacer = EditorSessionPacer()
    private var transfers: [UUID: (sent: Int, total: Int)] = [:]
    private var editingRequests: Set<UUID> = []
    private var editingGuests: Set<UUID> = []
    private var readyEditors: Set<UUID> = []
    private var writeLeases = EditorSessionWriteLeases()
    private var textHost = EditorSessionTextHost()

    private(set) var waiting: [UUID: String] = [:]
    private(set) var participants: [UUID: EditorSessionParticipant] = [:]
    private(set) var endReason: EditorSessionEndReason?

    init(peer: UUID, name: String, expiresAt: TimeInterval, project: EditorSessionProject, editing: Bool = false) throws {
        self.peer = peer
        self.name = EditorSessionGuest.cleanName(name) ?? "Studio"
        self.expiry = expiresAt
        self.editing = editing
        self.project = project
        self.snapshot = try EditorSessionHostWire.files(project, previous: nil, revision: 1)
    }

    var hasOutgoing: Bool { pacer.hasOutgoing }
    var editLocks: EditorSessionEditLocks? { editing ? writeLeases.locks : nil }

    func transferProgress(for participant: UUID) -> Double? {
        guard let progress = transfers[participant] else {
            return nil
        }
        return Double(progress.sent) / Double(progress.total)
    }

    mutating func receive(
        _ frame: Data,
        from source: UUID,
        at now: TimeInterval,
        readText: ((String) -> String?)? = nil,
        commitText: ((EditorSessionTextCommit) -> Bool)? = nil
    ) {
        guard endReason == nil, now < expiry, source != peer, !rejected.contains(source),
              let input = EditorSessionHostWire.decodeGuest(frame) else {
            return
        }
        switch input {
        case let .hello(requestedName, editing: offeredEditing):
            guard participants[source] == nil, waiting[source] == nil else {
                return
            }
            if waiting.count + participants.count >= Self.palette.count {
                refuse(source, reason: "full", at: now)
            } else {
                waiting[source] = requestedName
                if editing, offeredEditing { editingRequests.insert(source) }
            }
        case let .presence(update):
            guard var participant = participants[source], update.sequence > (participant.presence?.sequence ?? -1) else {
                return
            }
            participant.presence = update
            participants[source] = participant
            sendPresence(update, from: source, at: now)
        case let .writeLease(request):
            guard readyEditors.contains(source) else {
                return
            }
            receiveWriteLease(request, from: source, at: now)
        case let .text(message):
            guard readyEditors.contains(source) else {
                return
            }
            receiveText(message, from: source, at: now, read: readText, commit: commitText)
        }
    }

    mutating func admit(_ guest: UUID, at now: TimeInterval) {
        guard endReason == nil, now < expiry, let requestedName = waiting.removeValue(forKey: guest),
              let color = Self.palette.first(where: { color in !participants.values.contains { $0.color == color } }) else { return }
        participants[guest] = EditorSessionParticipant(id: guest, name: requestedName, color: color, isHost: false)
        let editingGuest = editingRequests.remove(guest) != nil
        enqueue(EditorSessionHostWire.admission(editing: editingGuest), to: guest, at: now)
        if editingGuest {
            editingGuests.insert(guest)
            enqueue(EditorSessionHostWire.editLocks(writeLeases.locks), to: guest, at: now)
        }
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
        guard endReason == nil, waiting.removeValue(forKey: guest) != nil else {
            return
        }
        editingRequests.remove(guest)
        refuse(guest, reason: "declined", at: now)
    }

    mutating func remove(_ guest: UUID, at now: TimeInterval) {
        guard endReason == nil, participants[guest] != nil else {
            return
        }
        drop(guest, at: now)
        rejected.insert(guest)
        enqueue(EditorSessionHostWire.control("remove"), to: guest, at: now)
    }

    mutating func disconnected(_ guest: UUID, at now: TimeInterval) {
        rejected.remove(guest)
        drop(guest, at: now)
    }

    mutating func publish(_ update: EditorSessionPresence, at now: TimeInterval) {
        guard endReason == nil, update.isValid, update.sequence > (pose?.sequence ?? -1) else {
            return
        }
        pose = update
        sendPresence(update, from: peer, at: now)
    }

    mutating func offer(_ savedProject: EditorSessionProject) {
        guard endReason == nil else {
            return
        }
        nextProject = savedProject
    }

    mutating func submitWriteLease(_ request: EditorSessionWriteLeaseRequest, at now: TimeInterval) {
        guard editing, endReason == nil, now < expiry else {
            return
        }
        receiveWriteLease(request, from: peer, at: now)
    }

    func writeLeaseResult(for request: UUID) -> EditorSessionWriteLeaseResult? {
        writeLeases.result(for: request, peer: peer)
    }

    func authorizesWriteLease(_ paths: [String], from source: UUID, request: UUID, generation: Int, at now: TimeInterval) -> Bool {
        guard editing, endReason == nil, now < expiry, source == peer || readyEditors.contains(source) else {
            return false
        }
        return writeLeases.authorizes(paths, peer: source, request: request, generation: generation, at: now)
    }

    mutating func replaceLocalText(
        path: String, before: String, text: String, at now: TimeInterval, commitText: (EditorSessionTextCommit) -> Bool
    ) -> Bool {
        guard editing, endReason == nil, now < expiry, project.files[path] != nil else {
            return false
        }
        advanceWriteLeases(at: now)
        let locked = textLocked(path)
        let result = textHost.replaceLocal(path: path, before: before, text: text, author: peer, locked: locked, commit: commitText)
        publishText(result.deliveries, at: now)
        return result.accepted
    }

    mutating func editLocalText(
        path: String,
        before: String,
        changes: [EditorSessionSharedText.Change],
        at now: TimeInterval,
        commitText: (EditorSessionTextCommit) -> Bool
    ) -> Bool {
        guard editing, endReason == nil, now < expiry, project.files[path] != nil else {
            return false
        }
        advanceWriteLeases(at: now)
        let locked = textLocked(path)
        let result = textHost.editLocal(path: path, before: before, changes: changes, author: peer, locked: locked, commit: commitText)
        publishText(result.deliveries, at: now)
        return result.accepted
    }

    mutating func undoLocalText(
        path: String, undo: Bool, at now: TimeInterval, commitText: (EditorSessionTextCommit) -> Bool
    ) -> Bool {
        guard editing, endReason == nil, now < expiry, project.files[path] != nil else {
            return false
        }
        advanceWriteLeases(at: now)
        let locked = textLocked(path)
        let result = textHost.localHistory(path: path, undo: undo, author: peer, locked: locked, commit: commitText)
        publishText(result.deliveries, at: now)
        return result.accepted
    }

    mutating func replaceLeasedLocalText(
        path: String,
        before: String,
        text: String,
        request: UUID,
        generation: Int,
        at now: TimeInterval,
        commitText: (EditorSessionTextCommit) -> Bool
    ) -> Bool {
        guard project.files[path] != nil, authorizesWriteLease([path], from: peer, request: request, generation: generation, at: now) else {
            return false
        }
        let result = textHost.replaceLocal(path: path, before: before, text: text, author: peer, locked: false, commit: commitText)
        publishText(result.deliveries, at: now)
        return result.accepted
    }

    mutating func next(at now: TimeInterval) throws -> EditorSessionPacer.Outgoing? {
        if endReason == nil, now >= expiry { end(.expired, at: now) }
        if transfers.isEmpty, let nextProject {
            self.nextProject = nil
            try apply(nextProject, at: now)
        }
        if editing, endReason == nil { advanceWriteLeases(at: now) }
        guard let message = pacer.next(at: now) else {
            return nil
        }
        if message.kind == .data, var transfer = transfers[message.recipient] {
            transfer.sent += 1
            transfers[message.recipient] = transfer.sent < transfer.total ? transfer : nil
            // The final snapshot.end frame is informational. A complete guest can write before it arrives.
            if transfer.sent >= transfer.total - 1, editingGuests.contains(message.recipient) {
                readyEditors.insert(message.recipient)
            }
        }
        return message
    }

    mutating func end(_ reason: EditorSessionEndReason = .hostLeft, at now: TimeInterval) {
        guard endReason == nil else {
            return
        }
        endReason = reason
        let peers = Array(waiting.keys) + Array(participants.keys)
        for id in peers {
            pacer.drop(id)
            enqueue(EditorSessionHostWire.control("remove", reason: "ended"), to: id, at: now)
        }
        waiting.removeAll()
        editingRequests.removeAll()
        editingGuests.removeAll()
        readyEditors.removeAll()
        writeLeases = EditorSessionWriteLeases()
        textHost = EditorSessionTextHost()
        participants.removeAll()
        transfers.removeAll()
        nextProject = nil
        pose = nil
        project.files.removeAll()
        snapshot.removeAll()
    }

    private mutating func apply(_ updated: EditorSessionProject, at now: TimeInterval) throws {
        guard updated != project, revision < EditorSessionMessage.maximumRevision else {
            return
        }
        let next = revision + 1
        let delta = try EditorSessionHostWire.files(updated, previous: project, revision: next)
        snapshot = try EditorSessionHostWire.files(updated, previous: nil, revision: next)
        revision = next
        let removed = project.files.keys.filter { updated.files[$0] == nil }
        textHost.discard(paths: removed)
        project = updated
        if editing, !removed.isEmpty {
            let previousRevision = writeLeases.revision
            let deliveries = writeLeases.revoke(paths: removed, at: now)
            publishWriteLeases(deliveries, after: previousRevision, at: now)
        }
        for id in participants.keys { enqueueSnapshot(delta, to: id, at: now) }
    }

    private mutating func drop(_ guest: UUID, at now: TimeInterval) {
        waiting[guest] = nil
        pacer.drop(guest)
        transfers[guest] = nil
        editingRequests.remove(guest)
        readyEditors.remove(guest)
        if editingGuests.remove(guest) != nil {
            textHost.disconnect(guest)
            let previousRevision = writeLeases.revision
            let deliveries = writeLeases.disconnect(guest, at: now)
            publishWriteLeases(deliveries, after: previousRevision, at: now)
        }
        if participants.removeValue(forKey: guest) != nil {
            sendRoster(at: now)
        }
    }

    private mutating func receiveText(
        _ message: EditorSessionTextWire,
        from source: UUID,
        at now: TimeInterval,
        read: ((String) -> String?)?,
        commit: ((EditorSessionTextCommit) -> Bool)?
    ) {
        guard project.files[message.path] != nil else {
            rejectTextOutsideProject(message, from: source, at: now)
            return
        }
        advanceWriteLeases(at: now)
        let owns = message.lease.map { lease in
            UUID(uuidString: lease.request).map {
                writeLeases.authorizes([message.path], peer: source, request: $0, generation: lease.generation, at: now)
            } ?? false
        } ?? false
        let files = project.files
        let textRead: (String) -> String? = read ?? { path in files[path].flatMap { String(data: $0, encoding: .utf8) } }
        let locked = textLocked(message.path)
        let deliveries = textHost.receive(message, from: source, read: textRead, commit: commit ?? { _ in false }, locked: locked, owns: owns)
        publishText(deliveries, at: now)
    }

    private mutating func rejectTextOutsideProject(_ message: EditorSessionTextWire, from source: UUID, at now: TimeInterval) {
        let response: EditorSessionTextWire
        if message.type == .open, let request = message.request {
            response = EditorSessionTextWire(type: .unavailable, path: message.path, request: request)
        } else if message.type == .submit, let document = message.document, case let .value(operation) = message.operation {
            response = EditorSessionTextWire(type: .rejected, path: message.path, document: document, operation: .id(operation.id), reason: "changed")
        } else {
            return
        }
        publishText([EditorSessionTextHost.Delivery(peer: source, message: response)], at: now)
    }

    private mutating func publishText(_ deliveries: [EditorSessionTextHost.Delivery], at now: TimeInterval) {
        for delivery in deliveries where editingGuests.contains(delivery.peer) {
            if let body = EditorSessionTextWire.encode(delivery.message), body.count <= EditorSessionTextWire.frameLimit {
                enqueue(body, to: delivery.peer, at: now)
            }
        }
    }

    private func textLocked(_ path: String) -> Bool {
        let pathKey = path.lowercased()
        return writeLeases.locks.leases.contains {
            EditorSessionWriteLeasePaths.overlap([pathKey], $0.paths.map { $0.lowercased() })
        }
    }

    private mutating func advanceWriteLeases(at now: TimeInterval) {
        let previousRevision = writeLeases.revision
        let deliveries = writeLeases.tick(at: now)
        publishWriteLeases(deliveries, after: previousRevision, at: now)
    }

    private mutating func receiveWriteLease(_ request: EditorSessionWriteLeaseRequest, from source: UUID, at now: TimeInterval) {
        let previousRevision = writeLeases.revision
        let deliveries = writeLeases.receive(request, from: source, at: now)
        publishWriteLeases(deliveries, after: previousRevision, at: now)
    }

    private mutating func publishWriteLeases(
        _ deliveries: [EditorSessionWriteLeases.Delivery], after previousRevision: Int, at now: TimeInterval
    ) {
        for delivery in deliveries where editingGuests.contains(delivery.peer) {
            enqueue(EditorSessionHostWire.writeLease(delivery.result), to: delivery.peer, at: now)
        }
        if writeLeases.revision != previousRevision {
            let frame = EditorSessionHostWire.editLocks(writeLeases.locks)
            for guest in editingGuests {
                enqueue(frame, to: guest, at: now)
            }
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
