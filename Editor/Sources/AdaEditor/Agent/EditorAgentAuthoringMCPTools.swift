import Foundation
import MCP

/// Desktop and mobile share the same knowledge and native asset services.
@MainActor
enum EditorAgentAuthoringMCPTools {
    static func tools() -> [Tool] {
        EditorAgentStudioAuthoring.tools() + EditorAgentAnimationTools.tools() + EditorAgentPublicationTools.tools() + EditorAgentKnowledgeTools.tools() + EditorAgentAssetTools.tools().filter {
            // Desktop scene edits must enter the open document's revision/undo path.
            // Image analysis requires a provider callback installed by the mobile host.
            !["editor.scene.asset.assign", "editor.image.read"].contains($0.name)
        }
    }

    static func handle(name: String, arguments: [String: Value]) async -> CallTool.Result? {
        guard let tool = tools().first(where: { $0.name == name }) else {
            return nil
        }
        do {
            guard let viewModel = EditorAgentMCPTools.shared.activeViewModel, let projectURL = viewModel.projectURL else {
                throw AuthoringError("Open an Ada project in Ada Studio first.")
            }
            if name == "editor.community.submit", viewModel.workbench.openDocuments.contains(where: \.isDirty) {
                throw AuthoringError("Save open documents before submitting the app for review.")
            }
            if tool.annotations?.readOnlyHint != true {
                let paths = [arguments["path"]?.stringValue, arguments["destination"]?.stringValue, arguments["previewPath"]?.stringValue].compactMap { $0 }
                let targets = Set(paths.map { projectURL.appendingPathComponent($0).resolvingSymlinksInPath().standardizedFileURL })
                let dirty = viewModel.workbench.openDocuments.contains { document in
                    let file = projectURL.appendingPathComponent(document.relativePath).resolvingSymlinksInPath().standardizedFileURL
                    return document.isDirty && targets.contains(file)
                }
                guard !dirty else { throw AuthoringError("Save the target document before editing its asset file with a tool.") }
            }
            var toolArguments = arguments
            var imageRouting = EditorImageRouting()
            if name == "editor.image.generate" {
                imageRouting = await desktopImageRouting(projectURL: projectURL, arguments: &toolArguments)
            }
            let result = try await execute(name: name, arguments: toolArguments, projectURL: projectURL, imageRouting: imageRouting)
            if tool.annotations?.readOnlyHint != true { viewModel.refreshProjectFiles(logsRefresh: false) }
            return result
        } catch {
            return .init(content: [.text(text: error.localizedDescription, annotations: nil, _meta: nil)], isError: true)
        }
    }

    static func execute(
        name: String,
        arguments: [String: Value],
        projectURL: URL,
        imageRouting: EditorImageRouting = .init()
    ) async throws -> CallTool.Result {
        let payload: [String: Any]
        if EditorAgentStudioAuthoring.tools().contains(where: { $0.name == name }), let viewModel = EditorAgentMCPTools.shared.activeViewModel {
            payload = try await EditorAgentStudioAuthoring.execute(name, arguments: arguments, in: viewModel)
        } else if name.hasPrefix("editor.animation."), let viewModel = EditorAgentMCPTools.shared.activeViewModel {
            payload = try await EditorAgentAnimationTools.execute(name: name, arguments: arguments, viewModel: viewModel)
        } else if name == "editor.community.submit" {
            payload = try await EditorAgentPublicationTools.submit(projectURL: projectURL, arguments: arguments)
        } else if EditorAgentKnowledgeTools.tools().contains(where: { $0.name == name }) {
            payload = try EditorAgentKnowledge.query(name: name, arguments: arguments)
        } else {
            payload = try await EditorAgentAssetToolService(
                projectURL: projectURL,
                imageClient: EditorImageHTTPClient(session: EditorCodexImageGeneration.makeSession()),
                imageRouting: imageRouting
            ).execute(name: name, arguments: arguments)
        }
        let data = try name.hasPrefix("editor.animation.") ? EditorAnimationAuthoringService.responseData(payload)
            : JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        return .init(content: [.text(text: try EditorAgentToolEncoding.string(data), annotations: nil, _meta: nil)], isError: false)
    }

    static func desktopAgentProvider(_ agent: EditorAgentViewModel) -> EditorImageProvider? {
        let target = agent.settings.configuration.target
        let usesCodex = agent.catalog.installed.contains { $0.id == "codex-acp" && $0.target == target }
            || EditorImageRouting.isCodexCommand(target.command)
        return usesCodex ? .codex : nil
    }

    private static func desktopImageRouting(projectURL: URL, arguments: inout [String: Value]) async -> EditorImageRouting {
        #if os(macOS) || os(Windows) || os(Linux)
            let activeProvider: EditorImageProvider?
            let followedAccount: (@Sendable (Bool) async throws -> EditorCodexImageAccount?)?
            #if os(macOS) || os(Windows)
                let scopeID = arguments.removeValue(forKey: EditorAgentImageScopes.toolArgument)?.stringValue
                if let scope = await EditorAgentImageScopes.shared.scope(scopeID, project: projectURL) {
                    activeProvider = .codex
                    followedAccount = { forceRefresh in
                        try await EditorCodexImageAccount.desktop(forceRefresh: forceRefresh, codexHome: scope.codexHome, preferredModel: scope.model)
                    }
                } else {
                    activeProvider = nil
                    followedAccount = nil
                }
            #else
                activeProvider = nil
                followedAccount = nil
            #endif
            return EditorImageRouting(
                activeProvider: activeProvider,
                codexAccount: { try await EditorCodexImageAccount.desktop(forceRefresh: $0) },
                followedCodexAccount: followedAccount
            )
        #else
            return EditorImageRouting()
        #endif
    }

    private struct AuthoringError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
