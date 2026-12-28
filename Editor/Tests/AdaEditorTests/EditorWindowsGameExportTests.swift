#if os(Windows)
@testable import AdaEditor
import AdaScriptCompilerCore
import Foundation
import Testing

@Suite("Windows game export")
struct EditorWindowsGameExportTests {
    @Test func exportsOnlySelectedGameFilesWithoutSteam() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var project = fixture.project
        project.build.includedFiles = ["Sources/Main.ada"]
        project.run.environment = ["LOCAL_TOKEN": "test-local-value"]
        try Data("func omitted() { return 7; }".utf8).write(to: fixture.root.appendingPathComponent("Sources/Omitted.ada"))

        let output = try await EditorWindowsGameExport.export(
            project: project,
            at: fixture.root,
            to: fixture.output,
            studioExecutable: fixture.studioExecutable,
            steamworks: nil
        )

        let storedManifest = try EditorWindowsGameExport.manifest(in: output)
        let manifest = try #require(storedManifest)
        #expect(manifest.steamAppID == nil)
        let portable = try ProjectSystem.loadProject(at: EditorWindowsGameExport.gameDirectory(in: output))
        #expect(portable.run.environment.isEmpty)
        #expect(portable.build.includedFiles.isEmpty)
        #expect(portable.runtime.entry.scene == project.runtime.entry.scene)
        let sources = try EditorAdaScriptProjectBuilder().prepare(project: portable, at: EditorWindowsGameExport.gameDirectory(in: output)).sources
        #expect(sources.count == 1)
        #expect(sources.first?.source.contains("func gameValue()") == true)
        #expect(fixture.exists("AdaGame.exe"))
        #expect(fixture.exists("swiftCore.dll"))
        #expect(fixture.exists("AdaEngine_AdaRender.resources"))
        #expect(!fixture.exists("BuildSDK"))
        #expect(!fixture.exists("adastudio.exe"))
        #expect(!fixture.exists("steam_appid.txt"))
        #expect(!fixture.exists("steam_api64.dll"))
    }

    @Test func enabledExportStagesOnlyTheSuppliedLibraryAndRollsBackOnFailure() async throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var project = fixture.project
        project.runtime.plugins.settings.steamworks.enabled = true
        project.runtime.plugins.settings.steamworks.appID = 480
        let configuration = EditorSteamworksGameLaunch(appID: 480, library: fixture.steamLibrary)
        let originalLibrary = Data("Steam library test fixture".utf8)
        try originalLibrary.write(to: fixture.steamLibrary)

        let output = try await EditorWindowsGameExport.export(
            project: project,
            at: fixture.root,
            to: fixture.output,
            studioExecutable: fixture.studioExecutable,
            steamworks: configuration,
            validateSteamLibrary: { library in
                guard try Data(contentsOf: library) == originalLibrary else { throw FixtureError.invalidLibrary }
            }
        )
        #expect(try EditorWindowsGameExport.manifest(in: output)?.steamAppID == 480)
        #expect(try Data(contentsOf: output.appendingPathComponent("steam_api64.dll")) == originalLibrary)
        #expect(!fixture.exists("steam_appid.txt"))

        try Data("broken replacement".utf8).write(to: fixture.steamLibrary)
        await #expect(throws: FixtureError.invalidLibrary) {
            _ = try await EditorWindowsGameExport.export(
                project: project,
                at: fixture.root,
                to: fixture.output,
                studioExecutable: fixture.studioExecutable,
                steamworks: configuration,
                validateSteamLibrary: { library in
                    guard try Data(contentsOf: library) == originalLibrary else { throw FixtureError.invalidLibrary }
                }
            )
        }
        #expect(try EditorWindowsGameExport.manifest(in: output)?.steamAppID == 480)
        #expect(try Data(contentsOf: output.appendingPathComponent("steam_api64.dll")) == originalLibrary)
    }

    @Test func developerAppIDsUseSeparateWorkingDirectories() throws {
        let first = try EditorSteamworksGameLaunch(appID: 480, library: URL(fileURLWithPath: "steam_api64.dll")).developerDirectory()
        defer { try? FileManager.default.removeItem(at: first) }
        let second = try EditorSteamworksGameLaunch(appID: 481, library: URL(fileURLWithPath: "steam_api64.dll")).developerDirectory()
        defer { try? FileManager.default.removeItem(at: second) }

        #expect(first != second)
        #expect(try String(contentsOf: first.appendingPathComponent("steam_appid.txt"), encoding: .utf8) == "480")
        #expect(try String(contentsOf: second.appendingPathComponent("steam_appid.txt"), encoding: .utf8) == "481")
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

        let output = try await EditorWindowsGameExport.export(
            project: project,
            at: fixture.root,
            to: fixture.output,
            studioExecutable: fixture.studioExecutable,
            steamworks: nil
        )
        let asset = EditorWindowsGameExport.gameDirectory(in: output).appendingPathComponent("extensions/label.txt")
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

        let output = try await EditorWindowsGameExport.export(
            project: project, at: fixture.root, to: fixture.output, studioExecutable: fixture.studioExecutable, steamworks: nil
        )
        let root = EditorWindowsGameExport.gameDirectory(in: output)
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
        _ = try await EditorWindowsGameExport.export(
            project: project, at: fixture.root, to: fixture.output, studioExecutable: fixture.studioExecutable, steamworks: nil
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

        let output = try await EditorWindowsGameExport.export(
            project: fixture.project,
            at: fixture.root,
            to: fixture.output,
            studioExecutable: fixture.studioExecutable,
            steamworks: nil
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

        let output = try await EditorWindowsGameExport.export(
            project: fixture.project,
            at: fixture.root,
            to: fixture.output,
            studioExecutable: fixture.studioExecutable,
            steamworks: nil
        )
        let relocated = fixture.directory.appendingPathComponent("Relocated")
        try files.moveItem(at: output, to: relocated)
        let root = EditorWindowsGameExport.gameDirectory(in: relocated)
        let portable = try ProjectSystem.loadProject(at: root)
        let artifact = try EditorAdaScriptProjectBuilder().prepare(project: portable, at: root)
        #expect(Set(artifact.sources.map(\.path)) == ["Main.ada", "Rules/Scoring.ada", "Libraries/export.rules/Sources/Bonus.ada"])
        #expect(artifact.report.systemCount == 1)
        #expect(!files.fileExists(atPath: root.appendingPathComponent(AdaScriptLibraryLock.relativePath).path))
    }

    private enum FixtureError: Error, Equatable { case invalidLibrary }

    private struct Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("AdaWindowsExport-\(UUID().uuidString)")
        let project: AdaProject

        var root: URL { directory.appendingPathComponent("Project") }
        var output: URL { directory.appendingPathComponent("Release") }
        var studioExecutable: URL { directory.appendingPathComponent("Studio/AdaEditor.exe") }
        var steamLibrary: URL { directory.appendingPathComponent("SteamSDK/steam_api64.dll") }

        init() throws {
            let root = directory.appendingPathComponent("Project")
            try FileManager.default.createDirectory(at: root.appendingPathComponent("Sources"), withIntermediateDirectories: true)
            project = try ProjectSystem.createDefaultProject(at: root, buildSystem: .adaScript)
            try Data("func gameValue() { return 42; }".utf8).write(to: root.appendingPathComponent("Sources/Main.ada"))
            let scene = root.appendingPathComponent(SceneDocumentFormat.defaultScenePath)
            try FileManager.default.createDirectory(at: scene.deletingLastPathComponent(), withIntermediateDirectories: true)
            try SceneDocumentFormat.defaultSceneYAML(projectName: "ExportFixture").write(to: scene, atomically: true, encoding: .utf8)
            let studio = directory.appendingPathComponent("Studio")
            for name in ["AdaEditor_AdaEditor.resources/Assets", "AdaEngine_AdaRender.resources", "BuildSDK", "ThirdPartyNotices", "../SteamSDK"] {
                try FileManager.default.createDirectory(at: studio.appendingPathComponent(name).standardizedFileURL, withIntermediateDirectories: true)
            }
            for name in ["AdaEditor.exe", "adastudio.exe", "swiftCore.dll", "steam_api64.dll", "steam_appid.txt", "LICENSE"] {
                try Data(name.utf8).write(to: studio.appendingPathComponent(name))
            }
            try Data("{\"distribution\":\"standalone\",\"target\":\"x86_64-unknown-windows-msvc\"}".utf8).write(
                to: studio.appendingPathComponent("release.json")
            )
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
