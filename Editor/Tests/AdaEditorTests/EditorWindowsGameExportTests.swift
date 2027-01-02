#if os(Windows) || (os(Linux) && arch(x86_64))
@testable import AdaEditor
import AdaScriptCompilerCore
import Foundation
import Testing

@Suite("Portable desktop game export")
struct EditorWindowsGameExportTests {
    @Test func releaseSelectsWindowsForBothScriptAndAssetCopies() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var project = fixture.project
        project.build.configuration = nil
        project.run.destination = .web
        let input = """
        #if RELEASE && os(Windows)
        func gameValue() { return "windows-game"; }
        #else
        func gameValue() { return "private-debug"; }
        #endif
        """
        for path in ["Sources/Main.ada", "Assets/Help.ada"] {
            try Data(input.utf8).write(to: fixture.root.appendingPathComponent(path))
        }
        let output = try await EditorWindowsGameExport.export(
            project: project, at: fixture.root, to: fixture.output, studioExecutable: fixture.studioExecutable
        )
        let game = EditorWindowsGameExport.gameDirectory(in: output)
        let manifest = try ProjectSystem.loadProject(at: game)
        #expect(manifest.build.configuration == "release")
        for path in ["PlayerSources/Main.ada", "Assets/Help.ada"] {
            let text = try String(contentsOf: game.appendingPathComponent(path), encoding: .utf8)
            #expect(text.contains("windows-game"))
            #expect(!text.contains("private-debug"))
            #expect(!text.contains("#if"))
        }
        #expect(try String(contentsOf: fixture.root.appendingPathComponent("Assets/Help.ada"), encoding: .utf8) == input)
    }
    @Test func exportsOnlySelectedGameFiles() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var project = fixture.project
        project.build.includedFiles = ["Sources/Main.ada"]
        project.run.environment = ["LOCAL_TOKEN": "test-local-value"]
        try Data("func omitted() { return 7; }".utf8).write(to: fixture.root.appendingPathComponent("Sources/Omitted.ada"))

        let output = try await EditorDesktopGameExport.export(
            project: project,
            at: fixture.root,
            to: fixture.output,
            studioExecutable: fixture.studioExecutable
        )

        let storedManifest = try EditorDesktopGameExport.manifest(in: output)
        let manifest = try #require(storedManifest)
        #expect(manifest.version == 1)
        let portable = try ProjectSystem.loadProject(at: EditorDesktopGameExport.gameDirectory(in: output))
        #expect(portable.run.environment.isEmpty)
        #expect(portable.build.includedFiles.isEmpty)
        #expect(portable.runtime.entry.scene == project.runtime.entry.scene)
        let sources = try EditorAdaScriptProjectBuilder().prepare(project: portable, at: EditorDesktopGameExport.gameDirectory(in: output)).sources
        #expect(sources.count == 1)
        #expect(sources.first?.source.contains("func gameValue()") == true)
        #if os(Linux)
        #expect(fixture.exists("AdaGame"))
        #expect(fixture.exists("lib/libswiftCore.so"))
        #expect(FileManager.default.isExecutableFile(atPath: output.appendingPathComponent("ada-game").path))
        #expect(!fixture.exists("adastudio"))
        #else
        #expect(fixture.exists("AdaGame.exe"))
        #expect(fixture.exists("swiftCore.dll"))
        #expect(!fixture.exists("adastudio.exe"))
        #endif
        #expect(fixture.exists("AdaEngine_AdaRender.resources"))
        #expect(!fixture.exists("BuildSDK"))
    }

    @Test func exportsAnOrdinaryAssetRootNamedExtensions() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var project = fixture.project
        project.paths.assets = "extensions"
        let assets = fixture.root.appendingPathComponent("extensions")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let label = Data("Ordinary game asset".utf8)
        try label.write(to: assets.appendingPathComponent("label.txt"))

        let output = try await EditorDesktopGameExport.export(
            project: project,
            at: fixture.root,
            to: fixture.output,
            studioExecutable: fixture.studioExecutable
        )
        let asset = EditorDesktopGameExport.gameDirectory(in: output).appendingPathComponent("extensions/label.txt")
        #expect(try Data(contentsOf: asset) == label)
    }

    #if arch(x86_64)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_NATIVE_EXTENSION_FIXTURES"] != nil))
    func exportsOnlyEnabledNativePackagesAndTheirProjectedAPIs() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let fixtures = try #require(ProcessInfo.processInfo.environment["ADA_NATIVE_EXTENSION_FIXTURES"])
        for archive in ["score-tools.zip", "dialogue-tools.zip"] {
            let url = URL(fileURLWithPath: fixtures, isDirectory: true).appendingPathComponent(archive)
            try EditorNativeExtensions.install(EditorNativeExtensions.preview(zip: url), in: fixture.root)
        }
        let records = try EditorNativeExtensions.receipts(in: fixture.root)
        let score = try #require(records.first { $0.id == "example.score-tools" })
        let dialogue = try #require(records.first { $0.id == "example.dialogue-tools" })
        try EditorNativeExtensions.setEnabled(true, record: score, in: fixture.root, approveNew: true)
        var project = fixture.project
        project.paths.resourceRoots = [".ada", "extensions"]
        try """
        import { ScoreTools as Score } from "@example.score-tools/api.ada";
        @system(id: "export.score")
        class ExportScore {
            func update(context) { print(Score.value(5)); }
        }
        """.write(to: fixture.root.appendingPathComponent("Sources/Main.ada"), atomically: true, encoding: .utf8)

        let output = try await EditorDesktopGameExport.export(
            project: project, at: fixture.root, to: fixture.output, studioExecutable: fixture.studioExecutable
        )
        let root = EditorDesktopGameExport.gameDirectory(in: output)
        let portable = try ProjectSystem.loadProject(at: root)
        let artifact = try EditorAdaScriptProjectBuilder().prepare(project: portable, at: root)
        #expect(artifact.sources.contains { $0.path == "Libraries/example.score-tools/api.ada" })
        #expect(try EditorNativeExtensions.receipts(in: root).map(\.id) == [score.id])
        #expect(try EditorNativeExtensions.payload(in: root, needsApproval: false).entries.map(\.record.id) == [score.id])
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("extensions/\(dialogue.id)").path))

        let active = try EditorNativeExtensions.receipts(in: fixture.root)
        let enabledScore = try #require(active.first { $0.id == score.id })
        try EditorNativeExtensions.setEnabled(false, record: enabledScore, in: fixture.root)
        try Data("func gameValue() { return 42; }".utf8).write(to: fixture.root.appendingPathComponent("Sources/Main.ada"))
        _ = try await EditorDesktopGameExport.export(
            project: project, at: fixture.root, to: fixture.output, studioExecutable: fixture.studioExecutable
        )
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(EditorNativeExtensions.indexPath).path))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("extensions/\(score.id)").path))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("extensions/\(dialogue.id)").path))
    }
    #endif

    @Test func fitsRuntimeNoticesInAShortSiblingStage() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let nameLength = 245 - fixture.output.path.utf16.count - "/ThirdPartyNotices//LICENSE".utf16.count
        try #require(nameLength > 0)
        let path = "ThirdPartyNotices/\(String(repeating: "a", count: nameLength))/LICENSE"
        let original = fixture.studioExecutable.deletingLastPathComponent().appendingPathComponent(path)
        try FileManager.default.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
        let notice = Data("Runtime dependency license".utf8)
        try notice.write(to: original)

        let output = try await EditorDesktopGameExport.export(
            project: fixture.project,
            at: fixture.root,
            to: fixture.output,
            studioExecutable: fixture.studioExecutable
        )
        #expect(try Data(contentsOf: output.appendingPathComponent(path)) == notice)
    }

    @Test func relocatedGameRebuildsWithRelativeAndInstalledLibraryImports() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let files = FileManager.default
        let source = fixture.root.appendingPathComponent("Sources")
        let rules = source.appendingPathComponent("Rules")
        let packageDirectory = UUID().uuidString
        let library = fixture.root.appendingPathComponent(".ada/libraries/\(packageDirectory)/Sources")
        try files.createDirectory(at: rules, withIntermediateDirectories: true)
        try files.createDirectory(at: library, withIntermediateDirectories: true)
        try "func award() { return 7; }".write(to: rules.appendingPathComponent("Scoring.ada"), atomically: true, encoding: .utf8)
        try "func bonus() { return 11; }".write(to: library.appendingPathComponent("Bonus.ada"), atomically: true, encoding: .utf8)
        let lock = AdaScriptLibraryLock(roots: ["export.rules"], libraries: [
            AdaScriptLockedLibrary(
                manifest: AdaScriptLibraryManifest(id: "export.rules", version: "1.0.0", sources: ["Sources/Bonus.ada"]),
                source: AdaScriptLibrarySource(provider: "fixture", location: "export/rules", revision: "release"),
                directory: packageDirectory
            )
        ])
        try JSONEncoder().encode(lock).write(to: fixture.root.appendingPathComponent(AdaScriptLibraryLock.relativePath))
        try """
        import { award } from "./Rules/Scoring.ada";
        import { bonus } from "@export.rules/Sources/Bonus.ada";
        @system(id: "export.fixture")
        class ExportFixture {
            func update(context) { print(award() + bonus()); }
        }
        """.write(to: source.appendingPathComponent("Main.ada"), atomically: true, encoding: .utf8)

        let output = try await EditorDesktopGameExport.export(
            project: fixture.project,
            at: fixture.root,
            to: fixture.output,
            studioExecutable: fixture.studioExecutable
        )
        let relocated = fixture.directory.appendingPathComponent("Relocated")
        try files.moveItem(at: output, to: relocated)
        let root = EditorDesktopGameExport.gameDirectory(in: relocated)
        let portable = try ProjectSystem.loadProject(at: root)
        let artifact = try EditorAdaScriptProjectBuilder().prepare(project: portable, at: root)
        #expect(Set(artifact.sources.map(\.path)) == ["Main.ada", "Rules/Scoring.ada", "Libraries/export.rules/Sources/Bonus.ada"])
        #expect(artifact.report.systemCount == 1)
        #expect(!files.fileExists(atPath: root.appendingPathComponent(AdaScriptLibraryLock.relativePath).path))
    }


    private struct Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("AdaDesktopExport-\(UUID().uuidString)")
        let project: AdaProject

        var root: URL { directory.appendingPathComponent("Project") }
        var output: URL { directory.appendingPathComponent("Release") }
        var studioExecutable: URL {
            #if os(Linux)
            directory.appendingPathComponent("Studio/AdaEditor")
            #else
            directory.appendingPathComponent("Studio/AdaEditor.exe")
            #endif
        }

        init() throws {
            let root = directory.appendingPathComponent("Project")
            try FileManager.default.createDirectory(at: root.appendingPathComponent("Sources"), withIntermediateDirectories: true)
            project = try ProjectSystem.createDefaultProject(at: root, buildSystem: .adaScript)
            try Data("func gameValue() { return 42; }".utf8).write(to: root.appendingPathComponent("Sources/Main.ada"))
            let scene = root.appendingPathComponent(SceneDocumentFormat.defaultScenePath)
            try FileManager.default.createDirectory(at: scene.deletingLastPathComponent(), withIntermediateDirectories: true)
            try SceneDocumentFormat.defaultSceneYAML(projectName: "ExportFixture").write(to: scene, atomically: true, encoding: .utf8)
            let studio = directory.appendingPathComponent("Studio")
            for name in ["AdaEditor_AdaEditor.resources/Assets", "AdaEngine_AdaRender.resources", "BuildSDK", "ThirdPartyNotices"] {
                try FileManager.default.createDirectory(at: studio.appendingPathComponent(name).standardizedFileURL, withIntermediateDirectories: true)
            }
            #if os(Linux)
            try FileManager.default.createDirectory(at: studio.appendingPathComponent("lib"), withIntermediateDirectories: false)
            let runtimeFiles = ["AdaEditor", "adastudio", "lib/libswiftCore.so", "LICENSE"]
            let release = #"{"distribution":"standalone","platform":"linux","architecture":"x86_64"}"#
            #else
            let runtimeFiles = ["AdaEditor.exe", "adastudio.exe", "swiftCore.dll", "LICENSE"]
            let release = #"{"distribution":"standalone","target":"x86_64-unknown-windows-msvc"}"#
            #endif
            for name in runtimeFiles {
                try Data(name.utf8).write(to: studio.appendingPathComponent(name))
            }
            try Data(release.utf8).write(to: studio.appendingPathComponent("release.json"))
        }

        func exists(_ path: String) -> Bool {
            FileManager.default.fileExists(atPath: output.appendingPathComponent(path).path)
        }

        func remove() {
            try? FileManager.default.removeItem(at: directory)
        }
    }
}
#endif
