@_spi(Internal) import AdaApp
import AdaEngine
import AdaScriptCompilerCore
import AdaStudioCore
import Foundation

@MainActor
enum PlayerSceneScript {
    case preview(AdaScriptSceneSchema, canKeepPreview: Bool)
    case play(AdaScriptPlugin)

    var diagnostics: [String] {
        switch self {
        case .preview: []
        case let .play(plugin): plugin.diagnostics
        }
    }

    func decodeSceneComponent(named name: String, data: Data) throws -> (any Component)? {
        switch self {
        case let .preview(schema, _): try schema.decodeSceneComponent(named: name, data: data)
        case let .play(plugin): try plugin.decodeSceneComponent(named: name, data: data)
        }
    }
}

@MainActor
enum PlayerSceneUI {
    static func decode(_ payload: StudioValue) throws -> UIComponent {
        guard payload["behaviour"] == .null || payload["behaviour"] == .string("overlay") else {
            throw AdaWebPlayerProjectError.invalid("Web Player requires overlay UI.")
        }
        let value = try JSONDecoder().decode(UIValue.self, from: payload.encoded())
        let source = try AdaScriptPreviewSnapshot.decodeSource(value)
        guard source.kind != .swiftView, !source.path.isEmpty else {
            throw AdaWebPlayerProjectError.invalid("Expected a document or script UI source.")
        }
        return UIComponent(source: source)
    }

    static func prepare(
        scene: PlayerSceneDocument,
        sources: [AdaScriptSource],
        script: PlayerSceneScript,
        project: AdaWebPlayerProject,
        directory: URL
    ) throws -> (PlayerScripts?, [String: [any Component]]) {
        let id = UUID()
        defer { ScriptableObjectRegistry.removeScope(id) }
        var plugin: PlayerScripts?
        if !PlayerBrowserSession.editMode && scene.entities.contains(where: { $0.components.raw["AdaScene.ScriptableComponents"] != nil }) {
            let schemas = try AdaScriptSchemaParser.parseScriptables(sources: sources).map { try makeRuntimeSchema($0) }
            let catalog = try AdaScriptObjectCatalog(schemas: schemas, sources: sources)
            try ScriptableObjectRegistry.install(catalog.descriptors, in: id)
            plugin = PlayerScripts(catalog: catalog)
        }
        let components = try AppWorldsExecutionContext.$currentID.withValue(id) {
            try PlayerSceneComponents.prepare(scene: scene, script: script, project: project, directory: directory)
        }
        return (plugin, components)
    }

    private static func makeRuntimeSchema(_ schema: AdaScriptableSchema) throws -> AdaScriptObjectSchema {
        var fields: [String: ReflectedFieldValue] = [:]
        for field in schema.fields {
            guard fields[field.name] == nil else { throw AdaWebPlayerProjectError.invalid("Duplicate script field") }
            fields[field.name] = try field.defaultValue.reflectedValue()
        }
        return AdaScriptObjectSchema(
            identifier: schema.id,
            className: schema.name,
            version: schema.version,
            aliases: schema.aliases,
            bindings: schema.bindings.map { binding in
                let kind: AdaScriptObjectBinding.Kind =
                    switch binding.kind {
                    case let .component(required): .component(required: required)
                    case let .resource(optional): .resource(optional: optional)
                    }
                return AdaScriptObjectBinding(
                    kind: kind,
                    propertyName: binding.propertyName,
                    typeName: binding.typeName
                )
            },
            fields: fields
        )
    }
}

private extension AdaScriptSchemaField.Value {
    func reflectedValue() throws -> ReflectedFieldValue {
        if case let .int(value) = self, Int(exactly: value) == nil {
            throw AdaWebPlayerProjectError.invalid("Integer default exceeds the player range.")
        }
        return switch self {
        case let .bool(value): .bool(value)
        case let .double(value): .double(value)
        case let .int(value): .int(Int(value))
        case let .string(value): .string(value)
        case let .vector(components): .array(components.map(ReflectedFieldValue.double))
        case let .color(components): .object(Dictionary(uniqueKeysWithValues: zip(["red", "green", "blue", "alpha"], components.map(ReflectedFieldValue.double))))
        case let .enumeration(_, _, selected): .string(selected)
        case .entity: .int(-1)
        case let .asset(path): path.map(ReflectedFieldValue.string) ?? .null
        }
    }
}

/// Each game owns its scriptable VM and factories; stopping it removes only its scope.
struct PlayerScripts: Plugin {
    let catalog: AdaScriptObjectCatalog

    @MainActor
    func setup(in app: borrowing AppWorlds) {
        do {
            try ScriptableObjectRegistry.install(catalog.descriptors, in: app.executionID)
            app.main.insertResource(PlayerScriptScope(id: app.executionID))
            app.withExecutionContext { ScriptableObjectPlugin().setup(in: app) }
        } catch {
            print("Script registration failed: \(error)")
        }
    }

    func destroy(for app: borrowing AppWorlds) { ScriptableObjectRegistry.removeScope(app.executionID) }
}

/// World storage owns the scope even when the embedded host releases it without calling Plugin.destroy.
private final class PlayerScriptScope: Resource, Sendable {
    private let id: UUID

    init(id: UUID) { self.id = id }

    deinit { ScriptableObjectRegistry.removeScope(id) }
}
