import Foundation
import Testing

@testable import AdaEditor

@Suite("Project recovery", .serialized)
@MainActor
struct ProjectRecoveryTests {
    @Test
    func terminalProgressWaitsForFinalResult() {
        let model = EditorViewModel(workspaceStatus: .resolving)
        model.handleWorkspaceProgress(.init(phase: .failed, title: "Workspace bootstrap failed"))
        #expect(model.workspaceStatus == .resolving)
        model.handleWorkspaceProgress(.init(phase: .ready, title: "Workspace ready"))
        #expect(model.workspaceStatus == .resolving)
    }

    @Test
    func failedIndexCannotReportReady() {
        let command = EditorProcessCommand(executablePath: "swift", arguments: [], workingDirectory: FileManager.default.temporaryDirectory)
        let success = EditorProcessResult(command: command, exitCode: 0, standardOutput: "", standardError: "warning: skipping cache")
        let failure = EditorProcessResult(command: command, exitCode: 1, standardOutput: "", standardError: "error: build failed")
        let result = SwiftPMBootstrapResult(
            toolchain: .init(swiftExecutablePath: "swift"),
            resolveResult: success,
            packageModel: nil,
            describeResult: success,
            indexBuildResult: failure,
            diagnostics: []
        )
        #expect(!result.succeeded)
    }
}
