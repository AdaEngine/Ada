import AdaScriptCompilerCore
import Foundation
import Testing

struct AdaScriptUIActionDeclarationsTests {
    @Test func onlyExportsSynchronousScriptableHandlersWithACompatiblePayload() throws {
        let valid = AdaScriptCompilerSource(path: "HUD.ada", source: """
        @scriptable(id: "sample.hud")
        class HUD {
            @uiAction
            func activate() {}
            @uiAction
            func changed(edit) {}
        }
        """)
        let actions = try AdaScriptUIActionDeclarations.parse(sources: [valid])
        #expect(actions["HUD"] == ["activate": 0, "changed": 1])
        for method in ["@uiAction func bad(edit: Int) {}", "@uiAction(\"bad\") func bad() {}"] {
            let invalid = AdaScriptCompilerSource(path: "BadHUD.ada", source: """
            @scriptable(id: "sample.bad")
            class BadHUD {
                \(method)
            }
            """)
            #expect(throws: (any Error).self) {
                try AdaScriptUIActionDeclarations.parse(sources: [invalid])
            }
        }
    }
}
