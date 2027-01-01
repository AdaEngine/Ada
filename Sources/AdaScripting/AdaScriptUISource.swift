import AdaRender
import AdaScriptCompilerCore
import AdaUI
import Foundation

extension NativeViewSession {
    var requiresWorldReload: Bool {
        scripts.values.contains { program in
            program.inputs.contains { input in
                input.annotations.contains { ["component", "res", "resource"].contains($0.name) }
            }
        }
    }
}

extension UIComponentRuntime {
    @MainActor
    func prepareViews(_ sources: [AdaScriptSource], snapshots: [ObjectIdentifier: [String: UIValue]]) throws -> @MainActor () -> Void {
        try prepareScriptReload { source, context in
            let file = source.path.replacingOccurrences(of: "\\", with: "/")
            let relative = file.hasPrefix("Sources/") ? String(file.dropFirst(8)) : file
            guard let match = sources.first(where: { $0.path == file || $0.path == relative || $0.path.hasSuffix("/" + file) }) else {
                throw UIDiagnostic("Missing mounted source '\(file)'")
            }
            func directory(_ path: String) -> Substring {
                path[..<(path.lastIndex(of: "/") ?? path.startIndex)]
            }
            let folder = directory(match.path)
            let module = sources.filter { directory($0.path) == folder }
            let registry = try NativeViewRegistry(catalog: catalog, resources: resources)
            return try Self.prepare(module, source: source, context: context, registry: registry, snapshot: snapshots[ObjectIdentifier(context)] ?? [:])
        }
    }

    @MainActor
    private static func prepare(
        _ module: [AdaScriptSource],
        source: UIComponentSource,
        context: UIBindingContext,
        registry: NativeViewRegistry,
        snapshot: [String: UIValue]?
    ) throws -> CommitScript {
        let identifier = try AdaScriptUISource.identifier(in: module, requested: source.identifier)
        let shadow = UIBindingContext(values: snapshot ?? [:], parent: context)
        let trial = try NativeViewSession(sources: module, registry: registry, context: shadow)
        // A file watcher cannot replace scheduler access metadata or read a live world.
        if snapshot == nil, context.requiresWorldReload || trial.requiresWorldReload {
            throw UIDiagnostic("Reload ECS-backed views through AdaScriptPlugin.reload with the running world.")
        }
        _ = try trial.observed(identifier, source: source, validateInitialFrame: true)
        let session = try NativeViewSession(sources: module, registry: registry, context: context)
        let root = try session.observed(identifier, source: source, initialize: false)
        var updates = snapshot ?? [:]
        for field in session.scripts[identifier]?.inputs ?? [] where context.value(field.name) == nil {
            updates[field.name] = shadow.value(field.name)
        }
        return {
            context.requiresWorldReload = session.requiresWorldReload
            for (key, value) in updates { context.set(key, to: value) }
            return root
        }
    }

    /// Installs the optional AdaScript source provider in this host's UI runtime.
    @MainActor
    public func enableAdaScript(sourceRoot: URL? = nil) {
        let project = sourceRoot ?? resources.rootURL.deletingLastPathComponent()
        scriptProjectRoot = project
        let catalog = catalog
        prepareFile = { source, context, resources in
            let module = try AdaScriptUISource.projectSources(path: source.path, project: project)
            let registry = try NativeViewRegistry(catalog: catalog, resources: resources)
            return try Self.prepare(module, source: source, context: context, registry: registry, snapshot: nil)
        }
        let provider: @MainActor (UIComponentSource, UIBindingContext, UISceneResources) throws -> AnyView = { source, context, resources in
            let sources = try AdaScriptUISource.projectSources(path: source.path, project: project)
            let identifier = try AdaScriptUISource.identifier(in: sources, requested: source.identifier)
            let session = try NativeViewSession(sources: sources, registry: NativeViewRegistry(catalog: catalog, resources: resources), context: context)
            let view = try session.observed(identifier, source: source)
            context.requiresWorldReload = session.requiresWorldReload
            return view
        }
        scriptFactory = provider
        // Keep the included script's document catalog separate to prevent recursive includes.
        let descriptor = UINativeViewDescriptor(signature: .init(
            id: "AdaScript", name: "AdaScript", parameters: [
                .init("path", type: .string), .init("identifier", type: .string),
                .init("inputs", type: .object, defaultValue: .object([:]))
            ]
        )) { arguments in
            guard let resources = arguments.resources, case let .object(values) = arguments.arguments["inputs"] else {
                throw UIDiagnostic("Missing script resources or inputs")
            }
            let source = UIComponentSource(
                kind: .script, path: arguments.string("path"), identifier: arguments.string("identifier"), inputs: values
            )
            return try provider(source, UIBindingContext(values: values, parent: arguments.context), resources)
        }
        if catalog.views["AdaScript"] == nil, let extended = try? catalog.adding(views: [descriptor]) {
            self.catalog = extended
        }
    }
}

extension UIComponent {
    @MainActor
    public init(
        script path: String,
        identifier: String? = nil,
        behaviour: Behaviour = .overlay,
        windowRef: WindowRef = .primary,
        resourceRoot: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    ) throws {
        self.init(source: .init(kind: .script, path: path, identifier: identifier ?? ""), behaviour: behaviour, windowRef: windowRef)
        _ = resourceRoot
        throw UIDiagnostic("AdaUI views in AdaScript are temporarily unavailable.")
    }
}

public enum AdaScriptUISource {
    static func projectSources(path: String, project: URL) throws -> [AdaScriptSource] {
        let root = project.standardizedFileURL.resolvingSymlinksInPath()
        let directory = root.appendingPathComponent("Sources", isDirectory: true)
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.first == "Sources", path.hasSuffix(".ada"), !path.contains("\\"), !path.contains(":"),
            parts.allSatisfy({ !$0.isEmpty && $0 != ".." && $0 != "." }) else {
            throw UIDiagnostic("Expected a relative Sources/*.ada path.")
        }
        let source = root.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()
        guard source.path.hasPrefix(directory.path + "/") else { throw UIDiagnostic("UI source escapes project sources.") }
        let settings = try AdaScriptProjectSettings.load(at: root)
        let module = try sources(at: source) { url in
            let relative = String(url.path.dropFirst(root.path.count + 1))
            return settings?.build.includes(relative) != false
        }
        return try AdaScriptConditionalCompilation(sources: module, context: settings?.context() ?? .init()).sources
    }

    /// Loads a source file with sibling module sources, in deterministic order.
    public static func sources(at url: URL) throws -> [AdaScriptSource] {
        try sources(at: url, including: { _ in true })
    }

    private static func sources(at url: URL, including: (URL) -> Bool) throws -> [AdaScriptSource] {
        let directory = url.deletingLastPathComponent()
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "ada" && including($0) }.sorted { $0.path < $1.path }
        guard urls.contains(where: { $0.standardizedFileURL.path == url.standardizedFileURL.path }) else {
            throw UIDiagnostic("Missing AdaScript file: \(url.path)")
        }
        return try urls.map { file in
            guard file.resolvingSymlinksInPath().deletingLastPathComponent().path == directory.resolvingSymlinksInPath().path else {
                throw UIDiagnostic("UI module contains an external source.")
            }
            return AdaScriptSource(path: file.path, source: try String(contentsOf: file, encoding: .utf8))
        }
    }

    public static func identifier(in sources: [AdaScriptSource], requested: String = "") throws -> String {
        let declarations = try AdaScriptViewScanner.declarations(in: sources)
        if !requested.isEmpty {
            guard declarations.contains(where: { $0.identifier == requested }) else {
                throw UIDiagnostic("Unknown AdaScript View '\(requested)'.")
            }
            return requested
        }
        guard declarations.count == 1, let declaration = declarations.first else {
            throw UIDiagnostic("Specify a View identifier when a module contains multiple @view declarations.")
        }
        return declaration.identifier
    }
}
