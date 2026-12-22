@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

@Suite("Project recovery actions", .serialized)
@MainActor
struct ProjectRecoveryActionTests {
    private let shared = EditorNotificationCenter.shared

    private func failure(_ text: String, code: Int32 = 1) -> EditorProcessResult {
        let command = EditorProcessCommand(executablePath: "swift", arguments: ["package", "resolve"], workingDirectory: FileManager.default.temporaryDirectory)
        return .init(command: command, exitCode: code, standardOutput: "", standardError: text)
    }

    @Test
    func onlyConfirmedFailuresOfferRepair() {
        let warning = "warning: 'yams': skipping cache due to an error: Couldn't fetch updates"
        let cache = failure(warning + "\nfatal: not a git repository: /cache/repositories/Yams")
        #expect(EditorProjectFailure(step: .resolve, result: cache).cause == .cache("yams"))
        #expect(EditorProjectFailure(step: .resolve, result: failure(warning, code: 0)).cause == .other)
        #expect(EditorProjectFailure(step: .resolve, result: failure(warning + "\nerror: authentication failed")).cause == .other)
        #expect(EditorProjectFailure(step: .resolve, result: failure(warning + "\nerror: no matching version")).cause == .other)
        let compiler = failure(warning + "\nerror STL1000: Unexpected compiler version, expected Clang 22 or newer.")
        #expect(EditorProjectFailure(step: .index, result: compiler).cause == .compiler)
    }

    @Test
    func compilerCacheAndUnrelatedWarningsAreNotGitFailures() {
        let compiler = failure("error: corrupt module cache")
        #expect(EditorProjectFailure(step: .build, result: compiler).cause == .other)
        let warning = "warning: 'Different': skipping cache\n"
        let git = failure(warning + "fatal: not a git repository: /cache/repositories/Yams")
        #expect(EditorProjectFailure(step: .resolve, result: git).cause == .cache(nil))
        let token = "ghp_" + String(repeating: "a", count: 36)
        let hostile = failure("warning: '\(token)': skipping cache\nfatal: not a git repository: /cache/repositories/\(token)")
        let diagnostic = EditorProjectFailure(step: .resolve, result: hostile)
        #expect(!diagnostic.request.contains(token))
        #expect(!diagnostic.title.contains(token))
    }

    @Test
    func draftPreservesTextAndRejectsOtherWindows() throws {
        let url = FileManager.default.temporaryDirectory
        let project = EditorProjectReference(name: "Same name", path: url.path)
        let model = EditorViewModel(project: project)
        let other = EditorViewModel(project: project)
        let output = "warning: '@skill:foo': skipping cache\nhttps://secret@host @file\nfatal: corrupt cache"
        model.publishRecovery(operation: .prepare, projectURL: url, step: .resolve, result: failure(output))
        let recovery = try #require(shared.recoveries.values.first { $0.owner === model })
        defer { shared.resolveRecovery(recovery.id) }
        let original = other.agent.prompt
        recovery.draft(in: other)
        #expect(other.agent.prompt == original)
        model.agent.prompt = "  existing draft\n"
        recovery.draft(in: model)
        let draft = model.agent.prompt
        #expect(draft.hasPrefix("  existing draft\n"))
        #expect(!draft.contains("@"))
        #expect(!draft.contains("secret"))
        #expect(!model.agent.isSending)
        recovery.draft(in: model)
        #expect(model.agent.prompt == draft)
        model.beginRecoveryAttempt(.prepare, retry: nil)
        #expect(!recovery.belongs(to: model))
    }

    @Test
    func retryIsScopedAndDoubleClickRunsOnce() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Example"), at: root)
        let runner = RecoveryRecordingRunner()
        let service = SwiftPMWorkspaceService(processRunner: runner, toolchain: .init(swiftExecutablePath: "swift"))
        let model = EditorViewModel(project: .init(name: "Example", path: root.path), workspaceService: service)
        model.bootstrapWorkspaceIfNeeded()
        await model.workspaceTask?.value
        let matches = shared.recoveries.values.filter { $0.owner === model }
        #expect(matches.count == 1)
        let recovery = try #require(matches.first)
        defer { shared.resolveRecovery(recovery.id) }
        #expect(recovery.option == .bypassCache)
        recovery.retry(in: model)
        recovery.retry(in: model)
        await model.workspaceTask?.value
        let commands = await runner.commands
        #expect(commands.filter { $0.arguments.contains("resolve") }.count == 2)
        #expect(commands.first?.arguments == ["package", "resolve"])
        #expect(commands.contains { $0.arguments == ["package", "--disable-dependency-cache", "resolve"] })
        #expect(model.workspaceStatus == .ready)
        #expect(shared.recoveries[recovery.id] == nil)
        #expect(!shared.toasts.contains { $0.id == recovery.id })
        #expect(service.makeCommand(.resolve, projectURL: root, toolchain: .init(swiftExecutablePath: "swift")).arguments == ["package", "resolve"])
    }

    #if os(Windows) && arch(x86_64)
    @Test
    func installedVisualCppOptionsStayLocal() async throws {
        guard EditorRecoveryOption.visualCppDirectory != nil else {
            return
        }
        let before = EditorHostTools.environmentValue("VCToolsVersion")
        let options = try #require(await EditorRecoveryOption.visualCppOptions())
        var command = failure("").command
        options.apply(to: &command)
        #expect(EditorHostTools.environmentValue("VCToolsVersion", in: command.environment)?.hasPrefix("14.44.") == true)
        #expect(EditorHostTools.environmentValue("VCToolsVersion") == before)
    }
    #endif

    @Test
    func cardShowsFullLog() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "RecoveryUI")))
        }
        let url = FileManager.default.temporaryDirectory
        let model = EditorViewModel(project: .init(name: "Example", path: url.path))
        let text = (1...510).map(String.init).joined(separator: "\n")
        model.publishRecovery(operation: .prepare, projectURL: url, step: .describe, result: failure(text))
        let recovery = try #require(shared.recoveries.values.first { $0.owner === model })
        defer { shared.resolveRecovery(recovery.id) }
        model.showsNotifications = true
        for width: Float in [344, 460] {
            let size = Size(width: width, height: 720)
            let container = UIContainerView(rootView: EditorNotificationOverlay(model: model, size: size).theme(.adaEditor))
            container.frame = Rect(x: 0, y: 0, width: width, height: 720)
            container.bounds.size = size
            container.layoutIfNeeded()
            let log = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Recovery.Log.\(recovery.id)")).absoluteFrame
            let agent = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Recovery.Agent.\(recovery.id)")).absoluteFrame
            #expect(log.width > 0 && log.maxX <= width)
            #expect(agent.width > 0 && agent.minX >= 0)
            #expect(agent.maxX <= log.minX || agent.maxY <= log.minY)
            if width == 460 {
                _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Recovery.Log.\(recovery.id)"))
            }
        }
        #expect(model.activeOutputTab == "Build")
        #expect(model.recoveryLog?.count == 510)
        #expect(model.recoveryLog?.last?.text == "510")
    }
}

private actor RecoveryRecordingRunner: EditorProcessRunning {
    private(set) var commands: [EditorProcessCommand] = []

    func run(_ command: EditorProcessCommand) async -> EditorProcessResult {
        commands.append(command)
        let first = commands.count == 1
        let error = first ? "warning: 'Yams': skipping cache\nfatal: not a git repository: /cache/repositories/Yams" : "warning: skipping cache"
        return .init(command: command, exitCode: first ? 1 : 0, standardOutput: "{}", standardError: error)
    }

    func cancelAll() async {}
}
