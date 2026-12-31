import AdaScriptCompilerCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

/// Local paths never enter the manifest, a panel binding or a VM event.
struct EditorSystemGrant: Codable, Sendable {
    struct Selection: Codable, Sendable {
        let path: String
        let identity: String
        #if os(macOS)
        var bookmark: Data?
        #endif

        init(_ url: URL, program: Bool, folder: Bool) throws {
            let selected = url.standardizedFileURL
            guard selected.isFileURL, selected.pathComponents == selected.resolvingSymlinksInPath().standardizedFileURL.pathComponents else {
                throw Failure.unavailable
            }
            let attributes = try selected.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey])
            guard attributes.isSymbolicLink != true, folder ? attributes.isDirectory == true : attributes.isRegularFile == true else {
                throw Failure.unavailable
            }
            path = selected.path
            if program {
                #if os(Windows)
                guard selected.pathExtension.lowercased() == "exe" else { throw Failure.unavailable }
                #else
                guard FileManager.default.isExecutableFile(atPath: path) else { throw Failure.unavailable }
                #endif
                identity = try EditorSystemGrant.digestProgram(selected)
            } else {
                identity = try EditorSystemGrant.fileIdentity(selected)
            }
            #if os(macOS)
            bookmark = try selected.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            #endif
        }

        func resolve() throws -> URL {
            #if os(macOS)
            guard let bookmark else { throw Failure.unavailable }
            var stale = false
            let url = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
            guard !stale, url.standardizedFileURL.path == path else { throw Failure.unavailable }
            return url
            #else
            return URL(fileURLWithPath: path)
            #endif
        }
    }

    typealias Failure = EditorStudioPluginManifest.Failure
    let generation: UUID
    let revision: String
    let project: String
    let projectIdentity: String
    let selections: [String: Selection]

    static var duplicate: String { "Another plugin already uses this ID. Remove the conflicting package before enabling." }

    static func hasSignedPackage(_ id: String) -> Bool {
        #if os(Windows) || os(Linux)
        guard EditorStudioExtensionManifest.validID(id) else {
            return false
        }
        let root = EditorStudioExtensionStore.shared.root
        return FileManager.default.fileExists(atPath: root.appendingPathComponent(id).appendingPathComponent("active.json").path)
        #else
        return false
        #endif
    }

    static func hasProjectPackage(_ id: String, in project: URL) -> Bool {
        let directory = project.appendingPathComponent("Tools", isDirectory: true).appendingPathComponent(id, isDirectory: true)
        return FileManager.default.fileExists(atPath: directory.appendingPathComponent(EditorStudioPluginManifest.filename).path)
    }

    /// Compare just the reviewed manifest and source bytes. Never recompile
    /// unrelated project tools on the UI thread for a system call.
    @concurrent static func matchesSource(project: URL, folder: URL, revision: String, overrides: [String: String]) async -> Bool {
        let directory = folder.appendingPathComponent(EditorStudioPluginManifest.sourceDirectory, isDirectory: true)
        guard directory.resolvingSymlinksInPath().standardizedFileURL.path == directory.standardizedFileURL.path else {
            return false
        }
        do {
            let manifest = folder.appendingPathComponent(EditorStudioPluginManifest.filename)
            var current = try EditorStudioPluginManifest.readFile(manifest).base64EncodedString()
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey], options: .skipsHiddenFiles)
            let sources = files.filter { ["ui", "ada"].contains($0.pathExtension.lowercased()) }
            guard (1...11).contains(sources.count) else {
                return false
            }
            for file in sources.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                try Task.checkCancellation()
                let path = String(file.path.dropFirst(folder.path.count + 1))
                let relative = String(file.path.dropFirst(project.path.count + 1))
                guard EditorStudioPluginManifest.sourceLayout(of: path) == .sources,
                      try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
                    return false
                }
                let data = try overrides[relative].map { Data($0.utf8) } ?? EditorStudioPluginManifest.readFile(file)
                guard data.count <= EditorStudioPluginManifest.fileLimit else {
                    return false
                }
                current += "|" + path + "|" + data.base64EncodedString()
            }
            return current == revision
        } catch { return false }
    }

    static func fileIdentity(_ url: URL) throws -> String {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType != .typeSymbolicLink else { throw Failure.unavailable }
        let volume = (attributes[.systemNumber] as? UInt64).map(String.init) ?? ""
        let item = (attributes[.systemFileNumber] as? UInt64).map(String.init)
        #if os(Linux)
        // swift-corelibs-foundation maps creationDate to ctime. Directory
        // changes (including the plugin's own staged writes) update ctime.
        guard let item, !volume.isEmpty else { throw Failure.unavailable }
        return [url.standardizedFileURL.path, volume, item].joined(separator: "|")
        #else
        let created = (attributes[.creationDate] as? Date)?.timeIntervalSince1970
        guard item != nil || created != nil else { throw Failure.unavailable }
        return [url.standardizedFileURL.path, volume, item ?? "", created.map { String($0) } ?? ""].joined(separator: "|")
        #endif
    }

    static func digestProgram(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        var size = 0
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            size += chunk.count
            guard size <= 512 * 1_048_576 else { throw Failure.unavailable }
            digest.update(data: chunk)
        }
        guard size > 0 else { throw Failure.unavailable }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func selection(_ url: URL, for slot: String, in manifest: EditorSystemManifest) throws -> Selection {
        let folder = manifest.roots?.contains { $0.id == slot && $0.kind == .folder } == true
        let program = manifest.programs?.contains { $0.id == slot && $0.file == nil } == true
        guard manifest.selections.contains(slot) else { throw Failure.unavailable }
        return try Selection(url, program: program, folder: folder)
    }

    static func make(project: URL, revision: String, selections: [String: Selection]) throws -> Self {
        try .init(generation: UUID(), revision: revision, project: project.path, projectIdentity: fileIdentity(project), selections: selections)
    }

    func valid(for manifest: EditorSystemManifest, project url: URL, revision expected: String, programs: Bool) -> Bool {
        guard project == url.path, revision == expected, projectIdentity == (try? Self.fileIdentity(url)),
              Set(selections.keys) == manifest.selections else {
            return false
        }
        for (slot, selection) in selections {
            guard let location = try? selection.resolve() else {
                return false
            }
            #if os(macOS)
            let scoped = location.startAccessingSecurityScopedResource()
            defer { if scoped { location.stopAccessingSecurityScopedResource() } }
            #endif
            if manifest.programs?.contains(where: { $0.id == slot }) == true {
                if programs, (try? Self.digestProgram(location)) != selection.identity {
                    return false
                }
            } else if (try? Self.fileIdentity(location)) != selection.identity {
                return false
            }
        }
        return true
    }
}
