#if os(macOS) || os(Windows) || os(Linux)
import Foundation

/// Updates the selected keys without rewriting comments or unrelated client settings.
struct EditorCLIJSONConfigurationDocument {
    private struct Token {
        let first: UInt8
        let span: Range<Int>
    }

    private var bytes: [UInt8]
    var data: Data { Data(bytes) }

    init(_ data: Data) {
        bytes = Array(data)
    }

    mutating func set(_ value: Any, at path: [String], onlyIfMissing: Bool = false) throws {
        let tokens = try scan()
        _ = try object(tokens: tokens)
        try edit(value, at: path[...], object: 0, tokens: tokens, onlyIfMissing: onlyIfMissing)
    }

    func object() throws -> [String: Any] {
        try object(tokens: scan())
    }

    private func object(tokens: [Token]) throws -> [String: Any] {
        var plain = Data()
        for (index, token) in tokens.enumerated() {
            let punctuation = index + 1 < tokens.count ? tokens[index + 1].first : 0
            if token.first == 44, punctuation == 125 || punctuation == 93 {
                continue
            }
            plain.append(contentsOf: bytes[token.span])
            plain.append(32)
        }
        guard let object = try JSONSerialization.jsonObject(with: plain) as? [String: Any] else {
            throw EditorCLIError.argument("Expected a JSON configuration object.")
        }
        return object
    }

    private mutating func edit(_ value: Any, at path: ArraySlice<String>, object: Int, tokens: [Token], onlyIfMissing: Bool) throws {
        guard let key = path.first, tokens[object].first == 123 else {
            throw EditorCLIError.argument("Expected a JSON object at the Ada Studio configuration entry.")
        }
        var index = object + 1
        var match: Range<Int>?
        while tokens[index].first != 125 {
            let name = try JSONDecoder().decode(String.self, from: Data(bytes[tokens[index].span]))
            let first = index + 2
            let end = valueEnd(starting: first, tokens: tokens)
            if name == key {
                guard match == nil else { throw EditorCLIError.argument("Duplicate JSON key '\(key)' in the client configuration.") }
                match = first..<end
            }
            index = tokens[end].first == 44 ? end + 1 : end
        }
        if let match {
            if path.count > 1 {
                try edit(value, at: path.dropFirst(), object: match.lowerBound, tokens: tokens, onlyIfMissing: onlyIfMissing)
            } else if !onlyIfMissing {
                let span = tokens[match.lowerBound].span.lowerBound..<tokens[match.upperBound - 1].span.upperBound
                let replacement = try encode(value)
                if Array(bytes[span]) != replacement { bytes.replaceSubrange(span, with: replacement) }
            }
        } else {
            let objectValue = path.dropFirst().reversed().reduce(value) { child, parent in [parent: child] as [String: Any] }
            let offset = tokens[index].span.lowerBound
            let previous = tokens[index - 1].first
            let delimiter = previous == 123 || previous == 44 ? "" : ","
            let lineStart = bytes[..<offset].lastIndex(of: 10).map { $0 + 1 } ?? 0
            let indentation = Array(bytes[lineStart..<offset].prefix(while: { $0 == 32 || $0 == 9 }))
            let newline = bytes.contains(13) ? "\r\n" : "\n"
            let member = Array((delimiter + newline).utf8) + indentation + [32, 32] + (try encode(key))
                + [58, 32] + (try encode(objectValue)) + Array(newline.utf8) + indentation
            bytes.insert(contentsOf: member, at: offset)
        }
    }

    private func valueEnd(starting first: Int, tokens: [Token]) -> Int {
        guard tokens[first].first == 123 || tokens[first].first == 91 else {
            return first + 1
        }
        var depth = 1
        var index = first + 1
        while depth > 0 {
            switch tokens[index].first {
            case 123, 91: depth += 1
            case 125, 93: depth -= 1
            default: break
            }
            index += 1
        }
        return index
    }

    private func scan() throws -> [Token] {
        var tokens: [Token] = []
        var index = bytes.starts(with: [239, 187, 191]) ? 3 : 0
        while index < bytes.count {
            let first = bytes[index]
            let next = index + 1 < bytes.count ? bytes[index + 1] : 0
            switch (first, next) {
            case (9...13, _), (32, _):
                index += 1
            case (47, 47):
                index += 2
                while index < bytes.count, bytes[index] != 10, bytes[index] != 13 { index += 1 }
            case (47, 42):
                index += 2
                while index + 1 < bytes.count, bytes[index] != 42 || bytes[index + 1] != 47 { index += 1 }
                guard index + 1 < bytes.count else { throw EditorCLIError.argument("Unclosed JSON block comment.") }
                index += 2
            default:
                let start = index
                index += 1
                if first == 34 {
                    while index < bytes.count, bytes[index] != 34 {
                        index += bytes[index] == 92 ? 2 : 1
                    }
                    guard index < bytes.count else { throw EditorCLIError.argument("Unclosed JSON string.") }
                    index += 1
                } else if ![123, 125, 91, 93, 44, 58].contains(first) {
                    while index < bytes.count, ![9, 10, 11, 12, 13, 32, 34, 44, 47, 58, 91, 93, 123, 125].contains(bytes[index]) { index += 1 }
                }
                tokens.append(.init(first: first, span: start..<index))
            }
        }
        return tokens
    }

    private func encode(_ value: Any) throws -> [UInt8] {
        Array(try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes]))
    }
}
#endif
