@testable import AdaEditor
import Foundation
import GravityLanguageCore
import Testing

@Suite("Code references in project files")
struct EditorCodeReferenceTests {
    @Test func sourceKitRangeAfterCRLFAndEmoji() {
        let content = "func example() {\r\n    let emoji = \"🍎\"; example()\r\n}"
        let prefix = "    let emoji = \"🍎\"; "
        let input = EditorSourceRange(
            start: EditorSourceLocation(line: 1, character: prefix.utf16.count),
            end: EditorSourceLocation(line: 1, character: prefix.utf16.count + "example".count)
        )
        let output = SourceKitLSPClient.editorRange(fromLSPRange: input, in: content)
        #expect(output.start == EditorSourceLocation(line: 1, character: prefix.count))
        #expect(output.end.character - output.start.character == "example".count)
        let line = EditorSourceLines.split(content)[1]
        #expect(EditorSwiftReferenceDeclaration.tokenRange(startingAt: output.start, in: line) == output)
    }

    @Test func adaReferenceWorkspaceDiscardedEditsAndRemovedFile() throws {
        let parent = FileManager.default.temporaryDirectory
        let root = parent.appendingPathComponent("CodeReferences-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }

        let declaration = root.appendingPathComponent("Rules.ada")
        let caller = root.appendingPathComponent("Wallet.ada")
        let savedSource = """
            import { award } from "./Rules.ada";
            func collect() { award(); }
            """
        try "func award() {}".write(to: declaration, atomically: true, encoding: .utf8)
        try savedSource.write(to: caller, atomically: true, encoding: .utf8)

        let workspace = GravityWorkspace()
        workspace.configure(rootURIs: [root.absoluteString])
        #expect(workspace.referenceGroups(uri: declaration.absoluteString)?.first?.references.count == 1)

        workspace.setReferenceBuffers([caller.absoluteString: savedSource.replacingOccurrences(of: "award();", with: "award(); award();")])
        #expect(workspace.referenceGroups(uri: declaration.absoluteString)?.first?.references.count == 2)

        workspace.setReferenceBuffers([:])
        #expect(workspace.referenceGroups(uri: declaration.absoluteString)?.first?.references.count == 1)

        try FileManager.default.removeItem(at: caller)
        workspace.refreshReferenceFiles(uris: [caller.absoluteString])
        #expect(workspace.referenceGroups(uri: declaration.absoluteString)?.first?.references.isEmpty == true)
    }

    @Test func swiftDeclarationsIncludeLocalBindingsAndMethods() {
        let source = """
            struct Wallet {
                var coins = 0
                func reward() -> Int {
                    let local = coins
                    if let bonus = Optional(1) { return local + bonus }
                    for step in [2, 3] { print(step) }
                    return local
                }
            }
            """
        let declarations = EditorSwiftReferenceDeclaration.parse(source)
        #expect(declarations.map(\.name) == ["coins", "reward", "local", "bonus", "step"])
        #expect(declarations.map(\.isLocal) == [false, false, true, true, true])
        #expect(declarations.first(where: { $0.name == "local" })?.range.start == EditorSourceLocation(line: 3, character: 12))
    }
}
