import Foundation
import Yams

enum EditorSessionSnapshotError: Error, Equatable, Sendable {
    case unsupportedProject
    case limitsExceeded
    case invalidProject
    case unreadable(String)
}

struct EditorSessionSnapshot: Equatable, Sendable {
    let project: EditorSessionProject
    let skippedFileCount: Int

    static func read(from root: URL) throws -> Self {
        let projectRoot = root.standardizedFileURL.resolvingSymlinksInPath()
        let properties: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        let metadataPath = ProjectSystemPath.metadataFile
        let metadataURL = projectRoot.appendingPathComponent(metadataPath)
        let metadata = try readFile(at: metadataURL, path: metadataPath, under: projectRoot, limit: EditorSessionAssembler.fileLimit)
        guard let localProject = try? ProjectSystem.loadProject(from: metadata) else {
            throw EditorSessionSnapshotError.invalidProject
        }
        let startupScene = localProject.preferredEditorScene ?? SceneDocumentFormat.defaultScenePath
        guard localProject.build.system.isAdaScript,
              localProject.buildTargets.allSatisfy({ $0.build.system.isAdaScript }),
              localProject.runtime.entry.view == nil,
              (localProject.paths.sources ?? "Sources") == "Sources",
              (localProject.paths.assets ?? "Assets") == "Assets",
              localProject.paths.resourceRoots.allSatisfy({ $0 == "Assets" }),
              EditorSessionPath.isValid(startupScene), startupScene.lowercased().hasSuffix(".ascn") else {
            throw EditorSessionSnapshotError.unsupportedProject
        }

        let title = [localProject.project.displayName, localProject.project.name, projectRoot.lastPathComponent]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? "Ada Studio"
        guard title.utf8.count <= 240 else { throw EditorSessionSnapshotError.limitsExceeded }
        var files = [metadataPath: try portableMetadata(localProject, startupScene: startupScene)]
        var total = files.values.reduce(0) { $0 + $1.count }
        var skipped = 0

        guard let entries = FileManager.default.enumerator(at: projectRoot, includingPropertiesForKeys: Array(properties)) else {
            throw EditorSessionSnapshotError.unreadable(".")
        }
        let rootDepth = projectRoot.pathComponents.count
        for case let url as URL in entries {
            let canonical = url.resolvingSymlinksInPath().standardizedFileURL
            let values = try url.resourceValues(forKeys: properties)
            if values.isSymbolicLink == true || !isContained(canonical, in: projectRoot) {
                entries.skipDescendants()
                skipped += 1
                continue
            }
            if values.isDirectory == true { continue }
            let path = canonical.pathComponents.dropFirst(rootDepth).joined(separator: "/")
            if path == metadataPath { continue }
            guard values.isRegularFile == true, includes(path, metadata: localProject) else {
                skipped += 1
                continue
            }
            guard files.count < EditorSessionAssembler.countLimit else {
                throw EditorSessionSnapshotError.limitsExceeded
            }
            let limit = path.hasPrefix("Sources/") ? 512 * 1024 : EditorSessionAssembler.fileLimit
            let bytes = try readFile(at: canonical, path: path, under: projectRoot, limit: limit)
            let data = path.lowercased().hasSuffix(".ascn") ? try portableScene(bytes) : bytes
            total += data.count
            guard data.count <= limit, total <= EditorSessionAssembler.projectLimit else {
                throw EditorSessionSnapshotError.limitsExceeded
            }
            files[path] = data
        }
        guard files[startupScene] != nil, files.keys.contains(where: { $0.hasPrefix("Sources/") }),
              EditorSessionPath.hasDistinctFiles(files.keys) else {
            throw EditorSessionSnapshotError.invalidProject
        }
        return Self(project: EditorSessionProject(title: title, files: files), skippedFileCount: skipped)
    }

    private static func includes(_ path: String, metadata: AdaProject) -> Bool {
        let folded = path.lowercased()
        if folded.hasPrefix("docs/attachments/") {
            return false
        }
        let components = folded.split(separator: "/")
        let generated = [metadata.paths.build, metadata.paths.generated]
            .compactMap { $0?.split(separator: "/").joined(separator: "/").lowercased() }
        guard !components.contains(where: { [".git", ".build", ".builds", ".swiftpm", "deriveddata"].contains($0) }),
              !generated.contains(where: { folded == $0 || folded.hasPrefix($0 + "/") }) else {
            return false
        }
        return EditorSessionPath.isValid(path)
    }

    private static func isContained(_ url: URL, in root: URL) -> Bool {
        let expected = root.standardizedFileURL.pathComponents
        let actual = url.standardizedFileURL.pathComponents
        return actual.count > expected.count && actual.starts(with: expected)
    }

    private static func readFile(at url: URL, path: String, under root: URL, limit: Int) throws -> Data {
        guard url.standardizedFileURL.path == url.resolvingSymlinksInPath().standardizedFileURL.path,
              isContained(url, in: root) else {
            throw EditorSessionSnapshotError.invalidProject
        }
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw EditorSessionSnapshotError.invalidProject
            }
            guard let size = values.fileSize, size <= limit else {
                throw EditorSessionSnapshotError.limitsExceeded
            }
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let bytes = try file.read(upToCount: limit + 1) ?? Data()
            guard bytes.count <= limit else { throw EditorSessionSnapshotError.limitsExceeded }
            guard bytes.count == size else { throw EditorSessionSnapshotError.unreadable(path) }
            return bytes
        } catch let error as EditorSessionSnapshotError {
            throw error
        } catch {
            throw EditorSessionSnapshotError.unreadable(path)
        }
    }

    private static func portableMetadata(_ localProject: AdaProject, startupScene: String) throws -> Data {
        let data = try JSONEncoder().encode(localProject)
        let original = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        var clean: [String: Any] = [
            "schemaVersion": localProject.schemaVersion,
            "project": original?["project"] ?? [:],
            "build": ["system": "adascript"],
            "paths": ["sources": "Sources", "assets": "Assets", "resourceRoots": ["Assets"], "run": [:]],
            "runtime": ["entry": ["scene": startupScene]],
            "editor": [:],
            "run": [:],
            "ai": [:]
        ]
        clean["engine"] = original?["engine"]
        clean["inputActions"] = original?["inputActions"]
        return try JSONSerialization.data(withJSONObject: clean, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    private static func portableScene(_ data: Data) throws -> Data {
        guard let text = String(data: data, encoding: .utf8),
              var document = try Yams.load(yaml: text) as? [String: Any] else {
            throw EditorSessionSnapshotError.invalidProject
        }
        guard document.removeValue(forKey: "editor") != nil else {
            return data
        }
        return Data(try Yams.dump(object: document, sortKeys: false).utf8)
    }
}
