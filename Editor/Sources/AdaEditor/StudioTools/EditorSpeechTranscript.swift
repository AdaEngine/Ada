import Foundation

struct EditorSpeechTranscript {
    enum Failure: Error { case protocolViolation }
    private struct Word: Decodable {
        let text: String
        let join: Bool?
    }
    private struct Event: Decodable {
        enum Kind: String, Decodable { case commit, partial, replace, eou }
        let type: Kind
        let words: [Word]?
        let open: [Word]?
        let tail: [Word]?
    }

    private(set) var final = ""

    mutating func receive(_ data: Data) throws -> String? {
        var preview: String?
        for event in try JSONDecoder().decode([Event].self, from: data) {
            switch event.type {
            case .commit, .replace:
                guard let words = event.words else { throw Failure.protocolViolation }
                final = try adding(words, to: event.type == .replace ? "" : final)
                preview = final
            case .partial:
                guard let open = event.open, let tail = event.tail else { throw Failure.protocolViolation }
                preview = try adding(open + tail, to: final)
            case .eou:
                break
            }
        }
        return preview
    }

    private func adding(_ words: [Word], to base: String) throws -> String {
        var text = base
        for word in words {
            guard !word.text.unicodeScalars.contains(where: {
                $0.properties.generalCategory == .privateUse || $0.properties.generalCategory == .control
            }) else { throw Failure.protocolViolation }
            if word.join != true && !text.isEmpty { text += " " }
            text += word.text
            guard text.utf8.count <= 65_536 else { throw Failure.protocolViolation }
        }
        return text
    }
}
