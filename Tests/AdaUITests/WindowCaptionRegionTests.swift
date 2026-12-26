@testable import AdaPlatform
@testable import AdaUI
import AdaUtils
import Math
import Testing

@MainActor
@Suite("Window caption input regions")
struct WindowCaptionRegionTests {
    init() async throws { try Application.prepareForTest() }

    @Test("Caption controls retain their native hit regions")
    func captionControls() throws {
        let tester = ViewTester {
            VStack(spacing: 0) {
                WindowCaptionControls()
                    .environment(\.windowCaption, WindowCaptionPresentation(isVisible: true))
                    .frame(height: 32)
                Button("Body control") {}.frame(height: 100)
            }.frame(width: 640, height: 400, alignment: .topLeading)
        }.setSize(Size(width: 640, height: 400)).performLayout()
        let window = UIWindow(configuration: .init())
        window.addSubview(tester.containerView)
        tester.performLayout()
        let caption = tester.containerView.windowCaptionInputRegions(height: 32, window: window)
        let maximize = try #require(tester.findNodeByAccessibilityIdentifier("AdaUI.Caption.Maximize"))
        let frame = maximize.visualAbsoluteFrame()
        #expect(caption.maximizeButton == frame)
        #expect(caption.regions.contains { $0.contains(point: Point(x: frame.midX, y: frame.midY)) })
        #expect(caption.regions.allSatisfy { $0.minY < 32 && $0.maxY > 0 })
    }

    @Test("Overflowing controls are found unless an ancestor clips them", arguments: [false, true])
    func overflowingControl(isClipped: Bool) {
        let tester = ViewTester {
            VStack(spacing: 0) {
                Color.clear.frame(height: 100)
                overflow(clipped: isClipped)
            }.frame(width: 640, height: 400, alignment: .topLeading)
        }.setSize(Size(width: 640, height: 400)).performLayout()
        let window = UIWindow(configuration: .init())
        window.addSubview(tester.containerView)
        tester.performLayout()
        let caption = tester.containerView.windowCaptionInputRegions(height: 32, window: window)
        #expect(caption.regions.isEmpty == isClipped)
    }

    @Test("Horizontal motion skips the body until a child moves into the caption")
    func horizontalMotion() throws {
        let tester = ViewTester { VStack { Color.clear } }
        let window = UIWindow(configuration: .init())
        window.addSubview(tester.containerView)
        tester.performLayout()
        let root = tester.containerView.viewTree.rootNode
        let stack = try #require(root.uiCollectNodes { $0 is ViewContainerNode }.first as? ViewContainerNode)
        let controls = (0..<64).map { _ in CaptionProbe(content: Color.clear) }
        let panel = ViewContainerNode(content: Color.clear, nodes: controls)
        panel.parent = stack
        stack.nodes.append(panel)
        let size = Size(width: 80, height: 24)
        func move(_ node: ViewNode, x: Float, y: Float) {
            node.place(in: Point(x: x, y: y), anchor: .topLeading, proposal: .init(size), measuredSize: size)
        }
        func regions() -> [Rect] {
            tester.containerView.windowCaptionInputRegions(height: 32, window: window).regions
        }

        move(panel, x: 10, y: 100)
        #expect(regions().isEmpty)
        let visits = controls.reduce(0) { $0 + $1.visits }
        move(panel, x: 90, y: 100)
        #expect(regions().isEmpty)
        #expect(controls.reduce(0) { $0 + $1.visits } == visits)

        move(controls[0], x: 0, y: -100)
        #expect(regions() == [Rect(x: 90, y: 0, width: 80, height: 24)])
        move(controls[0], x: 0, y: 0)
        #expect(regions().isEmpty)
        let extra = CaptionProbe(content: Color.clear)
        move(extra, x: 5, y: -94)
        extra.parent = panel
        panel.nodes.append(extra)
        #expect(regions() == [Rect(x: 95, y: 6, width: 80, height: 24)])
    }

    @ViewBuilder
    private func overflow(clipped: Bool) -> some View {
        if clipped {
            ScrollView {
                Button("Header") {}.frame(width: 100, height: 24).offset(y: -100)
            }.frame(width: 100, height: 24)
        } else {
            Button("Header") {}.frame(width: 100, height: 24).offset(y: -100)
        }
    }
}

private final class CaptionProbe: ViewNode, WindowDragBlockingNode {
    var visits = 0

    override var isClipping: Bool {
        visits += 1
        return false
    }
}
