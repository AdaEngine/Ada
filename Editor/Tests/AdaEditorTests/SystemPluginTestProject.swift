@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

/// Host integration harness. Only the OS picker result is supplied by the test.
@MainActor
final class SystemPluginTestProject {
    static let examples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Documentation/Examples/StudioTools")
    static let python: URL = {
        #if os(Windows)
        URL(fileURLWithPath: EditorHostTools.executable("python"))
        #else
        URL(fileURLWithPath: EditorHostTools.executable("python3"))
        #endif
    }()

    let base: URL
    let project: URL
    let output: URL
    let suite: String
    let defaults: UserDefaults
    let editor: EditorViewModel
    let host: EditorStudioToolHost
    private var fixtures: [Process] = []

    init() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "Plugin tests")))
        }
        let name = "SystemPluginTests-\(UUID())"
        suite = name
        defaults = try #require(UserDefaults(suiteName: name))
        host = EditorStudioToolHost(defaults: defaults)
        base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(name, isDirectory: true)
        project = base.appendingPathComponent("Project")
        output = base.appendingPathComponent("Ответы с пробелами")
        for url in [project, output] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Project", buildSystem: .adaScript), at: project)
        editor = EditorViewModel(project: .init(name: "Project", path: project.path), autosaveDelay: .seconds(60))
        host.open(projectURL: project, editor: editor)
    }

    func close() {
        host.close()
        for fixture in fixtures where fixture.isRunning {
            fixture.terminate()
            fixture.waitUntilExit()
        }
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: base)
    }

    func fixture(_ name: String, arguments: [String] = []) throws -> String {
        let process = Process()
        process.executableURL = Self.python
        process.arguments = [Self.examples.appendingPathComponent("SystemFixtures/" + name).path] + arguments
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        fixtures.append(process)
        try output.fileHandleForWriting.close()
        let bytes = output.fileHandleForReading.availableData
        return try #require(String(data: bytes, encoding: .utf8)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func install(_ sample: String, changes: [(String, String)] = []) throws -> String {
        let original = Self.examples.appendingPathComponent(sample)
        var files: [String: String] = [:]
        for path in ["plugin.json"] + (try FileManager.default.contentsOfDirectory(atPath: original.appendingPathComponent("Sources").path)).map({ "Sources/" + $0 }) {
            var text = try String(contentsOf: original.appendingPathComponent(path), encoding: .utf8)
            for (key, value) in changes { text = text.replacingOccurrences(of: key, with: value) }
            files[path] = text
        }
        return try install(files)
    }

    func install(_ files: [String: String]) throws -> String {
        let folder = base.appendingPathComponent(UUID().uuidString)
        let archive = base.appendingPathComponent(UUID().uuidString + ".zip")
        for (path, text) in files {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        let zip = Process()
        zip.currentDirectoryURL = folder
        zip.executableURL = Self.python
        let pack = """
            import sys, zipfile
            with zipfile.ZipFile(sys.argv[1], 'x') as out:
                for file in sys.argv[2:]:
                    out.write(file, file)
            """
        zip.arguments = ["-c", pack, archive.path] + files.keys.sorted()
        try zip.run()
        zip.waitUntilExit()
        try #require(zip.terminationStatus == 0)
        let id = try EditorStudioPluginInstaller.install(archive, in: project)
        host.reload()
        return id
    }

    func enable(_ id: String, selecting: [String: URL] = [:]) async throws -> EditorStudioToolPanel {
        host.enable(id)
        let review = try #require(host.permissionRequest, "\(host.error ?? "Missing review")")
        for (slot, url) in selecting { await host.bindResource(url, to: slot, requestID: review.id) }
        host.approve(review.id)
        return try #require(host.panels.first(where: { $0.toolID == id }), "\(host.error ?? host.permissionRequest?.selectionError ?? "No panel")")
    }

    func wait(_ panel: EditorStudioToolPanel, for expected: String, field: String = "status", seconds: Int = 4) async throws {
        let end = ContinuousClock.now.advanced(by: .seconds(seconds))
        while panel.session.context.value(field)?.string != expected, ContinuousClock.now < end, !panel.isRetired, panel.error == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(panel.session.context.value(field)?.string == expected, "\(panel.error ?? host.error ?? "Unexpected result")")
    }
}
