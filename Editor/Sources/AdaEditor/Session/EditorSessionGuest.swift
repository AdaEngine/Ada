//
//  EditorSessionGuest.swift
//  AdaEditor
//
//  A guest's side of a session, independent of the network and the UI.
//

import Foundation

struct EditorSessionParticipant: Equatable, Sendable {
    var id: UUID
    var name: String
    /// "#rrggbb"
    var color: String
    var isHost: Bool
    var presence: EditorSessionPresence?
}

struct EditorSessionProject: Equatable, Sendable {
    var title: String
    var files: [String: Data]
}

enum EditorSessionGuestState: Equatable, Sendable {
    case connecting
    case waiting
    case receiving
    case live
    case declined
    case removed
    case ended
    case unreachable
    case failed

    var isOver: Bool {
        switch self {
        case .declined, .removed, .ended, .unreachable, .failed:
            true
        default:
            false
        }
    }
}

struct EditorSessionGuest: Sendable {
    private static let earlyChunkLimit = 64
    private static let pendingLimit = 32
    private static let pendingByteLimit = 2 * EditorSessionAssembler.projectLimit

    let peerID: UUID
    let name: String
    private(set) var state: EditorSessionGuestState = .connecting
    private(set) var project: EditorSessionProject?
    private(set) var endReason: EditorSessionEndReason?
    private(set) var participants: [UUID: EditorSessionParticipant] = [:]
    private(set) var ownColor: String?
    private(set) var editLocks: EditorSessionEditLocks?
    private(set) var writeLeaseResults: [UUID: EditorSessionWriteLeaseResult] = [:]
    private var interruptedText: [String: String] = [:]

    var pendingText: [String: String] { interruptedText.merging(textClient.pendingText, uniquingKeysWith: Self.joinDrafts) }

    /// Messages to send to the host, in order. The owner drains them.
    var outgoing: [Data] = []

    private let offersEditing: Bool
    private var editingConfirmed = false
    private var trackedWriteRequests: Set<UUID> = []
    private var textClient: EditorSessionTextClient
    private var host: UUID?
    private var nextRevision: Int?
    private var assemblers: [Int: EditorSessionAssembler] = [:]
    private var early: [(revision: Int, path: String, index: Int, data: Data)] = []
    private var rosterVersion = 0
    private var unlisted: [UUID: EditorSessionPresence] = [:]
    private var sequence = 0

    init(peerID: UUID, name: String, editing: Bool = false) {
        self.peerID = peerID
        self.name = name
        self.offersEditing = editing
        self.textClient = EditorSessionTextClient(author: peerID)
    }

    var canRequestWriteLease: Bool {
        state == .live && editingConfirmed && editLocks != nil
    }

    var canEditSharedText: Bool { canRequestWriteLease }

    mutating func openText(path: String) {
        guard canEditSharedText, project?.files[path] != nil, let message = textClient.open(path) else {
            return
        }
        queueText(message)
    }

    func textDocument(path: String) -> EditorSessionTextDocumentView? {
        textClient.document(path: path)
    }

    func textLock(path: String) -> EditorSessionEditLock? {
        Self.textLock(path: path, locks: editLocks)
    }

    mutating func editText(path: String, changes: [EditorSessionSharedText.Change]) -> Bool {
        guard canEditSharedText else {
            return false
        }
        let locked = textLock(path: path) != nil
        let result = textClient.edit(path, changes: changes, locked: locked)
        queueText(result.message)
        return result.accepted
    }

    mutating func deferTextEdit(path: String, base: String, changes: [EditorSessionSharedText.Change]) -> Bool {
        guard canEditSharedText else {
            return false
        }
        let locked = textLock(path: path) != nil
        let result = textClient.deferEdit(path, base: base, changes: changes, locked: locked)
        queueText(result.message)
        return result.accepted
    }

    mutating func undoText(path: String, undo: Bool) -> Bool {
        guard canEditSharedText else {
            return false
        }
        let locked = textLock(path: path) != nil
        let result = textClient.history(path, undo: undo, locked: locked)
        queueText(result.message)
        return result.accepted
    }

    mutating func rememberTextResolution(path: String, text: String) {
        textClient.rememberResolution(path, text: text)
    }

    mutating func resolveTextConflict(path: String, revision: Int, resolution: String?) -> Bool {
        guard canEditSharedText else {
            return false
        }
        let locked = textLock(path: path) != nil
        let result = textClient.resolve(path, revision: revision, resolution: resolution, locked: locked)
        queueText(result.message)
        return result.accepted
    }

    private static func textLock(path: String, locks: EditorSessionEditLocks?) -> EditorSessionEditLock? {
        let pathKey = path.lowercased()
        return locks?.leases.first {
            EditorSessionWriteLeasePaths.overlap([pathKey], $0.paths.map { $0.lowercased() })
        }
    }

    private mutating func queueText(_ message: EditorSessionTextWire?) {
        guard let message, let encoded = EditorSessionTextWire.encode(message),
              encoded.count <= EditorSessionTextWire.frameLimit else {
            return
        }
        outgoing.append(encoded)
    }

    mutating func submitWriteLease(_ request: EditorSessionWriteLeaseRequest) -> Bool {
        guard canRequestWriteLease else {
            return false
        }
        switch request {
        case let .acquire(id, paths):
            guard EditorSessionWriteLeasePaths.keys(for: paths) != nil,
                  trackedWriteRequests.contains(id) || trackedWriteRequests.count < EditorSessionWriteLeases.maximumKnownPerPeer else {
                return false
            }
            trackedWriteRequests.insert(id)
        case .renew, .release:
            guard trackedWriteRequests.contains(request.id) else {
                return false
            }
        }
        outgoing.append(EditorSessionMessage.writeLeaseRequest(request))
        return true
    }

    var progress: (received: Int, total: Int)? {
        guard let nextRevision, let assembler = assemblers[nextRevision] else {
            return nil
        }
        return (assembler.receivedBytes, assembler.totalBytes)
    }

    mutating func connected(host: UUID) {
        guard state == .connecting else {
            return
        }
        self.host = host
        state = .waiting
        outgoing.append(EditorSessionMessage.hello(name: name, editing: offersEditing))
    }

    mutating func disconnected(peer: UUID) {
        if peer == host {
            finish(.ended, reason: .hostLeft)
        }
    }

    /// The connection closed or failed.
    mutating func closed(reason: EditorSessionEndReason = .connectionLost) {
        finish(state == .connecting ? .unreachable : .ended, reason: reason)
    }

    mutating func leave() {
        finish(.ended, reason: .left)
    }

    mutating func receive(from source: UUID, payload: Data) {
        guard !state.isOver, source == host else {
            return
        }
        guard let message = EditorSessionMessage.decode(payload) else {
            finish(.failed, reason: .invalidData)
            return
        }
        do {
            try handle(message)
        } catch {
            finish(.failed, reason: .invalidData)
        }
    }

    /// Presence to send, once the project has arrived.
    mutating func publish(camera: EditorSessionCamera, scene: String) {
        guard state == .live else {
            return
        }
        sequence += 1
        let presence = EditorSessionPresence(scene: scene, camera: camera, selected: nil, playing: false, sequence: sequence)
        if presence.isValid {
            outgoing.append(EditorSessionMessage.presenceData(presence))
        }
    }

    private mutating func handle(_ message: EditorSessionMessage) throws {
        switch message {
        case .decline:
            finish(.declined, reason: .declined)
            return
        case let .remove(ended):
            finish(ended ? .ended : .removed, reason: ended ? .hostLeft : .removed)
            return
        default:
            // The relay does not keep order: project data implies admission.
            if state == .waiting {
                state = .receiving
            }
        }
        switch message {
        case let .admit(editing):
            if offersEditing, editing { editingConfirmed = true }
        case .decline, .remove, .snapshotEnd:
            break
        case let .writeLease(result):
            acceptWriteLease(result)
        case let .editLocks(locks):
            if offersEditing, locks.revision > (editLocks?.revision ?? -1) {
                editLocks = locks
                let outgoing = textClient.locksChanged { Self.textLock(path: $0, locks: locks) != nil }
                for message in outgoing { queueText(message) }
            }
        case let .text(message):
            if canEditSharedText {
                let locked = textLock(path: message.path) != nil
                let response = textClient.receive(message, locked: locked)
                queueText(response)
            }
        case let .roster(version, entries):
            updateRoster(version: version, entries: entries)
        case let .presence(from, presence):
            accept(presence, from: from)
        case let .files(isFirst, revision, title, metas, removed):
            if isFirst {
                guard nextRevision == nil else {
                    throw EditorSessionError.invalidData
                }
                nextRevision = revision
            }
            guard assemblers.count < Self.pendingLimit, assemblers[revision] == nil,
                  revision >= (nextRevision ?? 0) else {
                throw EditorSessionError.invalidData
            }
            var assembler = try EditorSessionAssembler(revision: revision, title: title, files: metas, removed: removed)
            let pendingBytes = assemblers.values.reduce(assembler.totalBytes) { $0 + $1.totalBytes }
            // A live update can arrive while the final chunks of the snapshot are in flight.
            guard pendingBytes <= Self.pendingByteLimit else {
                throw EditorSessionError.invalidData
            }
            for chunk in early where chunk.revision == revision {
                try assembler.add(path: chunk.path, index: chunk.index, data: chunk.data)
            }
            early.removeAll { $0.revision == revision }
            assemblers[revision] = assembler
        case let .chunk(revision, path, index, data):
            guard revision >= (nextRevision ?? 0) else { throw EditorSessionError.invalidData }
            if assemblers[revision] != nil {
                try assemblers[revision]?.add(path: path, index: index, data: data)
            } else {
                guard early.count < Self.earlyChunkLimit else {
                    throw EditorSessionError.invalidData
                }
                early.append((revision, path, index, data))
            }
        }
        try applyCompletedRevisions()
    }

    private mutating func acceptWriteLease(_ result: EditorSessionWriteLeaseResult) {
        guard editingConfirmed, trackedWriteRequests.contains(result.request) else {
            return
        }
        if let prior = writeLeaseResults[result.request] {
            guard !prior.state.isTerminal, prior.state != .granted || result.state != .queued else {
                return
            }
        }
        writeLeaseResults[result.request] = result
    }

    private mutating func applyCompletedRevisions() throws {
        while let revision = nextRevision, let assembler = assemblers[revision], assembler.isComplete {
            let files = try assembler.finish(over: project?.files ?? [:])
            assemblers[revision] = nil
            nextRevision = revision + 1
            let removed = project?.files.keys.filter { files[$0] == nil } ?? []
            interruptedText.merge(textClient.discard(paths: removed), uniquingKeysWith: Self.joinDrafts)
            project = EditorSessionProject(title: assembler.title, files: files)
            state = .live
        }
    }

    private mutating func updateRoster(version: Int, entries: [EditorSessionRosterEntry]) {
        guard version > rosterVersion else {
            return
        }
        rosterVersion = version
        var next: [UUID: EditorSessionParticipant] = [:]
        for entry in entries {
            guard let id = UUID(uuidString: entry.id), let name = Self.cleanName(entry.name), Self.isColor(entry.color) else {
                continue
            }
            if id == peerID {
                ownColor = entry.color
                continue
            }
            next[id] = EditorSessionParticipant(id: id, name: name, color: entry.color, isHost: entry.host == true, presence: participants[id]?.presence)
        }
        participants = next
        for (id, presence) in unlisted where next[id] != nil {
            unlisted[id] = nil
            accept(presence, from: id)
        }
    }

    private mutating func accept(_ presence: EditorSessionPresence, from id: UUID) {
        guard var participant = participants[id] else {
            let last = unlisted[id]?.sequence ?? -1
            if presence.sequence > last && (last >= 0 || unlisted.count < 16) {
                unlisted[id] = presence
            }
            return
        }
        guard presence.sequence > (participant.presence?.sequence ?? -1) else {
            return
        }
        participant.presence = presence
        participants[id] = participant
    }

    private mutating func finish(_ result: EditorSessionGuestState, reason: EditorSessionEndReason) {
        guard !state.isOver else {
            return
        }
        state = result
        endReason = reason
        project = nil
        editLocks = nil
        interruptedText.merge(textClient.pendingText, uniquingKeysWith: Self.joinDrafts)
        textClient = EditorSessionTextClient(author: peerID)
        writeLeaseResults.removeAll()
        trackedWriteRequests.removeAll()
        outgoing.removeAll()
        assemblers = [:]
        early = []
        unlisted = [:]
        participants = [:]
    }

    private static func joinDrafts(_ previous: String, _ latest: String) -> String {
        previous.utf8.elementsEqual(latest.utf8) ? previous : previous + "\n\n" + latest
    }

    static func cleanName(_ name: String) -> String? {
        let hidden: Set<Unicode.Scalar> = ["\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}"]
        let scalars = name.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 && !hidden.contains($0) }
        let text = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : String(text.unicodeScalars.prefix(64))
    }

    private static func isColor(_ value: String) -> Bool {
        value.count == 7 && value.first == "#" && value.dropFirst().allSatisfy(\.isHexDigit)
    }
}
