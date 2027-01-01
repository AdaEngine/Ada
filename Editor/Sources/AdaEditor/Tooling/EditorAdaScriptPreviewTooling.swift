@_spi(AdaEngine) import AdaEngine
import AdaScriptCompilerCore
import Foundation

struct EditorAdaScriptPreviewArtifact: Sendable {
    var identifier: String
    var sources: [AdaScriptSource]
    var snapshot: AdaScriptPreviewSnapshot
}

struct EditorAdaScriptPreviewBuildRequest: Equatable, Sendable {
    var projectURL: URL
    var document: EditorTextDocument
    var packageModel: SwiftPackageModel?
    var declaration: EditorPreviewDeclaration
    var scene: EditorSceneModel?
}

actor EditorAdaScriptPreviewBuilder {
    func build(_ request: EditorAdaScriptPreviewBuildRequest) throws -> EditorAdaScriptPreviewArtifact {
        let document = request.document
        let root = request.projectURL.standardizedFileURL.resolvingSymlinksInPath()
        let candidate = (document.absolutePath.map { URL(fileURLWithPath: $0) }
            ?? root.appendingPathComponent(document.relativePath)).standardizedFileURL
        // Windows cannot expand a short parent path through a file that has not been saved yet.
        let file = FileManager.default.fileExists(atPath: candidate.path)
            ? candidate.resolvingSymlinksInPath()
            : candidate.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(candidate.lastPathComponent)
        guard file.path.hasPrefix(root.path + "/"), file.pathExtension.lowercased() == "ada" else {
            throw EditorPreviewBuildFailure(message: "Expected an AdaScript document inside the project.")
        }
        let settings = try AdaScriptProjectSettings.load(at: root)
        func included(_ url: URL) -> Bool {
            settings?.build.includes(String(url.path.dropFirst(root.path.count + 1))) != false
        }
        guard included(file) else { throw EditorPreviewBuildFailure(message: "The active target excludes this AdaScript file.") }
        let directory = file.deletingLastPathComponent()
        var inputs = [AdaScriptSource(path: file.path, source: document.content)]
        for sibling in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter({ $0.pathExtension.lowercased() == "ada" && $0.standardizedFileURL.path != file.path && included($0) })
            .sorted(by: { $0.path < $1.path }) {
            try Task.checkCancellation()
            guard sibling.resolvingSymlinksInPath().deletingLastPathComponent().path == directory.path else {
                throw EditorPreviewBuildFailure(message: "UI module contains an external source.")
            }
            inputs.append(AdaScriptSource(path: sibling.path, source: try String(contentsOf: sibling, encoding: .utf8)))
        }
        let identifier = request.declaration.id
        let sources = try AdaScriptConditionalCompilation(sources: inputs, context: settings?.context() ?? .init()).sources
        let programs = try AdaScriptViewProgram.parse(sources)
        guard programs.contains(where: {
            $0.schema.sourcePath == file.path && $0.schema.id == identifier && $0.schema.isPreviewable
        }) else {
            throw EditorPreviewBuildFailure(message: "AdaUI views in AdaScript are temporarily unavailable.")
        }
        let path = document.relativePath.replacingOccurrences(of: "\\", with: "/")
        let snapshot = try Self.snapshot(
            project: root,
            path: path,
            identifier: identifier,
            scene: request.scene,
            allowsImplicitID: programs.count == 1
        )
        return EditorAdaScriptPreviewArtifact(identifier: identifier, sources: sources, snapshot: snapshot)
    }

    private static func snapshot(
        project: URL, path: String, identifier: String, scene: EditorSceneModel?, allowsImplicitID: Bool
    ) throws -> AdaScriptPreviewSnapshot {
        func read(_ relativePath: String) throws -> UIValue? {
            let url = project.appendingPathComponent(relativePath).standardizedFileURL.resolvingSymlinksInPath()
            guard url.path.hasPrefix(project.path + "/"), FileManager.default.fileExists(atPath: url.path) else {
                return nil
            }
            return try JSONDecoder().decode(UIValue.self, from: Data(contentsOf: url))
        }
        let fallback = UIComponentSource(kind: .script, path: path, identifier: identifier)
        let entities: [UIValue]
        if let scene {
            let candidates = scene.entities.filter { $0.components[EditorBuiltInComponentType.uiComponent] != nil }
            entities = try JSONDecoder().decode([UIValue].self, from: JSONEncoder().encode(candidates))
        } else if let entry = try read(".ada/project.json")?.value(at: ["runtime", "entry", "scene"])?.string,
            let saved = try read(entry)?.value(at: ["entities"])?.array {
            entities = saved
        } else {
            return try AdaScriptPreviewSnapshot(source: fallback)
        }
        for entity in entities {
            guard let payload = entity.value(at: ["components", "AdaUI.UIComponent"]) else { continue }
            let fields = payload.value(at: ["source"]) ?? payload
            let target = fields.value(at: ["identifier"])?.string ?? ""
            guard fields.value(at: ["path"])?.string == path,
                target == identifier || (allowsImplicitID && target.isEmpty) else { continue }
            var source = try AdaScriptPreviewSnapshot.decodeSource(payload)
            source.identifier = identifier
            let scripts = entity.value(at: ["components", "AdaScene.ScriptableComponents"]) ?? .null
            return try AdaScriptPreviewSnapshot(source: source, scriptables: scripts)
        }
        return try AdaScriptPreviewSnapshot(source: fallback)
    }

    func build(_ request: EditorPreviewBuildRequest) throws -> EditorAdaScriptPreviewArtifact {
        try build(
            EditorAdaScriptPreviewBuildRequest(
                projectURL: request.projectURL,
                document: request.document,
                packageModel: request.packageModel,
                declaration: request.declaration
            )
        )
    }

}
