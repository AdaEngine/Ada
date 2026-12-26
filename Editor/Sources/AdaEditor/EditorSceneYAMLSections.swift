import Foundation

/// Boundaries in Studio's flat, block-style scene YAML. A single UTF-8 pass
/// avoids repeatedly searching (and bridging) the entire document per entity.
/// This locates candidate blocks only. The caller still verifies identity or
/// parses each fragment with Yams before accepting the result.
struct EditorSceneYAMLSections: Sendable {
    let bytes: [UInt8]
    let header: Range<Int>
    let blocks: [Range<Int>]
    let lineBreak: String

    init?(_ source: String) {
        guard source.hasPrefix("format:") else {
            return nil
        }
        let bytes = Array(source.utf8)
        let marker = "entities:\n".utf8
        let windowsMarker = "entities:\r\n".utf8
        var lineBreak = "\n"
        var start: Int?
        var end: Int?
        var blocks: [Range<Int>] = []
        var cursor: Int?
        for offset in bytes.indices {
            let byte = bytes[offset]
            // Anchors and aliases can couple two otherwise independent blocks.
            if byte == 0x26 || byte == 0x2a {
                return nil
            }
            guard byte == 0x0a, offset + 1 < bytes.count, end == nil else { continue }
            let line = offset + 1
            switch bytes[line] {
            case 0x20, 0x09, 0x0a, 0x0d, 0x23:
                continue
            default:
                break
            }
            if let start {
                if bytes[line...].starts(with: "- id: ".utf8) {
                    if let cursor {
                        blocks.append(cursor..<line)
                    } else if line != start {
                        return nil
                    }
                    cursor = line
                } else if bytes[line...].starts(with: "animations:".utf8)
                    || bytes[line...].starts(with: "cinematics:".utf8)
                    || bytes[line...].starts(with: "editor:".utf8)
                    || bytes[line...].starts(with: "...".utf8) {
                    end = line
                } else {
                    return nil
                }
            } else if bytes[line...].starts(with: marker) || bytes[line...].starts(with: windowsMarker) {
                guard line <= 16 * 1024 else {
                    return nil
                }
                let windows = bytes[line...].starts(with: windowsMarker)
                lineBreak = windows ? "\r\n" : "\n"
                start = line + (windows ? windowsMarker.count : marker.count)
            } else if !bytes[line...].starts(with: "schemaVersion:".utf8)
                && !bytes[line...].starts(with: "engineVersion:".utf8)
                && !bytes[line...].starts(with: "scene:".utf8) {
                return nil
            }
        }
        guard let start, let cursor else {
            return nil
        }
        blocks.append(cursor..<(end ?? bytes.count))
        self.bytes = bytes
        self.header = 0..<start
        self.blocks = blocks
        self.lineBreak = lineBreak
    }

    func matches(_ id: String, at index: Int) -> Bool {
        bytes[blocks[index]].starts(with: "- id: \(id)\(lineBreak)".utf8)
    }

    /// Yams emits LF. Convert only newly encoded blocks, keeping original bytes intact.
    func matchingLineBreaks(_ yaml: String) -> String {
        lineBreak == "\n" ? yaml : yaml.replacingOccurrences(of: "\n", with: lineBreak)
    }

    func replacingBlock(at index: Int, with replacement: String) -> String? {
        let range = blocks[index]
        let replacement = matchingLineBreaks(replacement)
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count - range.count + replacement.utf8.count)
        result.append(contentsOf: bytes[..<range.lowerBound])
        result.append(contentsOf: replacement.utf8)
        result.append(contentsOf: bytes[range.upperBound...])
        return String(bytes: result, encoding: .utf8)
    }
}
