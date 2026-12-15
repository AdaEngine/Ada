@_spi(AdaEngine) import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

/// The tweak files shown to users and agents must work as written.
@Suite("Tweak guide examples", .serialized)
@MainActor
struct EditorTweakGuideTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "TweakGuide")))
        }
        EditorComponentRegistry.registerBuiltIns()
    }

    @Test(arguments: ["../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioTweaks.md", "Sources/AdaEditor/Assets/AgentSkills/ada-tweaks/SKILL.md"])
    func theYAMLExampleBindsToAPointLight(document: String) throws {
        let editor = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: editor.appendingPathComponent(document), encoding: .utf8).replacingOccurrences(of: "\r\n", with: "\n")
        let start = try #require(text.range(of: "```yaml\n"))
        let end = try #require(text.range(of: "\n```", range: start.upperBound..<text.endIndex))
        let group = try EditorTweakGroup.parse(String(text[start.upperBound..<end.lowerBound]))
        let scene = EditorSceneModel(
            scene: .init(id: "cave", name: "Cave"),
            entities: [EditorSceneEntity(id: "torch", name: "Torch", enabled: true, components: [EditorBuiltInComponentType.pointLight3D: [:]])]
        )
        for control in group.controls {
            let binding = EditorTweakResolver.resolve(control, in: scene)
            #expect(binding.targets == ["torch"], "\(document): \(control.id): \(binding.state)")
        }
    }
}
