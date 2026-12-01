#if os(macOS) || os(Windows) || os(Linux)
import Foundation

enum EditorCLIAgentSetup {
    enum Client: String, CaseIterable {
        case antigravity
        case codex
        case claude
        case copilot
        case grok
        case opencode
        case qwen
        case vscode

        static func named(_ name: String) throws -> Self {
            guard let client = Self(rawValue: name == "claude-code" ? "claude" : name) else {
                throw EditorCLIError.argument("Unsupported client '\(name)'. Use 'mcp configure --list'.")
            }
            return client
        }

        var executableName: String {
            switch self {
            case .antigravity: "agy"
            case .vscode: "code"
            default: rawValue
            }
        }

        var executable: String {
            #if os(Windows)
            if self == .copilot {
                return windowsCandidate(ext: "exe") { url in
                    url.deletingLastPathComponent().lastPathComponent.lowercased() != "copilot-shim"
                        && FileManager.default.isExecutableFile(atPath: url.path)
                }?.path ?? "copilot.exe"
            }
            #endif
            let native = EditorHostTools.executable(executableName)
            #if os(Windows)
            if self == .opencode, !EditorHostTools.isAbsolutePath(native), let shim = windowsShim {
                let bundled = shim.deletingLastPathComponent().appendingPathComponent("node_modules/opencode-ai/bin/opencode.exe")
                if FileManager.default.isExecutableFile(atPath: bundled.path) {
                    return bundled.path
                }
            }
            #endif
            return native
        }

        var installed: Bool {
            if FileManager.default.isExecutableFile(atPath: executable) {
                return true
            }
            #if os(Windows)
            return configuration != nil && windowsShim != nil
            #else
            return false
            #endif
        }

        #if os(Windows)
        private var windowsShim: URL? {
            windowsCandidate(ext: "cmd") { FileManager.default.fileExists(atPath: $0.path) }
        }

        private func windowsCandidate(ext: String, matching predicate: (URL) -> Bool) -> URL? {
            (EditorHostTools.environmentValue("PATH") ?? "").split(separator: ";").lazy
                .map { URL(fileURLWithPath: String($0)).appendingPathComponent(executableName + "." + ext) }
                .first(where: predicate)
        }
        #endif

        func skillsRoot(home: URL) -> URL {
            let path: String
            switch self {
            case .antigravity: path = ".gemini/skills"
            case .codex: path = ".agents/skills"
            case .claude: path = ".claude/skills"
            case .copilot, .vscode:
                return Self.copilot.configurationRoot(home: home).appendingPathComponent("skills", isDirectory: true)
            case .grok: path = ".grok/skills"
            case .opencode:
                return Self.openCodeConfigRoot(home: home).appendingPathComponent("skills", isDirectory: true)
            case .qwen: path = ".qwen/skills"
            }
            return home.appendingPathComponent(path, isDirectory: true)
        }

        func registrationArguments(server: [String]) -> [String] {
            switch self {
            case .codex, .grok: return ["mcp", "add", "ada-studio", "--"] + server
            case .claude: return ["mcp", "add", "--scope", "user", "ada-studio", "--"] + server
            default: return []
            }
        }

        static func openCodeConfigRoot(home: URL) -> URL {
            if let path = EditorHostTools.environmentValue("XDG_CONFIG_HOME"), EditorHostTools.isAbsolutePath(path) {
                return URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("opencode", isDirectory: true)
            }
            return home.appendingPathComponent(".config/opencode", isDirectory: true)
        }

        var configuration: JSONConfiguration? {
            switch self {
            case .antigravity: .init(path: ".gemini/config/mcp_config.json", key: "mcpServers")
            case .copilot: .init(path: "mcp-config.json", key: "mcpServers", type: "local", defaultTools: true)
            case .qwen: .init(path: ".qwen/settings.json", key: "mcpServers")
            case .vscode:
                #if os(macOS)
                .init(path: "Library/Application Support/Code/User/mcp.json", key: "servers", type: "stdio")
                #else
                .init(path: "Code/User/mcp.json", key: "servers", type: "stdio")
                #endif
            default: nil
            }
        }

        func configurationRoot(home: URL) -> URL {
            switch self {
            case .copilot:
                if let path = EditorHostTools.environmentValue("COPILOT_HOME"), EditorHostTools.isAbsolutePath(path) {
                    return URL(fileURLWithPath: path, isDirectory: true)
                }
                return home.appendingPathComponent(".copilot")
            #if os(Windows)
            case .vscode:
                if let path = EditorHostTools.environmentValue("APPDATA"), EditorHostTools.isAbsolutePath(path) {
                    return URL(fileURLWithPath: path, isDirectory: true)
                }
                return home.appendingPathComponent("AppData/Roaming")
            #endif
            case .opencode:
                return Self.openCodeConfigRoot(home: home)
            default:
                return home
            }
        }
    }

    struct JSONConfiguration: Sendable {
        let path: String
        let key: String
        var type: String?
        var parentKey: String?
        var commandArray = false
        var defaultTools = false

        func register(server: [String], in home: URL, dryRun: Bool) throws -> String {
            let file = home.resolvingSymlinksInPath().appendingPathComponent(path)
            guard !dryRun else {
                return file.path
            }
            let parent = file.deletingLastPathComponent()
            let manager = FileManager.default
            guard file.resolvingSymlinksInPath().path == file.path, parent.resolvingSymlinksInPath().path == parent.path else {
                throw EditorCLIError.environment("The client configuration resolves through a symbolic link: \(file.path)")
            }
            let lock = try EditorCLIBuildLock(at: parent.appendingPathComponent(".ada-studio-mcp.lock"), purpose: "client setup")
            defer { lock.release() }
            var original = Data("{}\n".utf8)
            if manager.fileExists(atPath: file.path) {
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                guard let bytes = try handle.read(upToCount: 2_097_153), bytes.count <= 2_097_152 else {
                    throw EditorCLIError.environment("The client configuration is empty or too large: \(file.path)")
                }
                original = bytes
            }
            guard let executable = server.first else { throw EditorCLIError.argument("Studio executable path is required.") }
            let entry = [parentKey, key, "ada-studio"].compactMap { $0 }
            var document = EditorCLIJSONConfigurationDocument(original)
            do {
                var existing = try document.object()
                for key in entry {
                    if let value = existing[key] {
                        guard let object = value as? [String: Any] else {
                            throw EditorCLIError.argument("Expected a JSON object at '\(key)'.")
                        }
                        existing = object
                    } else {
                        existing = [:]
                        break
                    }
                }
                let existingType = existing["type"] as? String
                guard (existingType == nil || ["stdio", "local"].contains(existingType ?? "")),
                      ["httpUrl", "url", "serverUrl", "tcp"].allSatisfy({ existing[$0] == nil }) else {
                    throw EditorCLIError.argument("The existing 'ada-studio' entry uses another transport. Rename it before configuring Studio.")
                }
                try document.set(commandArray ? server as Any : executable, at: entry + ["command"])
                if !commandArray { try document.set(Array(server.dropFirst()), at: entry + ["args"]) }
                if let type { try document.set(type, at: entry + ["type"]) }
                if defaultTools { try document.set(["*"], at: entry + ["tools"], onlyIfMissing: true) }
            } catch {
                throw EditorCLIError.environment("Could not update \(file.path): \(error.localizedDescription)")
            }
            if document.data != original { try document.data.write(to: file, options: .atomic) }
            return file.path
        }
    }

    static func configure(
        _ invocation: EditorCLIInvocation,
        runner: any EditorProcessRunning,
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void,
        report: inout EditorCLIReport
    ) async throws {
        #if os(Linux)
        throw EditorCLIError.environment("Studio MCP setup is available on macOS and Windows.")
        #else
        let isSetup = invocation.command == .setup
        let operands = invocation.operands
        if !isSetup, operands.first != "configure" {
            throw EditorCLIError.argument("Use 'mcp' for stdio or 'mcp configure <client>' to register the server.")
        }
        if invocation.options["list"] == "true" {
            guard operands.count == (isSetup ? 0 : 1) else {
                throw EditorCLIError.argument("--list does not take a client.")
            }
            report.entries = Client.allCases.map { ["client": $0.rawValue, "executable": $0.executable] }
            return
        }
        let names = isSetup ? operands : Array(operands.dropFirst())
        guard names.count == 1, let name = names.first else {
            throw EditorCLIError.argument("Specify one client, such as codex or claude.")
        }
        let clients = if isSetup, name == "all" {
            Client.allCases.filter(\.installed)
        } else {
            [try Client.named(name)]
        }
        guard !clients.isEmpty else { throw EditorCLIError.environment("No supported AI client is installed.") }
        let dryRun = invocation.options["dry-run"] == "true"
        let editor = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        report.entries = []
        for client in clients {
            let project = invocation.options["project"].map { _ in invocation.projectURL.path }
            let port = invocation.options["port"]
            let server = [editor.path, "--ada-studio-cli", "mcp"] + (project.map { ["--project", $0] } ?? port.map { ["--port", $0] } ?? [])
            do {
                let entry = try await register(client, server: server, dryRun: dryRun, invocation: invocation, runner: runner, log: log)
                if dryRun {
                    report.entries?.append(entry)
                    continue
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                report.diagnostics.append(.init(code: "mcp.configure", message: "\(client.rawValue): \(error.localizedDescription)"))
                continue
            }
            if isSetup {
                do {
                    try EditorCLIManagedSkills.update("install", named: nil, for: client)
                } catch {
                    report.diagnostics.append(.init(code: "skill.install", message: "\(client.rawValue): \(error.localizedDescription)"))
                    continue
                }
            }
            report.entries?.append(["client": client.rawValue, "status": "configured"])
        }
        if !report.diagnostics.isEmpty {
            report.ok = false
            report.exitCode = 4
        }
        #endif
    }

    private static func register(
        _ client: Client,
        server: [String],
        dryRun: Bool,
        invocation: EditorCLIInvocation,
        runner: any EditorProcessRunning,
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void
    ) async throws -> [String: String] {
        var configuration = client.configuration
        let home = client.configurationRoot(home: FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath())
        if client == .opencode {
            var major = 2
            if !dryRun {
                let result = await runner.run(.init(
                    executablePath: client.executable, arguments: ["--version"], workingDirectory: invocation.projectURL
                ), output: { _ in })
                try Task.checkCancellation()
                guard result.succeeded, let version = Int(result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".").first ?? ""),
                      version == 1 || version == 2 else {
                    throw EditorCLIError.environment("Install OpenCode 1 or 2 to configure its MCP server.")
                }
                major = version
            }
            let jsonc = home.appendingPathComponent("opencode.jsonc")
            let name = FileManager.default.fileExists(atPath: jsonc.path) ? "opencode.jsonc" : "opencode.json"
            configuration = .init(path: name, key: major == 1 ? "mcp" : "servers", type: "local", parentKey: major == 1 ? nil : "mcp", commandArray: true)
        }
        if let configuration {
            let path = try configuration.register(server: server, in: home, dryRun: dryRun)
            let encoded = try JSONEncoder().encode(server)
            return ["client": client.rawValue, "config": path, "argv": String(bytes: encoded, encoding: .utf8) ?? ""]
        }
        let arguments = client.registrationArguments(server: server)
        if dryRun {
            let encoded = try JSONEncoder().encode([client.executable] + arguments)
            return ["client": client.rawValue, "argv": String(bytes: encoded, encoding: .utf8) ?? ""]
        }
        let result = await runner.run(.init(
            executablePath: client.executable, arguments: arguments, workingDirectory: invocation.projectURL
        ), output: log)
        try Task.checkCancellation()
        guard result.succeeded else { throw EditorCLIError.environment(result.combinedOutput) }
        return ["client": client.rawValue]
    }

    static func skills(_ invocation: EditorCLIInvocation, report: inout EditorCLIReport) throws {
        let operands = invocation.operands
        if operands.isEmpty || ["show", "list"].contains(operands[0]) {
            guard invocation.options["client"] == nil else { throw EditorCLIError.argument("--client is for skill management.") }
            try EditorCLIResources.skills(operands, report: &report)
            return
        }
        guard operands.count <= 2, let client = invocation.options["client"] else {
            throw EditorCLIError.argument("Use 'skill <operation> [id] --client <client>'.")
        }
        try EditorCLIManagedSkills.update(operands[0], named: operands.dropFirst().first, for: Client.named(client))
        report.details = ["client": client, "operation": operands[0]]
    }
}
#endif
