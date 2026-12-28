@_spi(AdaEngine) import AdaEngine
import Foundation
import MCP

@MainActor
enum EditorAgentStudioAuthoring {
    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static func tools() -> [Tool] {
        #if os(macOS) || os(Windows) || os(Linux)
            [
                tool("editor.audio.mixer.get", "Read the project mixer, revision, real levels when Play is active, and optional source settings.", ["scenePath", "entityID"], readOnly: true),
                tool("editor.audio.mixer.apply", "Configure the mixer or selected Audio Source. Actions: configure (configurationJSON from get), removeBus (busID and replacementID), source (scenePath, entityID, sourceJSON containing bus, pitchScale and/or pitchVariation), snapshot (snapshotID and optional duration), undo. Mutations use expectedRevision from get. Source uses sceneRevision.", ["action", "expectedRevision", "configurationJSON", "scenePath", "sceneRevision", "entityID", "sourceJSON", "snapshotID", "busID", "replacementID"], numbers: ["duration"], required: ["action", "expectedRevision"]),
                tool("editor.shader.get", "Inspect a shader source or graph inside Assets by path. With scenePath and entityID, inspect a sprite material or camera post effect and its exposed parameters.", ["path", "scenePath", "entityID", "component"], readOnly: true),
                tool("editor.shader.apply", "Create or edit a .wesl/.gdshader with action source and text, or a .shadergraph with action graph and graph JSON in text. Use expectedRevision from get or missing to create. For action bind use scenePath, entityID, component (sprite or camera), reference (@res:// cooked shader or sprite Shader Graph), and optional parametersJSON of parameter IDs to text values.", ["action", "path", "text", "expectedRevision", "scenePath", "entityID", "component", "reference", "parametersJSON"], switches: ["camera"], required: ["action", "expectedRevision"]),
                tool("editor.terrain.get", "Read terrain entities, backend, source and current revision in an open scene.", ["scenePath"], readOnly: true),
                tool("editor.terrain.apply", "Edit an active scene's terrain with its expectedRevision and entityID. Actions: create (backend heightfield or mesh, optional parentID), generate (seed, amplitude, frequency), sculpt, material, vegetation (strokeJSON encoding the corresponding brush stroke with terrain-local XYZ points and increasing times), join (source entityID, targetID and operation union or subtract).", ["action", "scenePath", "entityID", "expectedRevision", "backend", "parentID", "strokeJSON", "targetID", "operation"], numbers: ["seed", "amplitude", "frequency"], required: ["action", "expectedRevision"])
            ]
        #else
            []
        #endif
    }

    private static func tool(_ name: String, _ description: String, _ strings: [String], numbers: [String] = [],
                             switches: [String] = [], required: [String] = [], readOnly: Bool = false) -> Tool {
        var properties: [String: Value] = [:]
        for field in strings { properties[field] = .object(["type": "string"]) }
        for field in numbers { properties[field] = .object(["type": "number"]) }
        for field in switches { properties[field] = .object(["type": "boolean"]) }
        return Tool(name: name, description: description, inputSchema: .object([
            "type": "object", "properties": .object(properties), "required": .array(required.map(Value.string))
        ]), annotations: .init(readOnlyHint: readOnly))
    }

    static func execute(_ name: String, arguments: [String: Value], in editor: EditorViewModel) async throws -> [String: Any] {
        if name.hasSuffix(".apply"), editor.agent.agentPermissionMode == .deny {
            throw Failure("Studio's agent permission settings deny project changes.")
        }
        switch name {
        case "editor.audio.mixer.get": return try await audioRead(arguments, in: editor)
        case "editor.audio.mixer.apply": return try await audioEdit(arguments, in: editor)
        case "editor.terrain.get": return try terrainRead(arguments, in: editor)
        case "editor.terrain.apply": return try await terrainEdit(arguments, in: editor)
        #if os(macOS) || os(Windows) || os(Linux)
            case "editor.shader.get": return try shaderRead(arguments, in: editor)
            case "editor.shader.apply": return try await shaderEdit(arguments, in: editor)
        #endif
        default: throw Failure("This authoring operation is unavailable on the current platform.")
        }
    }

    private static func audioRead(_ args: [String: Value], in editor: EditorViewModel) async throws -> [String: Any] {
        let session = editor.audioMixer
        try session.load(in: editor)
        await session.refreshLevels(in: editor)
        var result: [String: Any] = ["revision": session.revision, "configuration": try json(session.configuration),
                                     "levels": try json(session.levels), "outputAvailable": !session.levels.isEmpty]
        if let status = session.snapshotStatus { result["snapshotStatus"] = try json(status) }
        if args["entityID"] != nil {
            let (document, _, source) = try component(args, type: EditorBuiltInComponentType.audioSource, in: editor)
            result["sceneRevision"] = revision(document.content)
            result["source"] = try json(source)
        }
        return result
    }

    private struct SourceEdit: Decodable {
        let bus: String?
        let pitchScale: Float?
        let pitchVariation: Float?
    }

    private static func audioEdit(_ args: [String: Value], in editor: EditorViewModel) async throws -> [String: Any] {
        let session = editor.audioMixer
        try session.load(in: editor)
        try compare(args, field: "expectedRevision", to: session.revision)
        switch try text(args, "action") {
        case "configure":
            let candidate = try decode(AudioMixerConfiguration.self, args, "configurationJSON")
            try session.commit(candidate, expectedRevision: session.revision, in: editor)
        case "removeBus":
            var candidate = session.configuration
            try candidate.removeBus(text(args, "busID"), replacingWith: text(args, "replacementID"))
            try session.commit(candidate, expectedRevision: session.revision, in: editor)
        case "source":
            let edit = try decode(SourceEdit.self, args, "sourceJSON")
            if let bus = edit.bus, !session.configuration.buses.contains(where: { $0.id == bus }) {
                throw Failure("The requested audio bus does not exist.")
            }
            if let pitch = edit.pitchScale, !pitch.isFinite || pitch <= 0 { throw Failure("Pitch must be positive and finite.") }
            if let spread = edit.pitchVariation, !(0...95).contains(spread) { throw Failure("Pitch variation must be between 0 and 95 percent.") }
            let type = EditorBuiltInComponentType.audioSource
            let (document, id, original) = try component(args, type: type, in: editor)
            try compare(args, field: "sceneRevision", to: revision(document.content))
            var source = original
            if let value = edit.bus { source["bus"] = .string(value) }
            if let value = edit.pitchScale { source["pitchScale"] = .double(Double(value)) }
            if let value = edit.pitchVariation { source["pitchVariation"] = .double(Double(value)) }
            _ = try editComponent(source, type: type, id: id, document: document, in: editor)
        case "snapshot":
            try await session.applySnapshot(text(args, "snapshotID"), duration: args["duration"]?.doubleValue ?? 0, in: editor)
        case "undo":
            guard session.history(redo: false, in: editor) else { throw Failure("There is no current mixer edit to undo.") }
        default: throw Failure("Unknown audio mixer action.")
        }
        return try await audioRead(args, in: editor)
    }

    private static func terrainRead(_ args: [String: Value], in editor: EditorViewModel) throws -> [String: Any] {
        let document = try scene(args, in: editor)
        let terrains = document.sceneModel?.entities.compactMap { entity -> [String: String]? in
            guard let terrain = entity.components[EditorBuiltInComponentType.terrain3DSource] else { return nil }
            let backend = entity.components[String(reflecting: MeshTerrain3DIdentity.self)] == nil ? "heightfield" : "mesh"
            return ["id": entity.id, "name": entity.name, "source": terrain["source"]?.stringValue ?? "", "backend": backend]
        } ?? []
        return ["scenePath": document.relativePath, "revision": revision(document.content), "terrains": terrains]
    }

    private static func terrainEdit(_ args: [String: Value], in editor: EditorViewModel) async throws -> [String: Any] {
        let document = try scene(args, in: editor)
        try compare(args, field: "expectedRevision", to: revision(document.content))
        guard editor.workbench.activeSceneDocument?.id == document.id, !document.isReadOnly,
              let viewport = editor.inspectorSidebar.numericViewport, !viewport.terrainEditing.isSourceBusy else {
            throw Failure("Activate an editable scene and wait for its terrain editor.")
        }
        let action = try text(args, "action")
        let noise = try commandNoise(args)
        switch action {
        case "create":
            let backend = args["backend"]?.stringValue ?? "heightfield"
            guard ["mesh", "heightfield"].contains(backend) else { throw Failure("Choose mesh or heightfield.") }
            let parent = args["parentID"]?.stringValue
            if let parent, document.sceneModel?.entities.contains(where: { $0.id == parent }) != true { throw Failure("The parent entity is unavailable.") }
            viewport.createTerrainSource(parentID: parent, backend: backend == "mesh" ? .mesh : .heightfield, noise: noise, selectCreated: false)
            guard let task = viewport.terrainEditing.sourceTask else { throw Failure("The terrain editor is still loading.") }
            await task.value
        case "join":
            let operation = args["operation"]?.stringValue ?? "union"
            guard ["union", "subtract"].contains(operation) else { throw Failure("Choose union or subtract for the mesh join.") }
            try await viewport.applyTerrainJoin(sourceID: text(args, "entityID"), targetID: text(args, "targetID"),
                                                operation: operation == "subtract" ? .subtract : .union)
        default:
            let id = try text(args, "entityID")
            let command: EditorTerrainStrokeCommand
            switch action {
            case "generate": command = .generate(noise)
            case "sculpt": command = .height(try decode(TerrainHeightBrushStroke.self, args, "strokeJSON"))
            case "material": command = .surface(try decode(TerrainSurfaceBrushStroke.self, args, "strokeJSON"))
            case "vegetation": command = .instances(try decode(TerrainInstanceBrushStroke.self, args, "strokeJSON"))
            default: throw Failure("Unknown terrain operation.")
            }
            guard viewport.terrainSourceEntity(for: id)?.enabled == true else { throw Failure("Choose an enabled terrain in this scene.") }
            guard !viewport.isMeshTerrainSource(for: id) else { throw Failure("Use a heightfield terrain for this operation.") }
            do {
                try await viewport.applyTerrainAuthoring(command, entityID: id)
            } catch EditorTerrainSourceAuthoring.Failure.unavailable {
                throw Failure("Terrain \(id) is unavailable in the active viewport. Check its visibility and wait briefly for the scene to load before retrying with the same revision.")
            }
        }
        var result = try terrainRead(args, in: editor)
        guard result["revision"] as? String != revision(document.content) else {
            throw Failure(viewport.terrainEditing.sourceFailure ?? "Terrain changes were not committed to the scene.")
        }
        if ["create", "generate"].contains(action) { result["seed"] = String(noise.seed) }
        return result
    }

    private static func commandNoise(_ args: [String: Value]) throws -> EditorTerrainNoise {
        let seed = args["seed"]?.doubleValue ?? 42
        let amplitude = args["amplitude"]?.doubleValue ?? 12
        let frequency = args["frequency"]?.doubleValue ?? 0.035
        guard let integerSeed = UInt64(exactly: seed), (0...128).contains(amplitude), (0.001...2).contains(frequency) else {
            throw Failure("Terrain requires a nonnegative integer seed, amplitude 0–128, and frequency 0.001–2.")
        }
        return EditorTerrainNoise(seed: integerSeed, amplitude: Float(amplitude), frequency: Float(frequency))
    }

    #if os(macOS) || os(Windows) || os(Linux)
        private static func shaderRead(_ args: [String: Value], in editor: EditorViewModel) throws -> [String: Any] {
            if args["entityID"] != nil {
                let camera = args["component"]?.stringValue == "camera"
                let (document, _, payload) = try component(args, type: camera ? EditorBuiltInComponentType.camera : EditorBuiltInComponentType.sprite, in: editor)
                let fields = shaderParameters(in: payload, camera: camera, editor: editor)
                return ["revision": revision(document.content), "component": try json(payload),
                        "parameters": fields.compactMap { field in
                            shaderParameterName(field).map { ["name": $0, "label": field.label, "value": field.displayValue(in: payload)] }
                        }]
            }
            let url = try shaderURL(args, in: editor)
            if !FileManager.default.fileExists(atPath: url.path) { return ["revision": "missing", "path": try text(args, "path")] }
            let data = try EditorShaderImporter.boundedRead(url, limit: 1_048_576)
            guard let source = String(data: data, encoding: .utf8) else { throw Failure("The shader file is not UTF-8.") }
            return ["revision": revision(source), "source": source, "path": try text(args, "path")]
        }

        private static func shaderEdit(_ args: [String: Value], in editor: EditorViewModel) async throws -> [String: Any] {
            let action = try text(args, "action")
            if action == "bind" { return try bindShader(args, in: editor) }
            let url = try shaderURL(args, in: editor)
            let current = try shaderRead(args, in: editor)
            guard !editor.workbench.openDocuments.contains(where: { opened in
                guard opened.isDirty, let path = opened.absolutePath else { return false }
                return URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL == url
            }) else { throw Failure("Save the open shader document before editing that asset.") }
            guard let previous = current["revision"] as? String, let root = editor.projectAssetsURL else { throw Failure("The shader is unavailable.") }
            try compare(args, field: "expectedRevision", to: previous)
            let source = try text(args, "text")
            switch action {
            case "source":
                try await editor.shaderSession.applyAgentSource(source, to: url, root: root,
                                                                 previous: current["source"] as? String, camera: args["camera"]?.boolValue ?? false)
            case "graph":
                guard url.pathExtension == "shadergraph", source.utf8.count <= 1_048_576 else { throw Failure("Choose a project Shader Graph asset.") }
                let graph = try JSONDecoder().decode(ShaderGraph.self, from: Data(source.utf8))
                _ = try graph.lowered()
                let before = (current["source"] as? String).map { Data($0.utf8) }
                if previous == "missing" {
                    try Data(source.utf8).write(to: url, options: .withoutOverwriting)
                } else {
                    let model = graphModel(url, in: editor)
                    guard !model.isDirty else { throw Failure("Save the open Shader Graph before applying an agent edit.") }
                    if model.edit({ $0 = graph }), !model.save() {
                        model.undo()
                        throw Failure("The Shader Graph changed or could not be saved.")
                    }
                }
                let after = try EditorShaderImporter.boundedRead(url, limit: 1_048_576)
                if after != before { editor.shaderSession.rememberAgentGraph(url, root: root, before: before, after: after) }
            default: throw Failure("Unknown shader action.")
            }
            return try shaderRead(args, in: editor)
        }

        private static func bindShader(_ args: [String: Value], in editor: EditorViewModel) throws -> [String: Any] {
            let camera = args["component"]?.stringValue == "camera"
            let type = camera ? EditorBuiltInComponentType.camera : EditorBuiltInComponentType.sprite
            let (document, id, previous) = try component(args, type: type, in: editor)
            try compare(args, field: "expectedRevision", to: revision(document.content))
            var payload = previous
            if let reference = args["reference"]?.stringValue {
                if reference.hasSuffix(".shadergraph") {
                    guard !camera, reference.hasPrefix("@res://"), EditorShaderFields.reference(payload) == nil else {
                        throw Failure("Shader Graph requires a compatible sprite with no canvas material assigned.")
                    }
                    let url = try shaderURL(["path": .string(String(reference.dropFirst(7)))], in: editor)
                    let model = graphModel(url, in: editor)
                    guard !model.isDirty, let graph = model.graph, graph.target == .sprite else {
                        throw Failure("Save a sprite Shader Graph before assigning it.")
                    }
                    _ = try graph.lowered()
                    EditorShaderGraphFields.write(reference, field: EditorShaderGraphFields.path, to: &payload)
                } else {
                    EditorShaderFields.write(reference, field: EditorShaderFields.path(camera: camera), to: &payload)
                    guard EditorShaderFields.reference(payload) == reference else { throw Failure("The shader reference cannot be assigned to this component.") }
                    _ = try EditorShaderPreview.read(reference, root: editor.projectAssetsURL, preview: false)
                }
            }
            if args["parametersJSON"] != nil {
                let parameters = try decode([String: String].self, args, "parametersJSON")
                let fields = shaderParameters(in: payload, camera: camera, editor: editor)
                for (name, value) in parameters {
                    guard let field = fields.first(where: { shaderParameterName($0) == name }) else { throw Failure("The shader has no parameter named \(name).") }
                    if field.coding == .shaderGraphValue {
                        guard EditorShaderGraphFields.writeValue(value, field: field, to: &payload) else {
                            throw Failure("Invalid Shader Graph parameter \(name).")
                        }
                    } else if field.kind == .assetReference {
                        if !value.isEmpty {
                            guard let root = editor.projectAssetsURL, let url = EditorShaderPreview.url(value, root: root),
                                  (try? AssetsManager.loadFreshSync(Image.self, at: url.path)) != nil else {
                                throw Failure("Use an existing project texture for Shader Graph parameter \(name).")
                            }
                        }
                        field.write(value, to: &payload)
                    } else {
                        try EditorShaderFields.writeChecked(value, field: field, to: &payload)
                    }
                }
            }
            try ShaderGraphResourceScope.$rootPath.withValue(editor.projectAssetsURL?.path) {
                _ = try editComponent(payload, type: type, id: id, document: document, in: editor)
            }
            return try shaderRead(args, in: editor)
        }

        private static func shaderParameters(in payload: EditorComponentPayload, camera: Bool,
                                             editor: EditorViewModel) -> [EditorComponentField] {
            if !camera, let material = payload["graphMaterial"], material != .null {
                return EditorShaderGraphFields.parameters(in: payload, resourceRoot: editor.projectAssetsURL)
            }
            return EditorShaderFields.parameters(in: payload, root: editor.projectAssetsURL, camera: camera)
                .filter { $0.key.hasPrefix("shaderValue:") }
        }

        private static func shaderParameterName(_ field: EditorComponentField) -> String? {
            if field.shaderRole != nil { return field.valuePath.dropLast().last }
            return field.valuePath.last
        }

        private static func shaderURL(_ args: [String: Value], in editor: EditorViewModel) throws -> URL {
            let path = try text(args, "path")
            guard let root = editor.projectAssetsURL?.resolvingSymlinksInPath().standardizedFileURL, !path.contains("\\"),
                  !path.split(separator: "/").contains(".."), !path.hasPrefix("/") else { throw Failure("Use a shader path relative to Assets.") }
            let url = root.appendingPathComponent(path).resolvingSymlinksInPath().standardizedFileURL
            guard url.path.hasPrefix(root.path + "/"), ["wesl", "gdshader", "shadergraph"].contains(url.pathExtension) else {
                throw Failure("Choose a .wesl, .gdshader or .shadergraph file inside Assets.")
            }
            return url
        }

        private static func graphModel(_ url: URL, in editor: EditorViewModel) -> EditorShaderGraphModel {
            for case let .asset(document) in editor.workbench.openDocuments where document.kind == .shaderGraph {
                if let path = document.absolutePath, URL(fileURLWithPath: path).standardizedFileURL == url {
                    return editor.workbench.shaderGraphModel(for: document)
                }
            }
            return EditorShaderGraphModel(url: url)
        }
    #endif

    private static func scene(_ args: [String: Value], in editor: EditorViewModel) throws -> EditorSceneDocument {
        try EditorAgentMCPTools.shared.sceneDocument(path: args["scenePath"]?.stringValue, in: editor)
    }

    private static func component(_ args: [String: Value], type: String, in editor: EditorViewModel) throws -> (EditorSceneDocument, String, EditorComponentPayload) {
        let document = try scene(args, in: editor)
        let id = try text(args, "entityID")
        guard let payload = document.sceneModel?.entities.first(where: { $0.id == id })?.components[type] else {
            throw Failure("The selected scene entity has no \(type) component.")
        }
        return (document, id, payload)
    }

    private static func editComponent(_ payload: EditorComponentPayload, type: String, id: String,
                                      document: EditorSceneDocument, in editor: EditorViewModel) throws -> EditorSceneDocument {
        try EditorAgentMCPTools.shared.applySceneOperations([.setComponent(entityID: id, typeName: type, payload: payload)],
                                                          expectedRevision: revision(document.content), document: document, viewModel: editor)
    }

    private static func revision(_ content: String) -> String { EditorAgentSceneToolService.revision(for: content) }

    private static func compare(_ args: [String: Value], field: String, to current: String) throws {
        let expected = try text(args, field)
        guard expected == current else { throw Failure("Revision changed. Expected \(expected), found \(current). Read the current state and retry.") }
    }

    private static func text(_ args: [String: Value], _ field: String) throws -> String {
        guard let value = args[field]?.stringValue, !value.isEmpty else { throw Failure("Provide \(field).") }
        return value
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ args: [String: Value], _ field: String) throws -> T {
        let value = try text(args, field)
        guard value.utf8.count <= 1_048_576 else { throw Failure("\(field) exceeds 1 MiB.") }
        return try JSONDecoder().decode(type, from: Data(value.utf8))
    }

    private static func json<T: Encodable>(_ value: T) throws -> Any {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(value), options: [.fragmentsAllowed])
    }
}
