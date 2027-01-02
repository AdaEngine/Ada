#if os(Linux)
@testable import AdaEditor
import Foundation
import Testing

@Suite("Linux model import refresh")
struct EditorImportRefreshTests {
    @Test("Completed commands release both of their output pipes", .timeLimit(.minutes(1)))
    func releasesPipesAfterRefresh() async throws {
        let runner = EditorProcessRunner()
        let directory = FileManager.default.temporaryDirectory
        let command = EditorProcessCommand(
            executablePath: "/usr/bin/readlink",
            arguments: ["/proc/self/fd/1", "/proc/self/fd/2"],
            workingDirectory: directory
        )
        // Match only the pipes inherited by this child, even in a parallel test run.
        let result = await runner.run(command)
        try #require(result.succeeded)
        let pipes = Set(result.standardOutput.split(whereSeparator: \.isNewline).map(String.init))
        try #require(pipes.count == 2 && pipes.allSatisfy { $0.hasPrefix("pipe:[") })
        let directoryPath = "/proc/self/fd"
        let descriptors = try FileManager.default.contentsOfDirectory(atPath: directoryPath)
        let open = Set(descriptors.compactMap {
            try? FileManager.default.destinationOfSymbolicLink(atPath: directoryPath + "/" + $0)
        })
        let retainedPipes = open.intersection(pipes)
        #expect(retainedPipes.isEmpty)
    }

    @Test("Rapid refreshes drain empty streams and short diagnostics", .timeLimit(.minutes(1)))
    func rapidRefreshesFinish() async {
        let runner = EditorProcessRunner()
        for index in 0..<32 {
            let command = EditorProcessCommand(
                executablePath: "/bin/sh",
                arguments: ["-c", index.isMultiple(of: 2) ? "printf 'ready'" : "printf 'missing' >&2 && exit 7"],
                workingDirectory: FileManager.default.temporaryDirectory
            )
            let result = await runner.run(command)
            #expect(result.exitCode == (index.isMultiple(of: 2) ? 0 : 7))
            #expect(result.standardOutput == (index.isMultiple(of: 2) ? "ready" : ""))
            #expect(result.standardError == (index.isMultiple(of: 2) ? "" : "missing"))
        }
    }

    @Test("A running refresh receives cancellation once its first output arrives", .timeLimit(.minutes(1)))
    func cancelsStartedRefresh() async {
        let runner = EditorProcessRunner()
        let command = EditorProcessCommand(
            executablePath: "/bin/sh",
            arguments: ["-c", "printf ready && exec /bin/sleep 1"],
            workingDirectory: FileManager.default.temporaryDirectory
        )
        let result = await runner.run(command) { _ in
            await runner.cancelAll()
        }
        #expect(result.standardOutput == "ready")
        #expect(!result.succeeded)
    }

    @Test("Large output drains before exit and preserves the requested tail", .timeLimit(.minutes(1)))
    func drainsBothStreams() async {
        let runner = EditorProcessRunner()
        let command = EditorProcessCommand(
            executablePath: "/bin/sh",
            arguments: ["-c", "printf '%150000sready' a && printf '%150000serror' b >&2"],
            workingDirectory: FileManager.default.temporaryDirectory,
            captureLimit: 5
        )
        let result = await runner.run(command)
        #expect(result.succeeded)
        #expect(result.standardOutput == "ready")
        #expect(result.standardError == "error")
    }
}
#endif
