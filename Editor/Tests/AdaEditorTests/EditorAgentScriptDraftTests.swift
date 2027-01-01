import AdaScriptCompilerCore
import Foundation
import MCP
import Testing

@testable import AdaEditor

@MainActor
@Suite("Desktop AdaScript draft tools", .serialized)
struct EditorAgentScriptDraftTests {
    @Test
    func draftContextAndUnsavedOverlayUseTheSelectedGameConfiguration() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sources = root.appendingPathComponent("Sources")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var project = ProjectSystem.defaultProject(buildSystem: .adaScript)
        project.run.destination = .android
        project.build.configuration = "release"
        project.build.adaScriptDefines = ["DEMO"]
        try ProjectSystem.saveProject(project, at: root)
        let original = """
        #if RELEASE && DEMO && os(Android) && !available(AdaStudio, 0, *)
        @component(id: "game.device") struct Device { @export var score = 1; }
        #else
        @component(id: "game.local") struct Local { @export var score = 1; }
        #endif
        """
        let location = sources.appendingPathComponent("Device.ada")
        try Data(original.utf8).write(to: location)
        let service = EditorMobileAgentToolService(projectURL: root)
        defer { service.finish() }
        func request(_ name: String) async throws -> [String: Any] {
            let context = await service.handle(name: "editor.adascript.context", arguments: ["symbol": .string(name)])
            try #require(context.ok)
            return try #require(JSONSerialization.jsonObject(with: Data(context.payload.utf8)) as? [String: Any])
        }
        let facts = try await request("Device.score")
        #expect(facts["resolution"] as? String == "found")
        let revision = try #require(facts["revision"] as? String)
        let overlay = """
        #if RELEASE && DEMO && os(Android)
        @deprecated(renamed: "current")
        func previous() { return 1; }
        func run() { return previous(); }
        #else
        import { ignored } from "./Missing.ada";
        #endif
        """
        let files = Value.array([.object(["path": "Sources/Device.ada", "content": .string(overlay)])])
        let report = await service.handle(name: "editor.adascript.check", arguments: ["revision": .string(revision), "files": files])
        #expect(report.ok)
        #expect(report.payload.contains("deprecated"))
        #expect(!report.payload.contains("Missing.ada"))
        project.build.adaScriptDefines = []
        try ProjectSystem.saveProject(project, at: root)
        #expect(throws: EditorAgentScriptDraft.Problem.self) { try service.verifyDraftWrite(.string(revision)) }
        let updated = try await request("Local.score")
        #expect(updated["resolution"] as? String == "found")
        #expect(try String(contentsOf: location, encoding: .utf8) == original)
    }

    @Test func mobileReadsProjectPolicyAndInvalidatesDrafts() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("contract-\(UUID().uuidString)", isDirectory: true)
        let sources = root.appendingPathComponent("Sources", isDirectory: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var project = ProjectSystem.defaultProject(buildSystem: .adaScript)
        let rule = "@contracts\n@requires(n >= 0)\nfunc score(n: Int) -> Int { return n; }"
        let file = sources.appendingPathComponent("Rules.ada")
        try rule.write(to: file, atomically: true, encoding: .utf8)
        let service = EditorMobileAgentToolService(projectURL: root)
        defer { service.finish() }
        var prior: String?
        for policy in ["auto", "project", "off", "auto"] {
            project.build.adaScriptContracts = try #require(AdaScriptContractMode(rawValue: policy))
            try ProjectSystem.saveProject(project, at: root)
            #expect(try ProjectSystem.loadProject(at: root).build.adaScriptContracts.rawValue == policy)
            if let prior {
                #expect(throws: EditorAgentScriptDraft.Problem.self) { try service.verifyDraftWrite(.string(prior)) }
                let stale = await service.handle(name: "editor.adascript.check", arguments: ["revision": .string(prior), "files": .array([])])
                #expect(!stale.ok)
                #expect(throws: EditorAgentScriptDraft.Problem.self) { try service.verifyDraftWrite(nil) }
            }
            let context = await service.handle(name: "editor.adascript.context", arguments: ["symbol": "score"])
            #expect(context.ok)
            let object = try #require(JSONSerialization.jsonObject(with: Data(context.payload.utf8)) as? [String: Any])
            #expect(object["contracts"] as? String == policy)
            let revision = try #require(object["revision"] as? String)
            try service.verifyDraftWrite(.string(revision))
            let files: Value = .array([
                .object(["path": "Sources/Rules.ada", "content": .string(rule + "\nfunc run() { score(-1); }")])
            ])
            if let prior {
                let stale = await service.handle(name: "editor.adascript.check", arguments: ["revision": .string(prior), "files": files])
                #expect(!stale.ok)
            }
            let check = await service.handle(name: "editor.adascript.check", arguments: ["revision": .string(revision), "files": files])
            #expect(check.ok)
            #expect(check.payload.contains("contract.violation") == (policy != "off"))
            #expect(try String(contentsOf: file, encoding: .utf8) == rule)
            prior = revision
        }
    }

    @Test func exposesReadOnlyChecks() {
        let tools = EditorAgentGravityMCPTools.tools()
        for name in ["editor.adascript.context", "editor.adascript.check"] {
            #expect(tools.contains { $0.name == name && $0.annotations?.readOnlyHint == true })
        }
    }

    @Test func checksUnsavedInputsWithoutWritingAndRejectsStaleDrafts() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("script-draft-\(UUID().uuidString)", isDirectory: true)
        let sources = root.appendingPathComponent("Sources", isDirectory: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var project = ProjectSystem.defaultProject(buildSystem: .adaScript)
        project.build.adaScriptTypeChecking = .strict
        try ProjectSystem.saveProject(project, at: root)
        let file = sources.appendingPathComponent("Health.ada")
        let disk = "@component(id: \"game.hp\") struct Health { @export var hp = 5; }"
        try disk.write(to: file, atomically: true, encoding: .utf8)
        let editor = EditorViewModel(project: EditorProjectReference(name: "Probe", path: root.path))
        // Existing style warnings must not displace a new type error from the bounded reply.
        let noise = (0..<125).map { "var x\($0)=1;" }.joined(separator: "\n")
        let buffer = disk.replacingOccurrences(of: "var hp", with: "var current") + "\n" + noise
        editor.workbench.open(.text(.init(
            id: "health",
            title: "Health.ada",
            relativePath: "Sources/Health.ada",
            absolutePath: file.path,
            language: .ada,
            content: buffer,
            lastSavedContent: disk,
            isDirty: true
        )))
        let host = EditorAgentMCPTools.shared
        host.activate(editor)
        defer { host.deactivate(editor) }
        let drafts = EditorAgentGravityMCPTools.shared.drafts
        let context = try await drafts.run(
            [
                "symbol": "Health.current", "conditions": "No healing",
                "examples": .array([.object(["input": "damage(5, -1)", "expected": "5"])]),
            ],
            checking: false
        )
        #expect(context.contains("No healing"))
        #expect(context.contains("damage(5, -1)"))
        #expect(context.utf8.count <= 4096)
        let facts = try #require(JSONSerialization.jsonObject(with: Data(context.utf8)) as? [String: Any])
        #expect(facts["resolution"] as? String == "found")
        let revision = try #require(facts["revision"] as? String)
        let rule: Value = .object(["path": "Sources/Rules.ada", "content": "func damage(h: Int, n: Int) -> Int { return h - n; }"])
        let call: Value = .object([
            "path": "Sources/Hit.ada",
            "content": "import { damage } from \"./Rules.ada\";\nfunc hit() { return damage(5, \"two\"); }"
        ])
        let args: [String: Value] = ["revision": .string(revision), "files": .array([rule, call])]
        let report = try await drafts.run(args, checking: true)
        #expect(report.contains("type.argumentType"))
        let response = try #require(JSONSerialization.jsonObject(with: Data(report.utf8)) as? [String: Any])
        #expect(response["truncated"] as? Bool == true)
        let findings = try #require(response["findings"] as? [[String: Any]])
        #expect(findings.first?["existing"] as? Bool == false)
        #expect(findings.first?["category"] as? String == "type.argumentType")
        #expect(report.contains("blocked"))
        #expect(try String(contentsOf: file, encoding: .utf8) == disk)
        #expect(try FileManager.default.contentsOfDirectory(atPath: sources.path) == ["Health.ada"])
        for invalid: [Value] in [[rule, rule], [.object(["path": "Sources/../Bad.ada", "content": ""])]] {
            do {
                _ = try await drafts.run(["revision": .string(revision), "files": .array(invalid)], checking: true)
                Issue.record("Invalid overlay accepted")
            } catch is EditorAgentScriptDraft.Problem {}
        }
        if #available(macOS 26, iOS 26, tvOS 26, visionOS 26, *) {
            // Start the first check synchronously up to its off-actor analysis.
            let obsolete = Task.immediate { @MainActor in
                try await drafts.run(args, checking: true)
            }
            _ = try await drafts.run(["symbol": "Health.current"], checking: false)
            do {
                _ = try await obsolete.value
                Issue.record("Superseded analysis published a result")
            } catch is EditorAgentScriptDraft.Problem {}
        }
        let cancelled = Task { @MainActor in
            try await drafts.run(args, checking: true)
        }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            Issue.record("Cancelled analysis returned a result")
        } catch is CancellationError {}
        try (disk + "\n").write(to: file, atomically: true, encoding: .utf8)
        #expect(throws: EditorAgentScriptDraft.Problem.self) { try drafts.verify(revision) }
        do {
            _ = try await drafts.run(args, checking: true)
            Issue.record("Stale revision accepted")
        } catch is EditorAgentScriptDraft.Problem {}
        let refreshed = try await drafts.run(["symbol": "Health.current"], checking: false)
        #expect(!refreshed.contains(revision))
        let updated = try #require(JSONSerialization.jsonObject(with: Data(refreshed.utf8)) as? [String: Any])
        let freshRevision = try #require(updated["revision"] as? String)
        host.deactivate(editor)
        #expect(throws: EditorAgentScriptDraft.Problem.self) { try drafts.verify(freshRevision) }
    }
}
