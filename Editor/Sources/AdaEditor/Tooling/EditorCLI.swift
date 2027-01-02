#if os(macOS) || os(Windows) || os(Linux)
import AdaEngine
import AdaScriptCompilerCore
import AdaStudioCore
#if os(macOS)
import Darwin
#elseif os(Linux)
import Glibc
#endif
import Dispatch
import Foundation

struct EditorCLIDiagnostic: Codable, Equatable, Sendable {
    var code: String
    var severity = "error"
    var message: String
    var file: String?
    /// One-based positions; column uses UTF-16, matching the editor's language services.
    var line: Int?
    var column: Int?

    static func contract(
        _ finding: AdaScriptDraftAnalysis.Finding, file: String?, severity: String = "error"
    ) -> Self {
        .init(
            code: finding.category, severity: severity, message: finding.message, file: file,
            line: finding.range.map { $0.start.line + 1 },
            column: finding.range.map { $0.start.utf16Column + 1 }
        )
    }

    var text: String {
        guard let file else {
            return "\(code): \(message)"
        }
        return "\(file):\(line ?? 1):\(column ?? 1): \(severity): \(message) (\(code))"
    }
}

struct EditorCLIReport: Codable, Sendable {
    var schemaVersion = 1
    var cliVersion = "1.0.0"
    var command: String
    var ok = true
    var exitCode: Int32 = 0
    var diagnostics: [EditorCLIDiagnostic] = []
    var artifacts: [String] = []
    var details: [String: String] = [:]
    var entries: [[String: String]]?
    var result: StudioValue?
    var project: AdaProject?

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

/// Headless commands exit before AppRuntime is initialized; a positional directory launches Studio.
enum EditorCLI {
    static func isInvocation(_ arguments: [String]) -> Bool {
        arguments.first.map { ["adastudio", "adastudio.exe"].contains(URL(fileURLWithPath: $0).lastPathComponent.lowercased()) } == true
            || arguments.dropFirst().first == "--ada-studio-cli"
    }

    static func run(arguments: [String]) async -> Int32 {
        var words = Array(arguments.dropFirst())
        if words.first == "--ada-studio-cli" { words.removeFirst() }
        let invocation: EditorCLIInvocation
        do {
            if let project = try EditorCommandLineProject.projectURL(arguments: arguments) {
                do {
                    _ = try EditorProjectStore().projectForOpening(at: project)
                } catch {
                    throw EditorCLIError.project(error.localizedDescription)
                }
                try EditorCommandLineProject.open(project)
                return 0
            }
            invocation = try EditorCLIInvocation(arguments: words)
        } catch {
            let report = failure(command: words.first ?? "help", error: error, fallbackCode: 2)
            let wantsJSON = zip(words, words.dropFirst()).contains { $0 == "--format" && $1 == "json" }
            emit(report, format: wantsJSON ? .json : .text)
            return report.exitCode
        }
        if invocation.command == .mcp, invocation.operands.isEmpty {
            #if os(macOS) || os(Windows)
            do {
                let pinned = try invocation.options["project"].map { _ in try EditorCLIWorkspace.select(invocation.projectURL) }
                let port = pinned?.port ?? invocation.options["port"].flatMap(Int.init) ?? EditorMCPServerAddress.port
                let address = "http://\(EditorMCPServerAddress.host):\(port)\(EditorMCPServerAddress.endpoint)"
                let bridge = EditorAgentMCPStdioBridge(endpoint: URL(string: address), workspace: pinned, validateWorkspace: {
                    guard let pinned else {
                        return true
                    }
                    let matches = EditorCLIWorkspace.instances().filter { $0.port == pinned.port }
                    return matches.count == 1 && matches.contains { $0.id == pinned.id && $0.key == pinned.key && $0.project == pinned.project }
                })
                try await bridge.run()
                return 0
            } catch {
                try? FileHandle.standardError.write(contentsOf: Data((error.localizedDescription + "\n").utf8))
                return 4
            }
            #else
            try? FileHandle.standardError.write(contentsOf: Data("Studio MCP stdio is available on macOS and Windows.\n".utf8))
            return 4
            #endif
        }
        let runner = EditorProcessRunner()
        let task = Task {
            await execute(invocation, runner: runner) { event in
                try? FileHandle.standardError.write(contentsOf: Data(event.text.utf8))
            }
        }
        // The CLI owns signal handling for its lifetime. Cancel both the task and tool processes.
        #if !os(Windows)
        let previous = signal(SIGINT, SIG_IGN)
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        interrupt.setEventHandler {
            task.cancel()
            Task { await runner.cancelAll() }
        }
        interrupt.resume()
        #else
        let interrupt = EditorCLIWindowsInterrupt { task.cancel(); Task { await runner.cancelAll() } }
        #endif
        let report = await task.value
        #if !os(Windows)
        interrupt.cancel()
        signal(SIGINT, previous)
        #else
        interrupt.close()
        #endif
        emit(report, format: invocation.format)
        return report.exitCode
    }

    static func execute(
        _ invocation: EditorCLIInvocation,
        runner: any EditorProcessRunning = EditorProcessRunner(),
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void = { _ in }
    ) async -> EditorCLIReport {
        do {
            var report = EditorCLIReport(command: invocation.command.rawValue)
            switch invocation.command {
            case .help:
                report.details["help"] = EditorCLIInvocation.help
            case .version:
                report.details["version"] = report.cliVersion
            case .agentResources:
                guard let path = invocation.options["output"] else { throw EditorCLIError.argument("Missing output file.") }
                let output = URL(fileURLWithPath: path, relativeTo: invocation.projectURL).standardizedFileURL
                let data = try await MainActor.run { try EditorAgentWebContract.encoded() }
                try data.write(to: output, options: .atomic)
                report.artifacts = [output.path]
                report.details["contractVersion"] = "1"
            case .doctor:
                let sdk = try EditorBuildSDK.locate(override: invocation.options["sdk"])
                let swift = await swiftExecutable(for: invocation)
                try await checkTools(swift: swift, runner: runner, at: sdk.engineRoot)
                guard EditorDistribution.current.supportsSwiftProjects else {
                    throw EditorCLIError.environment("Build tools require the standalone distribution of Ada Studio.")
                }
                report.details = [
                    "engine": sdk.engineRoot.path, "compiler": sdk.compilerRoot.path, "swift": swift,
                    "distribution": EditorDistribution.current.rawValue, "nativeTargets": nativeTargets, "validation": "available"
                ]
            case .run, .test:
                let root = invocation.projectURL
                let project = try ProjectSystem.validateProjectLayout(at: root)
                try validateProjectPaths(project, at: root)
                report.project = project
                report.details["projectPath"] = root.path
                if invocation.command == .run {
                    try await EditorCLIGameCommands.run(invocation, project: project, runner: runner, log: log, report: &report)
                } else {
                    try await EditorCLIGameCommands.test(invocation, project: project, runner: runner, log: log, report: &report)
                }
            case .docs:
                try await EditorCLIResources.documentation(invocation, report: &report)
            case .skill:
                try EditorCLIAgentSetup.skills(invocation, report: &report)
            case .plugin:
                try await EditorCLIResources.plugins(invocation, report: &report)
            case .assets:
                try EditorCLIAssetBundle.execute(invocation, report: &report)
            case .status, .command:
                try await EditorCLIWorkspace.execute(invocation, report: &report)
            case .install:
                throw EditorCLIError.environment("Use the adastudio launcher from a standalone Studio release to install another version.")
            case .store:
                try await EditorCLIStore.execute(invocation, report: &report)
                return report
            case .auth:
                do {
                    try await EditorCLIResources.account(invocation.operands, report: &report)
                    if let server = report.details["server"], var parts = URLComponents(string: server) {
                        parts.user = nil
                        parts.password = nil
                        parts.fragment = nil
                        parts.query = nil
                        parts.path = ""
                        report.details["server"] = parts.string
                    } else {
                        report.details["server"] = nil
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch let error as EditorCLIError {
                    throw error
                } catch EditorCloudAccount.CloudError.http(let status, _) {
                    throw EditorCLIError.environment("Ada Cloud rejected the request (HTTP \(status)). Check 'auth status'.")
                } catch {
                    throw EditorCLIError.environment("Cloud sign-in or account operation failed. Check your browser, network and secure credential store.")
                }
            case .analytics:
                report.details = try EditorCLIResources.analytics(invocation.operands)
            case .mcp, .setup:
                try await EditorCLIAgentSetup.configure(invocation, runner: runner, log: log, report: &report)
            case .projects:
                if let operation = invocation.operands.first, ["info", "verify", "audit"].contains(operation), invocation.operands.count == 1 {
                    if invocation.options["template"] != nil || invocation.options["url"] != nil
                        || invocation.options["apply"] != nil || invocation.options["output"] != nil
                        || (operation == "info" && invocation.options["lint"] != nil) {
                        throw EditorCLIError.argument("Unsupported option for 'projects \(operation)'.")
                    }
                    var arguments = [operation == "info" ? "inspect" : "validate", "--project", invocation.projectURL.path]
                    if let lint = invocation.options["lint"] { arguments += ["--lint", lint] }
                    var result = await execute(try EditorCLIInvocation(arguments: arguments), runner: runner, log: log)
                    result.command = "projects \(operation)"
                    return result
                }
                try await EditorCLIResources.projects(invocation, runner: runner, log: log, report: &report)
            case .inspect, .validate, .build, .export:
                let root = invocation.projectURL
                let project = try ProjectSystem.validateProjectLayout(at: root)
                report.project = project
                report.details["projectPath"] = root.path
                if invocation.command == .inspect {
                    return report
                }
                try validateProjectPaths(project, at: root)
                let context = try scriptContext(for: invocation, project: project)
                if project.build.system.isAdaScript {
                    try preflightTypes(project, at: root, context: context)
                    let validation = try EditorAdaScriptProjectBuilder().build(project: project, at: root, context: context)
                    report.diagnostics += validation.contractWarnings.map { issue in
                        let file = issue.category == "condition" ? issue.path.map { sourcePath($0, project: project, root: root) } : issue.path
                        return .contract(issue, file: file, severity: "warning")
                    }
                    report.details["entry"] = validation.entryDescription
                    report.details["sourceCount"] = String(validation.sourceCount)
                    report.details["systemCount"] = String(validation.systemCount)
                    report.details["validationScope"] = "metadata,adascript,entry-scene,runtime-bindings"
                } else {
                    report.details["validationScope"] = "metadata,layout"
                }
                if invocation.command == .validate {
                    if project.build.system.isAdaScript, invocation.options["lint"] != "off" {
                        let lint = try EditorAdaScriptLint.diagnostics(project: project, at: root, context: context)
                        report.diagnostics += lint
                        report.details["lintIssueCount"] = String(lint.count)
                        if invocation.options["lint"] == "strict", !lint.isEmpty {
                            report.ok = false
                            report.exitCode = 3
                        }
                    }
                    return report
                }
                #if os(Windows)
                guard let requestedTarget = invocation.options["target"], requestedTarget != "macos" else {
                    throw EditorCLIError.environment(
                        "Windows Studio can validate and run AdaScript projects locally. "
                            + "CLI app export supports --target web or android through the configured WSL toolchain; macOS app packaging requires macOS."
                    )
                }
                #endif
                #if os(Linux)
                throw EditorCLIError.environment("CLI app export is not yet available on Linux. Use Studio to build and run projects locally.")
                #else
                if invocation.options["target"] == "android" {
                    let sdk = try EditorBuildSDK.locate(override: invocation.options["sdk"])
                    var configuration = EditorAndroidConfiguration.load(engineRoot: sdk.engineRoot)
                    for (option, key) in [
                        ("swift", "SWIFT_ANDROID_SWIFT"),
                        ("swift-sdk", "SWIFT_ANDROID_SDK"),
                        ("android-sdk", "ANDROID_HOME"),
                        ("ndk", "ANDROID_NDK_HOME"),
                        ("swift-sdks", "SWIFT_ANDROID_SDKS_PATH"),
                        ("saga", "ADAENGINE_SAGA_PACKAGE_PATH"),
                    ] {
                        if let value = invocation.options[option] { configuration.environment[key] = value }
                    }
                    try configuration.validateBuildTools(engineRoot: sdk.engineRoot)
                    let tools = EditorAndroidTools(runner: runner)
                    var serial = invocation.options["device"]
                    if let avd = invocation.options["emulator"] {
                        let target = EditorAndroidTarget(id: "avd:" + avd, name: avd, kind: .emulator, serial: nil, avd: avd, state: "stopped")
                        serial = try await tools.resolve(target, configuration: configuration, at: root, log: log)
                    }
                    let abi: String
                    if let serial {
                        abi = try await tools.abi(serial: serial, configuration: configuration, at: root)
                    } else {
                        abi = invocation.options["abi"] ?? "arm64-v8a"
                    }
                    let output = URL(fileURLWithPath: invocation.options["output"] ?? root.appendingPathComponent("Exports/Android").path).standardizedFileURL
                    try validateOutput(output, project: root)
                    let lock = try EditorCLIBuildLock(at: root.appendingPathComponent(".ada/cli-build.lock"))
                    defer { lock.release() }
                    let scratch = invocation.options["scratch-path"].map { URL(fileURLWithPath: $0) }
                    let result = try await EditorAndroidProjectExporter(runner: runner).export(
                        project: project,
                        at: root,
                        to: output,
                        sdk: sdk,
                        configuration: configuration,
                        abi: abi,
                        product: invocation.options["product"],
                        buildConfiguration: context.configuration.rawValue,
                        scratchDirectory: scratch,
                        reportsScriptWarnings: false,
                        log: log
                    )
                    let apk = try EditorAndroidProjectExporter.apk(in: result)
                    if let serial {
                        try await tools.launch(
                            apk: apk,
                            applicationID: EditorAndroidConfiguration.applicationID(for: project.project.name ?? root.lastPathComponent),
                            serial: serial,
                            configuration: configuration,
                            at: root,
                            requiresAOTReady: project.build.system.isAdaScript,
                            immersive: project.openXR.enabled,
                            log: log
                        )
                        report.details["device"] = serial
                    }
                    report.artifacts = [apk.path]
                    report.details["exportDirectory"] = result.path
                    report.details["target"] = "android"
                    return report
                }
                guard project.build.system.isAdaScript else {
                    throw EditorCLIError.argument("CLI app packaging currently supports AdaScript projects. Build SwiftPM projects with swift build.")
                }
                #if canImport(GravityAOT)
                guard EditorDistribution.current.supportsSwiftProjects else {
                    throw EditorCLIError.environment("Build tools require the standalone distribution of Ada Studio.")
                }
                let sdk = try EditorBuildSDK.locate(override: invocation.options["sdk"])
                let swift = await swiftExecutable(for: invocation)
                #if os(macOS)
                try await checkTools(swift: swift, runner: runner, at: root)
                #endif
                let web = invocation.options["target"] == "web"
                let target = web ? "Web" : "macOS"
                let output = URL(fileURLWithPath: invocation.options["output"] ?? root.appendingPathComponent("Exports/\(target)").path).standardizedFileURL
                try validateOutput(output, project: root)
                let scratch = URL(fileURLWithPath: invocation.options["scratch-path"] ?? root.appendingPathComponent(".ada/cli-build/\(target)").path)
                let lock = try EditorCLIBuildLock(at: root.appendingPathComponent(".ada/cli-build.lock"))
                defer { lock.release() }
                let outputLock = try EditorCLIBuildLock(at: output.deletingLastPathComponent().appendingPathComponent(".\(output.lastPathComponent).ada-cli.lock"))
                defer { outputLock.release() }
                let scratchLock = try EditorCLIBuildLock(at: scratch.appendingPathComponent(".ada-cli.lock"))
                defer { scratchLock.release() }
                let options = EditorAdaScriptNativeExportOptions(
                    destination: web ? .web : .macOS,
                    gravityRoot: sdk.compilerRoot,
                    engineRoot: sdk.engineRoot,
                    swiftExecutable: swift,
                    buildEnvironment: EditorBuildExportConfiguration.load().environment(for: web ? .web : .macOS),
                    swiftSDK: invocation.options["swift-sdk"] ?? ProcessInfo.processInfo.environment["ADA_WEB_SWIFT_SDK"]
                        ?? EditorBuildExportConfiguration.load().values[EditorBuildPlatform.web.rawValue]?["ADA_WEB_SWIFT_SDK"] ?? "swift-6.3.2-RELEASE_wasm",
                    configuration: context.configuration,
                    engineVersion: sdk.engineVersion,
                    reportsScriptWarnings: false,
                    scratchDirectory: scratch,
                    hostScratchDirectory: web ? scratch.appendingPathComponent("host") : nil
                )
                let result: URL
                do {
                    result = try await EditorAdaScriptNativeExporter(runner: runner).export(project: project, at: root, to: output, options: options, log: log)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw EditorCLIError.build(error.localizedDescription)
                }
                report.artifacts = [result.appendingPathComponent(web ? "web/index.html" : "AdaNativeGame.app").path]
                report.details["exportDirectory"] = result.path
                report.details["target"] = web ? "web" : "macos"
                #else
                throw EditorCLIError.environment("This Studio build does not include the AdaScript AOT backend.")
                #endif
                #endif
            }
            try Task.checkCancellation()
            return report
        } catch {
            return failure(command: invocation.command.rawValue, error: error, fallbackCode: 3)
        }
    }

    private static func scriptContext(for invocation: EditorCLIInvocation, project: AdaProject) throws -> AdaScriptBuildContext {
        let platform: AdaScriptPlatform?
        switch invocation.options["target"] {
        case "web": platform = .web
        case "android": platform = .android
        case "macos": platform = .macOS
        default: platform = invocation.command == .validate ? nil : .macOS
        }
        let configuration = invocation.options["configuration"].flatMap(AdaScriptBuildContext.Configuration.init(rawValue:))
        let sdkPath = invocation.options["sdk"] ?? ProcessInfo.processInfo.environment["ADA_STUDIO_SDK"]
        var version: AdaScriptVersion? = .engineRelease
        if let sdkPath, project.build.system.isAdaScript {
            version = try EditorBuildSDK.locate(override: sdkPath).engineVersion
        } else if invocation.command != .validate, let sdk = try? EditorBuildSDK.locate() {
            version = sdk.engineVersion
        }
        return project.scriptContext(
            platform: platform,
            configuration: configuration,
            defaultConfiguration: invocation.command == .validate || platform == .android ? .debug : .release,
            engineVersion: version
        )
    }

    private static func sourcePath(_ path: String, project: AdaProject, root: URL) -> String {
        let relative = (project.paths.sources ?? "Sources") + "/" + path
        return FileManager.default.fileExists(atPath: root.appendingPathComponent(relative).path) ? relative : path
    }

    private static func preflightTypes(_ project: AdaProject, at root: URL, context: AdaScriptBuildContext) throws {
        // Keep compiler issue locations intact instead of converting them to the builder's UI text.
        let projectInputs = try EditorAdaScriptProjectBuilder().loadInputs(project: project, at: root)
        let nativeExtensions = try EditorNativeExtensions.declarations(in: root)
        let inputs = try projectInputs + nativeExtensions.modules(attachingTo: projectInputs)
        let selection: AdaScriptConditionalCompilation
        do {
            selection = try AdaScriptConditionalCompilation(sources: inputs, context: context)
            try AdaScriptModuleGraph(selection: selection).validateImports()
        } catch let issue as AdaScriptConditionDiagnostic {
            throw AdaScriptConditionDiagnostic(
                path: sourcePath(issue.path, project: project, root: root),
                range: issue.range,
                message: issue.message,
                severity: issue.severity
            )
        }
        let located = selection.sources.map { source in
            AdaScriptSource(path: sourcePath(source.path, project: project, root: root), source: source.source)
        }
        let sources = try AdaScriptContractReport.prepare(located, mode: project.build.adaScriptContracts, context: context)
        let swiftProtocols = try AdaScriptSwiftProtocol.contracts(at: root)
        try AdaScriptSwiftProtocolAnalyzer.validate(sources: sources, contracts: swiftProtocols)
        var environment = AdaScriptTypeEnvironment.standard
        environment.register(schemas: try AdaScriptSchemaParser.parse(sources: sources))
        try AdaScriptAnalyzer.analyze(sources: sources, environment: environment, nativeExtensions: nativeExtensions.apis, context: context)
            .requireValidTypes(mode: project.build.adaScriptTypeChecking)
    }

    private static func validateProjectPaths(_ project: AdaProject, at root: URL) throws {
        let canonical = root.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        let paths = [project.paths.sources ?? "Sources", project.paths.assets ?? "Assets", project.runtime.entry.scene].compactMap { $0 }
        for path in paths {
            let resolved = root.appendingPathComponent(path).resolvingSymlinksInPath().standardizedFileURL.path
            guard resolved.hasPrefix(canonical) else {
                throw EditorCLIError.project("Project path resolves outside the project: \(path)")
            }
        }
    }

    private static func validateOutput(_ output: URL, project: URL) throws {
        let canonical = output.resolvingSymlinksInPath().standardizedFileURL
        let root = project.resolvingSymlinksInPath().standardizedFileURL
        guard canonical != root, !root.path.hasPrefix(canonical.path + "/"), canonical.lastPathComponent != ".ada" else {
            throw EditorCLIError.argument("Output must be a separate directory, not the project or its parent.")
        }
    }

    private static func swiftExecutable(for invocation: EditorCLIInvocation) async -> String {
        if let explicit = invocation.options["swift"] {
            return explicit
        }
        if invocation.options["target"] == "web", let web = ProcessInfo.processInfo.environment["ADA_WEB_SWIFT_EXECUTABLE"] {
            return web
        }
        if invocation.options["target"] == "web", let web = EditorBuildExportConfiguration.load().swiftExecutable(for: .web) {
            return web
        }
        #if os(Windows)
            // An empty override lets the WSL worker select its installed Linux Swift.
            if invocation.options["target"] == "web" {
                return ""
            }
        #endif
        return await SwiftToolchainLocator.locate().swiftExecutablePath
    }

    private static func checkTools(swift: String, runner: any EditorProcessRunning, at root: URL) async throws {
        #if os(Windows)
        let executables = [swift]
        #else
        let executables = [swift, "/usr/bin/clang", "/usr/bin/python3"]
        #endif
        for executable in executables {
            try Task.checkCancellation()
            let result = await runner.run(EditorProcessCommand(executablePath: executable, arguments: ["--version"], workingDirectory: root))
            try Task.checkCancellation()
            guard result.succeeded else {
                throw EditorCLIError.environment("Required tool is unavailable: \(executable). \(result.combinedOutput)")
            }
        }
    }

    private static var nativeTargets: String {
        #if os(Windows)
        "web,android"
        #elseif os(Linux)
        ""
        #else
        "macos,web,android"
        #endif
    }

    private static func failure(command: String, error: any Error, fallbackCode: Int32) -> EditorCLIReport {
        var report = EditorCLIReport(command: command, ok: false, exitCode: (error as? EditorCLIError)?.exitCode ?? fallbackCode)
        if error is CancellationError {
            report.exitCode = 130
            report.diagnostics = [.init(code: "cancelled", message: "Command cancelled.")]
        } else if let failure = error as? AdaScriptContractReport.Failure,
                  failure.findings.contains(where: { $0.category.hasPrefix("lifetime.") }) {
            report.diagnostics = failure.findings.map { .contract($0, file: $0.path) }
        } else if let interfaceError = error as? AdaScriptSwiftProtocolValidationError {
            report.diagnostics = interfaceError.diagnostics.map { issue in
                .init(
                    code: "adascript.swift-protocol",
                    message: issue.message,
                    file: issue.path,
                    line: issue.range.start.line + 1,
                    column: issue.range.start.utf16Column + 1
                )
            }
        } else if let issue = error as? AdaScriptConditionDiagnostic {
            report.diagnostics = [
                .init(
                    code: "condition",
                    message: issue.message,
                    file: issue.path,
                    line: issue.range.start.line + 1,
                    column: issue.range.start.utf16Column + 1
                )
            ]
        } else if let typeError = error as? AdaScriptTypeCheckingError {
            report.diagnostics = typeError.issues.map { issue in
                .init(
                    code: "adascript.\(issue.kind)",
                    message: issue.message,
                    file: issue.path,
                    line: issue.range.start.line + 1,
                    column: issue.range.start.utf16Column + 1
                )
            }
        } else {
            let codes: [Int32: String] = [2: "usage.invalid", 3: "project.invalid", 4: "environment.unavailable", 5: "build.failed"]
            report.diagnostics = [.init(code: codes[report.exitCode] ?? "command.failed", message: error.localizedDescription)]
        }
        return report
    }

    private static func emit(_ report: EditorCLIReport, format: EditorCLIInvocation.Format) {
        if format == .json {
            do { try FileHandle.standardOutput.write(contentsOf: report.encoded() + Data("\n".utf8)) } catch {
                try? FileHandle.standardError.write(contentsOf: Data("Unable to encode CLI result: \(error)\n".utf8))
            }
        } else {
            let text: String
            if let help = report.details["help"] {
                text = help
            } else if let content = report.details["content"] {
                text = content
            } else {
                let result = report.result.flatMap { try? $0.encoded() }.flatMap { String(bytes: $0, encoding: .utf8) }
                text = (["\(report.command): \(report.ok ? "succeeded" : "failed")"]
                    + report.details.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
                    + (report.entries ?? []).map { entry in
                        entry.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\t")
                    }
                    + report.artifacts.map { "artifact: \($0)" }
                    + (result.map { [$0] } ?? [])
                    + report.diagnostics.map(\.text)).joined(separator: "\n")
            }
            try? (report.ok ? FileHandle.standardOutput : FileHandle.standardError).write(contentsOf: Data((text + "\n").utf8))
        }
    }
}
#endif
