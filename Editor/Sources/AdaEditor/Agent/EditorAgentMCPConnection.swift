import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if os(macOS) || os(Windows)
    import ACPModel

    enum EditorAgentMCPConnection {
        static let bridgeArgument = "--editor-mcp-stdio"
        static let imageScopeEnvironment = "ADA_EDITOR_IMAGE_SCOPE"

        static func servers(
            enabled: Bool,
            supportsHTTP: Bool,
            imageScope: String? = nil,
            executablePath: String = Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
        ) -> [MCPServerConfig] {
            guard enabled else {
                return []
            }
            if supportsHTTP, imageScope == nil {
                return [.http(.init(name: "AdaEditor", url: EditorMCPServerAddress.url, headers: []))]
            }
            // ACP requires stdio support. Reuse this executable as a bridge to the live
            // editor instead of launching another GUI with a separate project/undo history.
            return [
                .stdio(.init(
                    name: "AdaEditor",
                    command: executablePath,
                    args: [bridgeArgument, "--mcp-port=\(EditorMCPServerAddress.port)"],
                    env: imageScope.map { [.init(name: imageScopeEnvironment, value: $0)] } ?? []
                ))
            ]
        }
    }

    actor EditorAgentImageScopes {
        struct Scope: Sendable {
            let project: URL
            let codexHome: URL?
            var model: String?
        }

        static let shared = EditorAgentImageScopes()
        static let toolArgument = "_adaStudioImageScope"
        private var scopes: [String: Scope] = [:]

        func register(project: URL, codexHome: URL? = nil) -> String {
            let token = UUID().uuidString
            scopes[token] = Scope(project: project.resolvingSymlinksInPath().standardizedFileURL, codexHome: codexHome)
            return token
        }

        func remove(_ token: String?) {
            if let token { scopes.removeValue(forKey: token) }
        }

        func updateModel(_ model: String?, token: String?) {
            if let token { scopes[token]?.model = model }
        }

        func scope(_ token: String?, project: URL) -> Scope? {
            guard let token, let scope = scopes[token], scope.project == project.resolvingSymlinksInPath().standardizedFileURL else {
                return nil
            }
            return scope
        }
    }

    /// Bridges newline-delimited MCP stdio to the editor's session-based HTTP server.
    /// This mode runs before AppRuntime and writes only JSON-RPC messages to stdout.
    actor EditorAgentMCPStdioBridge {
        private let endpoint: URL?
        private let session: URLSession
        private let imageScope: String?
        private let validateWorkspace: @Sendable () -> Bool
        private let workspace: EditorCLIWorkspace.Instance?
        private var sessionID: String?
        private var verifiedSessionID: String?
        private var protocolVersion: String?

        init(endpoint: URL?, imageScope: String? = nil, workspace: EditorCLIWorkspace.Instance? = nil, validateWorkspace: @escaping @Sendable () -> Bool = { true }) {
            self.endpoint = endpoint
            self.imageScope = imageScope
            self.workspace = workspace
            self.validateWorkspace = validateWorkspace
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpCookieStorage = nil
            configuration.urlCache = nil
            configuration.timeoutIntervalForRequest = 300
            self.session = URLSession(configuration: configuration)
        }

        func run() async throws {
            do {
                #if os(Windows)
                var buffer = Data()
                for try await chunk in EditorWindowsACPTransport.chunks(FileHandle.standardInput) {
                    buffer.append(chunk)
                    while let newline = buffer.firstIndex(of: 10) {
                        let line = Data(buffer[..<newline])
                        buffer.removeSubrange(...newline)
                        guard line.count <= EditorWindowsACPTransport.maximumMessageBytes else { throw BridgeError.invalidMessage }
                        if line.isEmpty { continue }
                        if let response = await forward(line) { try FileHandle.standardOutput.write(contentsOf: response + Data([10])) }
                    }
                    guard buffer.count <= EditorWindowsACPTransport.maximumMessageBytes else { throw BridgeError.invalidMessage }
                }
                #else
                for try await line in FileHandle.standardInput.bytes.lines where !line.isEmpty {
                    let response = await forward(Data(line.utf8))
                    if let response {
                        try FileHandle.standardOutput.write(contentsOf: response + Data([10]))
                    }
                }
                #endif
            } catch {
                await disconnect()
                throw error
            }
            await disconnect()
        }

        func forward(_ data: Data) async -> Data? {
            var requestID: Any?
            do {
                guard data.count <= 16 * 1024 * 1024,
                    var message = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                else { throw BridgeError.invalidMessage }
                requestID = message["id"]
                guard validateWorkspace() else { throw BridgeError.workspaceChanged }
                guard let endpoint else { throw BridgeError.invalidEndpoint }
                let requestMethod = message["method"] as? String
                if workspace != nil {
                    try await verifyPinnedRequest(method: requestMethod, params: message["params"] as? [String: Any])
                }
                if requestMethod == "initialize" {
                    protocolVersion = (message["params"] as? [String: Any])?["protocolVersion"] as? String
                }
                var request = URLRequest(url: endpoint)
                request.httpMethod = "POST"
                if let workspace, requestMethod == "tools/call" {
                    guard var params = message["params"] as? [String: Any],
                          let name = params["name"] as? String, name.hasPrefix("editor.") else {
                        throw BridgeError.workspaceChanged
                    }
                    var arguments = params["arguments"] as? [String: Any] ?? [:]
                    arguments[EditorCLIWorkspace.mcpWorkspaceArgument] = ["key": workspace.key.uuidString, "project": workspace.project]
                    params["arguments"] = arguments
                    message["params"] = params
                    request.httpBody = try JSONSerialization.data(withJSONObject: message)
                } else if let imageScope, message["method"] as? String == "tools/call",
                    var parameters = message["params"] as? [String: Any], parameters["name"] as? String == "editor.image.generate" {
                    var arguments = parameters["arguments"] as? [String: Any] ?? [:]
                    arguments[EditorAgentImageScopes.toolArgument] = imageScope
                    parameters["arguments"] = arguments
                    message["params"] = parameters
                    request.httpBody = try JSONSerialization.data(withJSONObject: message)
                } else {
                    request.httpBody = data
                }
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
                request.setValue(sessionID, forHTTPHeaderField: "MCP-Session-Id")
                request.setValue(protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version")
                let (body, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw BridgeError.invalidResponse }
                if let value = http.value(forHTTPHeaderField: "MCP-Session-Id") { sessionID = value }
                guard (200..<300).contains(http.statusCode) else { throw BridgeError.httpStatus(http.statusCode) }
                guard requestID != nil, !body.isEmpty else {
                    return nil
                }
                let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? ""
                let payload: Data
                if contentType.hasPrefix("text/event-stream") {
                    guard let text = String(data: body, encoding: .utf8) else { throw BridgeError.invalidResponse }
                    let lines = text.components(separatedBy: .newlines)
                    let values = lines.filter { $0.hasPrefix("data:") }.map { String($0.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
                    payload = Data(values.joined(separator: "\n").utf8)
                } else {
                    payload = body
                }
                var object = try JSONSerialization.jsonObject(with: payload)
                if workspace != nil, requestMethod == "tools/list",
                   var reply = object as? [String: Any], var result = reply["result"] as? [String: Any],
                   let tools = result["tools"] as? [[String: Any]] {
                    result["tools"] = tools.filter {
                        guard let name = $0["name"] as? String else {
                            return false
                        }
                        return name.hasPrefix("editor.") && name != EditorCLIWorkspace.mcpIdentityCommand
                    }
                    reply["result"] = result
                    object = reply
                }
                if requestMethod == "initialize",
                    let result = (object as? [String: Any])?["result"] as? [String: Any],
                    let version = result["protocolVersion"] as? String {
                    protocolVersion = version
                    if workspace != nil, var reply = object as? [String: Any],
                       let capabilities = result["capabilities"] as? [String: Any] {
                        var scoped = result
                        scoped["capabilities"] = capabilities.filter { $0.key == "tools" }
                        reply["result"] = scoped
                        object = reply
                    }
                }
                return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            } catch {
                guard let requestID else {
                    return nil
                }
                return try? JSONSerialization.data(withJSONObject: [
                    "jsonrpc": "2.0", "id": requestID,
                    "error": ["code": -32603, "message": "Ada Editor MCP connection failed: \(error.localizedDescription)"]
                ])
            }
        }

        private func verifyPinnedRequest(method: String?, params: [String: Any]?) async throws {
            switch method {
            case "initialize", "notifications/initialized", "notifications/cancelled", "ping":
                return
            case "tools/list", "tools/call":
                if params?["name"] as? String == EditorCLIWorkspace.mcpIdentityCommand {
                    return
                }
            default:
                throw BridgeError.unsupportedPinnedMethod
            }
            guard let sessionID else { throw BridgeError.workspaceChanged }
            if verifiedSessionID == sessionID {
                return
            }
            let request = try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": UUID().uuidString, "method": "tools/call",
                "params": ["name": EditorCLIWorkspace.mcpIdentityCommand, "arguments": [:]],
            ])
            guard let bytes = await forward(request),
                  let reply = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let result = reply["result"] as? [String: Any], result["isError"] as? Bool != true,
                  let content = result["content"] as? [[String: Any]],
                  content.first?["text"] as? String == EditorCLIWorkspace.mcpIdentityResponse,
                  self.sessionID == sessionID else { throw BridgeError.workspaceChanged }
            verifiedSessionID = sessionID
        }

        func disconnect() async {
            if let endpoint, let sessionID {
                var request = URLRequest(url: endpoint)
                request.httpMethod = "DELETE"
                request.timeoutInterval = 3
                request.setValue(sessionID, forHTTPHeaderField: "MCP-Session-Id")
                request.setValue(protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version")
                _ = try? await session.data(for: request)
            }
            session.invalidateAndCancel()
        }

        private enum BridgeError: Error, LocalizedError {
            case invalidEndpoint
            case invalidMessage
            case invalidResponse
            case httpStatus(Int)
            case workspaceChanged
            case unsupportedPinnedMethod

            var errorDescription: String? {
                switch self {
                case .invalidEndpoint: "Invalid editor MCP endpoint."
                case .invalidMessage: "Invalid JSON-RPC message."
                case .invalidResponse: "Invalid editor MCP response."
                case let .httpStatus(status): "Editor MCP returned HTTP \(status)."
                case .workspaceChanged: "The pinned Studio project is no longer available."
                case .unsupportedPinnedMethod: "A pinned Studio connection only exposes project-scoped editor tools."
                }
            }
        }
    }
#endif
