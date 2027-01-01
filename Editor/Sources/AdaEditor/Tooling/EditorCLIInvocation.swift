import Foundation
#if os(macOS) || os(Windows) || os(Linux)

/// Strict, noninteractive command contract shared by the bundled CLI and its tests.
struct EditorCLIInvocation: Sendable {
    enum Command: String, Sendable {
        case help, version, doctor, inspect, validate, build, export, run, test, docs, skill, projects, plugin, auth, analytics, mcp, setup, assets
        case status, command, install, store
        case agentResources = "agent-resources"
    }
    enum Format: String, Sendable { case text, json }

    let command: Command
    let format: Format
    let projectURL: URL
    let commandProjectURL: URL?
    let commandArguments: [String: String]
    let options: [String: String]
    let operands: [String]
    let childArguments: [String]

    init(arguments: [String], directory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)) throws {
        var words = arguments
        if words.first == "project" {
            words.removeFirst()
            guard words.first == "inspect" else { throw EditorCLIError.argument("Expected 'project inspect'.") }
        }
        let first = words.first ?? "--help"
        switch first {
        case "--help", "help", "-h": command = .help
        case "--version", "version": command = .version
        default:
            guard let parsedCommand = Command(rawValue: first) else {
                throw EditorCLIError.argument("Unknown command '\(first)'. Use --help.")
            }
            command = parsedCommand
        }
        let common: Set<String> = ["format"]
        let project: Set<String> = ["project"]
        let toolchain: Set<String> = ["sdk", "swift"]
        let build: Set<String> = ["target", "configuration", "output", "scratch-path", "swift-sdk", "product", "abi", "device", "emulator", "android-sdk", "ndk", "swift-sdks", "saga"]
        let allowed: Set<String>
        switch command {
        case .help, .version: allowed = common
        case .doctor: allowed = common.union(toolchain)
        case .inspect: allowed = common.union(project)
        case .validate: allowed = common.union(project).union(["lint", "target", "configuration", "sdk"])
        case .build, .export: allowed = common.union(project).union(toolchain).union(build)
        case .run: allowed = common.union(project).union(["target", "artifact", "device", "emulator", "android-sdk"])
        case .test: allowed = common.union(project).union(["filter", "swift"])
        case .docs: allowed = common.union(["version"])
        case .store: allowed = common.union(["manifest", "output"])
        case .auth, .analytics: allowed = common
        case .skill: allowed = common.union(["client"])
        case .plugin: allowed = common.union(project).union(["version"])
        case .assets: allowed = common.union(project).union(["output"])
        case .mcp: allowed = common.union(project).union(["port"])
        case .setup: allowed = common
        case .status: allowed = common
        case .install: allowed = common.union(["destination"])
        case .command:
            allowed = common.union(project).union([
                "path", "revision", "operations-file", "camera-name", "max-dimension",
                "sequence-file", "sequence-id", "profile", "name", "job-id", "time"
            ])
        case .projects: allowed = common.union(project).union(["template", "lint", "url", "output"])
        case .agentResources: allowed = common.union(["output"])
        }
        var parsed: [String: String] = [:]
        var index = 1
        if [.store, .docs, .skill, .projects, .plugin, .auth, .analytics, .mcp, .setup, .assets, .command, .install].contains(command) {
            while index < words.count && !words[index].hasPrefix("--") { index += 1 }
        }
        operands = Array(words[1..<index])
        let acceptsCommandArguments = command == .command && operands.count == 2 && EditorCLIWorkspace.groups[operands[0]] == nil
        var commandArguments: [String: String] = [:]
        var remainder: [String] = []
        while index < words.count {
            let flag = words[index]
            if command == .projects, operands == ["exec"], flag == "--" {
                remainder = Array(words.dropFirst(index + 1))
                break
            }
            if ([.mcp, .setup].contains(command) && ["--dry-run", "--list"].contains(flag))
                || (command == .store && ["--dry-run", "--confirm-rights"].contains(flag))
                || (command == .projects && flag == "--apply") {
                let key = String(flag.dropFirst(2))
                guard parsed[key] == nil else { throw EditorCLIError.argument("Duplicate option '\(flag)'.") }
                parsed[key] = "true"
                index += 1
                continue
            }
            if acceptsCommandArguments, flag.hasPrefix("--"), flag != "--format", flag != "--project" {
                index = try Self.parseCommandArgument(words, at: index, into: &commandArguments)
                continue
            }
            guard flag.hasPrefix("--"), allowed.contains(String(flag.dropFirst(2))) else {
                throw Self.unknownOption(flag, command: command)
            }
            let key = String(flag.dropFirst(2))
            guard parsed[key] == nil else { throw EditorCLIError.argument("Duplicate option '\(flag)'.") }
            guard index + 1 < words.count, !words[index + 1].hasPrefix("--"), !words[index + 1].isEmpty else {
                throw EditorCLIError.argument("Missing value for '\(flag)'.")
            }
            parsed[key] = words[index + 1]
            index += 2
        }
        guard let format = Format(rawValue: parsed["format"] ?? "text") else {
            throw EditorCLIError.argument("--format must be text or json.")
        }
        if let configuration = parsed["configuration"], !["debug", "release"].contains(configuration) {
            throw EditorCLIError.argument("--configuration must be debug or release.")
        }
        if let lint = parsed["lint"], !["warning", "strict", "off"].contains(lint) {
            throw EditorCLIError.argument("--lint must be warning, strict or off.")
        }
        if let target = parsed["target"], !["macos", "web", "android"].contains(target) {
            throw EditorCLIError.argument("--target must be macos, web or android. iOS export is not available yet.")
        }
        if command == .build, parsed["target"] == "web" {
            throw EditorCLIError.argument("Use 'export --target web' for Web output.")
        }
        if command == .run, parsed["target"] != "android" {
            throw EditorCLIError.argument("Use 'run --target android' to run a completed Android export.")
        }
        if let port = parsed["port"], !(Int(port).map { (1...65535).contains($0) } ?? false) {
            throw EditorCLIError.argument("--port requires a number from 1 to 65535.")
        }
        if command == .mcp, operands.isEmpty, parsed.keys.contains(where: { !["port", "project"].contains($0) }) {
            throw EditorCLIError.argument("MCP stdio accepts --port or --project; use 'mcp configure' for client settings.")
        }
        if command == .mcp, parsed["project"] != nil, parsed["port"] != nil {
            throw EditorCLIError.argument("Choose --project or --port.")
        }
        let androidOptions: Set<String> = ["product", "abi", "device", "emulator", "android-sdk", "ndk", "swift-sdks", "saga"]
        if parsed["target"] != "android", !androidOptions.isDisjoint(with: parsed.keys) {
            throw EditorCLIError.argument("Android options require --target android.")
        }
        if parsed["device"] != nil, parsed["emulator"] != nil { throw EditorCLIError.argument("Choose --device or --emulator, not both.") }
        if let abi = parsed["abi"], !["arm64-v8a", "x86_64", "all"].contains(abi) { throw EditorCLIError.argument("Unsupported Android ABI.") }
        self.format = format
        if let saga = parsed["saga"] {
            parsed["saga"] = EditorAndroidConfiguration.absoluteSAGAPath(saga, relativeTo: directory)
        }
        if command == .agentResources, parsed["output"] == nil {
            throw EditorCLIError.argument("agent-resources requires --output <file>.")
        }
        options = parsed
        childArguments = remainder
        self.commandArguments = commandArguments
        let explicitProject = parsed["project"].map { URL(fileURLWithPath: $0, relativeTo: directory).standardizedFileURL }
        commandProjectURL = command == .command ? explicitProject ?? Self.containingProject(at: directory) : nil
        projectURL = commandProjectURL ?? explicitProject ?? directory.standardizedFileURL
    }

    private static func parseCommandArgument(_ words: [String], at index: Int, into inputs: inout [String: String]) throws -> Int {
        let parts = words[index].dropFirst(2).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard let name = parts.first.map(String.init), !name.isEmpty, name != "format", name != "project" else {
            throw EditorCLIError.argument("Invalid command argument '\(words[index])'.")
        }
        guard inputs[name] == nil else { throw EditorCLIError.argument("Duplicate command argument '--\(name)'.") }
        if parts.count == 2 {
            inputs[name] = String(parts[1])
            return index + 1
        }
        guard index + 1 < words.count, !words[index + 1].hasPrefix("--") else {
            throw EditorCLIError.argument("Missing value for '--\(name)'.")
        }
        inputs[name] = words[index + 1]
        return index + 2
    }

    private static func containingProject(at directory: URL) -> URL? {
        var current = directory.resolvingSymlinksInPath().standardizedFileURL
        while true {
            let metadata = ProjectSystem.metadataURL(forProjectAt: current)
            if (try? metadata.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                return current
            }
            let parent = current.deletingLastPathComponent()
            guard parent.path != current.path, !parent.path.isEmpty else {
                return nil
            }
            current = parent
        }
    }

    private static func unknownOption(_ flag: String, command: Command) -> EditorCLIError {
        if [.store, .auth].contains(command) {
            return .argument("Unknown option for \(command.rawValue). See adastudio --help.")
        }
        return .argument("Unknown option '\(flag)' for \(command.rawValue).")
    }

    static let help = """
    Ada Studio CLI

    Usage: adastudio <command> [options]
           adastudio <directory>   Open a project in Ada Studio (e.g. adastudio .)
           adastudio -- <directory>  Open a directory whose name matches a command
      --help                     Show this help
      --version                  Show CLI and protocol versions
      doctor                     Check the build SDK and host tools
      project inspect            Read project metadata without writing it
      validate                   Check metadata, AdaScript and the entry scene
      build                      Build an AdaScript macOS .app
      export                     Export a macOS .app, Web bundle or Android APK
      run --target android       Install and launch an existing Android APK
      test                       Run the project's AdaScript or SwiftPM tests
      docs [toc|<article-id>]    Browse the bundled Studio documentation
      docs search <query>        Search the bundled Studio documentation
      skill <operation>          Read or manage bundled agent skills
      projects <operation>       List, create, register, inspect, validate or open projects
      plugin <operation>         Manage project-local Studio Tool ZIP packages
      assets inspect|export|import
                                  Inspect or transfer Ada asset bundles
      store mine                 List assets owned by the selected Ada Cloud account
      store download <uuid>      --output <new.zip> (public, no login)
      store publish              --manifest <asset.json> (--dry-run | --confirm-rights)
      store update <uuid>        --manifest <changes.json> (--dry-run | --confirm-rights)
      auth <operation>           Use your Ada Cloud account and manage sessions
      analytics <operation>      View or change consent for usage analytics
      mcp                        Connect a stdio MCP client to the running desktop editor
      mcp configure <client>     Register the Studio MCP server in an AI client
      setup <client>             Configure MCP and install Ada skills for an AI client
      status                     List running Studio workspaces
      command [group] [action]   Discover or call a Studio or project AdaScript command
      install <latest|tag>       Install a compatible Studio release via the standalone launcher
                                 [--destination <path>] [--format text|json]
      agent-resources            Export native agent contracts with --output <file>

    Common:    --format text|json
    Project:   --project <directory> (default: current directory)
    Command:   Searches parent directories for the nearest project when --project is omitted.
    Validate:  --lint warning|strict|off (default warning) [--target macos|web|android] [--configuration debug|release] [--sdk <directory>]
    Run:       --artifact <APK> (default: project Exports/Android); --device or --emulator
    Test:      --filter <name>; --swift <Swift executable> for SwiftPM
    Build:     --target macos|web|android --configuration debug|release --output <directory>
               --scratch-path <directory> --swift-sdk <SDK identifier> (Web)
    Android:   --product <Swift product> --abi arm64-v8a|x86_64|all
               --device <adb serial> or --emulator <AVD name> to also install/run
               --android-sdk <path> --ndk <path> --swift-sdks <path>
               --saga <local SAGA checkout>
    Toolchain: --sdk <BuildSDK directory> --swift <Swift executable>

    Installed: "/Applications/Ada Studio.app/Contents/MacOS/adastudio" <command>
    Windows:   adastudio.exe <command> (beside AdaEditor.exe)
               AdaEditor.exe --ada-studio-cli <command>
    Source:    swift run AdaEditor --ada-studio-cli <command>
    macOS app build/export require standalone Studio, Xcode command-line tools and Python 3.
    On Windows, inspect/validate require no external build tools; Web/Android export use WSL.
    Windows does not package macOS apps or a standalone Windows game through this CLI.
    Web export additionally requires a matching Swift WebAssembly SDK.
    Validation reads saved files; it does not validate every asset or execute gameplay.
    Commands: JSON goes to stdout, build logs to stderr. No UI or prompts are opened.
    Exit codes: 0 success, 2 usage, 3 project, 4 environment, 5 build, 130 cancelled.
    """
}

#endif

enum EditorCLIError: Error, LocalizedError, Sendable {
    case argument(String)
    case environment(String)
    case project(String)
    case build(String)

    var errorDescription: String? {
        switch self {
        case let .argument(message), let .environment(message), let .project(message), let .build(message): message
        }
    }

    var exitCode: Int32 {
        switch self {
        case .argument: 2
        case .project: 3
        case .environment: 4
        case .build: 5
        }
    }
}
