import Foundation
#if os(Windows)
import WinSDK
#elseif canImport(Darwin)
import Darwin
#endif

/// Private on-disk copy used exclusively by the read-only session viewer.
struct EditorSessionFolder: Sendable {
    private static let markerName = ".owner.json"

    private struct Marker: Codable {
        let process: Int32
        let started: Date
    }

    let url: URL

    static func applicationRoot() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("AdaStudio/Sessions", isDirectory: true)
    }

    static func create(in parent: URL? = applicationRoot()) throws -> Self {
        guard let parent else { throw EditorSessionFolderError.diskFull }
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let root = parent.resolvingSymlinksInPath()
            let id = String(UUID().uuidString.prefix(8)).lowercased()
            let pid = ProcessInfo.processInfo.processIdentifier
            let pending = root.appendingPathComponent(".pending-\(pid)-\(id)", isDirectory: true)
            let final = root.appendingPathComponent(id, isDirectory: true)
            try manager.createDirectory(at: pending, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            do {
                let marker = try JSONEncoder().encode(Marker(process: pid, started: Date()))
                try marker.write(to: pending.appendingPathComponent(markerName))
                try manager.moveItem(at: pending, to: final)
            } catch {
                try? manager.removeItem(at: pending)
                throw error
            }
            #if os(macOS)
            var backupURL = final
            var backup = URLResourceValues()
            backup.isExcludedFromBackup = true
            try? backupURL.setResourceValues(backup)
            #endif
            return Self(url: final)
        } catch {
            throw EditorSessionFolderError.diskFull
        }
    }

    static func sweep(in parent: URL? = applicationRoot(), processIsLive: (Int32) -> Bool = isLive) {
        guard let parent else { return }
        let manager = FileManager.default
        let entries = (try? manager.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])) ?? []
        for folder in entries {
            guard isOwnedName(folder.lastPathComponent),
                  let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true else { continue }
            if folder.lastPathComponent.hasPrefix(".pending-") {
                let pid = folder.lastPathComponent.split(separator: "-").dropFirst().first.flatMap { Int32($0) }
                if let pid, processIsLive(pid) { continue }
            } else {
                let markerURL = folder.appendingPathComponent(markerName)
                let valid = (try? markerURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])).map {
                    $0.isRegularFile == true && $0.isSymbolicLink != true && ($0.fileSize ?? 1025) <= 1024
                } == true
                if valid, let data = try? Data(contentsOf: markerURL),
                   let marker = try? JSONDecoder().decode(Marker.self, from: data),
                   marker.process > 0, processIsLive(marker.process) { continue }
            }
            try? manager.removeItem(at: folder)
        }
    }

    func write(_ files: [String: Data], replacing previous: [String: Data]) throws {
        guard files.count <= EditorSessionAssembler.countLimit, EditorSessionPath.hasDistinctFiles(files.keys) else {
            throw EditorSessionFolderError.invalidData
        }
        var pending: [(destination: URL, data: Data)] = []
        var removals: [URL] = []
        var total = 0
        for (path, data) in files {
            guard data.count <= EditorSessionAssembler.fileLimit else { throw EditorSessionFolderError.invalidData }
            total += data.count
            guard total <= EditorSessionAssembler.projectLimit else { throw EditorSessionFolderError.invalidData }
            let destination = try validatedDestination(path)
            if previous[path] != data { pending.append((destination, data)) }
        }
        for path in previous.keys where files[path] == nil {
            removals.append(try validatedDestination(path))
        }
        let manager = FileManager.default
        do {
            for destination in removals where manager.fileExists(atPath: destination.path) {
                try manager.removeItem(at: destination)
                try removeEmptyParents(startingAt: destination.deletingLastPathComponent())
            }
            for entry in pending {
                try manager.createDirectory(at: entry.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try entry.data.write(to: entry.destination, options: .atomic)
            }
        } catch {
            throw EditorSessionFolderError.diskFull
        }
    }

    func remove() throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return
        }
    }

    func removeWithRetry() async throws {
        for delay in [50, 100, 200, 400, 800] {
            do {
                try remove()
                return
            } catch {
                try await Task.sleep(for: .milliseconds(delay))
            }
        }
        try remove()
    }

    private func validatedDestination(_ path: String) throws -> URL {
        guard EditorSessionPath.isValid(path) else { throw EditorSessionFolderError.invalidData }
        let target = url.appendingPathComponent(path).standardizedFileURL
        #if os(Windows)
        guard target.path.utf16.count < 259 else { throw EditorSessionFolderError.invalidData }
        #endif
        guard target.pathComponents.starts(with: url.pathComponents),
              url.resolvingSymlinksInPath().standardizedFileURL == url.standardizedFileURL else {
            throw EditorSessionFolderError.invalidData
        }
        var current = url
        for component in path.split(separator: "/") {
            current.appendPathComponent(String(component))
            if (try? current.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
                || current.resolvingSymlinksInPath().standardizedFileURL.path != current.standardizedFileURL.path {
                throw EditorSessionFolderError.invalidData
            }
        }
        return target
    }

    private func removeEmptyParents(startingAt parent: URL) throws {
        let manager = FileManager.default
        var current = parent.standardizedFileURL
        while current.pathComponents.count > url.pathComponents.count,
              try manager.contentsOfDirectory(atPath: current.path).isEmpty {
            try manager.removeItem(at: current)
            current.deleteLastPathComponent()
        }
    }

    private static func isOwnedName(_ name: String) -> Bool {
        let id = name.hasPrefix(".pending-") ? name.split(separator: "-").last.map(String.init) ?? "" : name
        return id.utf8.count == 8 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func isLive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        #if os(Windows)
        guard let process = OpenProcess(DWORD(SYNCHRONIZE), false, DWORD(pid)) else {
            return GetLastError() == DWORD(ERROR_ACCESS_DENIED)
        }
        defer { _ = CloseHandle(process) }
        return WaitForSingleObject(process, 0) != WAIT_OBJECT_0
        #elseif canImport(Darwin)
        return kill(pid, 0) == 0 || errno == EPERM
        #else
        return pid == ProcessInfo.processInfo.processIdentifier
        #endif
    }
}

enum EditorSessionFolderError: Error, Equatable, Sendable {
    case invalidData
    case diskFull
}
