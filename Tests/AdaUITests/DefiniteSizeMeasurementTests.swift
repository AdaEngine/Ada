@testable import AdaUI
import Math
import Testing

@MainActor
@Suite("Definite frame and scroll proposals")
struct DefiniteSizeMeasurementTests {
    @Test("A fixed frame measures its child only for placement")
    func fixedFrameDoesNotProbeContent() {
        let child = ProbeNode(content: EmptyView())
        let node = FrameViewNode(frameRule: .size(width: 140, height: 75, alignment: .topLeading), content: EmptyView(), contentNode: child)
        for width in 100...180 {
            #expect(node.sizeThatFits(.init(width: Float(width), height: nil)) == Size(width: 140, height: 75))
        }
        #expect(child.proposals.isEmpty)
        node.place(in: .zero, anchor: .topLeading, proposal: .unspecified)
        #expect(child.proposals.contains(.init(width: 140, height: 75)))
        #expect(child.frame == Rect(x: 0, y: 0, width: 140, height: 75))
    }

    @Test("A panel frame uses definite axes and still measures intrinsic and wrapping content")
    func flexibleFrameProbesOnlyForIntrinsicAxes() {
        let child = ProbeNode(content: EmptyView())
        let rule = FrameViewNode.Frame.constraints(
            minWidth: 0,
            idealWidth: nil,
            maxWidth: .infinity,
            minHeight: 0,
            idealHeight: nil,
            maxHeight: .infinity,
            alignment: .topLeading
        )
        let node = FrameViewNode(frameRule: rule, content: EmptyView(), contentNode: child)
        for width in 100...180 {
            #expect(node.sizeThatFits(.init(width: Float(width), height: 60)) == Size(width: Float(width), height: 60))
        }
        #expect(child.proposals.isEmpty)
        #expect(node.sizeThatFits(.init(width: 70, height: nil)) == Size(width: 70, height: 48))
        #expect(node.sizeThatFits(.init(width: 170, height: nil)) == Size(width: 170, height: 24))
        #expect(node.sizeThatFits(.unspecified) == Size(width: 120, height: 24))
        #expect(child.proposals.count == 3)
        for width in [Float(70), 170, 70] {
            node.place(in: .zero, anchor: .topLeading, proposal: .init(width: width, height: 60))
            #expect(child.frame == Rect(x: 0, y: 0, width: width, height: 60))
        }
    }

    @Test("A scroll viewport still measures an unspecified cross axis and lays out its full content")
    func scrollProbesOnlyForIntrinsicCrossAxis() {
        let recorder = Recorder()
        let node = ScrollViewNode(layout: ZStackLayout(anchor: .topLeading), content: { Probe(recorder: recorder) })
        node.axis = .vertical
        node.invalidateContent()
        recorder.calls = 0
        for width in 50...90 {
            #expect(node.sizeThatFits(.init(width: Float(width), height: 20)) == Size(width: Float(width), height: 20))
            #expect(node.sizeThatFits(.init(width: Float(width), height: nil)) == Size(width: Float(width), height: 0))
        }
        #expect(recorder.calls == 0)
        #expect(node.sizeThatFits(.init(width: nil, height: 20)) == Size(width: 120, height: 20))
        #expect(recorder.calls > 0)
        node.place(in: .zero, anchor: .topLeading, proposal: .init(width: 65, height: 20))
        #expect(node.nodes.first?.frame.size == Size(width: 65, height: 48))
        node.place(in: .zero, anchor: .topLeading, proposal: .init(width: 140, height: 20))
        #expect(node.nodes.first?.frame.size == Size(width: 140, height: 24))
    }
}

@MainActor
private final class Recorder {
    var calls = 0
}

private struct Probe: View, ViewNodeBuilder {
    let recorder: Recorder
    var body: Never { fatalError("The test constructs a view node directly") }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        let node = ProbeNode(content: self)
        node.recorder = recorder
        node.updateEnvironment(context.environment)
        return node
    }
}

private final class ProbeNode: ViewNode {
    var proposals: [ProposedViewSize] = []
    var recorder: Recorder?

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        recorder?.calls += 1
        proposals.append(proposal)
        let width = proposal.width ?? 120
        return Size(width: width, height: proposal.height ?? (width < 100 ? 48 : 24))
    }
}
