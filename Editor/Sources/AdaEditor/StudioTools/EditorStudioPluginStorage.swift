import Foundation

/// Managed project data is separate from replaceable plugin sources and survives uninstall.
struct EditorStudioPluginStorage: Sendable {
    let directory: URL
    private let project: URL

    init(project: URL, plugin: String) throws {
        let allowed = "abcdefghijklmnopqrstuvwxyz0123456789.-"
        guard plugin.utf8.count <= 64, plugin.first.map({ $0 >= "a" && $0 <= "z" }) == true,
              plugin.allSatisfy(allowed.contains) else { throw CocoaError(.fileReadInvalidFileName) }
        self.project = project.resolvingSymlinksInPath().standardizedFileURL
        directory = self.project.appendingPathComponent(".ada-plugin-data", isDirectory: true).appendingPathComponent(plugin, isDirectory: true)
    }

    func adoptLegacyCollection(_ name: String?) throws {
        guard let name else {
            return
        }
        guard name.hasPrefix(".ada-"), name != ".ada-plugin-data", (6...48).contains(name.utf8.count),
              name.dropFirst().allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }) else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let legacy = project.appendingPathComponent(name, isDirectory: true)
        guard try Self.existsDirectory(legacy), try !Self.existsDirectory(directory) else {
            return
        }
        let files = try FileManager.default.contentsOfDirectory(at: legacy, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard files.count <= 6_001, files.contains(where: { $0.lastPathComponent == "listings.json" }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for file in files {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            let filename = file.lastPathComponent
            let parts = filename.split(separator: ".", maxSplits: 1)
            let attachment = parts.count == 2 && UUID(uuidString: String(parts[0])) != nil
                && ["glb", "cover", "preview-v1.png", "removing"].contains(parts[1])
            guard values.isRegularFile == true, values.isSymbolicLink != true,
                  filename == "listings.json" || attachment else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        let parent = directory.deletingLastPathComponent()
        _ = try Self.existsDirectory(parent)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: legacy, to: directory)
    }

    static func legacyCollection(for view: String) -> String {
        ".ada-" + view.map { $0.isUppercase ? "-" + $0.lowercased() : String($0) }.joined()
    }

    func dataDirectory() throws -> URL {
        _ = try Self.existsDirectory(directory)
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
