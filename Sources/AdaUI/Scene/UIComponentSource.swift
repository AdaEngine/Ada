import AdaECS
import AdaRender
import AdaUIDescription
import AdaUtils
import Foundation
import Observation

/// Serializable source of an ECS UI. Native closures and live View instances are never encoded.
public struct UIComponentSource: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case ui, script, swiftView }
    public var kind: Kind
    public var path: String
    public var identifier: String
    public var contextName: String
    public var inputs: [String: UIValue]
    /// Input names mapped to exported fields of scripts attached to this UI entity.
    public var scriptBindings: [String: UIScriptFieldBinding]
    public var scriptActions: [String: UIScriptActionBinding]

    public init(
        kind: Kind = .ui,
        path: String = "",
        identifier: String = "",
        contextName: String = "",
        inputs: [String: UIValue] = [:],
        scriptBindings: [String: UIScriptFieldBinding] = [:],
        scriptActions: [String: UIScriptActionBinding] = [:]
    ) {
        self.kind = kind
        self.path = path
        self.identifier = identifier
        self.contextName = contextName
        self.inputs = inputs
        self.scriptBindings = scriptBindings
        self.scriptActions = scriptActions
    }

    private enum CodingKeys: String, CodingKey { case kind, path, identifier, contextName, inputs, scriptBindings, scriptActions }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Studio stores mappings as editable JSON strings in flat component fields.
        func mapping<Value: Decodable>(_ key: CodingKeys, _: Value.Type) throws -> [String: Value] {
            if let text = try? container.decode(String.self, forKey: key) {
                return try JSONDecoder().decode([String: Value].self, from: Data(text.utf8))
            }
            return try container.decodeIfPresent([String: Value].self, forKey: key) ?? [:]
        }
        self.init(
            kind: try container.decodeIfPresent(Kind.self, forKey: .kind) ?? .ui,
            path: try container.decodeIfPresent(String.self, forKey: .path) ?? "",
            identifier: try container.decodeIfPresent(String.self, forKey: .identifier) ?? "",
            contextName: try container.decodeIfPresent(String.self, forKey: .contextName) ?? "",
            inputs: try mapping(.inputs, UIValue.self),
            scriptBindings: try mapping(.scriptBindings, UIScriptFieldBinding.self),
            scriptActions: try mapping(.scriptActions, UIScriptActionBinding.self)
        )
    }
}

/// A stored-property binding scoped to the scripts on the same entity as the UI component.
public struct UIScriptFieldBinding: Codable, Hashable, Sendable {
    public var script: String
    public var field: String

    public init(script: String, field: String) {
        self.script = script
        self.field = field
    }
}

/// An action handler on a script attached to the same entity as the UI component.
public struct UIScriptActionBinding: Codable, Hashable, Sendable {
    public var script: String
    public var method: String

    public init(script: String, method: String) {
        self.script = script
        self.method = method
    }
}

/// Runtime services are scoped to a world/project, so concurrently open projects never share UI state.
@MainActor
public final class UIComponentRuntime {
    public var catalog: UICatalog
    public let resources: UISceneResources
    public var defaultContext: UIBindingContext?
    public var contexts: [String: UIBindingContext] = [:]
    public var scriptFactory: (@MainActor (UIComponentSource, UIBindingContext, UISceneResources) throws -> AnyView)?
    private var sessions: [WeakUISession] = []
    package var scriptProjectRoot: URL?
    package typealias CommitScript = @MainActor () -> AnyView
    package var prepareFile: (@MainActor (UIComponentSource, UIBindingContext, UISceneResources) throws -> CommitScript)?
    private var scripts: [WeakScriptMount] = []

    public init(resourceRoot: URL, catalog: UICatalog = .standard) {
        self.resources = UISceneResources(rootURL: resourceRoot)
        self.catalog = catalog
    }

    /// Validates persisted mappings without constructing a view or executing gameplay scripts.
    public func validateScriptBindings(source: UIComponentSource) throws {
        guard !source.scriptBindings.isEmpty || !source.scriptActions.isEmpty else {
            return
        }
        guard source.contextName.isEmpty else {
            throw UIDiagnostic("Script field bindings use an entity-owned context. Clear Data context.")
        }
        if source.kind == .script, scriptFactory != nil {
            return
        }
        guard source.kind == .ui else {
            throw UIDiagnostic("Script field bindings require a .ui source.")
        }
        let document = try resources.load(resources.resolve(source.path))
        if let name = source.scriptBindings.keys.first(where: { name in !document.inputs.contains { $0.name == name } }) {
            throw UIDiagnostic("UI input '\(name)' is not declared in '\(source.path)'.")
        }
        if let name = source.scriptActions.keys.first(where: { key in !document.actions.contains { $0.name == key } }) {
            throw UIDiagnostic("UI action '\(name)' is not declared in '\(source.path)'.")
        }
    }

    public func makeView(source: UIComponentSource, context suppliedContext: UIBindingContext? = nil) throws -> AnyView {
        try validateScriptBindings(source: source)
        let context: UIBindingContext
        if let suppliedContext {
            context = suppliedContext
        } else if source.contextName.isEmpty {
            context = defaultContext ?? UIBindingContext(values: source.inputs)
        } else if let named = contexts[source.contextName] {
            context = named
        } else {
            throw UIDiagnostic("Unknown UI context '\(source.contextName)'.")
        }
        switch source.kind {
        case .ui:
            let url = try resources.resolve(source.path)
            let document = try resources.load(url)
            let session = try UISceneInstance(document: document, context: context, catalog: catalog, resources: resources, sourceURL: url)
            sessions.append(WeakUISession(session))
            return AnyView(UISceneView(session: session))
        case .script:
            guard let scriptFactory else {
                throw UIDiagnostic("This host has no AdaScript UI source provider.")
            }
            let root = try scriptFactory(source, context, resources)
            let mount = ScriptMount(source: source, context: context, root: root)
            scripts.removeAll { $0.value == nil }
            scripts.append(WeakScriptMount(mount))
            return AnyView(MountedScriptView(mount: mount))
        case .swiftView:
            let node = UINodeDescription(type: source.identifier, arguments: source.inputs.mapValues { .init(value: $0) })
            return AnyView(UISceneView(session: try UISceneInstance(document: .init(root: node), context: context, catalog: catalog, resources: resources)))
        }
    }

    /// Prepare all affected mounts before the gameplay host retires the previous generation.
    package func prepareScriptReload(
        _ build: (UIComponentSource, UIBindingContext) throws -> CommitScript?
    ) throws -> @MainActor () -> Void {
        scripts.removeAll { $0.value == nil }
        let candidates = try scripts.compactMap(\.value).compactMap { mount -> (ScriptMount, CommitScript)? in
            guard let root = try build(mount.source, mount.context) else {
                return nil
            }
            return (mount, root)
        }
        return {
            for (mount, root) in candidates {
                mount.context.invalidate()
                mount.root = root()
            }
        }
    }

    /// Revalidates mounted scenes after a file watcher reports a resource change.
    public func reload(_ url: URL, document: UISceneDocument? = nil) throws {
        if url.pathExtension.lowercased() == "ada", let prepareFile {
            let directory = url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
            let commit = try prepareScriptReload { source, context in
                let file = (scriptProjectRoot ?? resources.rootURL.deletingLastPathComponent()).appendingPathComponent(source.path)
                guard file.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath().path == directory.path else {
                    return nil
                }
                return try prepareFile(source, context, resources)
            }
            commit()
            return
        }
        if let document {
            try resources.publish(document, at: url)
        } else {
            resources.invalidate(url)
        }
        sessions.removeAll { $0.value == nil }
        for session in sessions.compactMap(\.value) {
            let candidate = try session.sourceURL.map(resources.load) ?? session.document
            _ = session.update(candidate)
            session.context.invalidate()
        }
    }
}

@MainActor @Observable
private final class ScriptMount {
    let source: UIComponentSource
    let context: UIBindingContext
    var generation: UInt64 = 0
    var root: AnyView { didSet { generation &+= 1 } }

    init(source: UIComponentSource, context: UIBindingContext, root: AnyView) {
        self.source = source
        self.context = context
        self.root = root
    }
}

extension AnyView {
    @MainActor var panelGeneration: UInt64 {
        if let script = content as? MountedScriptView {
            return script.mount.generation
        }
        return (content as? UISceneView)?.session.contentRevision ?? 0
    }

    @MainActor package var spatialGroup: SpatialGroup? {
        let root = (content as? MountedScriptView)?.mount.root ?? self
        return root.content as? SpatialGroup
    }
}

private struct MountedScriptView: View {
    let mount: ScriptMount
    var body: some View { mount.root }
}

private final class WeakScriptMount {
    weak var value: ScriptMount?
    init(_ value: ScriptMount) { self.value = value }
}

private final class WeakUISession {
    weak var value: UISceneInstance?
    init(_ value: UISceneInstance) { self.value = value }
}

/// Insert into a world's resources before loading entities with file-backed UI components.
public struct UIComponentRuntimeResource: Resource {
    public let runtime: UIComponentRuntime
    public init(_ runtime: UIComponentRuntime) { self.runtime = runtime }
}

final class UIComponentStorage: Sendable {
    let source: UIComponentSource?
    let suppliedView: UIView?
    @MainActor private var resolvedView: UIView?
    @MainActor private var runtime: UIComponentRuntime?
    private let worldSpace: Bool
    @MainActor var scriptData: UIScriptBindingData?

    @MainActor func bindingData() -> UIScriptBindingData? {
        guard let source, ((worldSpace || source.kind == .script) && source.contextName.isEmpty) || !source.scriptBindings.isEmpty || !source.scriptActions.isEmpty else {
            return nil
        }
        if let scriptData {
            return scriptData
        }
        let data = UIScriptBindingData(values: source.inputs, actions: source.scriptActions)
        scriptData = data
        return data
    }

    init(view: UIView) {
        worldSpace = false
        suppliedView = view
        source = nil
    }
    init(source: UIComponentSource, worldSpace: Bool) {
        self.worldSpace = worldSpace
        suppliedView = nil
        self.source = source
    }

    @MainActor
    func resolve(runtime: UIComponentRuntime?) throws -> UIView {
        if let suppliedView {
            return suppliedView
        }
        if let resolvedView {
            return resolvedView
        }
        guard let source else {
            throw UIDiagnostic("Missing UI source.")
        }
        let runtime = runtime ?? self.runtime ?? UIComponentRuntime(resourceRoot: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        self.runtime = runtime
        let view = UIContainerView(rootView: try runtime.makeView(source: source, context: bindingData()?.context))
        view.backgroundColor = .clear
        resolvedView = view
        return view
    }
}
