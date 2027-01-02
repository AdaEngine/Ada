import AdaScriptCompilerCore
import Foundation

struct EditorStudioToolDefinition {
    let schema: AdaScriptToolSchema
    let sources: [AdaScriptCompilerSource]
    let directory: URL
    let manifest: EditorStudioPluginManifest?
    let manifestRevision: String
    var studioVersion: AdaScriptVersion? = EditorAdaScriptStudioHost.version

    var signature: String {
        let release = studioVersion?.description ?? "unknown"
        return manifestRevision + "\n" + release + "\n" + sources.map { $0.path + "\n" + $0.source }.joined(separator: "\n")
    }
}

enum EditorStudioToolDiscovery {
    static func discover(
        at projectURL: URL,
        overrides: [String: String] = [:],
        studioVersion: AdaScriptVersion? = EditorAdaScriptStudioHost.version
    ) throws -> [EditorStudioToolDefinition] {
        let root = projectURL.resolvingSymlinksInPath().standardizedFileURL
        let tools = root.appendingPathComponent("Tools", isDirectory: true)
        guard FileManager.default.fileExists(atPath: tools.path) else {
            return []
        }
        guard tools.resolvingSymlinksInPath() == tools else { throw Failure("Tools must be a project-local directory.") }
        return try EditorStudioPluginInstaller.withDirectoryLock(in: tools) {
            try discoverLocked(at: root, in: tools, overrides: overrides, studioVersion: studioVersion)
        }
    }

    static func discoverLocked(
        at root: URL,
        in tools: URL,
        overrides: [String: String] = [:],
        studioVersion: AdaScriptVersion? = EditorAdaScriptStudioHost.version
    ) throws -> [EditorStudioToolDefinition] {
        try EditorStudioPluginInstaller.recoverInterruptedUpdates(in: tools)
        let folders = try FileManager.default.contentsOfDirectory(at: tools, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)
        var result: [EditorStudioToolDefinition] = []
        for entry in folders.sorted(by: { $0.path < $1.path }) {
            let folder = entry.standardizedFileURL
            let properties = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard properties.isDirectory == true, properties.isSymbolicLink != true else { continue }
            guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey], options: .skipsHiddenFiles) else { continue }
            var sources: [AdaScriptCompilerSource] = []
            var sourcePaths: [String] = []
            for case let file as URL in enumerator {
                if try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
                    enumerator.skipDescendants()
                    continue
                }
                let standardized = file.standardizedFileURL
                let kind = standardized.pathExtension.lowercased()
                guard ["ada", "ui"].contains(kind), standardized.path.hasPrefix(folder.path + "/") else { continue }
                let relative = String(standardized.path.dropFirst(root.path.count + 1))
                let local = String(standardized.path.dropFirst(folder.path.count + 1))
                sourcePaths.append(local)
                guard kind == "ada" else { continue }
                sources.append(.init(path: local, source: try overrides[relative] ?? String(contentsOf: file, encoding: .utf8)))
            }
            sources.sort { $0.path < $1.path }
            let manifestURL = folder.appendingPathComponent(EditorStudioPluginManifest.filename)
            let data = FileManager.default.fileExists(atPath: manifestURL.path) ? try EditorStudioPluginManifest.readFile(manifestURL) : nil
            let manifest = try data.map(EditorStudioPluginManifest.decode)
            let workbench = try manifest?.workbenchURL(in: folder)
            if workbench != nil || manifest?.system != nil {
                try manifest?.validatePackagePaths(sourcePaths + [EditorStudioPluginManifest.filename])
            }
            let layout = try workbench.map { try EditorStudioPluginManifest.readFile($0).base64EncodedString() }
            sources = try EditorAdaScriptStudioHost.select(sources, version: studioVersion)
            let schemas = try AdaScriptSchemaParser.parseTools(sources: sources)
            if let manifest, schemas.count != 1 || schemas.first?.id != manifest.id { throw EditorStudioPluginManifest.Failure.manifest }
            for schema in schemas {
                var revision = (data?.base64EncodedString() ?? "") + (layout.map { "|" + $0 } ?? "")
                if schema.apiVersion == 5 || manifest?.system != nil {
                    guard let system = manifest?.system, folder.lastPathComponent == schema.id else {
                        throw EditorStudioPluginManifest.Failure.manifest
                    }
                    try system.inspect(sources, schema: schema, studioVersion: studioVersion)
                    for path in sourcePaths.sorted() {
                        let url = folder.appendingPathComponent(path)
                        let relative = String(url.path.dropFirst(root.path.count + 1))
                        let bytes = try overrides[relative].map { Data($0.utf8) } ?? EditorStudioPluginManifest.readFile(url)
                        guard bytes.count <= EditorStudioPluginManifest.fileLimit else { throw EditorStudioPluginManifest.Failure.archive }
                        revision += "|" + path + "|" + bytes.base64EncodedString()
                    }
                }
                result.append(.init(
                    schema: schema,
                    sources: sources,
                    directory: folder,
                    manifest: manifest,
                    manifestRevision: revision,
                    studioVersion: studioVersion
                ))
            }
        }
        var ids = Set<String>()
        for definition in result where !ids.insert(definition.schema.id).inserted {
            throw Failure("Duplicate Studio tool id: \(definition.schema.id)")
        }
        return result
    }

    struct Failure: Error, LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}
