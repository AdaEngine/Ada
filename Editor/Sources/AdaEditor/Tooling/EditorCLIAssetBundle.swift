#if os(macOS) || os(Windows) || os(Linux)
import AdaStudioCore
import Foundation

enum EditorCLIAssetBundle {
    static let archiveLimit = StudioSnapshot.maximumBytes + 1024 * 1024
    private static let manifestPath = "ada-manifest.json"
    private static let maxFileSize = 16 * 1024 * 1024

    private struct Manifest: Codable {
        var format = 1
        var assets: [String]
        var dependencies: [String]
    }

    static func execute(_ invocation: EditorCLIInvocation, report: inout EditorCLIReport) throws {
        let operands = invocation.operands
        switch operands.first {
        case "inspect", "import":
            guard operands.count == 2, invocation.options["output"] == nil else {
                throw EditorCLIError.argument("Use 'assets inspect|import <bundle>'.")
            }
            let url = URL(fileURLWithPath: operands[1]).standardizedFileURL
            let (manifest, payload) = try load(url)
            report.entries = manifest.assets.map { ["path": $0, "kind": "asset"] }
                + manifest.dependencies.map { ["path": $0, "kind": "dependency"] }
            if operands.first == "import" {
                let root = try importAssets(payload, into: invocation.projectURL)
                report.details["assetRoot"] = root.path
            }
        case "export":
            guard let output = invocation.options["output"], operands.count > 1 else {
                throw EditorCLIError.argument("Use 'assets export <asset-relative-path> [...] --output <bundle>'.")
            }
            let root = try assetRoot(for: invocation.projectURL)
            let url = URL(fileURLWithPath: output).standardizedFileURL
            try export(Array(operands.dropFirst()), from: root, to: url)
            report.artifacts = [url.path]
        default:
            throw EditorCLIError.argument("Use 'assets inspect|export|import'.")
        }
    }

    static func importAssets(_ bundle: URL, into project: URL) throws {
        let (_, payload) = try load(bundle)
        _ = try importAssets(payload, into: project)
    }

    private static func importAssets(_ files: [StudioFile], into project: URL) throws -> URL {
        let root = try assetRoot(for: project)
        try importFiles(files, at: root)
        return root
    }

    static func exportProject(at root: URL, to output: URL) throws {
        let project = try ProjectSystem.validateProjectLayout(at: root)
        let manager = FileManager.default
        let root = root.resolvingSymlinksInPath().standardizedFileURL
        let metadata = try regularData(at: ProjectSystem.metadataURL(forProjectAt: root), limit: 256 * 1024)
        var files: [StudioFile] = [.init(path: ".ada/project.json", data: metadata)]
        var size = metadata.count
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let paths = manager.enumerator(at: root, includingPropertiesForKeys: keys, options: .skipsHiddenFiles) else {
            throw EditorCLIError.project("Could not read the project directory.")
        }
        for case let file as URL in paths {
            let canonical = file.resolvingSymlinksInPath().standardizedFileURL
            guard canonical.path.hasPrefix(root.path + "/") else {
                paths.skipDescendants()
                continue
            }
            let relative = String(canonical.path.dropFirst(root.path.count + 1))
            if relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) {
                paths.skipDescendants()
                continue
            }
            let values = try file.resourceValues(forKeys: Set(keys))
            if values.isSymbolicLink == true {
                paths.skipDescendants()
                continue
            }
            if values.isRegularFile != true { continue }
            guard StudioSnapshot.validPath(relative) else {
                if ["Assets/", "Sources/", "Tests/", "Tools/"].contains(where: { relative.hasPrefix($0) }) {
                    throw EditorCLIError.project("The portable project format does not support \(relative).")
                }
                continue
            }
            let data = try regularData(at: file, limit: maxFileSize)
            size += data.count
            guard files.count < StudioSnapshot.maximumFiles, size <= StudioSnapshot.maximumBytes else {
                throw EditorCLIError.project("The portable project archive is too large.")
            }
            files.append(.init(path: relative, data: data))
        }
        let snapshot = StudioSnapshot(title: project.project.displayName ?? project.project.name ?? root.lastPathComponent, files: files)
        try StudioArchive.encode(snapshot.exportFiles()).write(to: output, options: .withoutOverwriting)
    }

    static func importProject(_ archive: URL, to root: URL) throws {
        let manager = FileManager.default
        guard !manager.fileExists(atPath: root.path) else { throw EditorCLIError.project("The destination project directory already exists.") }
        let data = try regularData(at: archive, limit: archiveLimit)
        let files = try StudioArchive.decode(
            data,
            maximumBytes: StudioSnapshot.maximumBytes,
            maximumFileBytes: maxFileSize,
            maximumFiles: StudioSnapshot.maximumFiles,
            regularFilesOnly: true,
            permits: StudioSnapshot.validPath
        )
        let snapshot = try StudioSnapshot(title: root.lastPathComponent, files: files).importedCopy()
        let stage = root.deletingLastPathComponent().appendingPathComponent(".ada-project-import-" + UUID().uuidString)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: stage) }
        for file in snapshot.files {
            let path = stage.appendingPathComponent(file.path)
            try manager.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
            try file.data.write(to: path, options: .withoutOverwriting)
        }
        _ = try ProjectSystem.validateProjectLayout(at: stage)
        try manager.moveItem(at: stage, to: root)
    }

    private static func assetRoot(for projectURL: URL) throws -> URL {
        let project = try ProjectSystem.validateProjectLayout(at: projectURL)
        let root = projectURL.resolvingSymlinksInPath().standardizedFileURL
        let assets = root.appendingPathComponent(project.paths.assets ?? "Assets", isDirectory: true).standardizedFileURL
        guard assets != root, assets.pathComponents.starts(with: root.pathComponents), assets.resolvingSymlinksInPath().path == assets.path else {
            throw EditorCLIError.project("The project asset directory must be inside the project.")
        }
        return assets
    }

    private static func valid(_ name: String) -> Bool {
        !name.split(separator: "/").contains(where: { $0.hasPrefix(".") || $0.hasSuffix(".") })
            && StudioSnapshot.validPath("Assets/" + name)
    }

    private static func load(_ bundle: URL) throws -> (Manifest, [StudioFile]) {
        let archive = try regularData(at: bundle, limit: archiveLimit)
        let files = try StudioArchive.decode(
            archive,
            maximumBytes: StudioSnapshot.maximumBytes,
            maximumFileBytes: maxFileSize,
            maximumFiles: StudioSnapshot.maximumFiles,
            regularFilesOnly: true,
            permits: { $0 == manifestPath || ($0.hasPrefix("Assets/") && valid(String($0.dropFirst(7)))) }
        )
        guard let entry = files.first(where: { $0.path == manifestPath }) else {
            throw EditorCLIError.project("Missing Ada asset bundle manifest.")
        }
        let manifest = try JSONDecoder().decode(Manifest.self, from: entry.data)
        let payload = files.filter { $0.path != manifestPath }.map { StudioFile(path: String($0.path.dropFirst(7)), data: $0.data) }
        let names = manifest.assets + manifest.dependencies
        guard manifest.format == 1, !manifest.assets.isEmpty, Set(names).count == names.count, Set(names) == Set(payload.map(\.path)) else {
            throw EditorCLIError.project("This Ada asset bundle has unsupported or mismatched entries.")
        }
        let required = try Set(payload.filter { isGLTF($0.path) }.flatMap { try glTFDependencies($0.data, scene: $0.path) })
        guard required.isSubset(of: Set(names)) else { throw EditorCLIError.project("The bundle omits a glTF dependency.") }
        return (manifest, payload)
    }

    private static func export(_ selected: [String], from root: URL, to output: URL) throws {
        let names = Array(Set(selected)).sorted()
        var dependencies: Set<String> = []
        var files: [StudioFile] = []
        var total = 0
        for name in names {
            let data = try readAsset(name, from: root)
            total += data.count
            guard total <= StudioSnapshot.maximumBytes else { throw EditorCLIError.project("The bundle is too large.") }
            files.append(.init(path: "Assets/" + name, data: data))
            if isGLTF(name) {
                dependencies.formUnion(try glTFDependencies(data, scene: name))
            }
        }
        dependencies.subtract(names)
        for dependency in dependencies.sorted() {
            let data = try readAsset(dependency, from: root)
            total += data.count
            guard total <= StudioSnapshot.maximumBytes else { throw EditorCLIError.project("The bundle is too large.") }
            files.append(.init(path: "Assets/" + dependency, data: data))
        }
        let manifest = Manifest(assets: names, dependencies: dependencies.sorted())
        files.append(.init(path: manifestPath, data: try JSONEncoder().encode(manifest)))
        guard files.count <= StudioSnapshot.maximumFiles,
              Set((names + dependencies.sorted()).map { $0.lowercased() }).count == files.count - 1 else {
            throw EditorCLIError.project("The bundle contains duplicate paths or too many files.")
        }
        try StudioArchive.encode(files).write(to: output, options: .withoutOverwriting)
    }

    private static func readAsset(_ name: String, from root: URL) throws -> Data {
        guard valid(name) else { throw EditorCLIError.argument("Unsupported asset path '\(name)'. Specify a path relative to the asset directory.") }
        let path = root.appendingPathComponent(name).standardizedFileURL
        guard path.resolvingSymlinksInPath().path == path.path else {
            throw EditorCLIError.project("The asset resolves through a symbolic link.")
        }
        return try regularData(at: path, limit: maxFileSize)
    }

    private static func regularData(at path: URL, limit: Int) throws -> Data {
        let attributes = try path.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard attributes.isRegularFile == true, attributes.isSymbolicLink != true, let size = attributes.fileSize, size <= limit else {
            throw EditorCLIError.project("Unsupported file or size limit exceeded: \(path.lastPathComponent).")
        }
        let data = try Data(contentsOf: path)
        guard data.count <= limit else { throw EditorCLIError.project("File size limit exceeded: \(path.lastPathComponent).") }
        return data
    }

    private static func isGLTF(_ path: String) -> Bool {
        URL(fileURLWithPath: path).pathExtension.lowercased() == "gltf"
    }

    private static func glTFDependencies(_ data: Data, scene: String) throws -> [String] {
        guard let document = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw EditorCLIError.project("Malformed glTF: \(scene).")
        }
        let entries = (document["buffers"] as? [[String: Any]] ?? []) + (document["images"] as? [[String: Any]] ?? [])
        let components = scene.split(separator: "/").dropLast()
        return try entries.compactMap { entry in
            guard let uri = entry["uri"] as? String, !uri.hasPrefix("data:") else {
                return nil
            }
            guard let name = uri.removingPercentEncoding, valid(name) else {
                throw EditorCLIError.project("Unsupported external dependency '\(uri)' in \(scene).")
            }
            return (components.map(String.init) + [name]).joined(separator: "/")
        }
    }

    private static func importFiles(_ files: [StudioFile], at root: URL) throws {
        let manager = FileManager.default
        for file in files {
            let path = root.appendingPathComponent(file.path).standardizedFileURL
            guard path.resolvingSymlinksInPath().path == path.path,
                  (try? manager.attributesOfItem(atPath: path.path)) == nil else {
                throw EditorCLIError.project("Asset already exists or resolves through a symbolic link: \(file.path).")
            }
        }
        let stage = root.deletingLastPathComponent().appendingPathComponent(".ada-assets-" + UUID().uuidString)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: stage) }
        var moves: [(source: URL, destination: URL)] = []
        for file in files {
            let source = stage.appendingPathComponent(file.path)
            try manager.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
            try file.data.write(to: source, options: .withoutOverwriting)
            moves.append((source, root.appendingPathComponent(file.path)))
        }
        var moved: [(source: URL, destination: URL)] = []
        do {
            for entry in moves {
                try manager.createDirectory(at: entry.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try manager.moveItem(at: entry.source, to: entry.destination)
                moved.append(entry)
            }
        } catch {
            for entry in moved.reversed() { try manager.moveItem(at: entry.destination, to: entry.source) }
            throw error
        }
    }
}
#endif
