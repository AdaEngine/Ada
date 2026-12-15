import Foundation

/// A replicated growable array of Unicode scalars, matching WebUI SharedText.
/// A run stores an implicit chain of scalars and materializes IDs only at edit boundaries.
struct EditorSessionSharedText: Sendable {
    static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    static func proposedText(base: String, changes: [Change]) -> String? {
        let source = Array(base.utf16)
        func isScalarBoundary(_ offset: Int) -> Bool {
            offset == source.count || !(0xDC00...0xDFFF).contains(source[offset])
        }
        // A draft is local. Preserve pastes even when they exceed the relay's operation limit.
        var proposed: [UInt16] = []
        proposed.reserveCapacity(source.count)
        var cursor = 0
        for change in changes {
            guard cursor <= change.from, change.from <= change.to, change.to <= source.count,
                  isScalarBoundary(change.from), isScalarBoundary(change.to) else {
                return nil
            }
            proposed.append(contentsOf: source[cursor..<change.from])
            proposed.append(contentsOf: change.insert.utf16)
            cursor = change.to
        }
        proposed.append(contentsOf: source[cursor...])
        return String(decoding: proposed, as: UTF16.self)
    }

    struct Change: Sendable {
        let from: Int
        let to: Int
        let insert: String
    }

    struct Operation: Codable, Sendable {
        enum Kind: String, Codable, Sendable {
            case change
            case visibility
        }

        struct Insertion: Codable, Sendable {
            private enum CodingKeys: String, CodingKey {
                case after
                case text
            }

            let after: String?
            let text: String

            init(after: String?, text: String) {
                self.after = after
                self.text = text
            }

            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                guard values.contains(.after) else {
                    throw DecodingError.keyNotFound(
                        CodingKeys.after, .init(codingPath: values.codingPath, debugDescription: "Expected a text anchor")
                    )
                }
                after = try values.decodeIfPresent(String.self, forKey: .after)
                text = try values.decode(String.self, forKey: .text)
            }

            func encode(to encoder: Encoder) throws {
                var values = encoder.container(keyedBy: CodingKeys.self)
                try values.encode(after, forKey: .after)
                try values.encode(text, forKey: .text)
            }
        }

        struct RemovalRange: Codable, Equatable, Sendable {
            let run: String
            let start: Int
            let count: Int
        }

        let id: String
        let clock: Int
        let kind: Kind
        let inserts: [Insertion]?
        let removes: [RemovalRange]?
        let target: String?
        let active: Bool?

        init(
            id: String,
            clock: Int,
            kind: Kind,
            inserts: [Insertion]? = nil,
            removes: [RemovalRange]? = nil,
            target: String? = nil,
            active: Bool? = nil
        ) {
            self.id = id
            self.clock = clock
            self.kind = kind
            self.inserts = inserts
            self.removes = removes
            self.target = target
            self.active = active
        }
    }

    private struct OperationRecord: Sendable {
        let author: String
        let kind: Operation.Kind
        let bytes: Data
        let clock: Int
        var active = true
        var visibilityClock = 0
        var visibilityID = ""
    }

    private struct Anchor: Sendable {
        let run: String
        let scalar: Int
    }

    private struct Deletion: Sendable {
        let operation: String
        let start: Int
        let end: Int
    }

    private struct Run: Sendable {
        let id: String
        let creator: String
        let clock: Int
        let ordinal: Int
        let layout: ScalarLayout
        var children: [Int: [String]] = [:]
        var deletions: [Deletion] = []
    }

    private struct ScalarLayout: Sendable {
        let units: [UInt16]
        private let surrogateStarts: [Int]
        var count: Int { units.count - surrogateStarts.count }

        init(_ text: String) {
            let units = Array(text.utf16)
            self.units = units
            surrogateStarts = units.indices.filter { (0xD800...0xDBFF).contains(units[$0]) }
        }

        func utf16Index(_ scalarIndex: Int) -> Int {
            let pairs = Self.lowerBound(count: surrogateStarts.count) { mid in
                surrogateStarts[mid] - mid < scalarIndex
            }
            return scalarIndex + pairs
        }

        func scalarIndex(_ utf16Index: Int) -> Int {
            let pairs = Self.lowerBound(count: surrogateStarts.count) { mid in
                surrogateStarts[mid] < utf16Index
            }
            return utf16Index - pairs
        }

        static func lowerBound(count: Int, before: (Int) -> Bool) -> Int {
            var start = 0
            var end = count
            while start < end {
                let middle = start + (end - start) / 2
                if before(middle) {
                    start = middle + 1
                } else {
                    end = middle
                }
            }
            return start
        }
    }

    private struct Span: Sendable {
        let run: String
        let layout: ScalarLayout
        let start: Int
        let from: Int
        let to: Int

        func utf16Index(_ offset: Int) -> Int {
            layout.utf16Index(start) + offset - from
        }

        func scalarIndex(_ offset: Int) -> Int {
            layout.scalarIndex(utf16Index(offset))
        }
    }

    private enum Part {
        case run(String)
        case span(Run, Range<Int>)
    }

    private struct View: Sendable {
        var text = ""
        var length = 0
        var spans: [Span] = []

        func spanIndex(at offset: Int) -> Int {
            ScalarLayout.lowerBound(count: spans.count) { spans[$0].to <= offset }
        }

        func isScalarBoundary(_ offset: Int) -> Bool {
            if offset == length {
                return true
            }
            let span = spans[spanIndex(at: offset)]
            return !(0xDC00...0xDFFF).contains(span.layout.units[span.utf16Index(offset)])
        }

        func anchor(at offset: Int) -> String? {
            guard offset > 0 else {
                return nil
            }
            let left = spans[spanIndex(at: offset - 1)]
            return "\(left.run):\(left.scalarIndex(offset) - 1)"
        }

        func baselineScalar(before offset: Int) -> Int? {
            guard offset > 0, offset <= length, isScalarBoundary(offset) else {
                return nil
            }
            let left = spans[spanIndex(at: offset - 1)]
            return left.run == "base" ? left.scalarIndex(offset) - 1 : nil
        }
    }

    private static let maximumInteger = 9_007_199_254_740_991
    private static let maximumInserts = 256
    private static let maximumRemovals = 4096
    private static let maximumOperationBytes = 96 * 1024

    private var roots = ["base"]
    private var runs: [String: Run]
    private var operations: [String: OperationRecord] = [:]
    private var clock = 0
    private var view: View

    var text: String { view.text }

    init(_ baseline: String) {
        let layout = ScalarLayout(baseline)
        runs = ["base": Run(id: "base", creator: "", clock: 0, ordinal: 0, layout: layout)]
        view = View(text: baseline, length: layout.units.count)
        if !layout.units.isEmpty {
            view.spans = [Span(run: "base", layout: layout, start: 0, from: 0, to: layout.units.count)]
        }
    }

    /// Builds an operation from sorted ranges in the pre-edit UTF-16 document.
    func makeChange(_ changes: [Change], id: String) -> Operation? {
        guard changes.count <= Self.maximumInserts else {
            return nil
        }
        var inserts: [Operation.Insertion] = []
        var removes: [Operation.RemovalRange] = []
        var previousEnd = 0
        for edit in changes {
            guard edit.from >= previousEnd, edit.to >= edit.from, edit.to <= view.length,
                  view.isScalarBoundary(edit.from), view.isScalarBoundary(edit.to) else {
                return nil
            }
            previousEnd = edit.to
            if !edit.insert.isEmpty {
                inserts.append(.init(after: view.anchor(at: edit.from), text: edit.insert))
            }
            collectRemovals(edit, into: &removes)
        }
        return Self.checked(.init(id: id, clock: clock + 1, kind: .change, inserts: inserts, removes: removes))?.operation
    }

    func makeVisibility(target: String, active: Bool, id: String) -> Operation? {
        guard let target = Self.uuid(target), operations[target]?.kind == .change else {
            return nil
        }
        return Self.checked(.init(id: id, clock: clock + 1, kind: .visibility, target: target, active: active))?.operation
    }

    /// An optional synchronous workspace write can decline a tentative update.
    /// Exact duplicates do not perform the workspace write again.
    mutating func apply(_ value: Operation, author: String, accept: ((String) throws -> Bool)? = nil) -> Bool {
        let accepting: ((View) throws -> Bool)? = accept.map { validate in
            { view in try validate(view.text) }
        }
        return apply(value, author: author, accepting: accepting)
    }

    /// The candidate callback can identify an existing baseline scalar without retaining the projection.
    mutating func apply(
        _ value: Operation,
        author: String,
        acceptAnchored: (String, (Int) -> Int?) throws -> Bool
    ) -> Bool {
        withoutActuallyEscaping(acceptAnchored) { validate in
            apply(value, author: author, accepting: { view in
                try validate(view.text, view.baselineScalar(before:))
            })
        }
    }

    private mutating func apply(_ value: Operation, author: String, accepting: ((View) throws -> Bool)?) -> Bool {
        guard !author.isEmpty, let checked = Self.checked(value) else {
            return false
        }
        let operation = checked.operation
        if let prior = operations[operation.id] {
            return prior.author == author && prior.bytes == checked.bytes
        }
        let record = OperationRecord(author: author, kind: operation.kind, bytes: checked.bytes, clock: operation.clock)
        operations[operation.id] = record
        let applied = switch operation.kind {
        case .change: applyChange(operation, accept: accepting)
        case .visibility: applyVisibility(operation, author: author, accept: accepting)
        }
        guard applied else {
            operations[operation.id] = nil
            return false
        }
        clock = max(clock, operation.clock)
        return true
    }
}

extension EditorSessionSharedText {
    private struct Addition {
        let run: Run
        let anchor: Anchor?
    }

    private struct Removal {
        let run: String
        let deletion: Deletion
    }

    private func collectRemovals(_ edit: Change, into removes: inout [Operation.RemovalRange]) {
        guard edit.from < edit.to else {
            return
        }
        let first = view.spanIndex(at: edit.from)
        for span in view.spans[first...] {
            if span.from >= edit.to { break }
            let start = span.scalarIndex(max(edit.from, span.from))
            let end = span.scalarIndex(min(edit.to, span.to))
            if let prior = removes.last, prior.run == span.run, prior.start + prior.count == start {
                removes.removeLast()
                removes.append(.init(run: span.run, start: prior.start, count: end - prior.start))
            } else {
                removes.append(.init(run: span.run, start: start, count: end - start))
            }
        }
    }

    private mutating func applyChange(_ operation: Operation, accept: ((View) throws -> Bool)?) -> Bool {
        var additions: [Addition] = []
        for (ordinal, insertion) in (operation.inserts ?? []).enumerated() {
            let run = Run(
                id: "\(operation.id).\(ordinal)",
                creator: operation.id,
                clock: operation.clock,
                ordinal: ordinal,
                layout: ScalarLayout(insertion.text)
            )
            if let after = insertion.after {
                guard let anchor = Self.anchor(after), let parent = runs[anchor.run],
                      anchor.scalar < parent.layout.count, operation.clock > parent.clock else {
                    return false
                }
                additions.append(Addition(run: run, anchor: anchor))
            } else {
                additions.append(Addition(run: run, anchor: nil))
            }
        }
        var removals: [Removal] = []
        for removal in operation.removes ?? [] {
            let end = removal.start + removal.count
            guard let run = runs[removal.run], end <= run.layout.count, operation.clock > run.clock else {
                return false
            }
            let deletion = Deletion(operation: operation.id, start: removal.start, end: end)
            removals.append(Removal(run: removal.run, deletion: deletion))
        }
        for addition in additions {
            add(addition)
        }
        for removal in removals {
            runs[removal.run]?.deletions.append(removal.deletion)
        }
        guard acceptProjection(accept) else {
            for removal in removals.reversed() {
                _ = runs[removal.run]?.deletions.popLast()
            }
            for addition in additions {
                remove(addition)
            }
            return false
        }
        return true
    }

    private mutating func add(_ addition: Addition) {
        let run = addition.run
        runs[run.id] = run
        if let anchor = addition.anchor {
            let siblings = runs[anchor.run]?.children[anchor.scalar] ?? []
            let ordered = sorted(siblings + [run.id])
            runs[anchor.run]?.children[anchor.scalar] = ordered
        } else {
            roots = sorted(roots + [run.id])
        }
    }

    private mutating func remove(_ addition: Addition) {
        let id = addition.run.id
        if let anchor = addition.anchor {
            let siblings = runs[anchor.run]?.children[anchor.scalar]?.filter { $0 != id } ?? []
            runs[anchor.run]?.children[anchor.scalar] = siblings.isEmpty ? nil : siblings
        } else {
            roots.removeAll { $0 == id }
        }
        runs[id] = nil
    }

    private func sorted(_ identifiers: [String]) -> [String] {
        identifiers.sorted { leftID, rightID in
            guard let left = runs[leftID], let right = runs[rightID] else {
                return leftID < rightID
            }
            if left.clock != right.clock {
                return left.clock > right.clock
            }
            if left.creator != right.creator {
                return left.creator > right.creator
            }
            return left.ordinal < right.ordinal
        }
    }

    private mutating func applyVisibility(_ operation: Operation, author: String, accept: ((View) throws -> Bool)?) -> Bool {
        guard let id = operation.target, let active = operation.active, let old = operations[id],
              old.kind == .change, old.author == author, operation.clock > old.clock else {
            return false
        }
        if operation.clock > old.visibilityClock ||
            (operation.clock == old.visibilityClock && operation.id > old.visibilityID) {
            operations[id]?.active = active
            operations[id]?.visibilityClock = operation.clock
            operations[id]?.visibilityID = operation.id
        }
        guard acceptProjection(accept) else {
            operations[id] = old
            return false
        }
        return true
    }

    private mutating func acceptProjection(_ accept: ((View) throws -> Bool)?) -> Bool {
        let next = projection()
        if let accept, (try? accept(next)) != true {
            return false
        }
        view = next
        return true
    }

    private func projection() -> View {
        var pending: [Part] = roots.reversed().map(Part.run)
        var units: [UInt16] = []
        var spans: [Span] = []
        while let part = pending.popLast() {
            switch part {
            case .run(let identifier):
                if let run = runs[identifier] {
                    pending.append(contentsOf: parts(of: run).reversed())
                }
            case let .span(run, range):
                let from = units.count
                let start = run.layout.utf16Index(range.lowerBound)
                let end = run.layout.utf16Index(range.upperBound)
                units.append(contentsOf: run.layout.units[start..<end])
                spans.append(Span(run: run.id, layout: run.layout, start: range.lowerBound, from: from, to: units.count))
            }
        }
        return View(text: String(decoding: units, as: UTF16.self), length: units.count, spans: spans)
    }

    private func parts(of run: Run) -> [Part] {
        var events = [run.layout.count: 0]
        for anchor in run.children.keys {
            events[anchor + 1] = 0
        }
        for deletion in run.deletions where operations[deletion.operation]?.active == true {
            events[deletion.start, default: 0] += 1
            events[deletion.end, default: 0] -= 1
        }
        let visible = operations[run.creator]?.active ?? true
        var result: [Part] = []
        var start = 0
        var covered = 0
        for boundary in events.keys.sorted() {
            if visible, covered == 0, boundary > start {
                result.append(.span(run, start..<boundary))
            }
            if let children = run.children[boundary - 1] {
                result.append(contentsOf: children.map(Part.run))
            }
            covered += events[boundary, default: 0]
            start = boundary
        }
        return result
    }
}

extension EditorSessionSharedText {
    private static func uuid(_ value: String) -> String? {
        guard value.utf8.count == 36 else {
            return nil
        }
        return UUID(uuidString: value)?.uuidString.lowercased()
    }

    private static func unsigned(_ value: Substring) -> Int? {
        guard !value.isEmpty, value == "0" || value.first != "0",
              value.utf8.allSatisfy({ (48...57).contains($0) }),
              let number = Int(value), number <= maximumInteger else {
                  return nil
              }
        return number
    }

    private static func runID(_ value: String) -> String? {
        if value == "base" {
            return value
        }
        guard let dot = value.lastIndex(of: "."), let id = uuid(String(value[..<dot])),
              let ordinal = unsigned(value[value.index(after: dot)...]), ordinal < maximumInserts else {
            return nil
        }
        return "\(id).\(ordinal)"
    }

    private static func anchor(_ value: String) -> Anchor? {
        guard let colon = value.lastIndex(of: ":"), let run = runID(String(value[..<colon])),
              let scalar = unsigned(value[value.index(after: colon)...]) else {
            return nil
        }
        return Anchor(run: run, scalar: scalar)
    }

    private static func checked(_ value: Operation) -> (operation: Operation, bytes: Data)? {
        guard let id = uuid(value.id), value.clock > 0, value.clock <= maximumInteger else {
            return nil
        }
        let operation: Operation
        switch value.kind {
        case .change:
            guard let inserts = value.inserts, let removes = value.removes,
                  let change = canonicalChange(id: id, clock: value.clock, inserts: inserts, removes: removes) else {
                return nil
            }
            operation = change
        case .visibility:
            guard let raw = value.target, let target = uuid(raw), let active = value.active else {
                return nil
            }
            operation = Operation(id: id, clock: value.clock, kind: .visibility, target: target, active: active)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let bytes = try? encoder.encode(operation), bytes.count <= maximumOperationBytes else {
            return nil
        }
        return (operation, bytes)
    }

    private static func canonicalChange(
        id: String, clock: Int, inserts: [Operation.Insertion], removes: [Operation.RemovalRange]
    ) -> Operation? {
        guard inserts.count <= maximumInserts, removes.count <= maximumRemovals,
              !inserts.isEmpty || !removes.isEmpty else {
            return nil
        }
        var insertedLength = 0
        var canonicalInserts: [Operation.Insertion] = []
        for insertion in inserts {
            insertedLength += insertion.text.utf16.count
            guard !insertion.text.isEmpty, insertedLength <= maximumOperationBytes else {
                return nil
            }
            if let after = insertion.after {
                guard let anchor = anchor(after) else {
                    return nil
                }
                canonicalInserts.append(.init(after: "\(anchor.run):\(anchor.scalar)", text: insertion.text))
            } else {
                canonicalInserts.append(insertion)
            }
        }
        var canonicalRemoves: [Operation.RemovalRange] = []
        for removal in removes {
            let count = removal.count
            guard let run = runID(removal.run), removal.start >= 0, removal.start <= maximumInteger,
                  count > 0, count <= maximumInteger - removal.start else {
                return nil
            }
            canonicalRemoves.append(.init(run: run, start: removal.start, count: count))
        }
        return Operation(id: id, clock: clock, kind: .change, inserts: canonicalInserts, removes: canonicalRemoves)
    }
}
