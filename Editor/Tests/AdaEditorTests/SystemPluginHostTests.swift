import Foundation
import Testing

@testable import AdaEditor

@Suite("Desktop plugin source packages", .serialized)
@MainActor
struct SystemPluginHostTests {
    private let manifest = """
        {
          "version":3,"id":"sample.probe","actions":[],
          "system":{
            "entry":"Sources/Probe.ada","kind":"panel",
            "roots":[{"id":"notes","kind":"folder","access":["read","write"]}],
            "endpoints":[{"id":"model","url":"http://127.0.0.1:11434/api/generate","method":"POST","operation":"streamJSON"}],
            "programs":[{"id":"tool","arguments":[["--version"]]}]
          }
        }
        """

    @Test func onlyTheExactManifestPrivilegesAreAvailable() throws {
        let candidate = try? EditorStudioPluginManifest.decode(Data(manifest.utf8))
        #expect(candidate != nil)
        guard let candidate else {
            return
        }
        try candidate.validatePackagePaths(["plugin.json", "Sources/Probe.ada", "Sources/Panel.ui"])
        #expect(candidate.supports(apiVersion: 5, permissions: ["workspace.read", "workspace.write", "network", "process"]))
        #expect(!candidate.supports(apiVersion: 4, permissions: ["network", "editor.plugins.library"]))
        #expect(!candidate.supports(apiVersion: 5, permissions: ["network", "process"]))
        #expect(throws: (any Error).self) { try candidate.validatePackagePaths(["plugin.json", "Sources/Probe.ada", "tool.exe"]) }
        #expect(throws: (any Error).self) { try candidate.validatePackagePaths(["plugin.json", "Sources/Other.ada"]) }
        for change in [
            ("127.0.0.1", "localhost"), ("127.0.0.1", "192.168.1.1"),
            ("/api/generate", "/api/%2e%2e/path"), ("Sources/Probe.ada", "../Probe.ada"),
            ("\"tool\"", "\"notes\""), ("\"--version\"", "\"a\\u0000b\""),
            ("\"folder\"", "\"package\""), ("\"panel\"", "\"speech\"")
        ] {
            let invalid = manifest.replacingOccurrences(of: change.0, with: change.1)
            #expect(throws: (any Error).self) { try EditorStudioPluginManifest.decode(Data(invalid.utf8)) }
        }
    }

    @Test func installerDoesNotExecuteTheEntryAndRejectsBrokenReplacements() throws {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: project) }
        let source = """
            @tool(id: "sample.probe", api: 5, version: "1.0.0", platforms: ["macos","windows","linux"],
                  permissions: ["workspace.read","workspace.write","network","process"])
            class Probe {
                func activate(editor) {
                    editor.addPanel(id: "main", title: "Test", location: "right", ui: "Panel.ui");
                    editor.process.spawn("tool", ["--version"]);
                }
                func onSystemEvent(editor, reply) {}
            }
            """
        let zip = project.appendingPathComponent("probe.zip")
        func write(_ text: String) throws {
            let panel = "format: ada.ui\nschemaVersion: 1\nroot:\n  id: probe\n  type: VStack\n"
            let process = Process()
            #if os(Windows)
            process.executableURL = URL(fileURLWithPath: EditorHostTools.executable("python"))
            #else
            process.executableURL = URL(fileURLWithPath: EditorHostTools.executable("python3"))
            #endif
            let writer = """
                import sys, zipfile
                with zipfile.ZipFile(sys.argv[1], 'w') as archive:
                    archive.writestr('plugin.json', sys.argv[2])
                    archive.writestr('Sources/Probe.ada', sys.argv[3])
                    archive.writestr('Sources/Panel.ui', sys.argv[4])
                """
            process.arguments = ["-c", writer, zip.path, manifest, text, panel]
            try process.run()
            process.waitUntilExit()
            try #require(process.terminationStatus == 0)
        }
        try write(source)
        let installed = try? EditorStudioPluginInstaller.install(zip, in: project)
        #expect(installed == "sample.probe")
        guard installed != nil else {
            return
        }
        let before = try #require(EditorStudioToolDiscovery.discover(at: project).first)
        let updated = source.replacingOccurrences(of: "1.0.0", with: "1.1.0")
        try write(updated.replacingOccurrences(of: "onSystemEvent", with: "inert"))
        #expect(throws: (any Error).self) { try EditorStudioPluginInstaller.install(zip, in: project) }
        #expect(try EditorStudioToolDiscovery.discover(at: project).first?.signature == before.signature)
        try write(updated)
        #expect(try EditorStudioPluginInstaller.install(zip, in: project) == installed)
        #expect(try EditorStudioToolDiscovery.discover(at: project).first?.signature != before.signature)
    }
}
