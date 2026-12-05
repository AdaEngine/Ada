import Testing

@testable import AdaScriptCompilerCore

@Suite("AdaScript command annotations")
struct AdaScriptCommandSchemaTests {
    @Test func commandAnnotationsAreValidOnFreeFunctions() throws {
        let source = """
            @command(group: "game", name: "scene-count", description: "Count entities.")
            func sceneCount(editor) -> Int { return editor.entityCount; }
            """
        let syntax = AdaScriptSyntax.parse(source: source, path: "Commands/SceneCount.ada")
        let command = try #require(syntax.functions.first)
        #expect(command.name == "sceneCount")
        #expect(command.annotations.first?.value(labelled: "group") == .string("game"))
        #expect(AdaScriptAnnotationCatalog.problems(in: syntax.annotationUses).isEmpty)
    }

    @Test func commandAnnotationsAreRejectedOnMethods() throws {
        let source = """
            class Tool {
                @command(group: "game", name: "bad", description: "Invalid placement.")
                func bad() {}
            }
            """
        let syntax = AdaScriptSyntax.parse(source: source, path: "Commands/Tool.ada")
        let problem = try #require(AdaScriptAnnotationCatalog.problems(in: syntax.annotationUses).first)
        #expect(problem.kind == .unsupportedTarget)
    }
}
