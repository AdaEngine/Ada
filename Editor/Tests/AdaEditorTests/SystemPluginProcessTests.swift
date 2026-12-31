import Foundation
import Testing

@testable import AdaEditor

@Suite("Supervised local commands", .serialized)
@MainActor
struct SystemPluginProcessTests {
    private func executable(_ test: SystemPluginTestProject) throws -> URL {
        #if os(Windows)
        let url = test.output.appendingPathComponent("Внешний инструмент.exe")
        #else
        let url = test.output.appendingPathComponent("Внешний инструмент")
        #endif
        let compile = Process()
        compile.executableURL = URL(fileURLWithPath: EditorHostTools.executable("clang"))
        let source = SystemPluginTestProject.examples.appendingPathComponent("SystemFixtures/probe.c")
        compile.arguments = [source.path, "-o", url.path]
        try compile.run()
        compile.waitUntilExit()
        try #require(compile.terminationStatus == 0)
        return url
    }

    @Test func exactArgumentsStreamingAndIdentity() async throws {
        let test = try SystemPluginTestProject()
        defer { test.close() }
        let url = try executable(test)
        let id = try test.install("SystemProbe")
        let panel = try await test.enable(id, selecting: ["probe": url])
        let context = panel.session.context
        context.perform("describe")
        try await test.wait(panel, for: "Exited")
        #expect(context.value("output")?.string == "[Мост с пробелами][][a\"b\\]")
        #expect(context.value("diagnostic")?.string == "diagnostic")
        #expect(panel.runtime.values["exitCode"] == .int(7))
        context.perform("denied")
        try await test.wait(panel, for: "denied")
        context.perform("interactive")
        try await test.wait(panel, for: "Exited")
        #expect(context.value("output")?.string == "Привет, Studio!")
        #expect(panel.runtime.values["exitCode"] == .int(0))
        context.set("status", to: .string(""))
        context.perform("both")
        try await test.wait(panel, for: "Exited")
        #expect(context.value("output")?.string == "Both streams verified")
        context.perform("timeout")
        try await test.wait(panel, for: "timeout", seconds: 6)
        var bytes = try Data(contentsOf: url)
        bytes.append(0)
        try bytes.write(to: url)
        context.perform("describe")
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !panel.isRetired, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(panel.isRetired)
        #expect(test.host.accessSuspended(try #require(test.host.definitions.first)))
        #expect(!test.host.enabledIDs.contains(id))
    }

    @Test func revokeKillsDescendantsAndRetiresEveryCallback() async throws {
        let test = try SystemPluginTestProject()
        defer { test.close() }
        let url = try executable(test)
        let id = try test.install("SystemProbe")
        for index in 0..<10 {
            let panel = try await test.enable(id, selecting: ["probe": url])
            panel.session.context.perform("hold")
            try await test.wait(panel, for: "Holding")
            if index == 0 {
                panel.session.context.perform("stop")
                try await test.wait(panel, for: "cancelled")
            }
            test.host.disable(id)
            let status = panel.session.context.value("status")
            try await Task.sleep(for: .milliseconds(30))
            #expect(panel.isRetired)
            #expect(panel.session.context.value("status") == status)
        }
        try await Task.sleep(for: .seconds(2))
        #expect(!FileManager.default.fileExists(atPath: test.output.appendingPathComponent("unexpected-descendant.txt").path))
    }
}
