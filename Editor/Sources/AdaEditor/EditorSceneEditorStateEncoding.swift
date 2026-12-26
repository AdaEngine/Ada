import Foundation
import Yams

extension EditorSceneModel {
    /// Selection and foldouts change no entity payloads. Reuse their original YAML bytes when
    /// the ordinary trailing editor block can be replaced independently of the scene.
    func encodedYAML(updatingEditorStateIn content: String) throws -> String {
        if let editor, let json = SceneJSONEditorPatch.updating(editor, in: content) {
            return json
        }
        if let json = encodedAsJSONIfNeeded(for: content) {
            return json
        }
        guard let editor, let start = Self.editorStateStart(in: content) else {
            return try encodedYAML()
        }
        var suffix = try YAMLEncoder().encode(["editor": editor])
        if content[..<start].last == "\r\n" {
            suffix = suffix.replacingOccurrences(of: "\n", with: "\r\n")
        }
        var updated = content
        updated.replaceSubrange(start..., with: suffix)
        return updated
    }

    static func onlyEditorStateChanged(from before: String, to after: String) -> Bool {
        if before.first(where: { !$0.isWhitespace && $0 != "\u{FEFF}" }) == "{",
           after.first(where: { !$0.isWhitespace && $0 != "\u{FEFF}" }) == "{",
           case var .object(old) = try? EditorSceneValue.decode(Data(before.utf8)),
           case var .object(new) = try? EditorSceneValue.decode(Data(after.utf8)) {
            old["editor"] = nil
            new["editor"] = nil
            return old == new
        }
        guard let oldStart = editorStateStart(in: before), let newStart = editorStateStart(in: after) else {
            return false
        }
        return before[..<oldStart] == after[..<newStart]
    }

    private static func editorStateStart(in content: String) -> String.Index? {
        // A CRLF is a single Character. Search for the byte after LF so
        // both line endings point to the leading 'e' on every platform.
        let bytes = content.utf8
        guard let newline = bytes.indices.reversed().first(where: { offset in
            bytes[offset] == 0x0a && bytes[bytes.index(after: offset)...].starts(with: "editor:".utf8)
        }) else { return nil }
        let start = bytes.index(after: newline)
        let tail = String(content[start...])
        // Unusual key order, flow/JSON documents or anchors use the normal complete encoder.
        // Parse only the small suffix; never build a YAML node graph for the mesh arrays.
        guard !tail.contains("&"), let node = try? Yams.compose(yaml: tail),
            let mapping = node.mapping, mapping.count == 1, mapping.first?.key.string == "editor" else {
            return nil
        }
        return start
    }
}

/// Operates on an already loaded scene. Skip nested payloads without decoding
/// their component values or changing the representation of authored numbers.
private struct SceneJSONEditorPatch {
    private let bytes: [UInt8]
    private var cursor = 0

    static func updating(_ state: EditorSceneState, in content: String) -> String? {
        guard content.first(where: { !$0.isWhitespace && $0 != "\u{FEFF}" }) == "{" else {
            return nil
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(state),
              (try? JSONDecoder().decode(EditorSceneState.self, from: data)) == state else {
                  return nil
              }
        var scanner = Self(bytes: Array(content.utf8))
        return scanner.replacingState(with: data)
    }

    private mutating func replacingState(with data: Data) -> String? {
        if bytes.starts(with: [0xef, 0xbb, 0xbf]) { cursor += 3 }
        skipSpace()
        guard take(UInt8(ascii: "{")) else {
            return nil
        }
        var editor: Range<Int>?
        repeat {
            skipSpace()
            let keyStart = cursor
            guard skipString(), let key = try? JSONDecoder().decode(String.self, from: Data(bytes[keyStart..<cursor])) else {
                return nil
            }
            skipSpace()
            guard take(UInt8(ascii: ":")) else {
                return nil
            }
            skipSpace()
            let start = cursor
            guard skipValue() else {
                return nil
            }
            if key == "editor" {
                // Flow YAML may have quoted top-level keys but an unquoted editor block.
                // Replacing that block could change the decoder used for the whole scene.
                guard editor == nil, (try? JSONDecoder().decode(EditorSceneState.self, from: Data(bytes[start..<cursor]))) != nil else {
                    return nil
                }
                editor = start..<cursor
            }
            skipSpace()
        } while take(UInt8(ascii: ","))
        let end = cursor
        guard take(UInt8(ascii: "}")) else {
            return nil
        }
        skipSpace()
        guard cursor == bytes.count else {
            return nil
        }
        var result = bytes
        if let editor {
            result.replaceSubrange(editor, with: data)
        } else {
            result.insert(contentsOf: Array(",\"editor\":".utf8) + Array(data), at: end)
        }
        return String(bytes: result, encoding: .utf8)
    }

    private mutating func skipSpace() {
        while cursor < bytes.count && bytes[cursor] <= 0x20 { cursor += 1 }
    }

    private mutating func take(_ byte: UInt8) -> Bool {
        guard cursor < bytes.count, bytes[cursor] == byte else {
            return false
        }
        cursor += 1
        return true
    }

    private mutating func skipString() -> Bool {
        guard take(UInt8(ascii: "\"")) else {
            return false
        }
        while cursor < bytes.count {
            let byte = bytes[cursor]
            cursor += 1
            if byte == UInt8(ascii: "\"") {
                return true
            }
            if byte == UInt8(ascii: "\\") { cursor += 1 }
        }
        return false
    }

    private mutating func skipValue() -> Bool {
        var depth = 0
        let start = cursor
        while cursor < bytes.count {
            switch bytes[cursor] {
            case UInt8(ascii: "\""):
                guard skipString() else {
                    return false
                }
                continue
            case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                if depth == 0 {
                    return cursor > start
                }
                depth -= 1
            case UInt8(ascii: ",") where depth == 0: return cursor > start
            case UInt8(ascii: "#"), UInt8(ascii: "'"), UInt8(ascii: "&"), UInt8(ascii: "*"): return false // YAML comments, quotes and anchors
            default: break
            }
            cursor += 1
        }
        return false
    }
}
