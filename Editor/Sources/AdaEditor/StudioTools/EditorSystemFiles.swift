#if canImport(CStudioSystem)
import AdaScripting
import CStudioSystem
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

enum EditorSystemFiles {
    typealias Value = AdaScriptSystemValue
    typealias Failure = EditorSystemError
    typealias Right = EditorSystemManifest.Right

    static func require(_ result: Int32) throws {
        switch result {
        case 0: return
        case 1: throw Failure.denied
        case 2: throw Failure.missing
        case 3: throw Failure.exists
        case 5: throw Failure.limit
        default: throw Failure.io
        }
    }

    /// The OS walk starts at an independently resolved root. No script-provided
    /// absolute path, concatenated URI or platform-specific separator is allowed.
    struct Location: Sendable {
        let root: String
        let path: String
        let scope: URL?
        var url: URL { URL(fileURLWithPath: root, isDirectory: true).appendingPathComponent(path) }

        init(_ access: EditorSystemAccess, slot: String, path: String, requiring rights: Set<Right>, allowRoot: Bool = false) throws {
            guard let rule = access.manifest.roots?.first(where: { $0.id == slot }),
                  rights.isSubset(of: rule.access) else { throw Failure.denied }
            if rule.kind == .file {
                guard path.isEmpty, let file = try access.grant.selections[slot]?.resolve() else { throw Failure.denied }
                scope = file
                root = file.deletingLastPathComponent().path
                self.path = file.lastPathComponent
                return
            }
            guard (allowRoot && path.isEmpty || EditorSystemManifest.validPath(path)),
                  !path.split(separator: "/").contains(where: { $0.lowercased().hasPrefix(".ada-stage-") }) else { throw Failure.denied }
            self.path = path
            switch rule.kind {
            case .workspace:
                guard let folder = rule.path else { throw Failure.denied }
                root = access.project.appendingPathComponent(folder, isDirectory: true).path
                scope = nil
            case .package:
                root = access.package.path
                scope = nil
            case .storage:
                let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                    .resolvingSymlinksInPath().standardizedFileURL
                let origin = access.signed.map { "publisher." + $0.item.manifest.publisherFingerprint } ?? "source"
                let identity = Data((access.grant.projectIdentity + "|" + access.pluginID + "|" + origin).utf8)
                let key = SHA256.hash(data: identity).map { String(format: "%02x", $0) }.joined()
                for path in ["AdaStudio", "AdaStudio/PluginData", "AdaStudio/PluginData/" + key] {
                    try unsafe require(ada_fs_mkdir(base.path, path))
                }
                root = base.appendingPathComponent("AdaStudio/PluginData/" + key, isDirectory: true).path
                scope = nil
            case .folder:
                guard let folder = try access.grant.selections[slot]?.resolve() else { throw Failure.denied }
                scope = folder
                root = folder.path
            case .file: throw Failure.denied
            }
        }

        func begin() -> () -> Void {
            #if os(macOS)
            if let scope, scope.startAccessingSecurityScopedResource() {
                return { scope.stopAccessingSecurityScopedResource() }
            }
            #endif
            return {}
        }

        func canChange(_ access: EditorSystemAccess) async throws {
            try await access.check()
            guard !(await access.inUse(url)) else { throw Failure.inUse }
            try Task.checkCancellation()
        }
    }

    /// A writer is used by one job only. Closing without committing abandons
    /// the private sibling, including after an error halfway through a stream.
    final class Writer {
        private let handle: OpaquePointer
        private let end: () -> Void
        let target: Location
        private(set) var size = 0

        init(_ location: Location) throws {
            target = location
            let stop = location.begin()
            var file: OpaquePointer?
            let result = unsafe ada_fs_stage(location.root, location.path, ".ada-stage-" + UUID().uuidString, &file)
            guard result == 0, let file else {
                stop()
                try require(result)
                throw Failure.io
            }
            handle = file
            end = stop
        }

        func append(_ data: Data) throws {
            try Task.checkCancellation()
            guard data.count <= 256 * 1_024 * 1_024 - size else { throw Failure.limit }
            let result = data.withUnsafeBytes { bytes in
                unsafe ada_fs_append(handle, bytes.bindMemory(to: UInt8.self).baseAddress, UInt32(bytes.count))
            }
            try require(result)
            size += data.count
        }

        func commit(_ access: EditorSystemAccess, replace: Bool = false) async throws -> Value {
            try await target.canChange(access)
            return try publish(replace: replace)
        }

        func publish(replace: Bool = false) throws -> Value {
            try Task.checkCancellation()
            try unsafe require(ada_fs_commit(handle, target.root, target.path, replace ? 1 : 0))
            return .integer(Int64(size))
        }

        deinit {
            unsafe ada_fs_close(handle)
            end()
        }
    }

    @concurrent
    static func execute(_ job: EditorSystemJob) async throws -> Value {
        let operation = job.operation
        let args = job.arguments
        guard let slot = args[0].string, let path = args[1].string else { throw Failure.invalid }
        let rights: Set<Right>
        switch operation {
        case "files.mkdir", "files.write", "files.writeText": rights = [.write]
        case "files.copy": rights = [.read, .write]
        case "files.move", "files.replace": rights = [.delete, .write]
        case "files.remove": rights = [.delete]
        default: rights = [.read]
        }
        let location = try Location(job.access, slot: slot, path: path, requiring: rights, allowRoot: ["files.stat", "files.list"].contains(operation))
        let end = location.begin()
        defer { end() }
        if rights != [.read] && operation != "files.copy" { try await location.canChange(job.access) }
        switch operation {
        case "files.mkdir":
            try unsafe require(ada_fs_mkdir(location.root, location.path))
            return .bool(true)
        case "files.list":
            return try list(location, args)
        case "files.stat":
            var info = ada_file_info()
            try unsafe require(ada_fs_info(location.root, location.path, &info))
            guard let size = Int64(exactly: info.size) else { throw Failure.limit }
            return .object(["directory": .bool(info.directory != 0), "size": .integer(size), "modified": .integer(info.modified)])
        case "files.read", "files.readText", "files.range", "files.stream":
            return try await read(location, job: job)
        case "files.write", "files.writeText", "files.replace":
            guard let data = args[2].data ?? args[2].string.map({ Data($0.utf8) }) else { throw Failure.invalid }
            let writer = try Writer(location)
            try writer.append(data)
            return try await writer.commit(job.access, replace: operation == "files.replace")
        case "files.copy", "files.move":
            guard let target = args[2].string, !target.isEmpty else { throw Failure.denied }
            let dest = try Location(job.access, slot: slot, path: target, requiring: [.write])
            try await dest.canChange(job.access)
            if operation == "files.copy" {
                let writer = try Writer(dest)
                _ = try await read(location, job: job, copy: writer)
                return try await writer.commit(job.access)
            }
            try unsafe require(ada_fs_move(location.root, location.path, dest.path))
            return .bool(true)
        case "files.remove":
            try unsafe require(ada_fs_remove(location.root, location.path))
            return .bool(true)
        default: throw Failure.unsupported
        }
    }

    private static func list(_ location: Location, _ args: [Value]) throws -> Value {
        guard let token = args[2].string, let cursor = UInt32(token.isEmpty ? "0" : token),
              let limit = args[3].integer, (1...256).contains(limit) else { throw Failure.invalid }
        var storage = [CChar](repeating: 0, count: 256 * Int(limit))
        let capacity = storage.count
        var count: UInt32 = 0
        var more: Int32 = 0
        try unsafe require(ada_fs_list(location.root, location.path, cursor, UInt32(limit), &storage, capacity, &count, &more))
        let names = try storage.split(separator: 0).map { part -> Value in
            guard let name = String(bytes: part.map({ UInt8(bitPattern: $0) }), encoding: .utf8) else { throw Failure.encoding }
            return .string(name)
        }
        let next = more != 0 ? String(cursor + count) : ""
        return .object(["names": .array(names), "cursor": .string(next)])
    }

    private static func read(_ location: Location, job: EditorSystemJob, copy: Writer? = nil) async throws -> Value {
        let range = job.operation == "files.range"
        let stream = job.operation == "files.stream"
        let offset = range ? job.arguments[2].integer ?? -1 : 0
        let single = 2 * 1_024 * 1_024
        let maximum = stream || copy != nil ? 256 * 1_024 * 1_024 : single
        let requested = range ? Int(job.arguments[3].integer ?? -1) : maximum
        guard offset >= 0, (0...maximum).contains(requested) else { throw Failure.bounds }
        var file: OpaquePointer?
        try unsafe require(ada_fs_read(location.root, location.path, UInt64(offset), &file))
        defer { unsafe ada_fs_close(file) }
        var buffer = [UInt8](repeating: 0, count: 65_536)
        var data = Data()
        var size = 0
        while !range || size < requested {
            try Task.checkCancellation()
            var count: UInt32 = 0
            let length = UInt32(min(buffer.count, requested - size + (range ? 0 : 1)))
            try unsafe require(ada_fs_next(file, &buffer, length, &count))
            if count == 0 { break }
            size += Int(count)
            guard size <= maximum else { throw Failure.limit }
            let bytes = Data(buffer.prefix(Int(count)))
            if stream {
                try await job.emit(.data, .bytes(bytes))
            } else if let copy {
                try copy.append(bytes)
            } else {
                data.append(bytes)
            }
        }
        if stream || copy != nil {
            return .integer(Int64(size))
        }
        if job.operation == "files.readText" {
            guard let text = String(data: data, encoding: .utf8), !text.utf8.contains(0) else { throw Failure.encoding }
            return .string(text)
        }
        return .bytes(data)
    }
}
#endif
