#if os(macOS) || os(Windows) || os(Linux)
import Foundation
import Testing

@Suite("AdaScript package generation")
struct AdaScriptPackageGenerationTests {
    private static let executable: URL? = {
        #if os(Windows)
        let binary = "AdaScriptGeneratorTool.exe"
        #else
        let binary = "AdaScriptGeneratorTool"
        #endif
        var root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        for _ in 0..<4 {
            let url = root.appendingPathComponent(binary)
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
            root.deleteLastPathComponent()
        }
        return nil
    }()

    @Test(.enabled(if: Self.executable != nil))
    func generatedSwiftContainsOnlyActiveTargetMembers() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Sources/Game")
        let metadata = root.appendingPathComponent(".ada")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: metadata, withIntermediateDirectories: true)
        try Data("""
        {
          "paths":{"sources":"Sources/Game"},
          "build":{"system":"swiftpm"},
          "activeBuildTargetID":"demo",
          "buildTargets":[{"id":"demo","build":{"system":"swiftpm","adaScriptDefines":["DEMO"],"excludedFiles":["Sources/Game/Unused.ada"]}}]
        }
        """.utf8).write(to: metadata.appendingPathComponent("project.json"))
        let script = folder.appendingPathComponent("Game.ada")
        let excluded = folder.appendingPathComponent("Unused.ada")
        let generated = root.appendingPathComponent("Generated.swift")
        try Data("""
        #if DEMO && !available(AdaStudio, 0, *)
        @deprecated(renamed: "current")
        func old() { return "demo-only"; }
        func play() { return old(); }
        #else
        func hidden() { return "private-only"; }
        #endif
        """.utf8).write(to: script)
        try Data("func other() { return \"excluded-only\"; }".utf8).write(to: excluded)
        let generator = Process()
        generator.executableURL = try #require(Self.executable)
        generator.arguments = [
            "--output", generated.path, "--root", folder.path, "--module-name", "Game", "--libraries-root", root.path,
            script.path, excluded.path
        ]
        let output = Pipe()
        generator.standardError = output
        try generator.run()
        let diagnostics = try #require(String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8))
        generator.waitUntilExit()
        try #require(generator.terminationStatus == 0, Comment(rawValue: diagnostics))
        let swift = try String(contentsOf: generated, encoding: .utf8)
        #expect(swift.contains("demo-only"))
        #expect(!swift.contains("private-only"))
        #expect(!swift.contains("excluded-only"))
        #expect(!swift.contains("#if DEMO"))
        #expect(diagnostics.components(separatedBy: "deprecated").count == 2)
        #expect(diagnostics.contains("Game.ada:4:22: warning:"))
        #expect(diagnostics.contains("current"))
    }

    @Test(.enabled(if: Self.executable != nil))
    func targetDefaultsYieldToExplicitOptionsAndFailedGenerationPreservesOutput() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let metadata = root.appendingPathComponent(".ada")
        try FileManager.default.createDirectory(at: metadata, withIntermediateDirectories: true)
        try Data("""
        {
          "build":{"system":"swiftpm","configuration":"debug"},
          "run":{"destination":"macos"},
          "activeBuildTargetID":"phone",
          "buildTargets":[{"id":"phone","build":{"system":"swiftpm","configuration":"release"},"run":{"destination":"ipados"}}]
        }
        """.utf8).write(to: metadata.appendingPathComponent("project.json"))
        let script = root.appendingPathComponent("Game.ada")
        let generated = root.appendingPathComponent("Generated.swift")
        try Data("""
        #if RELEASE && os(iOS) && available(iOS, 18, *) && !available(iOS, 19, *)
        func label() { return "selected-phone"; }
        #elseif DEBUG && os(Web)
        func label() { return "explicit-web"; }
        #else
        func label() { return "wrong-target"; }
        #endif
        """.utf8).write(to: script)

        func generate(_ options: [String]) throws -> (status: Int32, diagnostics: String, source: String) {
            let process = Process()
            process.executableURL = try #require(Self.executable)
            process.arguments = ["--output", generated.path, "--root", root.path, "--module-name", "Game"] + options + [script.path]
            let output = Pipe()
            process.standardError = output
            try process.run()
            let diagnostics = try #require(String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8))
            process.waitUntilExit()
            return try (process.terminationStatus, diagnostics, String(contentsOf: generated, encoding: .utf8))
        }

        let project = ["--libraries-root", root.path]
        let inherited = try generate(project)
        #expect(inherited.status == 0, Comment(rawValue: inherited.diagnostics))
        #expect(inherited.source.contains("selected-phone"))
        #expect(inherited.source.contains("#if !(os(iOS))"))
        #expect(inherited.source.contains("#error("))
        let sameDestination = try generate(project + ["--platform", "iOS"])
        #expect(sameDestination.status == 0, Comment(rawValue: sameDestination.diagnostics))
        #expect(sameDestination.source == inherited.source)
        #expect(sameDestination.diagnostics.isEmpty)
        let explicitMinimum = try generate(project + ["--platform", "iOS", "--minimum-version", "19"])
        #expect(explicitMinimum.status == 0, Comment(rawValue: explicitMinimum.diagnostics))
        #expect(explicitMinimum.source.contains("wrong-target"))
        #expect(!explicitMinimum.source.contains("selected-phone"))
        let overridden = try generate(project + ["--platform", "Web", "--configuration", "debug"])
        #expect(overridden.status == 0, Comment(rawValue: overridden.diagnostics))
        #expect(overridden.source.contains("explicit-web"))
        #expect(!overridden.source.contains("selected-phone"))
        #expect(overridden.source.contains("#if !(os(WASI) || arch(wasm32))"))
        #expect(overridden.source.contains("#error("))
        let android = try generate(project + ["--platform", "Android"])
        #expect(android.source.contains("#if !(os(Android))"))
        #expect(!android.source.contains("explicit-web"))
        let missing = try generate([])
        #expect(missing.status != 0)
        #expect(missing.diagnostics.contains("--platform"))
        #expect(missing.source == android.source)

        try Data("""
        @available(iOS, 27, *)
        func newInput() { return 1; }
        func play() { return newInput(); }
        """.utf8).write(to: script)
        let implicitHost = try generate([])
        #expect(implicitHost.status != 0)
        #expect(implicitHost.diagnostics.contains("--platform"))
        #expect(implicitHost.source == android.source)
        let ios = try generate(["--platform", "iOS", "--minimum-version", "18"])
        #expect(ios.status != 0)
        #expect(ios.diagnostics.contains("requires iOS 27"))
        let other = try generate(["--platform", "Android"])
        #expect(other.status == 0, Comment(rawValue: other.diagnostics))
        #expect(other.source.contains("#if !(os(Android))"))

        try Data("""
        #if available(AdaEngine, 0.1, *)
        func play() { return "sdk-only"; }
        #endif
        """.utf8).write(to: script)
        let sdk = try generate([])
        #expect(sdk.status == 0, Comment(rawValue: sdk.diagnostics))
        #expect(sdk.source.contains("sdk-only"))
        #expect(!sdk.source.contains("#error("))
    }

    @Test(.enabled(if: Self.executable != nil))
    func activeConditionalImportStopsSwiftGenerationBeforeReplacingOutput() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let script = root.appendingPathComponent("Game.ada")
        let generated = root.appendingPathComponent("Generated.swift")
        try Data("""
        #if RELEASE
        import { missing } from "./Missing.ada";
        @system class S { func update(context) { missing(); } }
        #else
        func debugOnly() { return 1; }
        #endif
        """.utf8).write(to: script)
        func generate(_ configuration: String) throws -> (Int32, String) {
            let process = Process()
            process.executableURL = try #require(Self.executable)
            process.arguments = ["--output", generated.path, "--root", root.path, "--module-name", "Game", "--configuration", configuration, script.path]
            let output = Pipe()
            process.standardError = output
            try process.run()
            let diagnostics = try #require(String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8))
            process.waitUntilExit()
            return (process.terminationStatus, diagnostics)
        }
        let debug = try generate("debug")
        try #require(debug.0 == 0, Comment(rawValue: debug.1))
        let previous = try Data(contentsOf: generated)
        let release = try generate("release")
        #expect(release.0 != 0)
        #expect(release.1.contains("Game.ada:2:25: error:"))
        #expect(release.1.contains("./Missing.ada"))
        #expect(try Data(contentsOf: generated) == previous)
    }
}
#endif
