import AdaAssets
import Foundation
import MCP
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

struct EditorCanvasGenerationRequest: Equatable, Sendable {
    enum Reference: Equatable, Sendable {
        case text(String)
        case image(EditorAgentAttachment, Data)
    }

    var kind: EditorCanvasDocument.Kind
    var prompt: String
    var references: [Reference]
    var modelID: String?
    var imageSize: String?
    var imageQuality: String?

    var instructions: String {
        let subject: String
        if kind == .scene {
            subject = """
                Build a small 3D environment with a floor and individually named parts.
                Center it at the origin in a volume roughly 4 meters wide for the camera at (0, 0, 5).
                """
        } else {
            subject = "Build the requested prop or character around the origin at game scale. Give its parts meaningful names."
        }
        return """
            Author a procedural 3D asset for Ada Studio. \(subject)
            Return only a single AdaScript program defining func build(model).
            Interpret the user brief and attached text and image references together as source material.

            Use these model methods with positional arguments:
            box(width, height, depth), sphere(radius, segments),
            cylinder(topRadius, bottomRadius, height, segments), group(),
            name(handle, text), parent(child, parent), place(handle, x, y, z),
            rotate(handle, pitch, yaw, roll), scale(handle, x, y, z),
            material(index, r, g, b), paint(handle, index).
            Y is up. Angles are degrees. RGB channels are 0 to 1.
            Example:
            func build(model) {
                var base = model.box(1.0, 0.1, 1.0);
                model.name(base, "Base");
                model.material(1, 0.5, 0.7, 0.8);
                model.paint(base, 1);
            }

            """
    }

    var input: [[String: String]] {
        let content = references.map { reference in
            switch reference {
            case .text(let text):
                ["type": "input_text", "text": "Text reference:\n\(text)"]
            case let .image(attachment, data):
                ["type": "input_image", "image_url": "data:\(attachment.mimeType);base64,\(data.base64EncodedString())", "detail": "auto"]
            }
        }
        return [["type": "input_text", "text": "Brief:\n\(prompt)"]] + content
    }
}

struct EditorCanvasGenerationFailure: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor
struct EditorCanvasGenerationService {
    typealias Author = @MainActor (EditorCanvasGenerationRequest) async throws -> String
    typealias Publish = @MainActor () throws -> Output
    typealias Run = @MainActor (EditorCanvasGenerationRequest) async throws -> Publish
    let projectURL: URL

    struct ImageRoute: Equatable {
        var label: String
        var size: String
        var quality: String
        var issue: String?
    }

    static let imageSizes = ["1024x1024", "1536x1024", "1024x1536"]
    static let imageQualities = ["low", "medium", "high"]

    func modelIssue(using agent: EditorAgentViewModel) -> String? {
        #if os(macOS) || os(Windows) || os(Linux)
            let settings = agent.settings.configuration
            guard settings.enabled, EditorAgentAuthoringMCPTools.desktopAgentProvider(agent) == .codex else {
                return "Select Codex in Agent Settings to generate from Canvas."
            }
            let home = EditorImageRouting.codexHome(for: settings.target, projectURL: projectURL)
            return EditorCodexImageAccount.CLIAuth.load(codexHome: home) == nil ? "Sign in to Codex to generate from Canvas." : nil
        #else
            return "No compatible generation provider is configured."
        #endif
    }

    func imageRoute(using agent: EditorAgentViewModel) async throws -> ImageRoute {
        let project = try ProjectSystem.loadProject(at: projectURL)
        let config = project.ai.imageGeneration
        guard config.enabled, !EditorImageProviderAuthorization.requiresConfirmation(config, projectURL: projectURL) else {
            throw EditorCanvasGenerationFailure("Enable an image provider in Agent Settings.")
        }
        let routing = imageRouting(using: agent)
        let provider = try routing.resolve(config.provider)
        let issue: String?
        switch provider {
        case .openAI:
            issue = (try? await EditorOpenAIImageCredentialStore().apiKey()) == nil
                ? "Set an image API key or OPENAI_API_KEY." : nil
        case .codex:
            #if os(macOS) || os(Windows) || os(Linux)
                let home = config.provider == EditorImageProvider.followAgent.rawValue
                    ? EditorImageRouting.codexHome(for: agent.settings.configuration.target, projectURL: projectURL) : nil
                issue = EditorCodexImageAccount.CLIAuth.load(codexHome: home) == nil ? "Sign in to Codex to generate from Canvas." : nil
            #else
                issue = "Enable an image provider in Agent Settings."
            #endif
        case .followAgent:
            issue = "Enable an image provider in Agent Settings."
        }
        return ImageRoute(label: "\(provider.title) · \(config.model)", size: config.size, quality: config.quality, issue: issue)
    }

    func generateImage(
        _ request: EditorCanvasGenerationRequest,
        using agent: EditorAgentViewModel
    ) async throws -> Publish {
        let route = try await imageRoute(using: agent)
        if let issue = route.issue {
            throw EditorCanvasGenerationFailure(issue)
        }
        var project = try ProjectSystem.loadProject(at: projectURL)
        try EditorImageProviderAuthorization.validate(project.ai.imageGeneration, projectURL: projectURL)
        _ = try assetsPath()
        if let size = request.imageSize, Self.imageSizes.contains(size) {
            project.ai.imageGeneration.size = size
        }
        if let quality = request.imageQuality, Self.imageQualities.contains(quality) {
            project.ai.imageGeneration.quality = quality
        }

        var text = [request.prompt]
        var source: (EditorAgentAttachment, Data)?
        for reference in request.references {
            switch reference {
            case .text(let brief):
                text.append(brief)
            case let .image(attachment, bytes):
                guard source == nil else {
                    throw EditorCanvasGenerationFailure("Image generation accepts one image reference.")
                }
                source = (attachment, bytes)
            }
        }
        let brief = text.filter { !$0.isEmpty }.joined(separator: "\n\n")
        let prompt = brief.isEmpty ? "Create a variation of the attached image." : brief
        let path = "Generated/Canvas/Image-\(UUID().uuidString.lowercased())"
        let service = EditorAgentImageToolService(
            project: project,
            projectURL: projectURL.resolvingSymlinksInPath().standardizedFileURL,
            httpClient: EditorImageHTTPClient(session: EditorCodexImageGeneration.makeSession()),
            routing: imageRouting(using: agent),
            preparesOnly: true
        )
        let result: EditorGeneratedImageAsset
        if let (attachment, bytes) = source {
            result = try await service.edit(
                prompt: prompt,
                sourceData: bytes,
                uploadName: attachment.name,
                uploadType: attachment.mimeType,
                destinationPath: path
            )
        } else {
            result = try await service.generate(prompt: prompt, destinationPath: path)
        }
        let relativeAssets = project.paths.assets ?? "Assets"
        return {
            let root = projectURL.resolvingSymlinksInPath().standardizedFileURL
            let assets = root.appendingPathComponent(relativeAssets).resolvingSymlinksInPath().standardizedFileURL
            let destination = root.appendingPathComponent(result.relativePath)
            let directory = destination.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
            guard assets.pathComponents.starts(with: root.pathComponents), directory.pathComponents.starts(with: assets.pathComponents) else {
                throw EditorCanvasGenerationFailure("The generated files folder is outside the project Assets folder.")
            }
            try EditorAgentImageToolService.publish(result, to: directory.appendingPathComponent(destination.lastPathComponent))
            return Output(assetPath: result.relativePath)
        }
    }

    private func imageRouting(using agent: EditorAgentViewModel) -> EditorImageRouting {
        #if os(macOS) || os(Windows) || os(Linux)
            let provider = EditorAgentAuthoringMCPTools.desktopAgentProvider(agent)
            let home = EditorImageRouting.codexHome(for: agent.settings.configuration.target, projectURL: projectURL)
            let selectedModel = agent.currentSessionConfiguration.selectors.first { $0.category == .model }?.currentValueID
            return EditorImageRouting(
                activeProvider: provider,
                codexAccount: { try await EditorCodexImageAccount.desktop(forceRefresh: $0) },
                followedCodexAccount: { try await EditorCodexImageAccount.desktop(forceRefresh: $0, codexHome: home, preferredModel: selectedModel) }
            )
        #else
            return EditorImageRouting()
        #endif
    }

    func author(_ request: EditorCanvasGenerationRequest, using agent: EditorAgentViewModel) async throws -> String {
        #if os(macOS) || os(Windows) || os(Linux)
            let settings = agent.settings.configuration
            guard settings.enabled, EditorAgentAuthoringMCPTools.desktopAgentProvider(agent) == .codex else {
                throw EditorCanvasGenerationFailure("Select Codex in Agent Settings to generate from Canvas.")
            }
            let home = EditorImageRouting.codexHome(for: settings.target, projectURL: projectURL)
            let selectedModel = agent.currentSessionConfiguration.selectors.first { $0.category == .model }?.currentValueID
            guard let account = try await EditorCodexImageAccount.desktop(
                forceRefresh: false,
                codexHome: home,
                preferredModel: request.modelID ?? selectedModel
            ) else {
                throw EditorCanvasGenerationFailure("Sign in to Codex to generate from Canvas.")
            }
            return try await Self.author(request, account: account, client: EditorImageHTTPClient(session: EditorCodexImageGeneration.makeSession()))
        #else
            throw EditorAgentServiceError.unsupportedPlatform
        #endif
    }

    static func author(
        _ input: EditorCanvasGenerationRequest, account: EditorCodexImageAccount, client: any EditorImageGenerationHTTPClient
    ) async throws -> String {
        guard let endpoint = URL(string: "https://chatgpt.com/backend-api/codex/responses") else {
            throw EditorAgentImageToolError.invalidHTTPResponse
        }
        var request = URLRequest(url: endpoint, timeoutInterval: 180)
        request.httpMethod = "POST"
        request.setValue("Bearer \(account.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(account.accountID, forHTTPHeaderField: "ChatGPT-Account-Id")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("AdaStudio", forHTTPHeaderField: "originator")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": account.model,
            "instructions": input.instructions,
            "input": [["type": "message", "role": "user", "content": input.input]],
            "tools": [],
            "tool_choice": "none",
            "store": false,
            "stream": true,
        ])
        let (data, response) = try await client.data(for: request)
        try Task.checkCancellation()
        if response.statusCode == 401 || response.statusCode == 403 {
            throw EditorCanvasGenerationFailure("Sign in to Codex to generate from Canvas.")
        }
        guard (200..<300).contains(response.statusCode) else {
            throw EditorCanvasGenerationFailure("Codex could not generate the asset (HTTP \(response.statusCode)).")
        }
        return try completedText(data)
    }

    private struct ResponseEvent: Decodable {
        struct Content: Decodable {
            var type: String
            var text: String?
        }

        struct Output: Decodable {
            var type: String
            var content: [Content]?
        }

        struct Response: Decodable {
            var output: [Output]
        }

        var type: String
        var response: Response?
    }

    private static func completedText(_ data: Data) throws -> String {
        let decoder = JSONDecoder()
        for line in data.split(separator: 0x0A) where line.starts(with: "data:".utf8) {
            guard let event = try? decoder.decode(ResponseEvent.self, from: Data(line.dropFirst(5))) else { continue }
            if event.type == "response.completed" {
                let text = event.response?.output.filter { $0.type == "message" }
                    .flatMap { $0.content ?? [] }.filter { $0.type == "output_text" }.compactMap(\.text).joined(separator: "\n")
                if let text, !text.isEmpty {
                    return text
                }
                break
            }
            if ["response.failed", "response.incomplete", "error"].contains(event.type) {
                break
            }
        }
        throw EditorCanvasGenerationFailure("The agent did not finish generating the asset.")
    }

    struct Output {
        var assetPath: String
        var sceneYAML: String?
    }

    func render(_ reply: String, kind: EditorCanvasDocument.Kind) throws -> Output {
        let source = try script(from: reply)
        let path = try outputPath(prefix: kind == .scene ? "Scene-Layout" : "Model", extension: "glb")
        let generated = try EditorAgentGeneratorToolService(projectURL: projectURL)
            .execute(name: "editor.model.generate", arguments: ["source": .string(source), "destination": .string(path)])
        let url = projectURL.appendingPathComponent(path)
        var usable = false
        defer { if !usable { try? FileManager.default.removeItem(at: url) } }
        guard let reference = generated["assetReference"] as? String else {
            throw EditorCanvasGenerationFailure("Unable to reference the generated model.")
        }
        _ = try NativeGLTFLoader().load(data: Data(contentsOf: url), baseURL: url.deletingLastPathComponent())
        if kind == .scene {
            var scene = EditorSceneModel.default(projectName: "Canvas Scene")
            let layout = scene.addEntity(template: .importedModel3D, parentID: "root")
            scene.updateField(
                typeName: EditorBuiltInComponentType.model3DSource,
                field: EditorComponentField(key: "source", label: "Model", kind: .assetReference),
                value: reference,
                in: layout.id
            )
            _ = scene.addEntity(template: .camera3D, parentID: "root")
            _ = scene.addEntity(template: .directionalLight3D, parentID: "root")
            scene.selectEntity(layout.id)
            let yaml = try scene.encodedYAML()
            _ = try EditorSceneModel.decode(from: yaml)
            usable = true
            return Output(assetPath: path, sceneYAML: yaml)
        }
        usable = true
        return Output(assetPath: path)
    }

    func saveScene(_ yaml: String) throws -> String {
        _ = try EditorSceneModel.decode(from: yaml)
        let path = try outputPath(prefix: "Scene", extension: "ascn")
        let root = projectURL.resolvingSymlinksInPath().standardizedFileURL
        let url = root.appendingPathComponent(path).resolvingSymlinksInPath().standardizedFileURL
        let assets = root.appendingPathComponent(try assetsPath()).resolvingSymlinksInPath().standardizedFileURL
        guard url.pathComponents.starts(with: assets.pathComponents), url.pathComponents.count > assets.pathComponents.count else {
            throw EditorCanvasGenerationFailure("The generated files folder is outside the project Assets folder.")
        }
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let staged = directory.appendingPathComponent(".canvas-scene-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: staged) }
        try Data(yaml.utf8).write(to: staged, options: .withoutOverwriting)
        try FileManager.default.moveItem(at: staged, to: url)
        return path
    }

    private func outputPath(prefix: String, extension ext: String) throws -> String {
        let assets = try assetsPath()
        let directory = assets.isEmpty ? "Generated/Canvas" : "\(assets)/Generated/Canvas"
        return "\(directory)/\(prefix)-\(UUID().uuidString.lowercased()).\(ext)"
    }

    private func assetsPath() throws -> String {
        let path = try ProjectSystem.loadProject(at: projectURL).paths.assets ?? "Assets"
        let root = projectURL.resolvingSymlinksInPath().standardizedFileURL
        let assets = root.appendingPathComponent(path).resolvingSymlinksInPath().standardizedFileURL
        guard assets.pathComponents.starts(with: root.pathComponents) else {
            throw EditorCanvasGenerationFailure("The Assets folder is outside the project.")
        }
        return assets.pathComponents.dropFirst(root.pathComponents.count).joined(separator: "/")
    }

    private func script(from reply: String) throws -> String {
        let fence = String(repeating: "\u{60}", count: 3)
        var source = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if source.hasPrefix(fence), source.hasSuffix(fence), let start = source.firstIndex(of: "\n") {
            source = String(source[source.index(after: start)...].dropLast(fence.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !source.isEmpty, source.utf8.count <= 64 * 1024 else {
            throw EditorCanvasGenerationFailure("The agent returned an empty or oversized generator script.")
        }
        return source
    }
}
