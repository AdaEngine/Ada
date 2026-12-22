import Crypto
import Foundation

/// Encodes the host side of version 1 without building a relay envelope.
enum EditorSessionHostWire {
    enum GuestMessage {
        case hello(String, editing: Bool)
        case presence(EditorSessionPresence)
        case writeLease(EditorSessionWriteLeaseRequest)
        case text(EditorSessionTextWire)
    }

    private struct Header: Codable {
        var v = 1
        let type: String
        var name: String?
        var reason: String?
        var revision: Int?
        var path: String?
        var index: Int?
        var title: String?
        var files: [EditorSessionFileMeta]?
        var removed: [String]?
        var version: Int?
        var participants: [EditorSessionRosterEntry]?
        var editing: Int?
        var request: String?
        var paths: [String]?
        var generation: Int?
        var state: EditorSessionWriteLeaseState?
        var leases: [EditorSessionEditLockWire]?
    }

    static func decodeGuest(_ frame: Data) -> GuestMessage? {
        guard frame.count <= EditorSessionTextWire.frameLimit,
              let header = try? JSONDecoder().decode(Header.self, from: frame), header.v == 1 else {
            return nil
        }
        if header.type.hasPrefix("edit.text.") {
            return EditorSessionTextWire.decode(frame, fromGuest: true).map(GuestMessage.text)
        }
        guard frame.count <= 4 * 1024 else {
            return nil
        }
        switch header.type {
        case "hello":
            guard let name = header.name.flatMap(EditorSessionGuest.cleanName) else {
                return nil
            }
            return .hello(name, editing: header.editing == 1)
        case "presence":
            guard let presence = try? JSONDecoder().decode(EditorSessionPresence.self, from: frame), presence.isValid else {
                return nil
            }
            return .presence(presence)
        case "edit.acquire":
            guard let request = header.request.flatMap(UUID.init(uuidString:)), let paths = header.paths else {
                return nil
            }
            return .writeLease(.acquire(request, paths: paths))
        case "edit.renew":
            guard let request = header.request.flatMap(UUID.init(uuidString:)), let generation = header.generation,
                  EditorSessionMessage.validGeneration(generation) else {
                return nil
            }
            return .writeLease(.renew(request, generation: generation))
        case "edit.release":
            guard let request = header.request.flatMap(UUID.init(uuidString:)),
                  header.generation.map(EditorSessionMessage.validGeneration) != false else {
                return nil
            }
            return .writeLease(.release(request, generation: header.generation))
        default:
            return nil
        }
    }

    static func roster(_ participants: [EditorSessionRosterEntry], version: Int) -> Data {
        encode(Header(type: "roster", version: version, participants: participants))
    }

    static func control(_ type: String, reason: String? = nil) -> Data {
        encode(Header(type: type, reason: reason))
    }

    static func admission(editing: Bool) -> Data {
        encode(Header(type: "admit", editing: editing ? 1 : nil))
    }

    static func writeLease(_ result: EditorSessionWriteLeaseResult) -> Data {
        encode(Header(
            type: "edit.lease",
            reason: result.reason?.rawValue,
            request: result.request.uuidString.lowercased(),
            generation: result.generation,
            state: result.state
        ))
    }

    static func editLocks(_ locks: EditorSessionEditLocks) -> Data {
        let leases = locks.leases.map { EditorSessionEditLockWire(peer: $0.peer.uuidString.lowercased(), paths: $0.paths) }
        return encode(Header(type: "edit.locks", revision: locks.revision, leases: leases))
    }

    static func validateManifest(_ project: EditorSessionProject) throws {
        let checksum = String(repeating: "0", count: 64)
        let files = project.files.map { EditorSessionFileMeta(path: $0.key, size: $0.value.count, sha256: checksum) }
        let header = Header(
            type: "snapshot.begin",
            revision: EditorSessionMessage.maximumRevision,
            title: project.title,
            files: files,
            removed: []
        )
        _ = try checkedFrame(header)
    }

    static func files(
        _ project: EditorSessionProject, previous: EditorSessionProject?, revision: Int
    ) throws -> [Data] {
        let changed = project.files.keys.sorted().filter { project.files[$0] != previous?.files[$0] }
        let removed = previous?.files.keys.filter { project.files[$0] == nil }.sorted() ?? []
        let declared = changed.compactMap { path -> EditorSessionFileMeta? in
            guard let bytes = project.files[path] else {
                return nil
            }
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            return EditorSessionFileMeta(path: path, size: bytes.count, sha256: digest)
        }
        let header = try checkedFrame(
            Header(
                type: previous == nil ? "snapshot.begin" : "files.changed",
                revision: revision,
                title: project.title,
                files: declared,
                removed: removed
            )
        )
        var frames = [header]
        for meta in declared {
            guard let bytes = project.files[meta.path] else { continue }
            let count = max(1, (bytes.count + EditorSessionAssembler.chunkBytes - 1) / EditorSessionAssembler.chunkBytes)
            for index in 0..<count {
                let start = index * EditorSessionAssembler.chunkBytes
                let end = min(start + EditorSessionAssembler.chunkBytes, bytes.count)
                let chunkHeader = encode(Header(type: "snapshot.chunk", revision: revision, path: meta.path, index: index))
                var frame = Data([1])
                let length = chunkHeader.count
                frame.append(contentsOf: [UInt8(length >> 24 & 255), UInt8(length >> 16 & 255), UInt8(length >> 8 & 255), UInt8(length & 255)])
                frame.append(chunkHeader)
                frame.append(bytes.dropFirst(start).prefix(end - start))
                frames.append(frame)
            }
        }
        frames.append(encode(Header(type: "snapshot.end", revision: revision)))
        return frames
    }

    private static func checkedFrame(_ header: Header) throws -> Data {
        let frame = encode(header)
        guard !frame.isEmpty, EditorSessionPacer.cost(of: frame) <= 256 * 1024 else {
            throw EditorSessionSnapshotError.limitsExceeded
        }
        return frame
    }

    private static func encode(_ header: Header) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(header)) ?? Data()
    }
}
