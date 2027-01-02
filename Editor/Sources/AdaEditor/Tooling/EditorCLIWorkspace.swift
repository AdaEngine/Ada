#if os(macOS) || os(Windows) || os(Linux)
#if os(macOS) || os(Windows)
@_spi(AdaEngine) import AdaEngine
#endif
import AdaStudioCore
@_spi(Internal) import AdaUI
import Foundation
import MCP

enum EditorCLIWorkspace {
    static let mcpWorkspaceArgument = "_adaStudioWorkspace"
    static let mcpIdentityCommand = "editor.cli.workspace.identity"
    static let mcpIdentityResponse = "Ada Studio project pin verified"

    static var identityTool: Tool {
        .init(name: mcpIdentityCommand, description: "Verify a pinned Studio workspace.", inputSchema: .object(["type": .string("object")]))
    }
    struct Instance: Codable, Sendable {
        var id: UUID
        var key: UUID
        var project: String
        var pid: Int32
        var port: Int
        var seenAt: Date
    }

    struct Request: Codable, Sendable {
        var key: UUID
        var project: String
        var group: String
        var action: String
        var arguments: [String: Value]
        var deadline: Date
    }

    struct Reply: Codable, Sendable {
        var result: String?
        var error: String?
    }

    static let groups: [String: [String]] = [
        "editor.playmode": ["start", "stop", "status", "capture"],
        "editor.scene": ["list", "get", "apply", "undo"],
        "editor.movie": ["get", "apply", "start", "status", "cancel"],
    ]

    static let projectCommandGroup = "_project.commands"

    private static var projectRequired: EditorCLIError {
        .argument("Run this command inside an Ada project or pass --project <directory>.")
    }

    static var directory: URL {
        EditorProjectStore.defaultStorageURL().deletingLastPathComponent().appendingPathComponent("CLIWorkspaces", isDirectory: true)
    }

    static func canonical(_ path: URL) -> String {
        path.resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func read<Value: Decodable>(_ type: Value.Type, at file: URL) throws -> Value {
        let info = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? Int.max) <= 16 * 1024 * 1024 else {
            throw EditorCLIError.argument("Invalid local CLI message.")
        }
        return try JSONDecoder().decode(type, from: Data(contentsOf: file))
    }

    static func instances() -> [Instance] {
        let manager = FileManager.default
        let folders = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { folder in
            guard let id = UUID(uuidString: folder.lastPathComponent), canonical(folder) == folder.standardizedFileURL.path,
                  let instance = try? read(Instance.self, at: folder.appendingPathComponent("instance.json")), instance.id == id,
                  abs(Date().timeIntervalSince(instance.seenAt)) < 8 else { return nil }
            return instance
        }.sorted { $0.project < $1.project }
    }

    static func select(_ project: URL) throws -> Instance {
        let root = canonical(project)
        let matching = instances().filter { $0.project == root }
        guard let instance = matching.first, matching.count == 1 else {
            throw EditorCLIError.environment(matching.isEmpty ? "Open this project in Ada Studio first." : "More than one running Studio instance has this project open.")
        }
        return instance
    }

    static func execute(_ invocation: EditorCLIInvocation, report: inout EditorCLIReport) async throws {
        #if os(Linux)
        if invocation.command == .command {
            guard let group = invocation.operands.first else {
                report.entries = [["group": "editor.movie"]]
                return
            }
            guard group == "editor.movie" else { throw EditorCLIError.environment("This live Studio command is available on macOS and Windows.") }
        }
        #endif
        if invocation.command == .status {
            report.entries = instances().map { ["project": $0.project, "pid": String($0.pid), "instance": $0.id.uuidString] }
            return
        }
        let words = invocation.operands
        guard words.count <= 2 else { throw EditorCLIError.argument("Expected a command group and optional command name.") }
        guard let group = words.first else {
            var names = Set(groups.keys)
            if let project = invocation.commandProjectURL, instances().contains(where: { $0.project == canonical(project) }) {
                do {
                    let result = try await request(project: project, group: projectCommandGroup, action: "list", arguments: [:])
                    names.formUnion(result?.array.compactMap(\.string) ?? [])
                } catch {
                    report.diagnostics.append(.init(code: "command.discovery", severity: "warning", message: error.localizedDescription))
                }
            }
            report.entries = names.sorted().map { ["group": $0] }
            return
        }
        if let commands = groups[group] {
            guard words.count == 2 else {
                report.entries = commands.map { ["group": group, "command": $0] }
                return
            }
            let action = words[1]
            guard commands.contains(action) else { throw EditorCLIError.argument("Unknown action '\(action)' in \(group).") }
            guard let project = invocation.commandProjectURL else { throw projectRequired }
            report.result = try await request(
                project: project, group: group, action: action, arguments: try arguments(invocation, group: group, action: action)
            )
            return
        }
        guard let project = invocation.commandProjectURL else { throw projectRequired }
        if words.count == 1 {
            let result = try await request(project: project, group: projectCommandGroup, action: "list", arguments: ["group": .string(group)])
            report.entries = result?.array.map { $0.object.compactMapValues(\.string) } ?? []
        } else {
            report.result = try await request(project: project, group: projectCommandGroup, action: "run", arguments: [
                "group": .string(group), "name": .string(words[1]), "inputs": .object(invocation.commandArguments.mapValues(Value.string)),
            ])
        }
    }

    static func closeProject(at project: URL) async throws -> StudioValue? {
        #if os(Linux)
        throw EditorCLIError.environment("Closing a Studio workspace is available on macOS and Windows.")
        #else
        try await request(project: project, group: "projects", action: "close", arguments: [:])
        #endif
    }

    private static func request(project: URL, group: String, action: String, arguments: [String: Value]) async throws -> StudioValue? {
        let instance = try select(project)
        let folder = directory.appendingPathComponent(instance.id.uuidString, isDirectory: true)
        let id = UUID().uuidString
        let requestFile = folder.appendingPathComponent(id + ".request")
        let responseFolder = group == "projects" ? directory : folder
        let replyFile = responseFolder.appendingPathComponent(id + ".reply")
        defer { try? FileManager.default.removeItem(at: requestFile); try? FileManager.default.removeItem(at: replyFile) }
        let deadline = Date().addingTimeInterval(30)
        let request = Request(
            key: instance.key,
            project: instance.project,
            group: group,
            action: action,
            arguments: arguments,
            deadline: deadline
        )
        try JSONEncoder().encode(request).write(to: requestFile, options: .atomic)
        // A project command may commit just before its execution cutoff. Keep polling long
        // enough for the server to publish that settled outcome.
        let responseDeadline = group == projectCommandGroup ? deadline.addingTimeInterval(2) : deadline
        while true {
            if FileManager.default.fileExists(atPath: replyFile.path) {
                let reply = try read(Reply.self, at: replyFile)
                if let error = reply.error { throw EditorCLIError.project(error) }
                return try reply.result.map { try StudioValue.decode(Data($0.utf8)) }
            }
            guard Date() < responseDeadline else { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw EditorCLIError.environment("Studio did not respond before the deadline. Check the workspace before retrying.")
    }

    private static func arguments(_ invocation: EditorCLIInvocation, group: String, action: String) throws -> [String: Value] {
        var result: [String: Value] = [:]
        if group == "editor.movie" {
            for (option, key) in [("path", "path"), ("revision", "expectedRevision"), ("sequence-id", "sequenceID"), ("profile", "profile"), ("name", "name"), ("job-id", "jobID")] {
                if let value = invocation.options[option] { result[key] = .string(value) }
            }
            if let path = invocation.options["sequence-file"] { result["sequence"] = try read(Value.self, at: URL(fileURLWithPath: path)) }
            if let time = invocation.options["time"] {
                guard let number = Double(time), number.isFinite else { throw EditorCLIError.argument("Expected a finite --time value in seconds.") }
                result["time"] = try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(number))
            }
        }
        if let scene = invocation.options["path"], group == "editor.scene", action != "list" {
            result["path"] = .string(scene)
        }
        if group == "editor.scene", action == "apply" {
            guard let revision = invocation.options["revision"], let file = invocation.options["operations-file"] else {
                throw EditorCLIError.argument("Scene apply requires --revision and --operations-file.")
            }
            result["expectedRevision"] = .string(revision)
            result["operations"] = .array(try read([Value].self, at: URL(fileURLWithPath: file)))
        }
        if group == "editor.playmode", action == "capture" {
            if let camera = invocation.options["camera-name"] { result["cameraName"] = .string(camera) }
            if let size = invocation.options["max-dimension"] {
                guard let dimension = Int(size), dimension >= 64 else {
                    throw EditorCLIError.argument("--max-dimension requires an integer of at least 64.")
                }
                result["maxDimension"] = .int(dimension)
            }
        }
        return result
    }
}

#if os(macOS) || os(Windows)
struct EditorCLIWindowBinding: UIViewRepresentable {
    let workspace: EditorViewModel

    func makeUIView(in _: Context) -> HostView {
        let view = HostView()
        view.backgroundColor = .clear
        view.isInteractionEnabled = false
        view.workspace = workspace
        return view
    }

    func updateUIView(_ view: HostView, in _: Context) {
        view.workspace = workspace
        view.viewDidMoveToWindow()
    }

    final class HostView: UIView {
        weak var workspace: EditorViewModel?
        override func viewDidMoveToWindow() {
            workspace?.cliHostWindow = window
            window?.allowsDocumentClose = { [weak workspace] in
                workspace?.shaderSession.prepareToLeaveProject() ?? true
            }
        }
    }
}
#endif

@MainActor
final class EditorCLIWorkspaceServer {
    static let shared = EditorCLIWorkspaceServer()
    private weak var workspace: EditorViewModel?
    private var workspaceKey: UUID?
    private var service: Task<Void, Never>?

    func start(for workspace: EditorViewModel) {
        if self.workspace === workspace {
            return
        }
        stop()
        self.workspace = workspace
        let key = UUID()
        workspaceKey = key
        service = Task { [weak workspace] in
            let id = UUID()
            let folder = EditorCLIWorkspace.directory.appendingPathComponent(id.uuidString, isDirectory: true)
            let manager = FileManager.default
            do {
                #if os(macOS) || os(Linux)
                try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                #else
                try manager.createDirectory(at: folder, withIntermediateDirectories: true)
                #endif
            } catch { return }
            defer { try? manager.removeItem(at: folder) }
            var advertised: Date = .distantPast
            while !Task.isCancelled, let workspace {
                if let root = workspace.projectURL {
                    let project = EditorCLIWorkspace.canonical(root)
                    if Date().timeIntervalSince(advertised) >= 1 {
                        advertised = Date()
                        let instance = EditorCLIWorkspace.Instance(
                            id: id,
                            key: key,
                            project: project,
                            pid: ProcessInfo.processInfo.processIdentifier,
                            port: EditorMCPServerAddress.port,
                            seenAt: advertised
                        )
                        if let data = try? JSONEncoder().encode(instance) {
                            try? data.write(to: folder.appendingPathComponent("instance.json"), options: .atomic)
                        }
                    }
                    await drain(folder, key: key, project: project, workspace: workspace)
                }
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            }
        }
    }

    func stop() {
        service?.cancel()
        service = nil
        workspace = nil
        workspaceKey = nil
    }

    func accepts(_ value: Value) -> Bool {
        guard case let .object(pin) = value, let key = pin["key"]?.stringValue, let workspace, let root = workspace.projectURL else {
            return false
        }
        return UUID(uuidString: key) == workspaceKey
            && pin["project"]?.stringValue == EditorCLIWorkspace.canonical(root)
            && EditorAgentMCPTools.shared.activeViewModel === workspace
    }

    private func drain(_ folder: URL, key: UUID, project: String, workspace: EditorViewModel) async {
        let manager = FileManager.default
        let files = (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "request" {
            guard !Task.isCancelled, UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil else { continue }
            let request = try? EditorCLIWorkspace.read(EditorCLIWorkspace.Request.self, at: file)
            guard (try? manager.removeItem(at: file)) != nil,
                  let request, request.key == key, request.project == project, request.deadline > Date(),
                  workspace.projectURL.map(EditorCLIWorkspace.canonical) == project,
                  EditorAgentMCPTools.shared.activeViewModel === workspace else { continue }
            let reply = await call(request, workspace: workspace)
            let closing = request.group == "projects" && request.action == "close"
            let settledProjectCommand = request.group == EditorCLIWorkspace.projectCommandGroup
            if (settledProjectCommand || ((closing || !Task.isCancelled) && request.deadline > Date())),
               let data = try? JSONEncoder().encode(reply) {
                let name = file.deletingPathExtension().lastPathComponent + ".reply"
                let responseFolder = closing ? EditorCLIWorkspace.directory : folder
                if closing, reply.error == nil { try? manager.removeItem(at: folder.appendingPathComponent("instance.json")) }
                try? data.write(to: responseFolder.appendingPathComponent(name), options: .atomic)
            }
            if closing, reply.error == nil {
                if self.workspace === workspace { stop() }
                return
            }
        }
    }

    private func call(_ request: EditorCLIWorkspace.Request, workspace: EditorViewModel) async -> EditorCLIWorkspace.Reply {
        let result: CallTool.Result?
        switch (request.group, request.action) {
        case ("editor.movie", _):
            do {
                return .init(result: try EditorCinematicCommands.run(request.action, arguments: request.arguments, workspace: workspace))
            } catch { return .init(error: error.localizedDescription) }
        case (EditorCLIWorkspace.projectCommandGroup, _):
            #if os(macOS) || os(Windows)
            return EditorCLIProjectCommands.handle(request, in: workspace)
            #else
            return .init(error: "Studio project commands are available on macOS and Windows.")
            #endif
        case ("projects", "close"):
            #if os(macOS) || os(Windows)
            guard !workspace.workbench.openDocuments.contains(where: \.isDirty) else {
                return .init(error: "The workspace has unsaved changes. Save them in Ada Studio before closing the project.")
            }
            guard let window = workspace.cliHostWindow, let manager = UIWindowManager.shared,
                  manager.windows[window.id] != nil, window.windowShouldClose() else {
                return .init(error: "The project window cannot close.")
            }
            if workspace.playModeState.isPlaying { workspace.stopPlayMode() }
            window.close()
            guard manager.windows[window.id] == nil else {
                return .init(error: "Ada Studio could not close the project window.")
            }
            return .init(result: #"{"closed":true}"#)
            #else
            return .init(error: "Closing a Studio workspace is available on macOS and Windows.")
            #endif
        case ("editor.playmode", "status"):
            #if os(macOS) || os(Windows) || os(Linux)
                if let player = workspace.windowPlayer {
                    return .init(result: #"{"playing":true,"playerPID":\#(player.pid),"playerReady":\#(player.ready)}"#)
                }
            #endif
            let result = workspace.playModeState.isPlaying ? #"{"playing":true}"# : #"{"playing":false}"#
            return .init(result: result)
        case ("editor.playmode", "stop"):
            #if os(macOS) || os(Windows) || os(Linux)
                if workspace.buildingWindowPlayer { workspace.cancelWorkspaceCommand() }
                if let player = workspace.windowPlayer {
                    player.stop()
                    for _ in 0..<120 where workspace.windowPlayer === player {
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                    if workspace.windowPlayer === player {
                        return .init(error: "The game is still stopping.")
                    }
                }
            #endif
            if workspace.playModeState.isPlaying { workspace.stopPlayMode() }
            return .init(result: #"{"playing":false}"#)
        case ("editor.playmode", "start"):
            result = EditorAgentWorkspaceMCPTools.shared.handle(name: "editor.play.start", arguments: ["mode": .string("scene")])
        case ("editor.playmode", "capture"):
            result = await EditorAgentWorkspaceMCPTools.shared.handleAsync(name: "editor.play.capture", arguments: request.arguments)
        case ("editor.scene", "list"):
            result = EditorAgentMCPTools.shared.handle(name: "editor.scene.list_open", arguments: [:])
        case ("editor.scene", "get"), ("editor.scene", "apply"), ("editor.scene", "undo"):
            result = EditorAgentMCPTools.shared.handle(name: "editor.scene." + request.action, arguments: request.arguments)
        default:
            return .init(error: "Unsupported Studio command.")
        }
        guard let result, case let .text(text, _, _)? = result.content.first else {
            return .init(error: "The workspace did not return a command result.")
        }
        if result.isError == true {
            return .init(error: text)
        }
        return .init(result: text)
    }
}
#endif
