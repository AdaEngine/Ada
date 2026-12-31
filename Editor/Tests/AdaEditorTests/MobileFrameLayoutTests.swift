@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaUI
import Math
import Testing

@MainActor
@Suite
struct MobileFrameLayoutTests {
    @Test
    func safeAreaChangesRelayoutTheContentWithoutRebuildingTheProjectLibrary() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "MobileLayout")))
        }
        let counter = LayoutCounter()
        let content = ProjectLibraryProbe(counter: counter)
            .mobileEditorSafeAreaContent(.bottom)
            .theme(.mobileStudio)
            .ignoresSafeArea([.horizontal, .bottom])
        let container = UIContainerView(rootView: content)
        container.userInterfaceIdiom = .phone
        func layout(_ size: Size, top: Float, side: Float, bottom: Float, keyboard: Float = 0) throws -> Rect {
            container.safeAreaInsets = EdgeInsets(top: top, leading: side, bottom: bottom, trailing: side)
            container.keyboardOccludedHeight = keyboard
            container.frame = Rect(origin: .zero, size: size)
            container.bounds.size = size
            container.setNeedsLayout()
            container.layoutIfNeeded()
            let view = try #require(container.viewTree.rootNode.findNodyByAccessibilityIdentifier("library"))
            return view.visualAbsoluteFrame()
        }
        let tall = Size(width: 402, height: 874)
        let wide = Size(width: 874, height: 402)
        let initial = try layout(tall, top: 62, side: 0, bottom: 34)
        #expect(initial == Rect(x: 0, y: 62, width: 402, height: 778))
        let initialBuilds = counter.builds
        #expect(try layout(wide, top: 0, side: 62, bottom: 21) == Rect(x: 0, y: 0, width: 874, height: 381))
        #expect(try layout(tall, top: 62, side: 0, bottom: 34, keyboard: 312).height == 500)
        #expect(try layout(tall, top: 62, side: 0, bottom: 34) == initial)
        #expect(counter.builds == initialBuilds, "Changes to safe area padding must not reconstruct the library")
    }
}

@MainActor
private final class LayoutCounter {
    var builds = 0
}

private struct ProjectLibraryProbe: View {
    let counter: LayoutCounter

    var body: some View {
        counter.builds += 1
        return Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("library")
    }
}
