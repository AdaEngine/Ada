#if os(Windows) || os(macOS)
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Testing

@testable import AdaEditor

@Suite("Graphics preferences", .serialized)
@MainActor
struct EditorGraphicsPreferenceTests {
    @Test("Apply persists the target across modes, and closing discards a draft")
    func preferences() throws {
        let suite = "SceneQuality." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func open() -> EditorSettingsWindowViewModel {
            EditorSettingsWindowViewModel(
                editorViewModel: nil, selectedSection: .general,
                selectedPage: EditorSettingsPage.graphics, buildExportDefaults: defaults
            )
        }
        let draft = open()
        #expect(draft.showsGraphics)
        #expect(draft.graphics == SceneViewQuality())
        draft.graphics.target = 90
        #expect(open().graphics.target == 60)
        draft.applyGraphics()
        let next = open()
        #expect(next.graphics == SceneViewQuality(target: 90))
        next.graphics.mode = .cinematic
        next.applyGraphics()
        #expect(open().graphics == SceneViewQuality(mode: .cinematic, target: 90))
        defaults.set(70, forKey: "AdaStudio.sceneTargetFPS")
        #expect(open().graphics.target == 60)
    }

    @Test("Both dropdowns remain accessible when settings are resized", arguments: [Float(720), Float(1100)])
    func controls(width: Float) async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "GraphicsSettings")))
        }
        let model = EditorSettingsWindowViewModel(editorViewModel: nil, selectedSection: .general)
        let container = UIContainerView(rootView: EditorSettingsWindowView(viewModel: model).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: width, height: 720)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Settings.Page.GRAPHICS"))
        for _ in 0..<10 {
            await Task.yield()
            container.update(1 / 60)
            container.layoutIfNeeded()
        }
        #expect(model.showsGraphics)
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Graphics.Mode"))
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Graphics.Target"))
    }
}
#endif
