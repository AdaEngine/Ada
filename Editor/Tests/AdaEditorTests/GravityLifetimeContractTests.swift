import AdaScriptCompilerCore
import Foundation
import GravityLanguageCore
import Testing

@Suite("AdaScript lifetime contracts in language tooling")
struct GravityLifetimeContractTests {
    private let helper = "func reduce(data: @borrow [Int], read: @noescape (Int) -> Int) -> Int { return read(data[0]); }"
    private let signature = "reduce(data: @borrow [Int], read: @noescape (Int) -> Int) -> Int"

    @Test func localSignaturesAndLocations() throws {
        let service = GravityLanguageService()
        let call = "func play() { reduce([1], "
        let position = GravitySourcePosition(line: 1, utf16Column: call.utf16.count)
        let help = service.signatureHelp(text: helper + "\n" + call, position: position)
        #expect(help?.activeParameter == 1)
        #expect(help?.label == signature)
        let result = service.analyze(text: helper)
        #expect(result.diagnostics.filter { $0.severity == .error }.map(\.message).isEmpty)
        #expect(result.symbols.first { $0.name == "reduce" }?.detail == signature)
        for marker in ["borrow", "noescape", "frame", "scene"] {
            let prefix = "@" + marker.prefix(2)
            let items = service.completions(text: prefix, position: .init(line: 0, utf16Column: prefix.utf16.count))
            #expect(items.contains { $0.label == marker && $0.insertText.hasPrefix(marker) })
        }
        let prefix = "func leak(x: @borrow [Int]) -> [Int] { /* 🌎 */ "
        let unsafeCode = prefix + "return x; }"
        let issue = service.analyze(text: unsafeCode).diagnostics.first { $0.code == "lifetime.escape" }
        #expect(issue?.range.start.utf16Column == prefix.utf16.count)
        #expect(issue?.severity == .error)
    }

    @Test func changedDependencyAndAlias() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Lifetime-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appendingPathComponent("Lib.ada").absoluteString
        let caller = root.appendingPathComponent("Game.ada").absoluteString
        let workspace = GravityWorkspace()
        workspace.configure(rootURIs: [root.absoluteString])
        let start = "func play() -> Int { return fold([1], "
        let source = "import { reduce as fold } from \"./Lib.ada\";\n" + start + "func(n) { return n; }); }"
        workspace.open(uri: library, text: helper, version: 1)
        workspace.open(uri: caller, text: source, version: 1)
        let position = GravitySourcePosition(line: 1, utf16Column: start.utf16.count)
        let help = workspace.signatureHelp(uri: caller, position: position)
        #expect(help?.activeParameter == 1)
        #expect(help?.label == signature.replacingOccurrences(of: "reduce(", with: "fold("))
        let prefix = "func play() -> Int { return fol"
        let completion = workspace.completions(uri: caller, position: .init(line: 1, utf16Column: prefix.utf16.count))
        #expect(completion.first { $0.label == "fold" }?.detail.contains("@noescape (Int) -> Int") == true)
        let normal = try #require(workspace.analysis(for: caller))
        #expect(normal.diagnostics.filter { $0.severity == .error }.map(\.message).isEmpty)
        let changed = helper.replacingOccurrences(of: "(Int) -> Int", with: "(Bool) -> Int")
            .replacingOccurrences(of: "read(data[0])", with: "read(true)")
        workspace.change(uri: library, text: changed, version: 2)
        let updated = try #require(workspace.analysis(for: caller))
        #expect(updated.diagnostics.contains { $0.code == "lifetime.signature" })
        #expect(workspace.signatureHelp(uri: caller, position: position)?.label.contains("@noescape (Bool)") == true)
        workspace.change(uri: library, text: helper, version: 3)
        let restored = try #require(workspace.analysis(for: caller))
        #expect(!restored.diagnostics.contains { $0.code == "lifetime.signature" })
    }

    @Test func restoredLibraryWithContractsOff() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Lifetime-\(UUID().uuidString)", isDirectory: true)
        let directory = UUID().uuidString
        let library = root.appendingPathComponent(".ada/libraries/\(directory)/Kit.ada")
        let caller = root.appendingPathComponent("Sources/Main.ada")
        defer { try? FileManager.default.removeItem(at: root) }
        for file in [library, caller] {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        let settings = #"{"paths":{"sources":"Sources"},"build":{"adaScriptContracts":"off"}}"#
        try Data(settings.utf8).write(to: root.appendingPathComponent(".ada/project.json"))
        let lock = AdaScriptLibraryLock(roots: ["test.math"], libraries: [
            .init(
                manifest: .init(id: "test.math", version: "1.0.0", sources: ["Kit.ada"]),
                source: .init(provider: "fixture", location: "test/math", revision: "v1"),
                directory: directory
            )
        ])
        try JSONEncoder().encode(lock).write(to: root.appendingPathComponent(AdaScriptLibraryLock.relativePath))
        try helper.write(to: library, atomically: true, encoding: .utf8)
        let line = "func game() -> Int { return reduce([1], "
        let source = "import { reduce } from \"@test.math/Kit\";\n" + line + "func(n) { return n; }); }"
        try source.write(to: caller, atomically: true, encoding: .utf8)
        let workspace = GravityWorkspace()
        workspace.configure(rootURIs: [root.absoluteString])
        let uri = caller.absoluteString
        let position = GravitySourcePosition(line: 1, utf16Column: line.utf16.count)
        let good = try #require(workspace.analysis(for: uri))
        #expect(good.diagnostics.filter { $0.severity == .error }.map(\.message).isEmpty)
        #expect(workspace.signatureHelp(uri: uri, position: position)?.label == signature)
        workspace.open(uri: uri, text: source.replacingOccurrences(of: "return n;", with: "return true;"), version: 1)
        let bad = try #require(workspace.analysis(for: uri))
        #expect(bad.diagnostics.contains { $0.code == "lifetime.signature" && $0.severity == .error })
    }
}
