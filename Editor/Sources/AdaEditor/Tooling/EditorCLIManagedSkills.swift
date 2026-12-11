#if os(macOS) || os(Windows) || os(Linux)
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

enum EditorCLIManagedSkills {
    private static let receipt = ".ada-studio-skill.json"
    private static let enabledFile = "SKILL.md"
    private static let disabledFile = ".ada-disabled-skill"

    static func update(
        _ operation: String,
        named id: String?,
        for client: EditorCLIAgentSetup.Client,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws {
        let manager = FileManager.default
        let root = client.skillsRoot(home: home.resolvingSymlinksInPath()).standardizedFileURL
        let parent = root.deletingLastPathComponent()
        guard parent.resolvingSymlinksInPath().path == parent.path,
              root.resolvingSymlinksInPath().path == root.path else {
            throw EditorCLIError.environment("The client skill directory resolves through a symbolic link.")
        }
        let skills = EditorAgentSkillStore.bundledSkills()
        let installed = try installedIDs(in: root)
        let ids: [String]
        switch operation {
        case "install":
            ids = id.map { [$0] } ?? skills.map(\.id)
        case "refresh", "sync":
            guard operation != "sync" || id == nil else { throw EditorCLIError.argument("'skill sync' updates all managed skills.") }
            ids = id.map { [$0] } ?? installed
        case "enable", "disable", "uninstall":
            guard let id else { throw EditorCLIError.argument("Specify the skill ID.") }
            ids = [id]
        default:
            throw EditorCLIError.argument("Use 'skill install|refresh|sync|enable|disable|uninstall'.")
        }
        for name in ids {
            guard name.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$"#, options: .regularExpression) != nil else {
                throw EditorCLIError.argument("Invalid skill ID.")
            }
            let destination = root.appendingPathComponent(name, isDirectory: true)
            guard destination.resolvingSymlinksInPath().path == destination.path else {
                throw EditorCLIError.project("Skill '\(name)' resolves through a symbolic link.")
            }
            let exists = manager.fileExists(atPath: destination.path)
            if exists {
                try verify(destination, id: name)
            } else if operation != "install" {
                throw EditorCLIError.project("Skill '\(name)' has no managed installation.")
            }
            switch operation {
            case "enable", "disable":
                let source = destination.appendingPathComponent(operation == "enable" ? disabledFile : enabledFile)
                let target = destination.appendingPathComponent(operation == "enable" ? enabledFile : disabledFile)
                if manager.fileExists(atPath: source.path) { try manager.moveItem(at: source, to: target) }
            case "uninstall":
                try manager.removeItem(at: destination)
            default:
                guard let skill = skills.first(where: { $0.id == name }) else {
                    throw EditorCLIError.argument("Unknown bundled skill '\(name)'.")
                }
                let source = URL(fileURLWithPath: skill.localPath).deletingLastPathComponent()
                let disabled = manager.fileExists(atPath: destination.appendingPathComponent(disabledFile).path)
                try publish(source, to: destination, in: root, isDisabled: disabled, replacing: exists)
            }
        }
    }

    private static func installedIDs(in root: URL) throws -> [String] {
        guard FileManager.default.fileExists(atPath: root.path) else {
            return []
        }
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent(receipt).path) }
            .map(\.lastPathComponent).sorted()
    }

    private static func verify(_ directory: URL, id: String) throws {
        let marker = directory.appendingPathComponent(receipt)
        guard let data = try? Data(contentsOf: marker),
              let installed = try? JSONDecoder().decode([String: String].self, from: data),
              try fingerprints(in: directory) == installed else {
            throw EditorCLIError.project("Skill '\(id)' is user-owned or locally modified.")
        }
    }

    private static func publish(_ source: URL, to destination: URL, in root: URL, isDisabled: Bool, replacing: Bool) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        let stage = root.appendingPathComponent(".ada-skill-" + UUID().uuidString)
        let backup = root.appendingPathComponent(".ada-skill-backup-" + UUID().uuidString)
        defer { try? manager.removeItem(at: stage) }
        try manager.copyItem(at: source, to: stage)
        let contents = try fingerprints(in: stage)
        if isDisabled {
            try manager.moveItem(at: stage.appendingPathComponent(enabledFile), to: stage.appendingPathComponent(disabledFile))
        }
        try JSONEncoder().encode(contents).write(to: stage.appendingPathComponent(receipt), options: .withoutOverwriting)
        if replacing { try manager.moveItem(at: destination, to: backup) }
        do {
            try manager.moveItem(at: stage, to: destination)
        } catch {
            if replacing { try manager.moveItem(at: backup, to: destination) }
            throw error
        }
        if replacing { try manager.removeItem(at: backup) }
    }

    private static func fingerprints(in directory: URL) throws -> [String: String] {
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey]
        guard let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys) else {
            throw EditorCLIError.project("Could not read the skill installation.")
        }
        let prefix = directory.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        var result: [String: String] = [:]
        for case let file as URL in files {
            let values = try file.resourceValues(forKeys: Set(keys))
            guard values.isSymbolicLink != true, values.isDirectory == true || values.isRegularFile == true else {
                throw EditorCLIError.project("Skill assets must be regular files and directories.")
            }
            guard values.isRegularFile == true else { continue }
            let path = file.resolvingSymlinksInPath().standardizedFileURL.path
            guard path.hasPrefix(prefix) else {
                throw EditorCLIError.project("Skill files must remain in their installation directory.")
            }
            var relative = String(path.dropFirst(prefix.count))
            if relative == receipt { continue }
            if relative == disabledFile { relative = enabledFile }
            let digest = SHA256.hash(data: try Data(contentsOf: file))
            guard result[relative] == nil else { throw EditorCLIError.project("Skill contains duplicate files.") }
            result[relative] = Data(digest).base64EncodedString()
        }
        return result
    }
}
#endif
