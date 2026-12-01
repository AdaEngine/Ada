import AdaScriptCompilerCore
import Testing

@Suite("Swift protocol declarations in AdaScript")
struct AdaScriptSwiftProtocolTests {
    @Test func validatesPluginDeclarations() {
        let contract = AdaScriptSwiftProtocol(id: "arcade.score-rule", methods: [
            .init("points", parameters: [.init("combo", "Int")], result: "Int", isThrowing: true)
        ])
        let source = AdaScriptCompilerSource(path: "Scores.ada", source: """
            @implements("arcade.score-rule", id: "arcade.double")
            class DoubleScore {
                func points(combo: Int) -> Int { return combo * 2; }
            }

            @implements("arcade.score-rule", id: "arcade.invalid")
            class InvalidScore {
                func points(combo: Float) -> Int { return 0; }
            }
            """)
        let result = AdaScriptSwiftProtocolAnalyzer.analyze(sources: [source], contracts: [contract])
        #expect(result.conformances.map(\.id) == ["arcade.double"])
        #expect(result.diagnostics.map(\.path) == ["Scores.ada"])
        #expect(result.diagnostics.first?.message.contains("points(combo: Int) -> Int") == true)
    }
}
