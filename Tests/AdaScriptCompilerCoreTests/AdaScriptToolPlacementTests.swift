import AdaScriptCompilerCore
import Testing

struct AdaScriptToolPlacementTests {
    @Test(arguments: ["panel.left", "panel.right", "workspace", "menuBar"])
    func acceptsPrimaryPlacement(_ placement: String) {
        let source = tool(", placement: \"\(placement)\", icon: \"animation\", context: \"asset.model3D\", panelID: \"primary\"")
        #expect((try? AdaScriptSchemaParser.parseTools(sources: [source]).count) == 1)
    }

    @Test(arguments: [", placement: \"contextMenu\"", ", context: \"asset.scene\"", ", icon: 42"])
    func rejectsInvalidPlacementMetadata(_ arguments: String) {
        #expect(throws: (any Error).self) {
            try AdaScriptSchemaParser.parseTools(sources: [tool(arguments)])
        }
    }

    private func tool(_ arguments: String) -> AdaScriptCompilerSource {
        AdaScriptCompilerSource(path: "Tool.ada", source: """
            @tool(id: "example.tool"\(arguments))
            class Tool {}
            """)
    }
}
