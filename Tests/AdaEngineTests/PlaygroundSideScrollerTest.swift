import AdaEngine
import AdaScripting
import Foundation
import Testing

@Suite
struct PlaygroundSideScrollerTest {
    @Test("The side-scroller's authored score test catches and verifies repair of double scoring")
    @MainActor
    func scoreRegression() async throws {
        RuntimeTypeRegistry.registerComponent(Transform.self, names: ["Transform"], makeDefault: { Transform() })
        RuntimeTypeRegistry.registerComponent(AudioSource.self, names: ["AudioSource"], makeDefault: { AudioSource() })
        ComponentReflectionRegistry.register(Transform.componentDescriptor)
        ComponentReflectionRegistry.register(AudioSource.componentDescriptor)

        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let example = repository.appendingPathComponent("Editor/Sources/AdaEditor/Assets/Examples/side-scroller-3d")
        let sources = try AdaScriptTestProject.sources(in: example)
        let scorePath = "Sources/Systems/ScoreSystem.ada"
        let correct = "game.gameState.score += passed;"
        let score = try #require(sources.first { $0.path == scorePath })
        try #require(score.source.contains(correct))

        for broken in [false, true, false] {
            let input = sources.map { source in
                guard broken, source.path == scorePath else {
                    return source
                }
                return AdaScriptSource(path: source.path, source: source.source.replacingOccurrences(of: correct, with: "game.gameState.score += passed * 2;"))
            }
            let plugin = try AdaScriptPlugin(sources: input, name: "SideScrollerScore", communityPolicy: .projectTests, includeTests: true)
            let tests = try await plugin.runTestsCooperatively(matching: "passing an obstacle")
            let test = try #require(tests.first)
            #expect(tests.count == 1)
            #expect(test.outcome == (broken ? .failed : .passed), "\(test.diagnostics)")
            if broken { #expect(test.diagnostics.contains { $0.contains("expected 1 but got 2") }) }
        }
    }
}
