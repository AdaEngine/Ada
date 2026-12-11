#if os(macOS) || os(Windows) || os(Linux)
import Foundation
import Testing

@testable import AdaEditor

@Suite("Ada Studio CLI", .serialized)
struct EditorCLITests {
    @Test func resolvesLiveCommandsFromNestedProjectDirectories() throws {
        let project = try fixture()
        let otherProject = try fixture()
        defer {
            try? FileManager.default.removeItem(at: project)
            try? FileManager.default.removeItem(at: otherProject)
        }
        let nested = project.appendingPathComponent("Sources/Gameplay", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let words = ["command", "game", "scene-count"]
        let inferred = try EditorCLIInvocation(arguments: words, directory: nested)
        #expect(EditorCLIWorkspace.canonical(inferred.projectURL) == EditorCLIWorkspace.canonical(project))
        let explicit = try EditorCLIInvocation(arguments: words + ["--project", otherProject.path], directory: nested)
        #expect(EditorCLIWorkspace.canonical(explicit.projectURL) == EditorCLIWorkspace.canonical(otherProject))
        let unrelated = try EditorCLIInvocation(arguments: ["validate"], directory: nested)
        #expect(unrelated.projectURL.standardizedFileURL.path == nested.standardizedFileURL.path)
    }
    @Test func recognizesGameCommandsAndRejectsUnsupportedRuns() throws {
        let run = try EditorCLIInvocation(arguments: ["run", "--target", "android", "--artifact", "Game.apk"])
        #expect(run.command.rawValue == "run")
        #expect(run.options["artifact"] == "Game.apk")
        #expect(try EditorCommandLineProject.projectURL(arguments: ["adastudio", "run", "--target", "android"]) == nil)
        #expect(throws: EditorCLIError.self) { try EditorCLIInvocation(arguments: ["run", "--target", "web"]) }
        #expect(throws: EditorCLIError.self) { try EditorCLIInvocation(arguments: ["run"]) }
        let test = try EditorCLIInvocation(arguments: ["test", "--filter", "player", "--format", "json"])
        #expect(test.command.rawValue == "test")
        #expect(test.options["filter"] == "player")
        #expect(try EditorCommandLineProject.projectURL(arguments: ["adastudio", "test"]) == nil)
    }

    @Test func runsSavedAdaScriptTestsWithoutOpeningStudio() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try "@test\nfunc passes() { expect(2 + 2 == 4); }".write(
            to: root.appendingPathComponent("Sources/Main.ada"),
            atomically: true,
            encoding: .utf8
        )
        let arguments = ["test", "--project", root.path, "--format", "json"]
        let all = await EditorCLI.execute(try EditorCLIInvocation(arguments: arguments))
        #expect(all.ok, Comment(rawValue: all.diagnostics.map(\.message).joined(separator: "\n")))
        #expect(all.details["passed"] == "1")
        let missing = await EditorCLI.execute(try EditorCLIInvocation(arguments: arguments + ["--filter", "doesNotExist"]))
        #expect(!missing.ok)
        #expect(missing.diagnostics.contains { $0.message.contains("No @test") })
    }

    @Test func readsBundledDocumentationAndSkills() async throws {
        let contents = await EditorCLI.execute(try EditorCLIInvocation(arguments: ["docs", "toc", "--format", "json"]))
        #expect(contents.ok)
        let articleID = try #require(EditorDocumentationLibrary.load().first?.id)
        let article = await EditorCLI.execute(try EditorCLIInvocation(arguments: ["docs", articleID]))
        #expect(article.ok)
        #expect(article.details["content"]?.isEmpty == false)
        let skill = await EditorCLI.execute(try EditorCLIInvocation(arguments: ["skill", "show", "ada-build-run"]))
        #expect(skill.ok)
        #expect(skill.details["content"]?.contains("editor.test.start") == true)
    }

    @Test func assetBundlesRoundTripAndRefuseOverwritingExistingFiles() async throws {
        let source = try fixture()
        let destination = try fixture()
        let bundle = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer {
            try? FileManager.default.removeItem(at: source)
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.removeItem(at: bundle)
        }
        let text = #"{"buffers":[{"uri":"data.bin","byteLength":3}]}"#
        let data = Data([13, 27, 44])
        try Data(text.utf8).write(to: source.appendingPathComponent("Assets/Model.GLTF"))
        try data.write(to: source.appendingPathComponent("Assets/data.bin"))
        let export = try EditorCLIInvocation(arguments: ["assets", "export", "Model.GLTF", "--project", source.path, "--output", bundle.path])
        let inspect = try EditorCLIInvocation(arguments: ["assets", "inspect", bundle.path])
        let restore = try EditorCLIInvocation(arguments: ["assets", "import", bundle.path, "--project", destination.path])
        #expect(await EditorCLI.execute(export).ok)
        let inspection = await EditorCLI.execute(inspect)
        #expect(inspection.entries?.contains(["path": "data.bin", "kind": "dependency"]) == true)
        #expect(await EditorCLI.execute(restore).ok)
        #expect(try Data(contentsOf: destination.appendingPathComponent("Assets/data.bin")) == data)
        let collision = await EditorCLI.execute(restore)
        #expect(!collision.ok)
        #expect(try Data(contentsOf: destination.appendingPathComponent("Assets/data.bin")) == data)
        #if os(macOS)
        let storeDestination = try fixture()
        defer { try? FileManager.default.removeItem(at: storeDestination) }
        let listing = Data(#"""
        {"id":"fd12c886-1d2d-4e0c-a317-dff9d098ce2d","title":"Model","authorName":"Creator",
         "category":"3d","license":"CC0-1.0","assetType":"asset-pack","bytes":64}
        """#.utf8)
        let asset = try JSONDecoder().decode(EditorAssetStoreClient.Asset.self, from: listing)
        try await EditorAssetStoreRouter.install(bundle, asset: asset, into: storeDestination)
        #expect(try Data(contentsOf: storeDestination.appendingPathComponent("Assets/data.bin")) == data)
        let existingContents = Data([91, 52])
        try existingContents.write(to: storeDestination.appendingPathComponent("Assets/data.bin"))
        await #expect(throws: EditorCLIError.self) {
            try await EditorAssetStoreRouter.install(bundle, asset: asset, into: storeDestination)
        }
        #expect(try Data(contentsOf: storeDestination.appendingPathComponent("Assets/data.bin")) == existingContents)
        #endif
    }

    @Test func managesOnlyUnchangedSkillCopies() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let client = EditorCLIAgentSetup.Client.codex
        let skill = "ada-build-run"
        let file = client.skillsRoot(home: home).appendingPathComponent(skill + "/SKILL.md")
        try EditorCLIManagedSkills.update("install", named: skill, for: client, home: home)
        let original = try Data(contentsOf: file)
        try EditorCLIManagedSkills.update("disable", named: skill, for: client, home: home)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        try EditorCLIManagedSkills.update("enable", named: skill, for: client, home: home)
        #expect(try Data(contentsOf: file) == original)
        let custom = Data("My changes".utf8)
        try custom.write(to: file)
        #expect(throws: EditorCLIError.self) {
            try EditorCLIManagedSkills.update("uninstall", named: skill, for: client, home: home)
        }
        #expect(try Data(contentsOf: file) == custom)
    }

    @Test(arguments: [
        EditorCLIAgentSetup.JSONConfiguration(path: ".qwen/settings.json", key: "mcpServers"),
        .init(path: "Code/User/mcp.json", key: "servers", type: "stdio"),
        .init(path: "opencode.json", key: "servers", type: "local", parentKey: "mcp", commandArray: true),
    ])
    func registersJSONClientsWithoutChangingOtherSettings(configuration: EditorCLIAgentSetup.JSONConfiguration) throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appendingPathComponent(configuration.path)
        let other = ["command": "other", "marker": "example"]
        let existing: [String: Any] = ["disabled": true, "command": "old"]
        var root: [String: Any] = ["unrelated": ["enabled": true]]
        let container: [String: Any] = [configuration.key: ["other": other, "ada-studio": existing]]
        if let parent = configuration.parentKey { root[parent] = container } else { root[configuration.key] = container[configuration.key] }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = try JSONSerialization.data(withJSONObject: root)
        try original.write(to: file)
        let server = ["Studio location/AdaEditor", "--ada-studio-cli", "mcp", "--project", "Game With Spaces"]
        _ = try configuration.register(server: server, in: home, dryRun: true)
        #expect(try Data(contentsOf: file) == original)
        _ = try configuration.register(server: server, in: home, dryRun: false)
        let updated = try Data(contentsOf: file)
        let json = try #require(JSONSerialization.jsonObject(with: updated) as? [String: Any])
        let output = configuration.parentKey.flatMap { json[$0] as? [String: Any] } ?? json
        let servers = try #require(output[configuration.key] as? [String: [String: Any]])
        #expect((json["unrelated"] as? [String: Bool]) == ["enabled": true])
        #expect((servers["other"] as? [String: String]) == other)
        let active = try #require(servers["ada-studio"])
        #expect((active["disabled"] as? Bool) == true)
        _ = try configuration.register(server: server, in: home, dryRun: false)
        #expect(try Data(contentsOf: file) == updated)
    }

    @Test func registersOpenCodeInJSONWithCommentsAndTrailingCommas() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let path = "opencode.jsonc"
        let file = home.appendingPathComponent(path)
        let source = """
        {
          // Keep this provider setting.
          "model": "a/b",
          "mcp": {"ada-studio": {"command": ["old"], "disabled": true /* retain this */ ,},},
        }
        """
        try Data(source.utf8).write(to: file)
        let config = EditorCLIAgentSetup.JSONConfiguration(path: path, key: "mcp", type: "local", commandArray: true)
        let command = ["C:/Program Files/Studio/AdaEditor.exe", "--ada-studio-cli", "mcp"]
        _ = try config.register(server: command, in: home, dryRun: false)
        let first = try Data(contentsOf: file)
        let edited = try #require(String(bytes: first, encoding: .utf8))
        #expect(edited.contains("// Keep this provider setting."))
        #expect(edited.contains(#""disabled": true /* retain this */"#))
        #expect(edited.contains("C:/Program Files/Studio/AdaEditor.exe"))
        _ = try config.register(server: command, in: home, dryRun: false)
        #expect(try Data(contentsOf: file) == first)
    }

    @Test func doesNotOverwriteAnExistingRemoteClientServerWithTheSameName() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let file = home.appendingPathComponent("settings.json")
        let original = Data(#"{"mcpServers":{"ada-studio":{"httpUrl":"https://example.test/mcp"}}}"#.utf8)
        try original.write(to: file)
        let config = EditorCLIAgentSetup.JSONConfiguration(path: "settings.json", key: "mcpServers")
        #expect(throws: EditorCLIError.self) {
            _ = try config.register(server: ["AdaEditor", "mcp"], in: home, dryRun: false)
        }
        #expect(try Data(contentsOf: file) == original)
    }

    @Test func projectArchiveOmitsTemplatePlaceholdersAndPortableMetadataIsUnique() async throws {
        let project = try fixture()
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: project)
            try? FileManager.default.removeItem(at: parent)
        }
        try Data().write(to: project.appendingPathComponent("Assets/.gitkeep"))
        let archive = parent.appendingPathComponent("Project.zip")
        let destination = parent.appendingPathComponent("Imported")
        try EditorCLIAssetBundle.exportProject(at: project, to: archive)
        #if os(macOS)
        let listing = Data(#"""
        {"id":"fd12c886-1d2d-4e0c-a317-dff9d098ce2d","title":"Template","authorName":"Creator",
         "category":"templates","license":"CC0-1.0","assetType":"project-template","bytes":64}
        """#.utf8)
        let asset = try JSONDecoder().decode(EditorAssetStoreClient.Asset.self, from: listing)
        try await EditorAssetStoreRouter.install(archive, asset: asset, into: destination)
        #else
        try EditorCLIAssetBundle.importProject(archive, to: destination)
        #endif
        let original = try ProjectSystem.loadProject(at: project)
        let copy = try ProjectSystem.validateProjectLayout(at: destination)
        #expect(copy.project.id != original.project.id)
        #expect(copy.runtime.entry.scene == original.runtime.entry.scene)
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("Assets/.gitkeep").path))
    }

    @Test func analyticsConsentUsesTheSelectedPreferenceDomain() throws {
        let suite = "AdaStudio.CLITests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(try EditorCLIResources.analytics(["status"], defaults: defaults)["consent"] == "opt-out")
        #expect(try EditorCLIResources.analytics(["opt-in"], defaults: defaults)["consent"] == "opt-in")
        #expect(try EditorCLIResources.analytics(["status"], defaults: defaults)["consent"] == "opt-in")
        #expect(try EditorCLIResources.analytics(["opt-out"], defaults: defaults)["consent"] == "opt-out")
    }

    @Test func pluginDiscoveryDeclinesToReadDuringPublication() throws {
        let project = try fixture()
        defer { try? FileManager.default.removeItem(at: project) }
        let tools = project.appendingPathComponent("Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        _ = try EditorStudioPluginInstaller.withDirectoryLock(in: tools) {
            #expect(throws: EditorStudioPluginInstaller.UpdateInProgress.self) { try EditorStudioToolDiscovery.discover(at: project) }
        }
        #expect(try EditorStudioToolDiscovery.discover(at: project).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: tools.path).isEmpty)
    }

    @Test @MainActor func cloudProfilesKeepAccountsSeparateAndMigrateTheLegacySession() throws {
        let first = try #require(UUID(uuidString: "e09a540e-b9f0-4b89-8b57-636ae035ff46"))
        let second = UUID()
        let server = "https://cloud.example.test"
        func session(_ id: UUID) -> EditorCloudValue {
            ["accountId": .string(id.uuidString), "server": .string(server), "accessToken": "fixture"]
        }
        let firstSession = session(first)
        let secondSession = session(second)
        var slots = ["session": try JSONEncoder().encode(firstSession)]
        let profiles = EditorCloudProfiles(
            read: { slots[$0] },
            write: { slots[$1] = $0 },
            delete: { slots[$0] = nil },
            scope: "fixture",
            server: server
        )
        let additionalOrigin = EditorCloudProfiles(
            read: { slots[$0] },
            write: { slots[$1] = $0 },
            delete: { slots[$0] = nil },
            scope: "additional-origin",
            server: "https://another.example.test"
        )
        var additionalSession = secondSession
        additionalSession["server"] = "https://another.example.test"
        try additionalOrigin.save(additionalSession)
        #expect(try profiles.index().ids == [first])
        #expect(try profiles.selected() == firstSession)
        try profiles.save(secondSession)
        try profiles.setDefault(first)
        #expect(try profiles.index().preferred == first)
        #expect(try profiles.select(first) == firstSession)
        var rotated = secondSession
        rotated["accessToken"] = "rotated"
        #expect(try profiles.rotate(rotated, replacing: secondSession) == false)
        #expect(try profiles.selected() == firstSession)
        #expect(throws: EditorAIError.self) { try profiles.rotate(secondSession, replacing: secondSession) }
        try profiles.signOut(firstSession)
        #expect(try profiles.selected()?.object == nil)
        #expect(try profiles.index().ids == [second])
        #expect(try profiles.index().preferred == nil)
        #expect(try profiles.select(second) == rotated)
        #expect(try additionalOrigin.selected() == additionalSession)
    }

    @Test @MainActor func storePluginUsesTheVerifiedPublishedVersion() throws {
        let fixture = Data(#"{"id":"c09a540e-b9f0-4b89-8b57-636ae035ff46","title":"Fixture","authorName":"Ada","category":"tools","license":"MIT","bytes":1234,"version":"2.1.0"}"#.utf8)
        let asset = try JSONDecoder().decode(EditorAssetStoreClient.Asset.self, from: fixture)
        #expect(try EditorCLICloudCommands.pluginVersion(for: asset, requested: "latest") == "2.1.0")
        #expect(try EditorCLICloudCommands.pluginVersion(for: asset, requested: "2.1.0") == "2.1.0")
        #expect(throws: EditorCLIError.self) {
            _ = try EditorCLICloudCommands.pluginVersion(for: asset, requested: "2.0.0")
        }
        let declaredAddon = Data(#"""
        {"id":"c09a540e-b9f0-4b89-8b57-636ae035ff46","title":"Fixture","authorName":"Ada",
         "category":"scripts","license":"MIT","bytes":1234,"version":"2.1.0","assetType":"addon"}
        """#.utf8)
        let addon = try JSONDecoder().decode(EditorAssetStoreClient.Asset.self, from: declaredAddon)
        #expect(try EditorCLICloudCommands.pluginVersion(for: addon, requested: nil) == "2.1.0")
    }

    @Test @MainActor func consumerReportOmitsUnexpectedSessionFields() {
        let id = UUID().uuidString.lowercased()
        let rows: EditorCloudValue = [
            ["id": .string(id), "createdAt": 3, "expiresAt": 5, "revoked": false, "refreshToken": "ignored"],
            ["id": "invalid"],
        ]
        #expect(EditorCLICloudCommands.sessionEntries(rows) == [["id": id, "createdAt": "3.0", "expiresAt": "5.0", "revoked": "false"]])
    }

    @Test func strictArguments() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Game With Spaces")
        let command = try EditorCLIInvocation(arguments: ["project", "inspect", "--project", root.path, "--format", "json"])
        #expect(command.command == .inspect)
        #expect(command.projectURL.path == root.path)
        #expect(command.format == .json)
        for words in [
            ["build", "--configuration", "fast"], ["validate", "--unknown", "x"], ["build", "--output"],
            ["validate", "--format", "json", "--format", "text"], ["project", "build"], ["build", "--target", "ios"],
            ["build", "--target", "web"], ["validate", "extra"]
        ] {
            #expect(throws: EditorCLIError.self) { try EditorCLIInvocation(arguments: words) }
        }
        #expect(EditorCLI.isInvocation(["/Applications/Ada Studio.app/Contents/MacOS/adastudio", "validate"]))
        #expect(EditorCLI.isInvocation(["AdaEditor", "--ada-studio-cli", "validate"]))
        #expect(EditorCLI.isInvocation(["adastudio.exe", "validate"]))
        #expect(!EditorCLI.isInvocation(["AdaEditor", "--ada-player"]))
        #expect(!EditorCLI.isInvocation(["AdaEditor", "something", "--ada-studio-cli"]))
    }

    @Test func inspectAndValidateDoNotRewriteProject() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let metadata = ProjectSystem.metadataURL(forProjectAt: root)
        let before = try Data(contentsOf: metadata)
        for command in ["inspect", "validate"] {
            let report = await EditorCLI.execute(try EditorCLIInvocation(arguments: [command, "--project", root.path, "--format", "json"]))
            #expect(report.ok, Comment(rawValue: report.diagnostics.map(\.message).joined(separator: "\n")))
            #expect(report.exitCode == 0)
            let decoded = try JSONDecoder().decode(EditorCLIReport.self, from: report.encoded())
            #expect(decoded.schemaVersion == 1)
            #expect(decoded.project?.runtime.entry.scene == "Assets/Main.ascn")
            #expect(try Data(contentsOf: metadata) == before)
        }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(".ada/cli-build.lock").path))
    }

    @Test func validationReportsTypeLocationsAndMissingScene() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        var project = try ProjectSystem.loadProject(at: root)
        project.build.adaScriptTypeChecking = .strict
        try ProjectSystem.saveProject(project, at: root)
        try "func wrong() -> Int { return \"bad\"; }".write(to: root.appendingPathComponent("Sources/Main.ada"), atomically: true, encoding: .utf8)
        let invocation = try EditorCLIInvocation(arguments: ["validate", "--project", root.path])
        let invalidTypes = await EditorCLI.execute(invocation)
        #expect(!invalidTypes.ok)
        #expect(invalidTypes.exitCode == 3)
        let diagnostic = try #require(invalidTypes.diagnostics.first)
        #expect(diagnostic.file == "Sources/Main.ada")
        #expect(diagnostic.line == 1)
        #expect((diagnostic.column ?? 0) > 0)
        try "func main() { return 42; }".write(to: root.appendingPathComponent("Sources/Main.ada"), atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(at: root.appendingPathComponent("Assets/Main.ascn"))
        let missingScene = await EditorCLI.execute(invocation)
        #expect(!missingScene.ok)
        #expect(missingScene.diagnostics.contains { $0.message.contains("Main.ascn") })
    }

    #if os(macOS)
    @Test func symlinkedProjectPathsAreRejected() async throws {
        let root = try fixture()
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }
        try FileManager.default.moveItem(at: root.appendingPathComponent("Sources"), to: outside)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Sources"), withDestinationURL: outside)
        var project = try ProjectSystem.loadProject(at: root)
        project.paths.sources = nil
        project.paths.assets = nil
        try ProjectSystem.saveProject(project, at: root)
        let report = await EditorCLI.execute(try EditorCLIInvocation(arguments: ["validate", "--project", root.path]))
        #expect(report.exitCode == 3)
        #expect(report.diagnostics.contains { $0.message.contains("outside the project") })
    }
    #endif

    @Test func bundleSDKSurvivesRelocationAndNeverFallsBackToCheckout() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("Relocated Studio.app")
        let executable = app.appendingPathComponent("Contents/MacOS/adastudio")
        let sdkRoot = app.appendingPathComponent("Contents/Resources/BuildSDK")
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        #expect(throws: EditorCLIError.self) { try EditorBuildSDK.locate(executable: executable, environment: [:]) }
        #if os(Windows)
        let compiler = "AdaScript/gravity.exe"
        #else
        let compiler = "AdaScript/gravity"
        #endif
        for path in ["AdaEngine/Package.swift", "AdaScript/Package.swift", "AdaScript/tools/aot_build.py", compiler] {
            let url = sdkRoot.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            #if os(Windows)
            if path == compiler {
                // Windows checks the executable itself; an empty .exe is not a
                // valid tool fixture. Copy a small OS PE without executing it.
                let windows = ProcessInfo.processInfo.environment["SystemRoot"] ?? "C:\\Windows"
                try FileManager.default.copyItem(at: URL(fileURLWithPath: windows).appendingPathComponent("System32/cmd.exe"), to: url)
            } else {
                try Data().write(to: url)
            }
            #else
            try Data().write(to: url)
            #endif
        }
        #if !os(Windows)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sdkRoot.appendingPathComponent(compiler).path)
        #endif
        try Data("{\"schemaVersion\":1}".utf8).write(to: sdkRoot.appendingPathComponent("sdk.json"))
        let sdk = try EditorBuildSDK.locate(executable: executable, environment: [:])
        #expect(sdk.engineRoot.path == sdkRoot.appendingPathComponent("AdaEngine").path)
        #expect(sdk.compilerRoot.path == sdkRoot.appendingPathComponent("AdaScript").path)
    }

    #if !os(Linux)
    @Test func concurrentBuildLockReleases() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("build.lock")
        let lock = try EditorCLIBuildLock(at: url)
        #expect(throws: EditorCLIError.self) { try EditorCLIBuildLock(at: url) }
        lock.release()
        let next = try EditorCLIBuildLock(at: url)
        next.release()
    }
    #endif

    @Test func buildPreflightRejectsMissingSDKWithoutReplacingOutput() async throws {
        let root = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let output = root.appendingPathComponent("Export")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let previous = output.appendingPathComponent("previous.app")
        try Data("old build".utf8).write(to: previous)
        let invocation = try EditorCLIInvocation(arguments: [
            "build", "--project", root.path, "--sdk", root.appendingPathComponent("MissingSDK").path,
            "--output", output.path, "--target", "android"
        ])
        let report = await EditorCLI.execute(invocation)
        #expect(report.exitCode == 4)
        #expect(try Data(contentsOf: previous) == Data("old build".utf8))
    }

    private func fixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CLI Game \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Assets"), withIntermediateDirectories: true)
        var project = ProjectSystem.defaultProject(projectName: "CLI Game", buildSystem: .adaScript)
        project.runtime.entry = .init(scene: "Assets/Main.ascn")
        try ProjectSystem.saveProject(project, at: root)
        try "func main() { return 42; }".write(to: root.appendingPathComponent("Sources/Main.ada"), atomically: true, encoding: .utf8)
        try EditorSceneModel.default(projectName: "CLI Game").encodedYAML().write(to: root.appendingPathComponent("Assets/Main.ascn"), atomically: true, encoding: .utf8)
        return root
    }
}
#endif
