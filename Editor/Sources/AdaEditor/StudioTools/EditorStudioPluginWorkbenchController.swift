import AdaScripting
import AdaUIDescription
import Foundation
import Synchronization

/// A data source for Studio's reusable asset gallery. Callbacks run inside the restricted VM.
@MainActor
final class EditorStudioPluginWorkbenchController {
    struct Layout: Decodable, Sendable {
        struct Store: Decodable, Sendable {
            let id: String
            let title: String
            let homepage: URL
            let folderImport: Bool?
        }

        struct Actions: Decodable, Sendable {
            let filter: String
            let identify: String
            let attachment: String
            let networkResult: String?
            /// API 4: scene actions handled by plugin callbacks instead of host commands.
            let commands: [String]?

            var callbacks: [String] { [filter, identify, attachment] + (networkResult.map { [$0] } ?? []) + (commands ?? []) }
        }

        let version: Int
        let title: EditorStudioPluginManifest.LocalizedText
        let stores: [Store]
        let actions: Actions
        let scene: UISceneDocument
        let strings: [String: EditorStudioPluginManifest.LocalizedText]
        let legacyDirectory: String?
        let detailsWidth: Float
        let wideAt: Float

        static func decode(_ data: Data, apiVersion: Int) throws -> Self {
            let layout = try JSONDecoder().decode(Self.self, from: data)
            guard [3, 4].contains(apiVersion),
                  apiVersion != 4 || layout.actions.networkResult?.isEmpty == false,
                  apiVersion == 4 || layout.actions.commands == nil, (layout.actions.commands?.count ?? 0) <= 24,
                  Set(layout.actions.commands ?? []).count == (layout.actions.commands?.count ?? 0),
                  layout.version == 2, layout.title.isValidDescription, layout.strings.count <= 96,
                  layout.strings.values.allSatisfy(\.isValidDescription), (180...540).contains(layout.detailsWidth),
                  (500...1_200).contains(layout.wideAt), layout.wideAt - layout.detailsWidth >= 240,
                  (1...8).contains(layout.stores.count), Set(layout.stores.map(\.id)).count == layout.stores.count,
                  layout.stores.allSatisfy({ store in
                      EditorStudioPluginLibrary.Store(rawValue: store.id) != nil && !store.title.isEmpty && store.title.utf8.count <= 128 &&
                      EditorStudioPluginWorkbenchController.isPublicHTTPS(store.homepage)
                  }) else { throw EditorStudioPluginManifest.Failure.manifest }
            try layout.scene.validate()
            var count = 0
            layout.scene.root.visit { _ in count += 1 }
            guard count <= 200, layout.scene.actions.count <= 30 else { throw EditorStudioPluginManifest.Failure.manifest }
            return layout
        }
    }

    nonisolated let layout: Layout
    private let runtime: AdaScriptToolRuntime
    private let definition: EditorStudioToolDefinition
    nonisolated let access = EditorStudioPluginAccess()
    /// The consented URL policy for API 4 plugins; nil for plugins without network access.
    nonisolated let networkPolicy: EditorStudioNetworkPolicy?
    nonisolated let pluginID: String

    init(definition: EditorStudioToolDefinition) throws {
        let apiVersion = definition.schema.apiVersion
        let permissions = definition.schema.permissions
        let supported = apiVersion == 3 && permissions == [.pluginLibrary] ||
            apiVersion == 4 && permissions == [.pluginLibrary, .network]
        guard let manifest = definition.manifest, manifest.version == 2, let file = try manifest.workbenchURL(in: definition.directory), supported else {
            throw EditorStudioPluginManifest.Failure.manifest
        }
        layout = try Layout.decode(EditorStudioPluginManifest.readFile(file), apiVersion: apiVersion)
        self.definition = definition
        networkPolicy = apiVersion == 4 ? manifest.network : nil
        pluginID = definition.schema.id
        runtime = try AdaScriptToolRuntime(
            sources: definition.sources,
            schema: definition.schema,
            grantedPermissions: [],
            readOnlyTool: true,
            studioVersion: definition.studioVersion
        )
        for callback in layout.actions.callbacks + manifest.actions.map(\.binding) {
            try runtime.validateAction(callback)
        }
    }

    func call(_ action: String, _ input: UIValue) throws -> UIValue {
        try access.require()
        return try runtime.performControllerAction(action, input: input, network: definition.schema.apiVersion == 4)
    }

    func callForAI(_ action: String, _ input: UIValue) throws -> UIValue {
        try access.require()
        guard definition.manifest?.actions.contains(where: { $0.binding == action }) == true else {
            throw EditorStudioPluginManifest.Failure.manifest
        }
        let tool = try AdaScriptToolRuntime(
            sources: definition.sources,
            schema: definition.schema,
            grantedPermissions: [],
            readOnlyTool: true,
            studioVersion: definition.studioVersion
        )
        return try tool.performControllerAction(action, input: input)
    }

    /// Resolve components once in the host. The script decides which storefront and listing forms it accepts.
    nonisolated static func listingInput(_ raw: String) throws -> UIValue {
        guard raw.utf8.count <= 2_048,
              let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)), isPublicHTTPS(url),
              let host = url.host?.lowercased() else { throw EditorStudioPluginManifest.Failure.unavailable }
        let parts = url.path.split(separator: "/").map(String.init)
        let simple = parts.dropFirst().allSatisfy { part in
            part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
        }
        return .object([
            "host": .string(host), "path": .string("/" + parts.joined(separator: "/")), "segments": .array(parts.map(UIValue.string)),
            "lastUUID": .string(parts.last.flatMap(UUID.init(uuidString:))?.uuidString.lowercased() ?? ""), "simplePath": .bool(simple)
        ])
    }

    nonisolated static func isPublicHTTPS(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.isEmpty == false && url.user == nil && url.password == nil && url.port == nil
    }
}

/// Serialize scoped storage commits with package replacement and access revocation.
final class EditorStudioPluginAccess: Sendable {
    private let active = Mutex(true)

    func require() throws {
        guard active.withLock({ $0 }) else { throw EditorStudioPluginManifest.Failure.unavailable }
    }

    func retire() { active.withLock { $0 = false } }

    func commit<T: Sendable>(retiring: Bool = false, _ operation: () throws -> T) throws -> T {
        try active.withLock { active in
            guard active else { throw EditorStudioPluginManifest.Failure.unavailable }
            try Task.checkCancellation()
            let result = try operation()
            if retiring { active = false }
            return result
        }
    }
}
