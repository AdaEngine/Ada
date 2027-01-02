#if os(macOS) || os(Windows) || os(Linux)
import Foundation

enum EditorCLIGameCommands {
    static func run(
        _ invocation: EditorCLIInvocation,
        project: AdaProject,
        runner: any EditorProcessRunning,
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void,
        report: inout EditorCLIReport
    ) async throws {
        let root = invocation.projectURL
        let apk: URL
        if let explicit = invocation.options["artifact"] {
            let url = URL(fileURLWithPath: explicit).standardizedFileURL
            guard url.pathExtension.lowercased() == "apk",
                  try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw EditorCLIError.argument("--artifact requires a saved Android APK file.")
            }
            apk = url
        } else {
            let output = root.appendingPathComponent("Exports/Android")
            guard let exported = try? EditorAndroidProjectExporter.apk(in: output) else {
                throw EditorCLIError.project("No completed Android export. Run 'adastudio export --target android' or pass --artifact <APK>.")
            }
            apk = exported
        }

        var configuration = EditorAndroidConfiguration.load()
        if let sdk = invocation.options["android-sdk"] { configuration.environment["ANDROID_HOME"] = sdk }
        guard FileManager.default.isExecutableFile(atPath: configuration.adb) else {
            throw EditorCLIError.environment("Android platform-tools were not found. Configure the Android SDK or pass --android-sdk.")
        }
        let applicationID = try await applicationID(for: apk, configuration: configuration, at: root, runner: runner)
        let tools = EditorAndroidTools(runner: runner)
        let target: EditorAndroidTarget
        if let serial = invocation.options["device"] {
            target = EditorAndroidTarget(id: "device:" + serial, name: serial, kind: .device, serial: serial, avd: nil, state: "device")
        } else if let name = invocation.options["emulator"] {
            target = EditorAndroidTarget(id: "avd:" + name, name: name, kind: .emulator, serial: nil, avd: name, state: "stopped")
        } else {
            let devices = try await tools.discover(configuration: configuration, at: root).filter { $0.state == "device" }
            guard devices.count == 1, let device = devices.first else {
                throw EditorCLIError.environment("Select an Android device with --device or an emulator with --emulator.")
            }
            target = device
        }
        let serial = try await tools.resolve(target, configuration: configuration, at: root, log: log)
        try await tools.launch(
            apk: apk,
            applicationID: applicationID,
            serial: serial,
            configuration: configuration,
            at: root,
            requiresAOTReady: project.build.system.isAdaScript, immersive: project.openXR.enabled,
            log: log
        )
        report.artifacts = [apk.path]
        report.details["device"] = serial
        report.details["target"] = "android"
        report.details["applicationID"] = applicationID
    }

    private static func applicationID(
        for apk: URL, configuration: EditorAndroidConfiguration, at root: URL, runner: any EditorProcessRunning
    ) async throws -> String {
        guard let sdk = configuration.environment["ANDROID_HOME"] else {
            throw EditorCLIError.environment("Configure the Android SDK before running an APK.")
        }
        #if os(Windows)
        let executable = "aapt2.exe"
        #else
        let executable = "aapt2"
        #endif
        let buildTools = URL(fileURLWithPath: sdk).appendingPathComponent("build-tools")
        let choices: [URL]
        if let version = configuration.environment["ANDROID_BUILD_TOOLS_VERSION"] {
            choices = [buildTools.appendingPathComponent(version)]
        } else {
            choices = (try? FileManager.default.contentsOfDirectory(at: buildTools, includingPropertiesForKeys: nil))?
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending } ?? []
        }
        guard let aapt = choices.map({ $0.appendingPathComponent(executable) }).first(where: {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }) else {
            throw EditorCLIError.environment("Install Android SDK Build-Tools to inspect the APK before deployment.")
        }
        let result = await runner.run(.init(
            executablePath: aapt.path,
            arguments: ["dump", "badging", apk.path],
            workingDirectory: root,
            environment: configuration.environment
        ))
        try Task.checkCancellation()
        let prefix = "package: name='"
        guard result.succeeded,
              let line = result.standardOutput.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix(prefix) }),
              let identifier = line.dropFirst(prefix.count).split(separator: "'", maxSplits: 1).first,
              identifier.range(of: #"^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$"#, options: .regularExpression) != nil else {
            throw EditorCLIError.project("Could not read the Android application ID from \(apk.lastPathComponent).")
        }
        return String(identifier)
    }

    static func test(
        _ invocation: EditorCLIInvocation,
        project: AdaProject,
        runner: any EditorProcessRunning,
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void,
        report: inout EditorCLIReport
    ) async throws {
        let root = invocation.projectURL
        let filter = invocation.options["filter"]
        if project.build.system.isAdaScript {
            let outcomes = try EditorAdaScriptTestRunner().run(project: project, at: root, filter: filter)
            let failed = outcomes.filter { !$0.passed }
            report.details["passed"] = String(outcomes.count - failed.count)
            report.details["failed"] = String(failed.count)
            report.diagnostics = failed.map { outcome in
                .init(code: "test.failed", message: EditorAdaScriptTestRunner.lines(for: outcome).joined(separator: "\n"), file: outcome.path, line: outcome.line)
            }
        } else {
            let items = try await swiftTests(
                at: root, filter: filter, configuration: project.build.configuration, swift: invocation.options["swift"], runner: runner, log: log
            )
            let failures = items.filter { $0.status == .failed }
            report.details["passed"] = String(items.filter { $0.status == .passed }.count)
            report.details["failed"] = String(failures.count)
            report.details["skipped"] = String(items.filter { $0.status == .skipped }.count)
            report.diagnostics = failures.map { item in
                .init(code: "test.failed", message: item.detail.isEmpty ? item.id : item.detail, file: item.path.isEmpty ? nil : item.path, line: item.line)
            }
        }
        try Task.checkCancellation()
        if !report.diagnostics.isEmpty {
            report.ok = false
            report.exitCode = 5
        }
    }

    private static func swiftTests(
        at root: URL,
        filter: String?,
        configuration: String?,
        swift: String?,
        runner: any EditorProcessRunning,
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void
    ) async throws -> [EditorTestItem] {
        let service = SwiftPMWorkspaceService(processRunner: runner)
        let toolchain = await SwiftToolchainLocator.locate()
        let explorer = await EditorTestExplorer()
        let output = await explorer.prepareSwiftReport()
        var command = service.makeCommand(.test(filter: filter, eventStreamPath: output.path), projectURL: root, toolchain: toolchain)
        if let swift { command.executablePath = swift }
        var discovery = command
        discovery.arguments = ["test", "list"]
        if let configuration, ["debug", "release"].contains(configuration) {
            discovery.arguments += ["-c", configuration]
        }
        let listed = await runner.run(discovery)
        try Task.checkCancellation()
        guard listed.succeeded else { throw EditorCLIError.build(listed.combinedOutput) }
        let discovered = await EditorTestExplorer.swiftTests(from: listed.standardOutput)
        guard !discovered.isEmpty else { throw EditorCLIError.project("This SwiftPM project has no tests.") }
        let result = await runner.run(command, output: log)
        let items = await MainActor.run {
            explorer.items = discovered
            explorer.begin(filter: nil)
            explorer.consume(result.combinedOutput)
            explorer.finish()
            return explorer.items.filter { [.passed, .failed, .skipped].contains($0.status) }
        }
        try Task.checkCancellation()
        if !result.succeeded, items.allSatisfy({ $0.status != .failed }) {
            throw EditorCLIError.build(result.combinedOutput)
        }
        guard !items.isEmpty else { throw EditorCLIError.project("No SwiftPM test matched the requested selection.") }
        return items
    }
}
#endif
