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
    /// Messages to send to the host, in order. The owner drains them.
    var outgoing: [Data] = []

    private var host: UUID?
    private var nextRevision: Int?
    private var assemblers: [Int: EditorSessionAssembler] = [:]
    private var early: [(revision: Int, path: String, index: Int, data: Data)] = []
    private var rosterVersion = 0
    private var unlisted: [UUID: EditorSessionPresence] = [:]
    private var sequence = 0

    init(peerID: UUID, name: String) {
        self.peerID = peerID
        self.name = name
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
        outgoing.append(EditorSessionMessage.hello(name: name))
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
        guard !state.isOver, source == host else { return }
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
        case .admit, .decline, .remove, .snapshotEnd:
            break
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

    private mutating func applyCompletedRevisions() throws {
        while let revision = nextRevision, let assembler = assemblers[revision], assembler.isComplete {
            let files = try assembler.finish(over: project?.files ?? [:])
            assemblers[revision] = nil
            nextRevision = revision + 1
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
        outgoing.removeAll()
        assemblers = [:]
        early = []
        unlisted = [:]
        participants = [:]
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
