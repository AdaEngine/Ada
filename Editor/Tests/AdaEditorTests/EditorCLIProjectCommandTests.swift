#if os(macOS) || os(Windows)
import AdaStudioCore
import Foundation
import MCP
import Testing

@testable import AdaEditor

@MainActor
@Suite("AdaScript project CLI commands", .serialized)
struct EditorCLIProjectCommandTests {
    @Test func discoversAndRunsSavedCommandsWithNamedInputs() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.save("""
            @command(group: "game", name: "echo", description: "Echo a message.")
            func echo(message: String, copies: Int, enabled: Bool) {
                if (enabled && copies == 2) { return message + message; }
                return "disabled";
            }
            """)
        let groups = try fixture.result(fixture.list())
        #expect(groups == .array([.string("game")]))
        let commands = try fixture.result(fixture.list(group: "game")).array
        #expect(commands.first?["command"] == .string("echo"))
        #expect(commands.first?["arguments"] == .string("--message <String> --copies <Int> --enabled <Bool>"))
        let invocation = try EditorCLIInvocation(arguments: [
            "command", "game", "echo", "--message", "Hello Ada", "--copies=2", "--enabled", "true", "--format", "json",
        ], directory: fixture.root)
        let run = fixture.run("echo", inputs: invocation.commandArguments)
        #expect(try fixture.result(run) == .string("Hello AdaHello Ada"))
        #expect(fixture.run("echo", inputs: ["message": "Ada", "copies": "two", "enabled": "true"]).error?.contains("--copies") == true)
        #expect(fixture.run("echo", inputs: ["message": "Ada", "enabled": "true"]).error?.contains("--copies") == true)
        #expect(fixture.run("echo", inputs: ["extra": "value"]).error?.contains("--extra") == true)
        #expect(throws: EditorCLIError.self) {
            try EditorCLIInvocation(arguments: ["command", "game", "echo", "--message", "one", "--message", "two"], directory: fixture.root)
        }

        try fixture.save("""
            @command(group: "game", name: "echo", description: "Return an exact integer.")
            func echo() { return ["values": [9007199254740993]]; }
            """)
        #expect(try fixture.result(fixture.run("echo")) == .object(["values": .array([.int(9_007_199_254_740_993)])]))
        try FileManager.default.removeItem(at: fixture.source)
        #expect(try fixture.result(fixture.list()) == .array([]))
        #expect(fixture.run("echo").error?.contains("Unknown project command") == true)
    }

    @Test func readsLiveSceneAndCommitsOnlySuccessfulBatches() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.save("""
            @command(group: "game", name: "scene-count", description: "Count entities.")
            func sceneCount(editor) -> Int { return editor.entityCount; }

            @command(group: "game", name: "add-pair", description: "Add entities.")
            func addPair(editor) {
                editor.createEntity("First", 1, 2);
                editor.createEntity("Second", 3, 4);
                return true;
            }

            @command(group: "game", name: "fail", description: "Exercise a failed batch.")
            func fail(editor) {
                editor.createEntity("Discard this", 0, 0);
                editor.createEntity("", 0, 0);
            }
            """)
        let before = try #require(fixture.editor.workbench.activeSceneDocument)
        let count = try #require(before.sceneModel).entities.count
        #expect(try fixture.result(fixture.run("scene-count")) == .int(count))
        #expect(fixture.run("fail").error?.contains("Invalid entity") == true)
        #expect(fixture.editor.workbench.activeSceneDocument?.content == before.content)
        #expect(!fixture.editor.workbench.performDocumentHistory(redo: false))
        #expect(fixture.run("add-pair", deadline: .distantPast).error?.contains("expired") == true)
        #expect(try fixture.result(fixture.run("add-pair")) == .bool(true))
        #expect(fixture.editor.workbench.activeSceneDocument?.isDirty == true)
        #expect(try fixture.result(fixture.run("scene-count")) == .int(count + 2))
        #expect(fixture.editor.workbench.performDocumentHistory(redo: false))
        #expect(fixture.editor.workbench.activeSceneDocument?.content == before.content)
        #expect(!fixture.editor.workbench.performDocumentHistory(redo: false))
    }

    @Test func rejectsConflictingDeclarationsAndKeepsCommandsOutOfGameSources() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let source = """
            @command(group: "game", name: "hello", description: "Say hello.")
            func hello() { return "hello"; }
            """
        try fixture.save(source)
        let second = fixture.source.deletingLastPathComponent().appendingPathComponent("Same.ada")
        try source.write(to: second, atomically: true, encoding: .utf8)
        let error = try #require(fixture.list().error)
        #expect(error.contains("Commands/Command.ada"))
        #expect(error.contains("Commands/Same.ada"))
        #expect(fixture.run("hello").error?.contains("Duplicate command") == true)
        try FileManager.default.removeItem(at: second)
        try fixture.save(source.replacingOccurrences(of: #"group: "game""#, with: #"group: "editor.scene""#))
        #expect(fixture.list().error?.contains("reserved") == true)
        try fixture.save(source.replacingOccurrences(of: "func hello()", with: "func hello(value: Float)"))
        #expect(fixture.list().error?.contains("needs type String, Int or Bool") == true)
        try fixture.save(source.replacingOccurrences(of: "return", with: "return ("))
        #expect(fixture.run("hello").error?.contains("Commands/Command.ada") == true)

        var project = try ProjectSystem.loadProject(at: fixture.root)
        project.paths.sources = "."
        let artifact = try EditorAdaScriptProjectBuilder().prepare(project: project, at: fixture.root, validatesRuntime: false)
        #expect(!artifact.sources.contains { $0.path.hasPrefix("Commands/") })
    }

    @MainActor
    private struct Fixture {
        let base: URL
        let root: URL
        let source: URL
        let editor: EditorViewModel

        init() throws {
            base = FileManager.default.temporaryDirectory.appendingPathComponent("CLICommand-\(UUID())")
            let reference = try EditorProjectStore(storageURL: base.appendingPathComponent("projects.json"))
                .createProject(named: "Game", at: base, template: .adaScript)
            root = URL(fileURLWithPath: reference.path, isDirectory: true)
            let directory = root.appendingPathComponent("Commands", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            source = directory.appendingPathComponent("Command.ada")
            let model = EditorSceneModel.default(projectName: "Game")
            let content = try model.encodedYAML()
            let path = "Assets/Main.ascn"
            let scene = root.appendingPathComponent(path)
            try content.write(to: scene, atomically: true, encoding: .utf8)
            editor = EditorViewModel(project: reference, autosaveDelay: .seconds(60))
            editor.workbench.open(.scene(.init(
                id: "scene:" + path,
                title: "Main.ascn",
                relativePath: path,
                absolutePath: scene.path,
                content: content,
                lastSavedContent: content,
                isReadOnly: false,
                sceneModel: model,
                errorMessage: nil,
                isDirty: false,
                statusMessage: nil,
                loadSummary: EditorSceneFileLoader.summary(from: content)
            )))
        }

        func save(_ script: String) throws {
            try script.write(to: source, atomically: true, encoding: .utf8)
        }

        func remove() {
            try? FileManager.default.removeItem(at: base)
        }

        func list(group: String? = nil) -> EditorCLIWorkspace.Reply {
            handle("list", arguments: group.map { ["group": .string($0)] } ?? [:])
        }

        func run(_ name: String, inputs: [String: String] = [:], deadline: Date = Date().addingTimeInterval(30)) -> EditorCLIWorkspace.Reply {
            handle("run", arguments: ["group": .string("game"), "name": .string(name), "inputs": .object(inputs.mapValues(Value.string))], deadline: deadline)
        }

        func result(_ reply: EditorCLIWorkspace.Reply) throws -> StudioValue {
            if let error = reply.error { throw EditorCLIError.project(error) }
            return try StudioValue.decode(Data(try #require(reply.result).utf8))
        }

        private func handle(
            _ action: String, arguments: [String: Value], deadline: Date = Date().addingTimeInterval(30)
        ) -> EditorCLIWorkspace.Reply {
            EditorCLIProjectCommands.handle(
                .init(
                    key: UUID(),
                    project: EditorCLIWorkspace.canonical(root),
                    group: EditorCLIWorkspace.projectCommandGroup,
                    action: action,
                    arguments: arguments,
                    deadline: deadline
                ),
                in: editor
            )
        }
    }
}
#endif
