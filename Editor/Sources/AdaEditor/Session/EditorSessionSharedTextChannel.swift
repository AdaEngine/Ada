import Foundation

struct EditorSessionTextCommit: Sendable {
    let path: String
    let author: UUID
    let before: String
    let text: String
}

struct EditorSessionTextConflict: Sendable {
    let reason: String
    let proposed: String
}

struct EditorSessionTextDocumentView: Sendable {
    let ready: Bool
    let unavailable: Bool
    let revision: Int
    let acceptedText: String?
    let text: String?
    let conflict: EditorSessionTextConflict?
    let hasPending: Bool
    let canUndo: Bool
    let canRedo: Bool
}

struct EditorSessionTextWire: Codable, Equatable, Sendable {
    typealias Operation = EditorSessionSharedText.Operation

    enum Kind: String, Codable, Sendable {
        case open = "edit.text.open"
        case submit = "edit.text.submit"
        case state = "edit.text.state"
        case chunk = "edit.text.chunk"
        case unavailable = "edit.text.unavailable"
        case accepted = "edit.text.accepted"
        case rejected = "edit.text.rejected"
        case cursor = "edit.text.cursor"
    }

    enum OperationField: Codable, Sendable {
        case value(Operation)
        case id(String)

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let id = try? value.decode(String.self) {
                self = .id(id)
            } else {
                self = .value(try value.decode(Operation.self))
            }
        }

        func encode(to encoder: Encoder) throws {
            var value = encoder.singleValueContainer()
            switch self {
            case let .value(operation): try value.encode(operation)
            case let .id(operationID): try value.encode(operationID)
            }
        }
    }

    struct Lease: Codable, Sendable {
        let request: String
        let generation: Int
    }

    static let stateLimit = 16 * 1024 * 1024
    static let chunkUnits = 20 * 1024
    static let chunkLimit = (stateLimit + chunkUnits - 2) / (chunkUnits - 1)
    static let frameLimit = 128 * 1024

    var v = 1
    let type: Kind
    let path: String
    var request: String?
    var document: String?
    var revision: Int?
    var count: Int?
    var index: Int?
    var data: String?
    var operation: OperationField?
    var author: String?
    var reason: String?
    var base: Int?
    var lease: Lease?
    var sequence: Int?

    static func == (left: Self, right: Self) -> Bool {
        encode(left) == encode(right)
    }

    static func canEdit(_ path: String) -> Bool {
        guard EditorSessionPath.isValid(path) else {
            return false
        }
        let key = path.lowercased()
        return !key.hasPrefix("docs/attachments/") && (key.hasSuffix(".ada") || key.hasSuffix(".md") || key.hasSuffix(".txt"))
    }

    static func decode(_ frame: Data, fromGuest: Bool) -> Self? {
        guard frame.count <= frameLimit, let message = try? JSONDecoder().decode(Self.self, from: frame),
              message.v == 1, canEdit(message.path), message.isValid(fromGuest: fromGuest) else {
            return nil
        }
        return message
    }

    static func encode(_ value: some Encodable) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(value)
    }

    private func isValid(fromGuest: Bool) -> Bool {
        let hasRequest = request.flatMap(UUID.init(uuidString:)) != nil
        let hasDocument = document.flatMap(UUID.init(uuidString:)) != nil
        let hasRevision = revision.map(EditorSessionMessage.validRevision) == true
        switch type {
        case .open:
            return fromGuest && hasRequest
        case .submit:
            guard fromGuest, hasDocument, case let .value(value) = operation, UUID(uuidString: value.id) != nil,
                  base.map(EditorSessionMessage.validRevision) != false else {
                return false
            }
            return lease.map { UUID(uuidString: $0.request) != nil && EditorSessionMessage.validGeneration($0.generation) } ?? true
        case .state:
            return !fromGuest && hasRequest && hasDocument && hasRevision && count.map { (1...Self.chunkLimit).contains($0) } == true
        case .chunk:
            return !fromGuest && hasRequest && index.map { (0..<Self.chunkLimit).contains($0) } == true
                && data.map { !$0.isEmpty && $0.utf16.count <= Self.chunkUnits } == true
        case .unavailable:
            return !fromGuest && hasRequest
        case .accepted:
            guard !fromGuest, hasDocument, hasRevision, author.flatMap(UUID.init(uuidString:)) != nil,
                  case let .value(value) = operation else {
                return false
            }
            return UUID(uuidString: value.id) != nil
        case .rejected:
            guard !fromGuest, hasDocument, case let .id(id) = operation else {
                return false
            }
            return UUID(uuidString: id) != nil && reason.map { !$0.isEmpty && $0.utf8.count <= 64 } == true
        case .cursor:
            return hasDocument && sequence.map(EditorSessionMessage.validGeneration) == true
        }
    }
}

private struct SessionTextEntry: Codable, Sendable {
    let operation: EditorSessionSharedText.Operation
    let author: String
}

private struct SessionTextState: Codable, Sendable {
    let baseline: String
    let entries: [SessionTextEntry]
}

private enum SessionTextValue {
    static func nextID() -> String { UUID().uuidString.lowercased() }

    static func changes(from previous: String, to text: String) -> [EditorSessionSharedText.Change] {
        let before = Array(previous.utf16)
        let after = Array(text.utf16)
        if before == after {
            return []
        }
        var start = 0
        var end = before.count
        var afterEnd = after.count
        let isLow = { (unit: UInt16) in (0xDC00...0xDFFF).contains(unit) }
        while start < end, start < afterEnd, before[start] == after[start] {
            start += 1
        }
        if (start < end && isLow(before[start])) || (start < afterEnd && isLow(after[start])) {
            start -= 1
        }
        while end > start, afterEnd > start, before[end - 1] == after[afterEnd - 1] {
            end -= 1
            afterEnd -= 1
        }
        if end < before.count, isLow(before[end]) {
            end += 1
            afterEnd += 1
        }
        return [.init(from: start, to: end, insert: String(decoding: after[start..<afterEnd], as: Unicode.UTF16.self))]
    }

    static func chunks(_ text: String) -> [String] {
        let units = Array(text.utf16)
        var chunks: [String] = []
        var start = 0
        while start < units.count {
            var end = min(start + EditorSessionTextWire.chunkUnits, units.count)
            if end < units.count, (0xDC00...0xDFFF).contains(units[end]) {
                end -= 1
            }
            chunks.append(String(decoding: units[start..<end], as: Unicode.UTF16.self))
            start = end
        }
        return chunks
    }
}

private struct SessionTextLineEndings: Sendable {
    private enum Ending: String, Sendable {
        case lf = "\n"
        case cr = "\r"
        case crlf = "\r\n"
    }

    private let preferred: Ending
    private let baselineOverrides: [Int: Ending]

    init(_ raw: String) {
        let scalars = raw.unicodeScalars
        var position = scalars.startIndex
        var baselineScalar = 0
        var firstEnding: Ending?
        var overrides: [Int: Ending] = [:]
        while position != scalars.endIndex {
            let scalar = scalars[position]
            position = scalars.index(after: position)
            let ending: Ending?
            switch scalar {
            case "\r" where position != scalars.endIndex && scalars[position] == "\n":
                position = scalars.index(after: position)
                ending = .crlf
            case "\r":
                ending = .cr
            case "\n":
                ending = .lf
            default:
                ending = nil
            }
            if let ending {
                if let firstEnding {
                    if ending != firstEnding { overrides[baselineScalar] = ending }
                } else {
                    firstEnding = ending
                }
            }
            baselineScalar += 1
        }
        self.preferred = firstEnding ?? .lf
        self.baselineOverrides = overrides
    }

    func render(_ text: String, baselineScalar: (Int) -> Int?) -> String {
        if baselineOverrides.isEmpty {
            return preferred == .lf ? text : text.replacingOccurrences(of: "\n", with: preferred.rawValue)
        }

        var workspace = ""
        workspace.reserveCapacity(text.utf8.count)
        var offset = 0
        var followsLoneCR = false
        for scalar in text.unicodeScalars {
            offset += scalar.value <= 0xFFFF ? 1 : 2
            if scalar == "\n" {
                let ending = baselineScalar(offset).flatMap { baselineOverrides[$0] } ?? preferred
                // Preserve both lines when an edit brings a lone CR next to a separate LF.
                workspace.append(followsLoneCR && ending == .lf ? Ending.crlf.rawValue : ending.rawValue)
                followsLoneCR = ending == .cr
            } else {
                workspace.unicodeScalars.append(scalar)
                followsLoneCR = false
            }
        }
        return workspace
    }
}

struct EditorSessionTextHost: Sendable {
    struct Delivery: Sendable {
        let peer: UUID
        let message: EditorSessionTextWire
    }

    private struct Document: Sendable {
        let id = SessionTextValue.nextID()
        let baseline: String
        let lineEndings: SessionTextLineEndings
        var replica: EditorSessionSharedText
        var workspaceText: String
        var maximumClock = 0
        var undo: [String] = []
        var redo: [String] = []
        var entries: [SessionTextEntry] = []
        var applied: [String: Int] = [:]
        var viewers: Set<UUID> = []
        var budget: Int

        init?(_ text: String) {
            guard text.utf16.count <= EditorSessionTextWire.stateLimit / 2 else {
                return nil
            }
            let baseline = EditorSessionSharedText.normalized(text)
            guard let body = EditorSessionTextWire.encode(SessionTextState(baseline: baseline, entries: [])),
                  String(decoding: body, as: Unicode.UTF8.self).utf16.count <= EditorSessionTextWire.stateLimit else {
                return nil
            }
            self.baseline = baseline
            self.lineEndings = SessionTextLineEndings(text)
            self.replica = EditorSessionSharedText(baseline)
            self.workspaceText = text
            self.budget = String(decoding: body, as: Unicode.UTF8.self).utf16.count
        }
    }

    private var documents: [String: Document] = [:]

    mutating func receive(
        _ message: EditorSessionTextWire,
        from author: UUID,
        read: (String) -> String?,
        commit: (EditorSessionTextCommit) -> Bool,
        locked: Bool,
        owns: Bool
    ) -> [Delivery] {
        switch message.type {
        case .open:
            guard let request = message.request else {
                return []
            }
            return open(message.path, request: request, author: author, read: read)
        case .submit:
            return submit(message, author: author, commit: commit, locked: locked, owns: owns)
        default:
            return []
        }
    }

    mutating func replaceLocal(
        path: String, before: String, text: String, author: UUID, locked: Bool, commit: (EditorSessionTextCommit) -> Bool
    ) -> (accepted: Bool, deliveries: [Delivery]) {
        let changes = SessionTextValue.changes(from: EditorSessionSharedText.normalized(before), to: EditorSessionSharedText.normalized(text))
        return editLocal(path: path, before: before, changes: changes, author: author, locked: locked, commit: commit)
    }

    mutating func editLocal(
        path: String,
        before: String,
        changes: [EditorSessionSharedText.Change],
        author: UUID,
        locked: Bool,
        commit: (EditorSessionTextCommit) -> Bool
    ) -> (accepted: Bool, deliveries: [Delivery]) {
        guard !locked, EditorSessionTextWire.canEdit(path), var document = document(path, initial: { before }),
              document.workspaceText.utf8.elementsEqual(before.utf8) else {
            return (false, [])
        }
        guard !changes.isEmpty else {
            return (true, [])
        }
        guard let operation = document.replica.makeChange(changes, id: SessionTextValue.nextID()),
              let update = apply(operation, path: path, to: &document, author: author, commit: commit) else {
            return (false, [])
        }
        document.undo.append(operation.id)
        document.redo.removeAll()
        documents[path] = document
        return (true, document.viewers.map { Delivery(peer: $0, message: update) })
    }

    mutating func localHistory(
        path: String, undo: Bool, author: UUID, locked: Bool, commit: (EditorSessionTextCommit) -> Bool
    ) -> (accepted: Bool, deliveries: [Delivery]) {
        guard !locked, EditorSessionTextWire.canEdit(path), var document = documents[path],
              let target = (undo ? document.undo : document.redo).last,
              let operation = document.replica.makeVisibility(target: target, active: !undo, id: SessionTextValue.nextID()),
              let update = apply(operation, path: path, to: &document, author: author, commit: commit) else {
            return (false, [])
        }
        if undo {
            document.undo.removeLast()
            document.redo.append(target)
        } else {
            document.redo.removeLast()
            document.undo.append(target)
        }
        documents[path] = document
        return (true, document.viewers.map { Delivery(peer: $0, message: update) })
    }

    mutating func discard(paths: [String]) {
        for path in paths { documents[path] = nil }
    }

    mutating func disconnect(_ peer: UUID) {
        for path in Array(documents.keys) {
            documents[path]?.viewers.remove(peer)
        }
    }

    private func document(_ path: String, initial: () -> String?) -> Document? {
        if let document = documents[path] {
            return document
        }
        guard !documents.keys.contains(where: { $0.caseInsensitiveCompare(path) == .orderedSame }),
              let initial = initial() else {
            return nil
        }
        return Document(initial)
    }

    private mutating func open(_ path: String, request: String, author: UUID, read: (String) -> String?) -> [Delivery] {
        guard var document = document(path, initial: { read(path) }),
              let encoded = EditorSessionTextWire.encode(SessionTextState(baseline: document.baseline, entries: document.entries)) else {
            return [Delivery(peer: author, message: .init(type: .unavailable, path: path, request: request))]
        }
        let body = String(decoding: encoded, as: Unicode.UTF8.self)
        guard body.utf16.count <= EditorSessionTextWire.stateLimit else {
            return [Delivery(peer: author, message: .init(type: .unavailable, path: path, request: request))]
        }
        document.viewers.insert(author)
        documents[path] = document
        let chunks = SessionTextValue.chunks(body)
        let header = EditorSessionTextWire(
            type: .state, path: path, request: request, document: document.id, revision: document.entries.count, count: chunks.count
        )
        return [Delivery(peer: author, message: header)] + chunks.enumerated().map { index, text in
            Delivery(peer: author, message: .init(type: .chunk, path: path, request: request, index: index, data: text))
        }
    }

    private mutating func submit(
        _ message: EditorSessionTextWire, author: UUID, commit: (EditorSessionTextCommit) -> Bool, locked: Bool, owns: Bool
    ) -> [Delivery] {
        let path = message.path
        guard var document = documents[path], document.viewers.contains(author),
              case let .value(operation) = message.operation, let identity = message.document else {
            return []
        }
        let reject = { (reason: String) in
            [Delivery(peer: author, message: .init(type: .rejected, path: path, document: identity, operation: .id(operation.id), reason: reason))]
        }
        guard identity.lowercased() == document.id else {
            return reject("changed")
        }
        if let revision = document.applied[operation.id.lowercased()] {
            let entry = document.entries[revision - 1]
            guard entry.author == author.uuidString.lowercased(),
                  EditorSessionTextWire.encode(entry.operation) == EditorSessionTextWire.encode(operation) else {
                return reject("invalid")
            }
            return [Delivery(peer: author, message: accepted(entry, path: path, document: identity, revision: revision))]
        }
        if message.lease != nil {
            guard owns else {
                return reject("released")
            }
            guard message.base != nil else {
                return reject("changed")
            }
        } else if locked {
            return reject("leased")
        }
        if let base = message.base, base != document.entries.count {
            return reject("changed")
        }
        guard let update = apply(operation, path: path, to: &document, author: author, commit: commit) else {
            return reject("changed")
        }
        documents[path] = document
        return document.viewers.map { Delivery(peer: $0, message: update) }
    }

    private func apply(
        _ operation: EditorSessionSharedText.Operation,
        path: String,
        to document: inout Document,
        author: UUID,
        commit: (EditorSessionTextCommit) -> Bool
    ) -> EditorSessionTextWire? {
        guard operation.clock > 0, operation.clock <= document.maximumClock + 1 else {
            return nil
        }
        let entry = SessionTextEntry(operation: operation, author: author.uuidString.lowercased())
        guard let bytes = EditorSessionTextWire.encode(entry), bytes.count <= EditorSessionTextWire.frameLimit / 4 * 3 else {
            return nil
        }
        let addedUnits = String(decoding: bytes, as: Unicode.UTF8.self).utf16.count + 1
        guard document.budget + addedUnits <= EditorSessionTextWire.stateLimit else {
            return nil
        }
        let old = document.workspaceText
        let lineEndings = document.lineEndings
        var committed: String?
        let applied = document.replica.apply(operation, author: entry.author, acceptAnchored: { new, baselineScalar in
            let text = lineEndings.render(new, baselineScalar: baselineScalar)
            guard commit(EditorSessionTextCommit(path: path, author: author, before: old, text: text)) else {
                return false
            }
            committed = text
            return true
        })
        guard applied, let committed else {
            return nil
        }

        document.workspaceText = committed
        document.maximumClock = max(document.maximumClock, operation.clock)
        document.budget += addedUnits
        document.entries.append(entry)
        let revision = document.entries.count
        document.applied[operation.id.lowercased()] = revision
        return accepted(entry, path: path, document: document.id, revision: revision)
    }

    private func accepted(_ entry: SessionTextEntry, path: String, document: String, revision: Int) -> EditorSessionTextWire {
        .init(type: .accepted, path: path, document: document, revision: revision, operation: .value(entry.operation), author: entry.author)
    }
}

struct EditorSessionTextClient: Sendable {
    private struct Sync: Sendable {
        let request = SessionTextValue.nextID()
        var header: EditorSessionTextWire?
        var chunks: [Int: String] = [:]
        var units = 0
    }

    private struct Review: Sendable {
        let revision: Int
        let proposed: String
    }

    private struct Pending: Sendable {
        let operation: EditorSessionSharedText.Operation
        let revision: Int
        let review: Review?
    }

    private struct Conflict: Sendable {
        var reason: String
        var proposed: String
        let revision: Int
    }

    private struct Document: Sendable {
        var id: String?
        var baseline: String?
        var current: EditorSessionSharedText?
        var optimistic: EditorSessionSharedText?
        var sync: Sync?
        var entries: [SessionTextEntry] = []
        var pending: [Pending] = []
        var updates: [Int: EditorSessionTextWire] = [:]
        var inflight: String?
        var conflict: Conflict?
        var unavailable = false
        var undo: [String] = []
        var redo: [String] = []

        var ready: Bool { current != nil && sync == nil && !unavailable }

        mutating func preserve(_ reason: String) {
            guard conflict == nil, let text = optimistic?.text else {
                return
            }
            conflict = Conflict(reason: reason, proposed: text, revision: pending.first?.revision ?? entries.count)
        }
    }

    private static let maximumPending = 128
    private static let maximumBacklog = 256

    let author: String
    private var documents: [String: Document] = [:]

    init(author: UUID) {
        self.author = author.uuidString.lowercased()
    }

    var pendingText: [String: String] {
        documents.compactMapValues { document in
            if let conflict = document.conflict {
                return conflict.proposed
            }
            return document.pending.isEmpty ? nil : document.optimistic?.text
        }
    }

    mutating func discard(paths: [String]) -> [String: String] {
        guard !paths.isEmpty else {
            return [:]
        }
        let drafts = pendingText
        var removed: [String: String] = [:]
        for path in paths {
            removed[path] = drafts[path]
            documents[path] = nil
        }
        return removed
    }

    func document(path: String) -> EditorSessionTextDocumentView? {
        guard let document = documents[path] else {
            return nil
        }
        let conflict = document.conflict.map { EditorSessionTextConflict(reason: $0.reason, proposed: $0.proposed) }
        return EditorSessionTextDocumentView(
            ready: document.ready,
            unavailable: document.unavailable,
            revision: document.entries.count,
            acceptedText: document.current?.text,
            text: conflict == nil ? document.optimistic?.text : document.current?.text,
            conflict: conflict,
            hasPending: !document.pending.isEmpty,
            canUndo: !document.undo.isEmpty,
            canRedo: !document.redo.isEmpty
        )
    }

    mutating func open(_ path: String) -> EditorSessionTextWire? {
        guard EditorSessionTextWire.canEdit(path), documents[path] == nil else {
            return nil
        }
        var document = Document()
        let message = request(path, for: &document)
        documents[path] = document
        return message
    }

    mutating func edit(
        _ path: String, changes: [EditorSessionSharedText.Change], locked: Bool
    ) -> (accepted: Bool, message: EditorSessionTextWire?) {
        guard !locked, var document = documents[path], canSubmit(document),
              let operation = document.optimistic?.makeChange(changes, id: SessionTextValue.nextID()),
              enqueue(operation, in: &document) else {
            return (false, nil)
        }
        document.undo.append(operation.id)
        document.redo.removeAll()
        let message = sendNext(path, document: &document, locked: locked)
        documents[path] = document
        return (true, message)
    }

    mutating func deferEdit(
        _ path: String, base: String, changes: [EditorSessionSharedText.Change], locked: Bool
    ) -> (accepted: Bool, message: EditorSessionTextWire?) {
        guard var document = documents[path], document.ready, let current = document.optimistic, document.conflict == nil else {
            return (false, nil)
        }
        if locked, current.text.utf8.elementsEqual(base.utf8), document.pending.count < Self.maximumPending,
           let operation = current.makeChange(changes, id: SessionTextValue.nextID()), enqueue(operation, in: &document) {
            document.undo.append(operation.id)
            document.redo.removeAll()
            document.preserve("leased")
        } else {
            guard let proposal = EditorSessionSharedText.proposedText(base: base, changes: changes) else {
                return (false, nil)
            }
            document.conflict = Conflict(reason: "changed", proposed: proposal, revision: document.entries.count)
        }
        documents[path] = document
        return (true, nil)
    }

    mutating func history(
        _ path: String, undo: Bool, locked: Bool
    ) -> (accepted: Bool, message: EditorSessionTextWire?) {
        guard !locked, var document = documents[path], canSubmit(document),
              let id = (undo ? document.undo : document.redo).last,
              let operation = document.optimistic?.makeVisibility(target: id, active: !undo, id: SessionTextValue.nextID()),
              enqueue(operation, in: &document) else {
            return (false, nil)
        }
        if undo {
            document.undo.removeLast()
            document.redo.append(id)
        } else {
            document.redo.removeLast()
            document.undo.append(id)
        }
        let message = sendNext(path, document: &document, locked: locked)
        documents[path] = document
        return (true, message)
    }

    mutating func rememberResolution(_ path: String, text: String) {
        guard var conflict = documents[path]?.conflict, !text.utf8.elementsEqual(conflict.proposed.utf8) else {
            return
        }
        conflict.proposed = text
        // The user has revised this proposal, so applying it requires explicit review.
        if conflict.reason == "leased" { conflict.reason = "changed" }
        documents[path]?.conflict = conflict
    }

    mutating func resolve(
        _ path: String, revision: Int, resolution: String?, locked: Bool
    ) -> (accepted: Bool, message: EditorSessionTextWire?) {
        guard !locked, var document = documents[path], document.ready, document.conflict != nil,
              document.entries.count == revision, let current = document.current else {
            return (false, nil)
        }
        let discarded = Set(document.pending.map { $0.operation.id })
        document.undo.removeAll { discarded.contains($0) }
        document.redo.removeAll { discarded.contains($0) }
        document.pending.removeAll()
        document.inflight = nil
        document.conflict = nil
        document.optimistic = current
        if let resolution {
            let proposed = EditorSessionSharedText.normalized(resolution)
            let changes = SessionTextValue.changes(from: current.text, to: proposed)
            if !changes.isEmpty {
                let review = Review(revision: revision, proposed: proposed)
                guard let operation = current.makeChange(changes, id: SessionTextValue.nextID()),
                      enqueue(operation, in: &document, review: review) else {
                    return (false, nil)
                }
                document.undo.append(operation.id)
            }
        }
        let message = sendNext(path, document: &document, locked: locked)
        documents[path] = document
        return (true, message)
    }

    mutating func receive(_ message: EditorSessionTextWire, locked: Bool) -> EditorSessionTextWire? {
        let path = message.path
        guard var document = documents[path] else {
            return nil
        }
        let response: EditorSessionTextWire?
        switch message.type {
        case .state, .chunk, .unavailable:
            response = receiveState(message, document: &document, locked: locked)
        case .accepted:
            guard let revision = message.revision, revision > document.entries.count else {
                return nil
            }
            if document.updates.count >= Self.maximumBacklog {
                document.updates.removeAll()
                response = request(path, for: &document)
            } else {
                document.updates[revision] = message
                response = applyUpdates(path, document: &document, locked: locked)
            }
        case .rejected:
            guard message.document?.lowercased() == document.id, case let .id(operation) = message.operation,
                  operation.lowercased() == document.inflight else {
                return nil
            }
            document.inflight = nil
            if let review = document.pending.first?.review {
                let laterDraft = document.pending.count > 1 ? document.optimistic?.text : nil
                let proposal = document.conflict?.proposed ?? laterDraft ?? review.proposed
                document.conflict = Conflict(reason: "changed", proposed: proposal, revision: review.revision)
                response = request(path, for: &document)
            } else {
                document.preserve(message.reason ?? "changed")
                // Reads of the accepted revision precede replay when lease and edit frames interleave.
                response = !locked && document.conflict?.reason == "leased" ? request(path, for: &document) : nil
            }
        default:
            return nil
        }
        documents[path] = document
        return response
    }

    mutating func locksChanged(_ locked: (String) -> Bool) -> [EditorSessionTextWire] {
        var outgoing: [EditorSessionTextWire] = []
        for path in Array(documents.keys) where !locked(path) {
            guard var document = documents[path] else {
                continue
            }
            let message = document.conflict?.reason == "leased"
                ? request(path, for: &document) : sendNext(path, document: &document, locked: false)
            if let message { outgoing.append(message) }
            documents[path] = document
        }
        return outgoing
    }

    private func request(_ path: String, for document: inout Document) -> EditorSessionTextWire? {
        guard document.sync == nil else {
            return nil
        }
        let sync = Sync()
        document.sync = sync
        document.unavailable = false
        return EditorSessionTextWire(type: .open, path: path, request: sync.request)
    }

    private func canSubmit(_ document: Document) -> Bool {
        document.ready && document.conflict == nil && document.pending.count < Self.maximumPending
    }

    private func enqueue(_ operation: EditorSessionSharedText.Operation, in document: inout Document, review: Review? = nil) -> Bool {
        guard document.optimistic?.apply(operation, author: author) == true else {
            return false
        }
        document.pending.append(Pending(operation: operation, revision: document.entries.count, review: review))
        return true
    }

    private func sendNext(_ path: String, document: inout Document, locked: Bool) -> EditorSessionTextWire? {
        guard !locked, document.ready, document.inflight == nil, document.conflict == nil,
              let id = document.id, let next = document.pending.first else {
            return nil
        }
        document.inflight = next.operation.id
        return EditorSessionTextWire(type: .submit, path: path, document: id, operation: .value(next.operation), base: next.review?.revision)
    }

    private func receiveState(_ message: EditorSessionTextWire, document: inout Document, locked: Bool) -> EditorSessionTextWire? {
        guard var sync = document.sync, message.request?.lowercased() == sync.request else {
            return nil
        }
        if message.type == .unavailable {
            document.sync = nil
            document.unavailable = true
            return nil
        }
        if message.type == .state {
            sync.header = message
        } else if let index = message.index, let data = message.data, sync.chunks[index] == nil {
            sync.units += data.utf16.count
            guard sync.units <= EditorSessionTextWire.stateLimit else {
                document.sync = nil
                document.unavailable = true
                return nil
            }
            sync.chunks[index] = data
        }
        document.sync = sync
        guard let header = sync.header, let count = header.count, sync.chunks.count >= count else {
            return nil
        }
        let chunks = (0..<count).compactMap { sync.chunks[$0] }
        guard chunks.count == count else {
            return nil
        }
        guard let state = try? JSONDecoder().decode(SessionTextState.self, from: Data(chunks.joined().utf8)),
              state.entries.count == header.revision, let replica = replica(for: state) else {
            document.sync = nil
            document.unavailable = true
            return nil
        }
        let known = Set(state.entries.map { $0.operation.id.lowercased() })
        document.pending.removeAll { known.contains($0.operation.id) }
        if !document.pending.isEmpty {
            document.preserve("changed")
        }
        document.inflight = nil
        document.id = header.document?.lowercased()
        document.baseline = state.baseline
        document.entries = state.entries
        document.current = replica
        document.optimistic = replica
        document.sync = nil
        if let message = applyUpdates(message.path, document: &document, locked: locked) {
            return message
        }
        recoverDeferred(&document, locked: locked)
        return sendNext(message.path, document: &document, locked: locked)
    }

    private func replica(for state: SessionTextState) -> EditorSessionSharedText? {
        var replica = EditorSessionSharedText(state.baseline)
        for entry in state.entries {
            guard UUID(uuidString: entry.author) != nil,
                  replica.apply(entry.operation, author: entry.author.lowercased()) else {
                return nil
            }
        }
        return replica
    }

    private func applyUpdates(_ path: String, document: inout Document, locked: Bool) -> EditorSessionTextWire? {
        guard document.ready else {
            return nil
        }
        document.updates = document.updates.filter { revision, update in
            revision > document.entries.count && update.document?.lowercased() == document.id
        }
        while let update = document.updates.removeValue(forKey: document.entries.count + 1) {
            guard case let .value(operation) = update.operation, let sender = update.author?.lowercased(),
                  document.current?.apply(operation, author: sender) == true else {
                return request(path, for: &document)
            }
            if document.conflict == nil, document.optimistic?.apply(operation, author: sender) != true {
                document.preserve("changed")
            }
            document.entries.append(SessionTextEntry(operation: operation, author: sender))
            if document.inflight == operation.id.lowercased(), sender == author {
                document.inflight = nil
                document.pending.removeFirst()
            }
        }
        return sendNext(path, document: &document, locked: locked)
    }

    private func recoverDeferred(_ document: inout Document, locked: Bool) {
        guard !locked, document.ready, let conflict = document.conflict, conflict.reason == "leased",
              var replica = document.current else {
            return
        }
        let accepted = document.entries.dropFirst(conflict.revision)
        if accepted.contains(where: { entry in document.pending.contains(where: { touches($0.operation, entry.operation) }) }) {
            document.conflict?.reason = "changed"
            return
        }
        for item in document.pending where !replica.apply(item.operation, author: author) {
            document.conflict?.reason = "changed"
            return
        }
        document.optimistic = replica
        document.conflict = nil
    }

    private func touches(_ change: EditorSessionSharedText.Operation, _ other: EditorSessionSharedText.Operation) -> Bool {
        guard change.kind == .change, other.kind == .change else {
            return true
        }
        let overlaps = { (first: EditorSessionSharedText.Operation.RemovalRange, second: EditorSessionSharedText.Operation.RemovalRange) in
            first.run == second.run && first.start < second.start + second.count && second.start < first.start + first.count
        }
        let contains = { (removal: EditorSessionSharedText.Operation.RemovalRange, insertion: EditorSessionSharedText.Operation.Insertion) in
            guard let anchor = insertion.after, let split = anchor.lastIndex(of: ":"),
                  anchor[..<split] == removal.run, let offset = Int(anchor[anchor.index(after: split)...]) else {
                return false
            }
            return offset >= removal.start && offset < removal.start + removal.count
        }
        let removed = change.removes ?? []
        let otherRemoved = other.removes ?? []
        return removed.contains { range in
            otherRemoved.contains { overlaps(range, $0) } || other.inserts?.contains { contains(range, $0) } == true
        } || otherRemoved.contains { range in
            change.inserts?.contains { contains(range, $0) } == true
        }
    }
}
