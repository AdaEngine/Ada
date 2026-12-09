import Foundation

/// Reads and writes the tweak files of one project. Never follows symbolic links.
struct EditorTweakStore: Sendable {
    struct File: Equatable, Sendable, Identifiable {
        var name: String
        var group: EditorTweakGroup?
        var problem: EditorTweakProblem?

        var id: String { name }
    }

    static let directoryName = "Tweaks"
    static let fileExtension = "tweak"

    let projectURL: URL

    var directoryURL: URL { projectURL.appendingPathComponent(Self.directoryName, isDirectory: true) }

    /// Every tweak file in name order. A file that cannot be used is listed with its problem and left as it is.
    func load() -> [File] {
        guard !Self.isSymbolicLink(directoryURL),
            let contents = try? FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)
        else {
            return []
        }
        let names = contents.filter { $0.pathExtension == Self.fileExtension }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
        return names.enumerated().map { index, name in
            guard index < EditorTweakLimits.groups else {
                return File(name: name, problem: Self.groupLimit)
            }
            do {
                return File(name: name, group: try read(name: name))
            } catch let problem as EditorTweakProblem {
                return File(name: name, problem: problem)
            } catch {
                return File(name: name, problem: EditorTweakProblem("The tweak file could not be read."))
            }
        }
    }

    /// The file a group named like this is written to. Rejects bad names, links and a group over the limit.
    @discardableResult
    func checkDestination(name: String) throws -> URL {
        let url = try fileURL(name: name)
        if Self.isSymbolicLink(directoryURL) || Self.isSymbolicLink(url) {
            throw EditorTweakProblem("Tweak files cannot be symbolic links.")
        }
        if !FileManager.default.fileExists(atPath: url.path), load().count >= EditorTweakLimits.groups {
            throw Self.groupLimit
        }
        return url
    }

    /// Creates or replaces one group. An existing file that cannot be read is never overwritten.
    func save(_ group: EditorTweakGroup, name: String) throws {
        let url = try checkDestination(name: name)
        try group.validate()
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try read(name: name)
        }
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try Data(try group.encodedYAML().utf8).write(to: url, options: .atomic)
    }

    func remove(name: String) throws {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\\"), !Self.isSymbolicLink(directoryURL) else {
            throw EditorTweakProblem("Tweak files cannot be symbolic links.")
        }
        try FileManager.default.removeItem(at: directoryURL.appendingPathComponent("\(name).\(Self.fileExtension)"))
    }

    private static var groupLimit: EditorTweakProblem {
        EditorTweakProblem("A project can have \(EditorTweakLimits.groups) tweak groups.")
    }

    private static func isSymbolicLink(_ url: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.type] as? FileAttributeType == .typeSymbolicLink
    }

    private func fileURL(name: String) throws -> URL {
        guard name.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil else {
            throw EditorTweakProblem("A tweak file name may use letters, digits, hyphens and underscores.")
        }
        return directoryURL.appendingPathComponent("\(name).\(Self.fileExtension)")
    }

    private func read(name: String) throws -> EditorTweakGroup {
        let url = try fileURL(name: name)
        guard !Self.isSymbolicLink(url) else {
            throw EditorTweakProblem("Tweak files cannot be symbolic links.")
        }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= EditorTweakLimits.fileBytes else {
            throw EditorTweakProblem("The tweak file is too large.")
        }
        return try EditorTweakGroup.parse(String(contentsOf: url, encoding: .utf8))
    }
}
