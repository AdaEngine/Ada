import Foundation

/// Managed project data is separate from replaceable plugin sources and survives uninstall.
struct EditorStudioPluginStorage: Sendable {
    let directory: URL
    private let legacy: URL?

    init(project: URL, plugin: String) throws {
        let allowed = "abcdefghijklmnopqrstuvwxyz0123456789.-"
        guard plugin.utf8.count <= 64, plugin.first.map({ $0 >= "a" && $0 <= "z" }) == true,
              plugin.allSatisfy(allowed.contains) else { throw CocoaError(.fileReadInvalidFileName) }
        let project = project.resolvingSymlinksInPath().standardizedFileURL
        directory = project.appendingPathComponent(".ada-plugin-data", isDirectory: true).appendingPathComponent(plugin, isDirectory: true)
        legacy = plugin == EditorStudioPluginManifest.assetLibraryID ? project.appendingPathComponent(".ada-external-assets", isDirectory: true) : nil
    }

    func adoptLegacyLibraryIfNeeded() throws {
        guard let legacy, try Self.existsDirectory(legacy) else {
            return
        }
        guard try !Self.existsDirectory(directory) else { throw CocoaError(.fileWriteFileExists) }
        let parent = directory.deletingLastPathComponent()
        _ = try Self.existsDirectory(parent)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: legacy, to: directory)
    }

    func dataDirectory(legacyCompatible: Bool) throws -> URL {
        if try Self.existsDirectory(directory) {
            return directory
        }
        if legacyCompatible, let legacy {
            _ = try Self.existsDirectory(legacy)
            return legacy
        }
        return directory
    }

    private static func existsDirectory(_ url: URL) throws -> Bool {
        let manager = FileManager.default
        let parent = url.deletingLastPathComponent()
        guard parent.resolvingSymlinksInPath().pathComponents == parent.pathComponents,
              url.resolvingSymlinksInPath().pathComponents == url.pathComponents,
              (try? manager.destinationOfSymbolicLink(atPath: url.path)) == nil else { throw CocoaError(.fileReadNoPermission) }
        guard manager.fileExists(atPath: url.path) else {
            return false
        }
        guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw CocoaError(.fileReadNoPermission) }
        return true
    }
}
