import AdaScriptCompilerCore
import AdaScripting
import Testing

@Suite("Studio plugin controllers")
@MainActor
struct StudioPluginControllerRuntimeTests {
    @Test func acceptsVersionThreeForDetachedPluginActions() throws {
        let source = AdaScriptSource(path: "Controller.ada", source: """
            @tool(id: "test.controller", api: 3, platforms: ["windows", "macos"], permissions: [])
            class Controller {
                func activate(editor) {}
                func status(inputJSON) { return inputJSON; }
            }
            """)
        let schema = try #require(AdaScriptSchemaParser.parseTools(sources: [source]).first)
        let runtime = try AdaScriptToolRuntime(sources: [source], schema: schema, grantedPermissions: [], readOnlyTool: true)
        #expect(try runtime.performReadOnlyTool("status", inputJSON: #"{"ready":true}"#) == #"{"ready":true}"#)
    }
}
