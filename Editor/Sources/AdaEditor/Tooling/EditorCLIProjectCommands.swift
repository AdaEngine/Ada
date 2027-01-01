#if os(macOS) || os(Windows)
import AdaScriptCompilerCore
import AdaScripting
import AdaStudioCore
import Foundation
import MCP

/// Discovers project commands from saved sources and runs them in the selected workspace.
@MainActor
enum EditorCLIProjectCommands {
    static func handle(_ request: EditorCLIWorkspace.Request, in workspace: EditorViewModel) -> EditorCLIWorkspace.Reply {
        do {
            try requireCurrent(request, workspace: workspace)
            guard let project = workspace.projectURL else { throw EditorCLIError.environment("Open this project in Ada Studio first.") }
            let catalog = try Catalog(project: project)
            switch request.action {
            case "list":
                let value = try catalog.list(group: request.arguments["group"]?.stringValue)
                return .init(result: String(bytes: try value.encoded(), encoding: .utf8))
            case "run":
                guard let group = request.arguments["group"]?.stringValue, let name = request.arguments["name"]?.stringValue,
                      case let .object(inputs)? = request.arguments["inputs"] else {
                    throw EditorCLIError.argument("A command needs a group, name and named inputs.")
                }
                let result = try run(group: group, name: name, inputs: inputs, catalog: catalog, request: request, in: workspace)
                return .init(result: result.flatMap { String(bytes: $0, encoding: .utf8) })
            default:
                throw EditorCLIError.argument("Unsupported project command request.")
            }
        } catch {
            return .init(error: error.localizedDescription)
        }
    }

    private static func run(
        group: String,
        name: String,
        inputs: [String: Value],
        catalog: Catalog,
        request: EditorCLIWorkspace.Request,
        in workspace: EditorViewModel
    ) throws -> Data? {
        guard let command = catalog.commands.first(where: { $0.group == group && $0.name == name }) else {
            throw EditorCLIError.argument("Unknown project command '\(group) \(name)'. Run adastudio command \(group) to list commands.")
        }
        let arguments = try bind(inputs, to: command)
        let document = command.usesScene ? workspace.workbench.activeSceneDocument : nil
        let scene = document.flatMap { document in
            document.sceneModel.map {
                AdaScriptToolScene(
                    path: document.relativePath,
                    revision: EditorAgentSceneToolService.revision(for: document.content),
                    entityCount: $0.entities.count
                )
            }
        }
        if command.usesScene, scene == nil {
            throw EditorCLIError.project("Open a scene in Ada Studio to run '\(group) \(name)'.")
        }
        try requireCurrent(request, workspace: workspace)
        let outcome: AdaScriptCommandRuntime.Outcome
        do {
            outcome = try AdaScriptCommandRuntime.run(
                command, sources: catalog.sources, inputs: arguments, scene: scene, studioVersion: catalog.studioVersion
            )
        } catch {
            throw EditorCLIError.project("\(command.location): \(group) \(name): \(error.localizedDescription)")
        }
        try requireCurrent(request, workspace: workspace)
        if !outcome.entities.isEmpty, let document {
            try apply(outcome.entities, from: document, request: request, in: workspace)
        }
        return outcome.result
    }

    private static func bind(_ inputs: [String: Value], to command: AdaScriptCommandSchema) throws -> [AdaScriptSchemaField.Value] {
        let names = Set(command.arguments.map(\.name))
        if let extra = inputs.keys.sorted().first(where: { !names.contains($0) }) {
            throw EditorCLIError.argument("Unknown argument '--\(extra)' for \(command.group) \(command.name).")
        }
        return try command.arguments.map { argument in
            guard let text = inputs[argument.name]?.stringValue else {
                throw EditorCLIError.argument("Missing required argument '--\(argument.name)'.")
            }
            switch argument.kind {
            case .string: return .string(text)
            case .int:
                if let value = Int64(text) {
                    return .int(value)
                }
            case .bool:
                if text == "true" || text == "false" {
                    return .bool(text == "true")
                }
            }
            throw EditorCLIError.argument("Argument '--\(argument.name)' must be \(argument.kind.rawValue).")
        }
    }

    private static func requireCurrent(_ request: EditorCLIWorkspace.Request, workspace: EditorViewModel) throws {
        guard !Task.isCancelled, Date() < request.deadline else {
            throw EditorCLIError.environment("The Studio command request expired.")
        }
        guard workspace.projectURL.map(EditorCLIWorkspace.canonical) == request.project else {
            throw EditorCLIError.environment("The selected Studio project changed. Run the command again.")
        }
    }

    private static func apply(
        _ entities: [AdaScriptToolEntity],
        from document: EditorSceneDocument,
        request: EditorCLIWorkspace.Request,
        in workspace: EditorViewModel
    ) throws {
        guard let project = workspace.projectURL,
              let current = workspace.workbench.activeSceneDocument,
              current.id == document.id, current.content == document.content, !current.isReadOnly,
              let model = current.sceneModel else {
            throw EditorCLIError.project("The active scene changed or is read-only. Run the command again.")
        }

        let operations = entities.map { entity in
            var transform = EditorComponentRegistry.defaultPayload(for: EditorBuiltInComponentType.transform)
            transform["position"] = .array([.double(entity.x), .double(entity.y), .double(0)])
            return EditorAgentSceneOperation.createEntity(
                id: nil, name: entity.name, parentID: nil, components: [EditorBuiltInComponentType.transform: transform]
            )
        }
        var updatedModel = try EditorAgentSceneToolService(projectURL: project).applying(operations: operations, to: model)
        updatedModel.editor = model.editor
        var updated = current
        updated.sceneModel = updatedModel
        updated.content = try updatedModel.encodedYAML()
        updated.loadSummary = EditorSceneFileLoader.summary(from: updated.content)
        updated.isDirty = updated.content != updated.lastSavedContent
        updated.statusMessage = "Applied project command"
        try requireCurrent(request, workspace: workspace)
        workspace.workbench.replaceSceneDocument(updated)
    }

    private struct Catalog {
        let sources: [AdaScriptCompilerSource]
        let commands: [AdaScriptCommandSchema]
        let studioVersion: AdaScriptVersion?

        init(project: URL) throws {
            studioVersion = EditorAdaScriptStudioHost.version
            sources = try EditorAdaScriptStudioHost.select(Self.loadSources(project: project), version: studioVersion)
            commands = try sources.flatMap { try AdaScriptCommandSchema.discover(in: $0) }.sorted {
                ($0.group, $0.name, $0.sourcePath, $0.line) < ($1.group, $1.name, $1.sourcePath, $1.line)
            }
            var seen: [String: AdaScriptCommandSchema] = [:]
            for command in commands {
                if EditorCLIWorkspace.groups[command.group] != nil {
                    throw EditorCLIError.project("\(command.location): Group '\(command.group)' is reserved for built-in Studio commands.")
                }
                let id = "\(command.group) \(command.name)"
                if let previous = seen.updateValue(command, forKey: id) {
                    throw EditorCLIError.project("Duplicate command '\(id)' in \(previous.location) and \(command.location).")
                }
            }
        }

        func list(group: String?) throws -> StudioValue {
            guard let group else {
                return .array(Set(commands.map(\.group)).sorted().map(StudioValue.string))
            }
            let groupCommands = commands.filter { $0.group == group }
            guard !groupCommands.isEmpty else { throw EditorCLIError.argument("Unknown project command group '\(group)'.") }
            return .array(groupCommands.map { command in
                .object([
                    "group": .string(group),
                    "command": .string(command.name),
                    "description": .string(command.description),
                    "arguments": .string(command.arguments.map { "--\($0.name) <\($0.kind.rawValue)>" }.joined(separator: " ")),
                ])
            })
        }

        private static func loadSources(project: URL) throws -> [AdaScriptCompilerSource] {
            let manager = FileManager.default
            let root = project.resolvingSymlinksInPath().standardizedFileURL
            let directory = root.appendingPathComponent("Commands", isDirectory: true)
            guard manager.fileExists(atPath: directory.path) else {
                return []
            }
            let directoryProperties = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard directoryProperties.isDirectory == true, directoryProperties.isSymbolicLink != true,
                  directory.resolvingSymlinksInPath().path == directory.path,
                  let files = manager.enumerator(
                    at: directory,
                    includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                    options: .skipsHiddenFiles
                  ) else {
                throw EditorCLIError.project("Commands must be a readable project-local directory.")
            }
            let prefix = root.path + "/"
            var sources: [AdaScriptCompilerSource] = []
            for case let file as URL in files {
                let properties = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                if properties.isSymbolicLink == true {
                    files.skipDescendants()
                    continue
                }
                let canonical = file.resolvingSymlinksInPath().standardizedFileURL
                guard canonical.path.hasPrefix(prefix) else {
                    files.skipDescendants()
                    continue
                }
                guard properties.isRegularFile == true, canonical.pathExtension.lowercased() == "ada" else { continue }
                let path = String(canonical.path.dropFirst(prefix.count))
                do {
                    sources.append(.init(path: path, source: try String(contentsOf: canonical, encoding: .utf8)))
                } catch {
                    throw EditorCLIError.project("\(path): \(error.localizedDescription)")
                }
            }
            return sources.sorted { $0.path < $1.path }
        }
    }
}
#endif
