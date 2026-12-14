//
//  EditorSessionProtocol.swift
//  AdaEditor
//
//  Wire format of editor collaboration sessions, shared with the Web editor
//  (`Editor/WebUI/src/collab/protocol.js`). Everything received is untrusted.
//

import Crypto
import Foundation

enum EditorSessionError: Error, Equatable {
    case invalidData
}

/// The editor camera of one participant, as the engine camera transform.
struct EditorSessionCamera: Codable, Equatable, Sendable {
    var position: [Float]
    /// Quaternion in x, y, z, w order. Cameras look along +Z.
    var rotation: [Float]
    /// Orthographic scale; absent for a perspective camera.
    var zoom: Float?

    private enum CodingKeys: String, CodingKey { case position, rotation, zoom }

    init(position: [Float], rotation: [Float], zoom: Float? = nil) {
        self.position = position
        self.rotation = rotation
        self.zoom = zoom
    }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        position = try fields.decode([Float].self, forKey: .position)
        rotation = try fields.decode([Float].self, forKey: .rotation)
        zoom = fields.contains(.zoom) ? try fields.decode(Float.self, forKey: .zoom) : nil
    }

    var isValid: Bool {
        let vector = { (values: [Float], count: Int) in
            values.count == count && values.allSatisfy { $0.isFinite && abs($0) < 1_000_000 }
        }
        guard vector(position, 3), vector(rotation, 4), rotation.contains(where: { $0 != 0 }) else {
            return false
        }
        guard let zoom else {
            return true
        }
        return zoom.isFinite && zoom > 0 && zoom <= 10_000
    }
}

struct EditorSessionPresence: Codable, Equatable, Sendable {
    var scene: String
    var camera: EditorSessionCamera
    var selected: String?
    var playing: Bool
    var sequence: Int

    private enum CodingKeys: String, CodingKey { case scene, camera, selected, playing, sequence }

    init(scene: String, camera: EditorSessionCamera, selected: String? = nil, playing: Bool, sequence: Int) {
        self.scene = scene
        self.camera = camera
        self.selected = selected
        self.playing = playing
        self.sequence = sequence
    }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        scene = try fields.decode(String.self, forKey: .scene)
        camera = try fields.decode(EditorSessionCamera.self, forKey: .camera)
        selected = try fields.decode(String?.self, forKey: .selected)
        playing = try fields.decode(Bool.self, forKey: .playing)
        sequence = try fields.decode(Int.self, forKey: .sequence)
    }

    var isValid: Bool {
        camera.isValid && EditorSessionMessage.validRevision(sequence) && (selected?.utf16.count ?? 0) <= 128
            && !scene.isEmpty && scene.utf8.count <= 512 && scene.utf8.allSatisfy(EditorSessionPath.isPathByte)
    }
}

struct EditorSessionFileMeta: Codable, Equatable, Sendable {
    var path: String
    var size: Int
    var sha256: String
}

struct EditorSessionRosterEntry: Codable, Equatable, Sendable {
    var id: String
    var name: String
    var color: String
    var host: Bool?
}

struct EditorSessionEditLockWire: Codable, Sendable {
    let peer: String
    let paths: [String]
}

enum EditorSessionMessage: Equatable, Sendable {
    case admit(editing: Bool)
    case writeLease(EditorSessionWriteLeaseResult)
    case editLocks(EditorSessionEditLocks)
    case text(EditorSessionTextWire)
    case decline
    case remove(ended: Bool)
    case roster(version: Int, participants: [EditorSessionRosterEntry])
    case presence(from: UUID, presence: EditorSessionPresence)
    /// `isFirst` distinguishes the full snapshot from a later change.
    case files(isFirst: Bool, revision: Int, title: String, files: [EditorSessionFileMeta], removed: [String])
    case chunk(revision: Int, path: String, index: Int, data: Data)
    case snapshotEnd(revision: Int)

    private static let limit = 256 * 1024
    static let maximumRevision = 9_007_199_254_740_991

    static func validRevision(_ revision: Int) -> Bool {
        revision >= 0 && revision <= maximumRevision
    }

    static func validGeneration(_ generation: Int) -> Bool {
        generation > 0 && validRevision(generation)
    }

    /// Returns nil for anything that is not a well-formed message from a host.
    static func decode(_ data: Data) -> Self? {
        guard let first = data.first, data.count <= limit else {
            return nil
        }
        // A file chunk is binary: 1, header length, JSON header, file bytes.
        if first == 1 {
            guard data.count >= 5 else {
                return nil
            }
            let length = data.dropFirst().prefix(4).reduce(0) { $0 << 8 | Int($1) }
            let rest = data.dropFirst(5)
            guard length <= rest.count,
                  let header = try? JSONDecoder().decode(Header.self, from: rest.prefix(length)),
                  header.v == 1, header.type == "snapshot.chunk",
                  let revision = header.revision, validRevision(revision),
                  let path = header.path, EditorSessionPath.isValid(path),
                  let index = header.index, index >= 0, index < EditorSessionAssembler.maximumChunks,
                  rest.count - length <= EditorSessionAssembler.chunkBytes else {
                return nil
            }
            return .chunk(revision: revision, path: path, index: index, data: Data(rest.dropFirst(length)))
        }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.v == 1 else {
            return nil
        }
        if header.type.hasPrefix("edit.text.") {
            return EditorSessionTextWire.decode(data, fromGuest: false).map(Self.text)
        }
        switch header.type {
        case "admit":
            return .admit(editing: header.editing == 1)
        case "edit.lease":
            return decodeWriteLease(header)
        case "edit.locks":
            return decodeEditLocks(header)
        case "decline":
            return .decline
        case "remove":
            return .remove(ended: header.reason == "ended")
        case "roster":
            guard let version = header.version, validRevision(version),
                  let participants = header.participants, participants.count <= 8 else {
                return nil
            }
            return .roster(version: version, participants: participants)
        case "presence":
            guard let from = header.from.flatMap(UUID.init(uuidString:)),
                  let presence = try? JSONDecoder().decode(EditorSessionPresence.self, from: data),
                  presence.isValid else {
                return nil
            }
            return .presence(from: from, presence: presence)
        case "snapshot.begin", "files.changed":
            guard let revision = header.revision, validRevision(revision), let title = header.title,
                  let files = header.files, let removed = header.removed else {
                return nil
            }
            return .files(isFirst: header.type == "snapshot.begin", revision: revision, title: String(title.prefix(240)), files: files, removed: removed)
        case "snapshot.end":
            guard let revision = header.revision, validRevision(revision) else {
                return nil
            }
            return .snapshotEnd(revision: revision)
        default:
            return nil
        }
    }

    private static func decodeWriteLease(_ header: Header) -> Self? {
        guard let request = header.request.flatMap(UUID.init(uuidString:)), let state = header.state,
              header.generation.map(validGeneration) != false,
              state != .granted || header.generation != nil,
              state != .queued || header.generation == nil else {
            return nil
        }
        return .writeLease(EditorSessionWriteLeaseResult(
            request: request,
            state: state,
            generation: header.generation,
            reason: header.reason.flatMap(EditorSessionWriteLeaseReason.init(rawValue:))
        ))
    }

    private static func decodeEditLocks(_ header: Header) -> Self? {
        guard let revision = header.revision, validRevision(revision),
              let entries = header.leases, entries.count <= EditorSessionEditLocks.maximumLeases else {
            return nil
        }
        var leases: [EditorSessionEditLock] = []
        var allPaths: [String] = []
        for entry in entries {
            guard let peer = UUID(uuidString: entry.peer), let keys = EditorSessionWriteLeasePaths.keys(for: entry.paths),
                  !EditorSessionWriteLeasePaths.overlap(keys, allPaths) else {
                return nil
            }
            allPaths.append(contentsOf: keys)
            leases.append(EditorSessionEditLock(peer: peer, paths: entry.paths))
        }
        return .editLocks(EditorSessionEditLocks(revision: revision, leases: leases))
    }

    private struct Header: Decodable {
        var v: Int
        var type: String
        var reason: String?
        var version: Int?
        var participants: [EditorSessionRosterEntry]?
        var from: String?
        var revision: Int?
        var title: String?
        var files: [EditorSessionFileMeta]?
        var removed: [String]?
        var path: String?
        var index: Int?
        var editing: Int?
        var request: String?
        var generation: Int?
        var state: EditorSessionWriteLeaseState?
        var leases: [EditorSessionEditLockWire]?
    }

    // MARK: Guest messages

    static func hello(name: String, editing: Bool = false) -> Data {
        var payload: [String: Any] = ["v": 1, "type": "hello", "name": name]
        if editing { payload["editing"] = 1 }
        return encode(payload)
    }

    static func writeLeaseRequest(_ request: EditorSessionWriteLeaseRequest) -> Data {
        var payload: [String: Any] = ["v": 1, "request": request.id.uuidString.lowercased()]
        switch request {
        case let .acquire(_, paths):
            payload["type"] = "edit.acquire"
            payload["paths"] = paths
        case let .renew(_, generation):
            payload["type"] = "edit.renew"
            payload["generation"] = generation
        case let .release(_, generation):
            payload["type"] = "edit.release"
            if let generation { payload["generation"] = generation }
        }
        return encode(payload)
    }

    static func presenceData(_ presence: EditorSessionPresence, from source: UUID? = nil) -> Data {
        var camera: [String: Any] = [
            "position": presence.camera.position.map(Double.init),
            "rotation": presence.camera.rotation.map(Double.init)
        ]
        if let zoom = presence.camera.zoom {
            camera["zoom"] = Double(zoom)
        }
        var payload: [String: Any] = [
            "v": 1, "type": "presence", "scene": presence.scene, "camera": camera,
            "selected": presence.selected.map { $0 as Any } ?? NSNull(),
            "playing": presence.playing, "sequence": presence.sequence
        ]
        if let source {
            payload["from"] = source.uuidString
        }
        return encode(payload)
    }

    private static func encode(_ value: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])) ?? Data()
    }
}

/// The portable project file set a host may send.
enum EditorSessionPath {
    static func isPathByte(_ byte: UInt8) -> Bool {
        (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
            || byte == UInt8(ascii: "_") || byte == UInt8(ascii: ".") || byte == UInt8(ascii: "/") || byte == UInt8(ascii: "-")
    }

    private static let assetExtensions: Set<String> = [
        "png", "jpg", "jpeg", "wav", "ogg", "ascn", "tilemap", "tileset", "json", "ui", "glb", "gltf", "bin", "vox"
    ]
    private static let reservedNames: Set<String> = Set(
        ["con", "prn", "aux", "nul"] + (1...9).flatMap { ["com\($0)", "lpt\($0)"] }
    )

    static func isValid(_ path: String) -> Bool {
        guard !path.isEmpty, path.utf8.count <= 512, path.utf8.allSatisfy(isPathByte) else {
            return false
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        // Windows treats "a." as "a" and device names as devices in any folder.
        guard components.allSatisfy({ component in
            !component.isEmpty && !component.hasSuffix(".")
                && !reservedNames.contains(component.lowercased().split(separator: ".").first.map(String.init) ?? "")
        }) else {
            return false
        }
        if path == ".ada/project.json" || ["AGENTS.md", "DESIGN.md", "PLAN.md", "PROGRESS.md", "README.md"].contains(path) {
            return true
        }
        guard let file = components.last, let dot = file.lastIndex(of: ".") else {
            return false
        }
        let ext = file[file.index(after: dot)...]
        switch components.first {
        case ".ada":
            return components.count == 4 && components[1] == "skills" && dot != file.startIndex && ext == "md"
                && !components[2].contains(".")
        case "Docs":
            return components.count > 1 && (ext == "md" || ext == "txt")
        case "Tests", "Sources":
            return components.count > 1 && path.hasSuffix(".ada")
        case "Assets":
            return components.count > 1 && assetExtensions.contains(ext.lowercased())
        default:
            return false
        }
    }

    /// Validates the complete file set, including names that would collide on a case-insensitive volume.
    static func hasDistinctFiles(_ paths: some Collection<String>) -> Bool {
        let folded = Set(paths.map { $0.lowercased() })
        guard folded.count == paths.count else {
            return false
        }
        for path in folded {
            var prefix = ""
            for component in path.split(separator: "/").dropLast() {
                prefix += prefix.isEmpty ? String(component) : "/\(component)"
                if folded.contains(prefix) {
                    return false
                }
            }
        }
        return true
    }
}

/// Collects one revision. Completion is by chunk count, not message order.
struct EditorSessionAssembler {
    static let chunkBytes = 98_304
    static let fileLimit = 16 * 1024 * 1024
    static let projectLimit = 64 * 1024 * 1024
    static let countLimit = 512
    static let maximumChunks = (fileLimit + chunkBytes - 1) / chunkBytes

    let revision: Int
    let title: String
    private let removed: [String]
    private let metas: [String: EditorSessionFileMeta]
    private var chunks: [String: [Data?]] = [:]
    private var missing = 0
    let totalBytes: Int
    private(set) var receivedBytes = 0

    var isComplete: Bool { missing == 0 }

    init(revision: Int, title: String, files: [EditorSessionFileMeta], removed: [String]) throws {
        guard EditorSessionMessage.validRevision(revision), files.count <= Self.countLimit, removed.count <= Self.countLimit,
              removed.allSatisfy(EditorSessionPath.isValid), Set(removed).count == removed.count,
              EditorSessionPath.hasDistinctFiles(files.map(\.path)) else {
            throw EditorSessionError.invalidData
        }
        var metas: [String: EditorSessionFileMeta] = [:]
        var total = 0
        for meta in files {
            guard EditorSessionPath.isValid(meta.path), meta.size >= 0, meta.size <= Self.fileLimit else {
                throw EditorSessionError.invalidData
            }
            total += meta.size
            guard total <= Self.projectLimit else {
                throw EditorSessionError.invalidData
            }
            metas[meta.path] = meta
            let count = max(1, (meta.size + Self.chunkBytes - 1) / Self.chunkBytes)
            chunks[meta.path] = Array(repeating: nil, count: count)
            missing += count
        }
        self.revision = revision
        self.title = title
        self.removed = removed
        self.metas = metas
        self.totalBytes = total
    }

    mutating func add(path: String, index: Int, data: Data) throws {
        guard let meta = metas[path], var parts = chunks[path], parts.indices.contains(index), parts[index] == nil,
              data.count == min(Self.chunkBytes, meta.size - index * Self.chunkBytes) else {
            throw EditorSessionError.invalidData
        }
        parts[index] = data
        chunks[path] = parts
        missing -= 1
        receivedBytes += data.count
    }

    /// Applies this revision to the previous files after checking every hash.
    func finish(over previous: [String: Data]) throws -> [String: Data] {
        guard isComplete else {
            throw EditorSessionError.invalidData
        }
        var files = previous
        for path in removed {
            files[path] = nil
        }
        for (path, meta) in metas {
            let data = (chunks[path] ?? []).reduce(into: Data()) { $0.append($1 ?? Data()) }
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard data.count == meta.size, digest == meta.sha256 else {
                throw EditorSessionError.invalidData
            }
            files[path] = data
        }
        guard files.count <= Self.countLimit, files.values.reduce(0, { $0 + $1.count }) <= Self.projectLimit,
              EditorSessionPath.hasDistinctFiles(files.keys) else {
            throw EditorSessionError.invalidData
        }
        return files
    }
}
