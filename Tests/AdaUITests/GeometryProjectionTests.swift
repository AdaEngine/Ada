@testable import AdaPlatform
@_spi(Internal) @testable import AdaUI
import AdaUtils
import Math
import Observation
import Testing

@MainActor
@Suite("Geometry-dependent layout")
struct GeometryProjectionTests {
    init() async throws {
        try Application.prepareForTest()
    }

    @Observable
    final class ProbeState {
        @ObservationIgnored var builds = 0
        var flagged = false

        func identifier(compact: Bool) -> String {
            builds += 1
            if flagged {
                return "alert"
            }
            return compact ? "compact" : "full"
        }
    }

    @Test("A window receives one damage rectangle for a branch full of resized rows")
    func coalescesPlacementDamage() throws {
        let window = UIWindow(frame: Rect(x: 0, y: 0, width: 420, height: 240))
        let container = UIContainerView(rootView: VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { _ in
                Color.blue.frame(maxWidth: .infinity).frame(height: 4)
            }
        })
        container.frame = window.bounds
        window.addSubview(container)
        window.layoutIfNeeded()
        let root = container.viewTree.rootNode.contentNode
        func place(_ x: Float, width: Float) {
            root.place(in: Point(x, 12), anchor: .zero, proposal: .init(width: width, height: 96))
        }
        place(16, width: 210)
        _ = window.consumeDirtyRect()
        let enabled = UILayoutDebugCounters.isEnabled
        UILayoutDebugCounters.isEnabled = true
        defer { UILayoutDebugCounters.isEnabled = enabled }
        UILayoutDebugCounters.reset()
        place(30, width: 320)
        let cost = UILayoutDebugCounters.snapshot
        let area = try #require(window.consumeDirtyRect())
        #expect(cost.layoutPasses >= 24)
        #expect(cost.displayInvalidations == 1)
        #expect(area.minX <= 16 && area.maxX >= 350)
        #expect(area.minY <= 12 && area.maxY >= 108)
        UILayoutDebugCounters.reset()
        place(30, width: 320)
        #expect(UILayoutDebugCounters.snapshot.layoutPasses == 0)
        #expect(window.consumeDirtyRect() == nil)
    }

    @Test("Retained geometry content receives resized bounds and follows state and width transitions")
    func preservesContentInWidthClass() async throws {
        let state = ProbeState()
        let tester = ViewTester {
            GeometryReader(projecting: { $0.width < 540 }) { compact in
                Color.clear
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .accessibilityIdentifier(state.identifier(compact: compact))
            }
        }
        .setSize(Size(width: 612, height: 72))
        .performLayout()

        let original = try #require(tester.findNodeByAccessibilityIdentifier("full"))
        let builds = state.builds
        for width in stride(from: 608, through: 540, by: -4) {
            // ViewTester.setSize explicitly invalidates the root builder. A
            // divider only places the mounted subtree with a new proposal.
            tester.containerView.frame.size = Size(width: Float(width), height: 94)
            tester.performLayout()
        }
        #expect(state.builds == builds)
        #expect(tester.findNodeByAccessibilityIdentifier("full") === original)
        #expect(original.frame.size == Size(width: 540, height: 94))

        tester.invalidateContent().performLayout()
        #expect(state.builds > builds)

        tester.containerView.frame.size = Size(width: 539, height: 75)
        tester.performLayout()
        #expect(tester.findNodeByAccessibilityIdentifier("compact") != nil)
        #expect(tester.findNodeByAccessibilityIdentifier("full") == nil)
        state.flagged = true
        for _ in 0..<4 { await Task.yield() }
        tester.performLayout()
        #expect(tester.findNodeByAccessibilityIdentifier("alert") != nil)
    }
}
