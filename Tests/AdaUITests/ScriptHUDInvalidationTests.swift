@testable import AdaRender
@_spi(Internal) @testable import AdaUI
import Foundation
import Math
import Observation
import Synchronization
import Testing

@MainActor
@Suite(.serialized)
struct ScriptHUDInvalidationTests {
    @Test
    func changingCounterUpdatesOnlyItsLabel() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let data = UIScriptBindingData(values: [:], actions: [:])
        func publish(_ value: String) {
            data.synchronize(
                mappings: ["wave": UIScriptFieldBinding(script: "hud", field: "wave")],
                read: { _ in UIScriptFieldSnapshot(owner: ObjectIdentifier(data), value: .string(value)) },
                write: { _, _ in }
            )
        }
        publish("1")
        let document = UISceneDocument(root: .init(type: "FreeLayout", children: [
            .init(type: "Text", arguments: ["text": .init(binding: "wave")])
        ]))
        let session = try UISceneInstance(document: document, context: data.context)
        let container = UIContainerView(rootView: UISceneView(session: session))
        container.frame = Rect(x: 0, y: 0, width: 800, height: 600)
        container.layoutSubviews()
        let rebuilt = Atomic(false)
        _ = withObservationTracking {
            session.render()
        } onChange: {
            rebuilt.store(true, ordering: .relaxed)
        }
        let next = "Волна 123"
        publish(next)
        for _ in 0..<12 {
            await Task.yield()
            container.updateHierarchy(1.0 / 60)
        }
        func find(_ node: ViewNode) -> ViewNode? {
            if (node.content as? Text)?.plainText == next {
                return node
            }
            return node.transientEnvironmentChildren.lazy.compactMap(find).first
        }
        let text = try #require(find(container.viewTree.rootNode))
        #expect(text.frame.width > 20)
        let invalidated = rebuilt.load(ordering: .relaxed)
        #expect(!invalidated, "A single counter invalidated the entire HUD")

        data.synchronize(
            mappings: ["wave": UIScriptFieldBinding(script: "hud", field: "wave")],
            read: { _ in throw UIDiagnostic("Unavailable counter") },
            write: { _, _ in }
        )
        for _ in 0..<12 {
            await Task.yield()
            container.updateHierarchy(1.0 / 60)
        }
        #expect(find(container.viewTree.rootNode) != nil)
        publish("2")
        for _ in 0..<12 {
            await Task.yield()
            container.updateHierarchy(1.0 / 60)
        }
        #expect(find(container.viewTree.rootNode) == nil)
        #expect(data.context.scriptText("wave")?.lastText == "2")
    }
}
