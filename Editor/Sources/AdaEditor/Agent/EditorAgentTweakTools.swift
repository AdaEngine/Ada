import Foundation
import MCP

/// Lets desktop agents manage the tweak groups of the open project. No tool changes scene values.
@MainActor
enum EditorAgentTweakTools {
    private static let listTool = "editor.tweaks.list"
    private static let saveTool = "editor.tweaks.save"
    private static let removeTool = "editor.tweaks.remove"

    static func contains(_ name: String) -> Bool {
        [listTool, saveTool, removeTool].contains(name)
    }

    static func tools() -> [Tool] {
        [
            Tool(
                name: listTool,
                description: "List the project's tweak groups: persistent Studio controls bound to scene values, with their state and target counts.",
                inputSchema: schema([:], required: []),
                annotations: .init(readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
            ),
            Tool(
                name: saveTool,
                description: "Create or replace one tweak group in the Tweaks tab. Read the ada-tweaks skill first. Scene values do not change.",
                inputSchema: schema(
                    [
                        "name": .object(["type": "string", "description": "File name: letters, digits, hyphens and underscores."]),
                        "title": .object(["type": "string", "description": "Title shown to the user, in their language."]),
                        "scene": .object(["type": "string", "description": "Project-relative scene path."]),
                        "controls": .object([
                            "type": "array",
                            "description": "1-32 controls.",
                            "items": .object([
                                "type": "object",
                                "properties": .object([
                                    "id": .object(["type": "string"]),
                                    "label": .object(["type": "string"]),
                                    "kind": .object(["type": "string", "enum": .array(["number", "toggle", "color", "choice"].map(Value.string))]),
                                    "min": .object(["type": "number", "description": "Required for number."]),
                                    "max": .object(["type": "number", "description": "Required for number."]),
                                    "step": .object(["type": "number"]),
                                    "unit": .object(["type": "string"]),
                                    "options": .object([
                                        "type": "array",
                                        "description": "Choice only.",
                                        "items": .object([
                                            "type": "object",
                                            "properties": .object(["value": .object(["type": "string"]), "label": .object(["type": "string"])]),
                                            "required": .array(["value", "label"].map(Value.string)),
                                        ]),
                                    ]),
                                    "targets": .object([
                                        "type": "object",
                                        "description": "Exactly one of ids, name (with * and ?) or all: true.",
                                        "properties": .object([
                                            "ids": .object(["type": "array", "items": .object(["type": "string"])]),
                                            "name": .object(["type": "string"]),
                                            "all": .object(["type": "boolean"]),
                                        ]),
                                    ]),
                                    "component": .object(["type": "string", "description": "Component type name. Give this or script."]),
                                    "script": .object(["type": "string", "description": "AdaScript scriptable object name with an @export field."]),
                                    "field": .object(["type": "string"]),
                                ]),
                                "required": .array(["id", "label", "kind", "targets", "field"].map(Value.string)),
                            ]),
                        ]),
                    ],
                    required: ["name", "title", "scene", "controls"]
                ),
                annotations: .init(readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false)
            ),
            Tool(
                name: removeTool,
                description: "Remove one tweak group. Scene values stay as they are.",
                inputSchema: schema(["name": .object(["type": "string"])], required: ["name"]),
                annotations: .init(readOnlyHint: false, destructiveHint: true, idempotentHint: false, openWorldHint: false)
            ),
        ]
    }

    static func handle(name: String, arguments: [String: Value], viewModel: EditorViewModel?, allowsChanges: Bool) -> CallTool.Result {
        do {
            guard let viewModel, viewModel.project != nil else {
                throw EditorTweakProblem("Open a project to use tweaks.")
            }
            if name != listTool, !allowsChanges {
                throw EditorTweakProblem("Tweak changes are disabled in the current agent settings.")
            }
            let result: [String: Any]
            switch name {
            case saveTool: result = try save(arguments, in: viewModel.tweaks)
            case removeTool: result = try remove(arguments, in: viewModel.tweaks)
            default: result = list(viewModel.tweaks)
            }
            let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            return .init(content: [.text(text: try EditorAgentToolEncoding.string(data), annotations: nil, _meta: nil)], isError: false)
        } catch {
            return .init(content: [.text(text: error.localizedDescription, annotations: nil, _meta: nil)], isError: true)
        }
    }

    private static func save(_ arguments: [String: Value], in tweaks: EditorTweaksViewModel) throws -> [String: Any] {
        var body = arguments
        guard let name = body.removeValue(forKey: "name")?.stringValue else {
            throw EditorTweakProblem("A tweak file name may use letters, digits, hyphens and underscores.")
        }
        body["version"] = .int(1)
        // `list` adds these to each control to describe the scene; they are not part of its definition.
        if case let .array(controls)? = body["controls"] {
            body["controls"] = .array(controls.map { control in
                guard case var .object(fields) = control else {
                    return control
                }
                for key in ["matches", "state", "value", "problem"] {
                    fields[key] = nil
                }
                return .object(fields)
            })
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        // JSON is YAML, so the arguments pass the same key and value checks as a file.
        let group = try EditorTweakGroup.parse(EditorAgentToolEncoding.string(encoder.encode(Value.object(body))))
        let checked = try tweaks.checked(group)
        try tweaks.save(checked.group, name: name)
        return [
            "name": name,
            "file": file(name),
            "title": checked.group.title,
            "scene": checked.group.scene,
            "controls": zip(checked.group.controls, checked.bindings).map { control, binding in
                ["id": control.id, "matches": binding.targets.count] as [String: Any]
            },
        ]
    }

    private static func remove(_ arguments: [String: Value], in tweaks: EditorTweaksViewModel) throws -> [String: Any] {
        tweaks.reload()
        guard let name = arguments["name"]?.stringValue, tweaks.files.contains(where: { $0.name == name }) else {
            throw EditorTweakProblem("No tweak group has that name.")
        }
        tweaks.remove(name: name)
        if let problem = tweaks.problem {
            throw problem
        }
        return ["removed": file(name)]
    }

    private static func list(_ tweaks: EditorTweaksViewModel) -> [String: Any] {
        tweaks.reload()
        return [
            "groups": tweaks.files.map { entry -> [String: Any] in
                var result: [String: Any] = ["name": entry.name, "file": file(entry.name)]
                guard let group = entry.group else {
                    result["problem"] = entry.problem?.message ?? ""
                    return result
                }
                result["title"] = group.title
                result["scene"] = group.scene
                do {
                    result["controls"] = zip(group.controls, try tweaks.bindings(of: group)).map(describe)
                } catch {
                    result["problem"] = error.localizedDescription
                }
                return result
            }
        ]
    }

    private static func describe(_ control: EditorTweakControl, _ binding: EditorTweakBinding) -> [String: Any] {
        // The stored definition, so a listed control can be sent back to `save` unchanged.
        let definition = (try? JSONEncoder().encode(control)).flatMap { try? JSONSerialization.jsonObject(with: $0) }
        var result = definition as? [String: Any] ?? ["id": control.id]
        result["matches"] = binding.targets.count
        switch binding.state {
        case let .ready(value):
            result["state"] = "ready"
            result["value"] = value
        case .mixed:
            result["state"] = "mixed"
        case let .broken(problem):
            result["state"] = "broken"
            result["problem"] = problem.message
        }
        return result
    }

    private static func file(_ name: String) -> String {
        "\(EditorTweakStore.directoryName)/\(name).\(EditorTweakStore.fileExtension)"
    }

    private static func schema(_ properties: [String: Value], required: [String]) -> Value {
        var schema: [String: Value] = ["type": "object", "properties": .object(properties), "additionalProperties": false]
        if !required.isEmpty {
            schema["required"] = .array(required.map(Value.string))
        }
        return .object(schema)
    }
}
