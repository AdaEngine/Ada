//
//  EditorSessionVectorTests.swift
//  AdaEditorTests
//
//  Runs the accept and refuse vectors that the browser implementation also runs
//  (`Editor/WebUI/test/collab-vectors.test.mjs`), so that the two cannot drift.
//

import Foundation
import Testing

@testable import AdaEditor

/// A string, or `{"parts": [text | {"unit", "count"}]}`.
private struct VectorString: Decodable {
    let value: String

    init(from decoder: any Decoder) throws {
        if let text = try? decoder.singleValueContainer().decode(String.self) {
            value = text
            return
        }
        let parts = try decoder.container(keyedBy: Keys.self).decode([Part].self, forKey: .parts)
        value = parts.map(\.text).joined()
    }

    private enum Keys: String, CodingKey { case parts }

    private struct Part: Decodable {
        let text: String

        init(from decoder: any Decoder) throws {
            if let text = try? decoder.singleValueContainer().decode(String.self) {
                self.text = text
                return
            }
            let keys = try decoder.container(keyedBy: Keys.self)
            let unit = try keys.decode(String.self, forKey: .unit)
            text = String(repeating: unit, count: try keys.decode(Int.self, forKey: .count))
        }

        private enum Keys: String, CodingKey { case unit, count }
    }
}

/// Any JSON value, with `{"parts": ...}` objects replaced by their string.
private enum VectorJSON: Decodable {
    case null, bool(Bool), number(Double), string(String), array([VectorJSON]), object([String: VectorJSON])

    init(from decoder: any Decoder) throws {
        let single = try decoder.singleValueContainer()
        if single.decodeNil() {
            self = .null
        } else if let value = try? single.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? single.decode(Double.self) {
            self = .number(value)
        } else if let value = try? single.decode(String.self) {
            self = .string(value)
        } else if let value = try? single.decode([VectorJSON].self) {
            self = .array(value)
        } else if let text = try? single.decode(VectorString.self), (try? single.decode([String: VectorJSON].self))?["parts"] != nil {
            self = .string(text.value)
        } else {
            self = .object(try single.decode([String: VectorJSON].self))
        }
    }

    var foundation: Any {
        switch self {
        case .null: NSNull()
        case let .bool(value): value
        case let .number(value): value
        case let .string(value): value
        case let .array(value): value.map(\.foundation)
        case let .object(value): value.mapValues(\.foundation)
        }
    }
}

private struct PathVector: Decodable {
    let path: VectorString
    let valid: Bool
    let native: Bool?
    var expected: Bool { native ?? valid }
}

private struct NameVector: Decodable {
    let input: VectorString
    let expected: VectorString?
}

private struct PresenceVector: Decodable {
    let name: String
    let value: VectorJSON?
    let raw: String?
    let valid: Bool
    let native: Bool?
    var expected: Bool { native ?? valid }
}

private struct FrameVector: Decodable {
    struct Binary: Decodable {
        let header: VectorJSON?
        let body: String?
        let headerLength: Int?
        let truncateTo: Int?
    }

    let name: String
    let text: String?
    let json: VectorJSON?
    let padTo: Int?
    let binary: Binary?
    let valid: Bool
}

private struct SnapshotVector: Decodable {
    struct File: Decodable {
        let path: VectorString
        let size: Int
        let sha256: String
    }

    let name: String
    let revision: Int?
    let files: [File]?
    let removed: [VectorString]?
    let fileCount: Int?
    let removedCount: Int?
    let raw: String?
    let valid: Bool
    let native: Bool?
    var expected: Bool { native ?? valid }
}

private struct Vectors: Decodable {
    let paths: [PathVector]
    let names: [NameVector]
    let presence: [PresenceVector]
    let frames: [FrameVector]
    let snapshots: [SnapshotVector]

    static func load() throws -> Vectors {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let file = tests.appendingPathComponent("Fixtures/SessionProtocol/vectors.json")
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: file))
    }
}

@Suite("Session protocol vectors shared with the browser")
struct EditorSessionVectorTests {
    @Test("a native refusal is never weaker than the browser's")
    func nativeIsNeverLooser() throws {
        let vectors = try Vectors.load()
        for entry in vectors.paths where entry.native == true {
            #expect(entry.valid, "path \(entry.path.value)")
        }
        for entry in vectors.snapshots where entry.native == true {
            #expect(entry.valid, "snapshot \(entry.name)")
        }
    }

    @Test("path vectors")
    func paths() throws {
        for entry in try Vectors.load().paths {
            #expect(EditorSessionPath.isValid(entry.path.value) == entry.expected, "path \(entry.path.value.prefix(80))")
        }
    }

    @Test("name vectors")
    func names() throws {
        for entry in try Vectors.load().names {
            #expect(EditorSessionGuest.cleanName(entry.input.value) == entry.expected?.value, "name \(entry.input.value.prefix(40))")
        }
    }

    @Test("presence vectors")
    func presence() throws {
        for entry in try Vectors.load().presence {
            let data: Data
            if let raw = entry.raw {
                data = Data(raw.utf8)
            } else if let value = entry.value {
                data = try JSONSerialization.data(withJSONObject: value.foundation, options: [.sortedKeys])
            } else {
                Issue.record("presence vector \(entry.name) has neither value nor raw")
                continue
            }
            let accepted = (try? JSONDecoder().decode(EditorSessionPresence.self, from: data))?.isValid ?? false
            #expect(accepted == entry.expected, "presence \(entry.name)")
        }
    }

    @Test("frame vectors")
    func frames() throws {
        for entry in try Vectors.load().frames {
            #expect((EditorSessionMessage.decode(try Self.frame(entry)) != nil) == entry.valid, "frame \(entry.name)")
        }
    }

    @Test("snapshot vectors")
    func snapshots() throws {
        for entry in try Vectors.load().snapshots {
            var accepted: Bool
            do {
                _ = try Self.assembler(entry)
                accepted = true
            } catch {
                accepted = false
            }
            #expect(accepted == entry.expected, "snapshot \(entry.name)")
        }
    }

    // MARK: Building inputs

    private static func frame(_ entry: FrameVector) throws -> Data {
        if let text = entry.text {
            return Data(text.utf8)
        }
        if let json = entry.json {
            guard var object = json.foundation as? [String: Any] else {
                throw EditorSessionError.invalidData
            }
            if let padTo = entry.padTo {
                object["pad"] = ""
                let base = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
                object["pad"] = String(repeating: "x", count: padTo - base.count)
            }
            return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        }
        guard let binary = entry.binary else {
            throw EditorSessionError.invalidData
        }
        if let truncateTo = binary.truncateTo {
            return Data([1, 0, 0].prefix(truncateTo))
        }
        let header = try JSONSerialization.data(withJSONObject: binary.header?.foundation ?? [:], options: [.sortedKeys])
        let length = UInt32(binary.headerLength ?? header.count)
        var data = Data([1, UInt8(length >> 24 & 255), UInt8(length >> 16 & 255), UInt8(length >> 8 & 255), UInt8(length & 255)])
        data.append(header)
        data.append(Data((binary.body ?? "").utf8))
        return data
    }

    private static func assembler(_ entry: SnapshotVector) throws -> EditorSessionAssembler {
        if let raw = entry.raw {
            struct Raw: Decodable { var revision: Int }
            let value = try JSONDecoder().decode(Raw.self, from: Data(raw.utf8))
            return try EditorSessionAssembler(revision: value.revision, title: "t", files: [], removed: [])
        }
        let files: [EditorSessionFileMeta]
        if let count = entry.fileCount {
            files = (0..<count).map { EditorSessionFileMeta(path: "Sources/f\($0).ada", size: 1, sha256: "00") }
        } else {
            files = (entry.files ?? []).map { EditorSessionFileMeta(path: $0.path.value, size: $0.size, sha256: $0.sha256) }
        }
        let removed = entry.removedCount.map { count in (0..<count).map { "Sources/r\($0).ada" } } ?? (entry.removed ?? []).map(\.value)
        return try EditorSessionAssembler(revision: entry.revision ?? 0, title: "t", files: files, removed: removed)
    }
}
