import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

enum EditorImageProvider: String, CaseIterable, Sendable {
    case followAgent
    case codex
    case openAI = "openai"

    init?(setting: String) {
        guard let provider = Self.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(setting) == .orderedSame }) else {
            return nil
        }
        self = provider
    }

    var title: String {
        switch self {
        case .followAgent: "Follow agent"
        case .codex: "Codex"
        case .openAI: "OpenAI API"
        }
    }
}

struct EditorCodexImageAccount: Sendable {
    let accessToken: String
    let accountID: String
    let model: String

    static func selectModel(preferred: String?, accessToken: String, accountID: String) async throws -> String {
        let request = try EditorProviderModelCatalog.codexRequest(accessToken: accessToken, accountID: accountID)
        let catalog = try await EditorProviderModelCatalog.fetch(request, session: EditorCodexImageGeneration.makeSession()).map(\.id)
        let preferredID = preferred?.split(separator: ":").last.map(String.init)
        if let preferredID, catalog.contains(preferredID) {
            return preferredID
        }
        if catalog.contains("gpt-6.2-sol") {
            return "gpt-6.2-sol"
        }
        guard let model = catalog.max(by: { $0.compare($1, options: .numeric) == .orderedAscending }) else {
            throw EditorProviderModelCatalog.CatalogError.empty
        }
        return model
    }

    #if os(macOS) || os(Windows) || os(Linux)
        struct CLIAuth: Decodable {
            struct Tokens: Decodable {
                let accessToken: String
                let accountID: String

                enum CodingKeys: String, CodingKey {
                    case accessToken = "access_token"
                    case accountID = "account_id"
                }
            }

            let tokens: Tokens

            static func load(codexHome: URL? = nil) -> Tokens? {
                let environment = ProcessInfo.processInfo.environment
                let home = codexHome ?? environment["CODEX_HOME"].map { URL(fileURLWithPath: $0, isDirectory: true) }
                    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
                guard let data = try? Data(contentsOf: home.appendingPathComponent("auth.json")),
                    let auth = try? JSONDecoder().decode(Self.self, from: data),
                    !auth.tokens.accessToken.isEmpty, !auth.tokens.accountID.isEmpty
                else { return nil }
                return auth.tokens
            }
        }

        static func desktop(forceRefresh: Bool, codexHome: URL? = nil, preferredModel: String? = nil) async throws -> Self? {
            // The CLI owns refresh and storage for the host's Codex sign-in.
            guard !forceRefresh, let tokens = CLIAuth.load(codexHome: codexHome) else {
                return nil
            }
            let model = try await selectModel(preferred: preferredModel, accessToken: tokens.accessToken, accountID: tokens.accountID)
            return Self(accessToken: tokens.accessToken, accountID: tokens.accountID, model: model)
        }
    #endif
}

struct EditorImageRouting: Sendable {
    var activeProvider: EditorImageProvider?
    var codexAccount: (@Sendable (_ forceRefresh: Bool) async throws -> EditorCodexImageAccount?)?
    var followedCodexAccount: (@Sendable (_ forceRefresh: Bool) async throws -> EditorCodexImageAccount?)?

    static func isCodexCommand(_ command: String?) -> Bool {
        guard let command else {
            return false
        }
        let name = URL(fileURLWithPath: command).lastPathComponent.lowercased()
        return name == "codex-acp" || name == "codex-acp.exe" || name.hasPrefix("codex-acp-")
    }

    static func codexHome(for target: AdaProjectAgentTarget, projectURL: URL) -> URL? {
        guard let home = target.environment["CODEX_HOME"], !home.isEmpty else {
            return nil
        }
        let cwd = target.cwd?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let workingDirectory = cwd.isEmpty ? projectURL : projectURL.appendingPathComponent(cwd, isDirectory: true).standardizedFileURL
        return URL(fileURLWithPath: home, isDirectory: true, relativeTo: workingDirectory).standardizedFileURL
    }

    #if os(iOS) || os(Android) || os(visionOS)
        static func mobile(activeProvider: EditorImageProvider?, preferredCodexModel: String?) -> Self {
            Self(activeProvider: activeProvider, codexAccount: { forceRefresh in
                try await MobileCodexOAuth.refresh(force: forceRefresh)
                guard let auth = await MainActor.run(body: { MobileCodexCredentialStore.load() }), let accountID = auth.accountID else {
                    return nil
                }
                let model = try await EditorCodexImageAccount.selectModel(preferred: preferredCodexModel, accessToken: auth.accessToken, accountID: accountID)
                return EditorCodexImageAccount(accessToken: auth.accessToken, accountID: accountID, model: model)
            })
        }
    #endif

    func resolve(_ provider: String) throws -> EditorImageProvider {
        guard let configured = EditorImageProvider(setting: provider) else {
            throw EditorAgentImageToolError.unsupportedProvider(provider)
        }
        guard configured == .followAgent else {
            return configured
        }
        guard let activeProvider, activeProvider != .followAgent else {
            throw EditorAgentImageToolError.chooseProvider
        }
        return activeProvider
    }
}

@MainActor
enum EditorImageProviderAuthorization {
    static func validate(_ config: AdaProjectImageGeneration, projectURL: URL) throws {
        guard !requiresConfirmation(config, projectURL: projectURL) else {
            throw EditorAgentImageToolError.configureProviderInStudio
        }
    }

    static func requiresConfirmation(_ config: AdaProjectImageGeneration, projectURL: URL) -> Bool {
        guard config.enabled, let provider = EditorImageProvider(setting: config.provider) else {
            return false
        }
        let authorized = UserDefaults.standard.string(forKey: key(projectURL))
        if authorized == nil, provider == .openAI {
            return false
        }
        return authorized != value(provider: provider, enabled: true)
    }

    static func record(_ config: AdaProjectImageGeneration, projectURL: URL) {
        guard let provider = EditorImageProvider(setting: config.provider) else {
            return
        }
        UserDefaults.standard.set(value(provider: provider, enabled: config.enabled), forKey: key(projectURL))
    }

    static func clear(projectURL: URL) {
        UserDefaults.standard.removeObject(forKey: key(projectURL))
    }

    private static func key(_ url: URL) -> String {
        "AdaEditor.ImageProviderAuthorization." + url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private static func value(provider: EditorImageProvider, enabled: Bool) -> String {
        "\(provider.rawValue):\(enabled)"
    }
}

struct EditorCodexImageGeneration: Sendable {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 185
        return URLSession(configuration: config, delegate: RejectRedirect(), delegateQueue: nil)
    }()

    private struct Event: Decodable {
        struct Item: Decodable {
            let type: String
            let result: String?
        }

        struct Response: Decodable {
            let output: [Item]?
        }

        let type: String
        let item: Item?
        let response: Response?
    }

    private final class RejectRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    var client: any EditorImageGenerationHTTPClient
    var account: @Sendable (Bool) async throws -> EditorCodexImageAccount?

    func generate(
        prompt: String,
        source: (data: Data, mimeType: String)? = nil,
        configuration: AdaProjectImageGeneration
    ) async throws -> Data {
        var input = [["type": "input_text", "text": prompt]]
        if let source {
            input.append(["type": "input_image", "image_url": "data:\(source.mimeType);base64,\(source.data.base64EncodedString())", "detail": "auto"])
        }
        let tool: [String: String] = [
            "type": "image_generation",
            "model": configuration.model,
            "size": configuration.size,
            "quality": configuration.quality,
            "background": configuration.background,
            "output_format": configuration.outputFormat,
            "action": source == nil ? "generate" : "edit",
        ]
        guard let endpoint = URL(string: "https://chatgpt.com/backend-api/codex/responses") else {
            throw EditorAgentImageToolError.invalidHTTPResponse
        }

        var originalAccountID: String?
        for forceRefresh in [false, true] {
            try Task.checkCancellation()
            let credentials: EditorCodexImageAccount
            do {
                guard let connected = try await account(forceRefresh) else { throw EditorAgentImageToolError.missingCodexAccount }
                credentials = connected
            } catch EditorProviderModelCatalog.CatalogError.http(401) where !forceRefresh {
                continue
            }
            guard originalAccountID == nil || originalAccountID == credentials.accountID else {
                throw EditorAgentImageToolError.missingCodexAccount
            }
            originalAccountID = credentials.accountID
            var request = URLRequest(url: endpoint, timeoutInterval: 180)
            request.httpMethod = "POST"
            request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue(credentials.accountID, forHTTPHeaderField: "ChatGPT-Account-Id")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            request.setValue("AdaStudio", forHTTPHeaderField: "originator")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "model": credentials.model,
                "instructions": "Fulfill the request using the image_generation tool.",
                "store": false,
                "stream": true,
                "input": [["type": "message", "role": "user", "content": input]],
                "tools": [tool],
                "tool_choice": ["type": "allowed_tools", "mode": "required", "tools": [["type": "image_generation"]]],
            ])

            let (data, response) = try await client.data(for: request)
            try Task.checkCancellation()
            if response.statusCode == 401, !forceRefresh { continue }
            guard (200..<300).contains(response.statusCode) else {
                throw EditorAgentImageToolError.requestFailed(
                    statusCode: response.statusCode,
                    message: response.statusCode == 401 || response.statusCode == 403
                        ? "Connect Codex again in Agent Settings."
                        : "Check the current Codex image capability and image settings."
                )
            }
            return try Self.completedImage(in: data)
        }
        throw EditorAgentImageToolError.missingCodexAccount
    }

    static func completedImage(in data: Data) throws -> Data {
        let decoder = JSONDecoder()
        var image: String?
        for line in data.split(separator: 0x0A) {
            guard line.starts(with: "data:".utf8),
                let event = try? decoder.decode(Event.self, from: Data(line.dropFirst(5)))
            else { continue }
            switch event.type {
            case "response.output_item.done":
                if event.item?.type == "image_generation_call", let result = event.item?.result, !result.isEmpty {
                    image = result
                }
            case "response.completed":
                let output = event.response?.output?.first { $0.type == "image_generation_call" && $0.result?.isEmpty == false }
                guard let encoded = output?.result ?? image else { throw EditorAgentImageToolError.missingImageData }
                guard let data = Data(base64Encoded: encoded), data.count <= 25 * 1024 * 1024 else {
                    throw EditorAgentImageToolError.invalidBase64Image
                }
                return data
            case "response.failed", "response.incomplete", "error":
                throw EditorAgentImageToolError.requestFailed(statusCode: 200, message: "Codex did not complete image generation.")
            default:
                continue
            }
        }
        throw EditorAgentImageToolError.missingImageData
    }

    static func makeSession() -> URLSession {
        session
    }
}
