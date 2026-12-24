import Foundation

struct EditorCall: Codable, Sendable {
    struct Function: Codable, Sendable {
        let name: String
        let arguments: String
    }

    let id: String
    let function: Function
    var type = "function"
}

struct Message: Codable, Sendable {
    let role: String
    var content: String
    var images: [String]?
    var toolCalls: [EditorCall]?
    var toolCallID: String?
    var kind: String?
}

struct Start: Decodable, Sendable {
    let channel: String
    let model: String
    let generation: Int
    let messages: [Message]
    let schemaBytes: Int
    let names: [String]
}

enum TurnError: Error {
    case interrupted
    case oversized
    case unavailable
}

/// One turn, including completed tool pairs. Never trim a result away from its call.
struct Context {
    private let header: Message
    let goal: Message
    private let budget: Int
    private var groups: [[Message]] = []
    private var pendingImages: [String] = []
    private var feedback: String?

    init(start: Start) throws {
        guard start.messages.count >= 2, let first = start.messages.first,
              let last = start.messages.last, last.role == "user", !last.content.isEmpty else {
            throw TurnError.interrupted
        }
        header = first
        goal = last
        // Reserve headroom for response tokens, tool envelopes and transport encoding.
        budget = min(145_000, 220_000 - start.schemaBytes)
        for var message in start.messages.dropFirst().dropLast() {
            if message.kind == "tool-images" || message.kind == "runtime-feedback" { continue }
            message.images = nil
            if message.role == "tool" {
                guard let id = message.toolCallID,
                      groups.last?.first?.toolCalls?.contains(where: { $0.id == id }) == true else { continue }
                groups[groups.count - 1].append(message)
            } else {
                groups.append([message])
            }
        }
        groups.removeAll { group in
            guard let calls = group.first?.toolCalls else {
                return false
            }
            return Set(calls.map(\.id)) != Set(group.compactMap(\.toolCallID))
        }
        groups.append([goal])
    }

    mutating func record(_ group: [Message], images: [String], diagnostics: String?) {
        groups.append(group)
        pendingImages = images
        if let diagnostics { feedback = diagnostics }
    }

    func request() throws -> [Message] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        var tail: [Message] = []
        if let feedback { tail.append(Message(role: "user", content: feedback)) }
        if !pendingImages.isEmpty {
            tail.append(Message(role: "user", content: "Current game frames", images: pendingImages))
        }
        let current = groups.lastIndex { $0.first?.role == "user" }
        var remaining = budget - (try encoder.encode([header] + tail).count) + pendingImages.joined().utf8.count
        var history: [[Message]] = []
        var seen = Set<String>()
        for index in groups.indices.reversed() {
            var group = groups[index]
            let required = index == current || index == groups.count - 1
            if index == current, !group.isEmpty, index < groups.count - 1 { group[0].images = nil }
            if !required {
                for item in group.indices {
                    let original = group[item].content
                    if group[item].role == "tool", original.utf8.count > 1024 {
                        if !seen.insert(original).inserted {
                            group[item].content = "[Same result as a later read.]"
                        } else if index + 3 < groups.count {
                            group[item].content = String(original.prefix(480)) + "\n[Abbreviated earlier result. Read again if needed.]"
                        }
                    }
                }
            }
            let size = try encoder.encode(group).count - (group.first?.images ?? []).joined().utf8.count
            if size > remaining, required { throw TurnError.oversized }
            if !required, size > min(remaining - (index > (current ?? 0) ? goal.content.utf8.count + 256 : 0), 32_000) { continue }
            history.append(group)
            remaining -= size
        }
        let result = [header] + history.reversed().flatMap { $0 } + tail
        guard result.flatMap({ $0.images ?? [] }).reduce(0, { $0 + $1.utf8.count }) <= 750_000 else { throw TurnError.oversized }
        return result
    }
}
