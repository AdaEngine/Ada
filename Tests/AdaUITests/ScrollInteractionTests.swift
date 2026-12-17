import AdaInput
@testable import AdaPlatform
@testable import AdaUI
import AdaUtils
import Math
import Testing

@MainActor
@Suite(.serialized)
struct ScrollInteractionTests {
    init() async throws {
        try Application.prepareForTest()
    }

    @Test
    func visibleThumbsDragToBothEnds() throws {
        let tester = ViewTester {
            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                Text("Scrollable content").frame(width: 900, height: 800)
            }.accessibilityIdentifier("Scroll")
        }.setSize(Size(width: 240, height: 160)).performLayout()
        let scroll = try #require(tester.findNodeByAccessibilityIdentifier("Scroll") as? ScrollViewNode)
        let vertical = try #require(scroll.scrollIndicatorRects.first)
        let horizontal = try #require(scroll.scrollIndicatorRects.last)
        let down = Point(vertical.midX, vertical.midY)
        let right = Point(horizontal.midX, horizontal.midY)
        let endY = Point(230, 200)
        let endX = Point(280, 150)

        tester.sendMouseEvent(at: down, phase: .began)
        tester.sendMouseEvent(at: endY, phase: .changed)
        tester.sendMouseEvent(at: endY, phase: .ended)
        #expect(scroll.contentOffset == Point(0, 640))

        tester.sendMouseEvent(at: right, phase: .began)
        tester.sendMouseEvent(at: endX, phase: .changed)
        tester.sendMouseEvent(at: endX, phase: .ended)
        #expect(scroll.contentOffset == Point(660, 640))

        let bottom = try #require(scroll.scrollIndicatorRects.first)
        let up = Point(bottom.midX, bottom.midY)
        tester.sendMouseEvent(at: up, phase: .began)
        tester.sendMouseEvent(at: Point(up.x, -20), phase: .ended)
        #expect(scroll.contentOffset == Point(660, 0))
    }

    @Test
    func wheelReachesNestedViewportThenItsParent() throws {
        let tester = ViewTester {
            ScrollView {
                VStack(spacing: 0) {
                    ScrollView {
                        Text("Nested content").frame(width: 240, height: 180)
                    }
                    .accessibilityIdentifier("Inner")
                    .frame(height: 80)
                    Color.clear.frame(width: 240, height: 600)
                }
            }.accessibilityIdentifier("Outer")
        }.setSize(Size(width: 240, height: 160)).performLayout()
        let outer = try #require(tester.findNodeByAccessibilityIdentifier("Outer") as? ScrollViewNode)
        let inner = try #require(tester.findNodeByAccessibilityIdentifier("Inner") as? ScrollViewNode)
        let point = Point(30, 30)
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .changed, scrollDelta: Point(0, -0.5))
        #expect(inner.contentOffset.y == 50)
        #expect(outer.contentOffset.y == 0)
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .changed, scrollDelta: Point(0, -0.5))
        #expect(inner.contentOffset.y == 100)
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .changed, scrollDelta: Point(0, -0.5))
        #expect(outer.contentOffset.y == 50)

        let visibleInnerEdge = Point(30, 10)
        tester.sendMouseEvent(at: visibleInnerEdge, button: .scrollWheel, phase: .began, scrollDelta: Point(0, -0.5))
        tester.sendMouseEvent(at: visibleInnerEdge, button: .scrollWheel, phase: .ended)
        #expect(inner.contentOffset.y == 100)
        #expect(outer.contentOffset.y == 100)
    }

    @Test
    func reversingDiscreteWheelAtEndMovesImmediately() throws {
        let tester = ViewTester {
            ScrollView {
                Color.clear.frame(width: 200, height: 380)
            }.accessibilityIdentifier("Scroll")
        }.setSize(Size(width: 200, height: 180)).performLayout()
        let scroll = try #require(tester.findNodeByAccessibilityIdentifier("Scroll") as? ScrollViewNode)
        let point = Point(40, 40)
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .changed, scrollDelta: Point(0, -6))
        #expect(scroll.contentOffset.y == 200)
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .changed, scrollDelta: Point(0, 1))
        #expect(scroll.contentOffset.y == 100)
    }

    @Test
    func lateLazyMeasurementsExtendTheWheelRange() throws {
        let tester = ViewTester {
            ScrollView {
                LazyVStack(Array(0..<90), id: \.self, spacing: 0, estimatedRowHeight: 20) { index in
                    Color.clear.frame(width: 200, height: index < 36 ? 20 : 54)
                        .accessibilityIdentifier("Row.\(index)")
                }
            }.accessibilityIdentifier("Scroll")
        }.setSize(Size(width: 200, height: 160)).performLayout()
        let scroll = try #require(tester.findNodeByAccessibilityIdentifier("Scroll") as? ScrollViewNode)
        for _ in 0..<90 {
            tester.sendMouseEvent(at: Point(40, 40), button: .scrollWheel, phase: .changed, scrollDelta: Point(0, -1))
            tester.advanceFrame(deltaTime: 0.06)
            tester.performLayout()
        }
        let last = try #require(tester.findNodeByAccessibilityIdentifier("Row.89"))
        #expect(last.visualAbsoluteFrame().maxY <= scroll.visualAbsoluteFrame().maxY + 1)
    }

    @Test
    func phasedWheelChoosesAxisAfterZeroDeltaBegin() throws {
        let tester = ViewTester {
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ScrollView(.vertical) {
                        Color.clear.frame(width: 120, height: 800)
                    }
                    .accessibilityIdentifier("Inner")
                    .frame(width: 120, height: 160)
                    Color.clear.frame(width: 800, height: 160)
                }
            }.accessibilityIdentifier("Outer")
        }.setSize(Size(width: 240, height: 160)).performLayout()
        let outer = try #require(tester.findNodeByAccessibilityIdentifier("Outer") as? ScrollViewNode)
        let inner = try #require(tester.findNodeByAccessibilityIdentifier("Inner") as? ScrollViewNode)
        let point = Point(30, 30)
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .began)
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .changed, scrollDelta: Point(-1, 0))
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .ended)
        #expect(outer.contentOffset.x == 100)
        #expect(inner.contentOffset == .zero)
    }

    @Test
    func deactivatingCapturedThumbLetsWheelScroll() throws {
        let tester = ViewTester {
            ScrollView(showsIndicators: true) {
                Color.clear.frame(width: 200, height: 700)
            }.accessibilityIdentifier("Scroll")
        }.setSize(Size(width: 200, height: 180)).performLayout()
        let scroll = try #require(tester.findNodeByAccessibilityIdentifier("Scroll") as? ScrollViewNode)
        let thumb = try #require(scroll.scrollIndicatorRects.first)
        tester.sendMouseEvent(at: Point(thumb.midX, thumb.midY), phase: .began)
        #expect(tester.containerView.deactivateInput(in: scroll))

        tester.sendMouseEvent(at: Point(40, 40), button: .scrollWheel, phase: .changed, scrollDelta: Point(0, -1))
        #expect(scroll.contentOffset.y == 100)
    }

    @Test
    func deactivatingPhasedWheelCancelsOverscroll() throws {
        let tester = ViewTester {
            ScrollView {
                Color.clear.frame(width: 200, height: 700)
            }.accessibilityIdentifier("Scroll")
        }.setSize(Size(width: 200, height: 180)).performLayout()
        let scroll = try #require(tester.findNodeByAccessibilityIdentifier("Scroll") as? ScrollViewNode)
        let point = Point(40, 40)
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .began)
        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .changed, scrollDelta: Point(0, 3))
        #expect(scroll.contentOffset.y < 0)
        #expect(tester.containerView.deactivateInput(in: scroll))

        tester.sendMouseEvent(at: point, button: .scrollWheel, phase: .changed, scrollDelta: Point(0, -1))
        #expect(scroll.contentOffset.y == 100)
    }

    @Test
    func shortViewportHasDraggableThumb() throws {
        let tester = ViewTester {
            ScrollView(showsIndicators: true) {
                Color.clear.frame(width: 200, height: 600)
            }.accessibilityIdentifier("Scroll")
        }.setSize(Size(width: 200, height: 28)).performLayout()
        let scroll = try #require(tester.findNodeByAccessibilityIdentifier("Scroll") as? ScrollViewNode)
        let thumb = try #require(scroll.scrollIndicatorRects.first)
        tester.sendMouseEvent(at: Point(thumb.midX, thumb.midY), phase: .began)
        tester.sendMouseEvent(at: Point(thumb.midX, 40), phase: .ended)
        #expect(scroll.contentOffset.y == 572)
    }
}
