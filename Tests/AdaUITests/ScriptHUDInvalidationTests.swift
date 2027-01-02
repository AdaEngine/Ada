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
    func numericHUDGeometryUpdatesWithoutRebuildingTheScene() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let data = UIScriptBindingData(values: [:], actions: [:])
        func publish(width: Double, x: Double) {
            data.synchronize(
                mappings: [
                    "width": UIScriptFieldBinding(script: "hud", field: "width"),
                    "x": UIScriptFieldBinding(script: "hud", field: "x")
                ],
                read: { mapping in
                    UIScriptFieldSnapshot(owner: ObjectIdentifier(data), value: .number(mapping.field == "width" ? width : x))
                },
                write: { _, _ in }
            )
        }
        publish(width: 40, x: 0)
        let document = UISceneDocument(root: .init(type: "FreeLayout", children: [
            .init(id: "bar", type: "Rectangle", modifiers: [
                .init(type: "frame", arguments: ["width": .init(binding: "width"), "height": .init(value: .number(12))]),
                .init(type: "offset", arguments: ["x": .init(binding: "x")])
            ])
        ]))
        // The game host extends the built-in catalog with its script view.
        let catalog = try UICatalog.standard.adding(views: [
            .init(signature: .init(id: "ExtraView", name: "ExtraView")) { _ in AnyView(EmptyView()) }
        ])
        let session = try UISceneInstance(document: document, context: data.context, catalog: catalog)
        let container = UIContainerView(rootView: UISceneView(session: session))
        container.frame = Rect(x: 0, y: 0, width: 800, height: 600)
        container.layoutSubviews()
        func find(_ nodes: [UINodeSnapshot]) -> UINodeSnapshot? {
            for node in nodes {
                if node.sceneNodeID == "bar" {
                    return node
                }
                if let child = find(node.children) {
                    return child
                }
            }
            return nil
        }
        let before = try #require(find(container.uiTreeRoots())).absoluteFrame
        let revision = data.context.revision
        let rebuilt = Atomic(false)
        _ = withObservationTracking {
            session.render()
        } onChange: {
            rebuilt.store(true, ordering: .relaxed)
        }
        publish(width: 80, x: 15)
        for _ in 0..<12 {
            await Task.yield()
            container.updateHierarchy(1.0 / 60)
        }
        container.layoutSubviews()
        let after = try #require(find(container.uiTreeRoots())).absoluteFrame
        #expect(before.width == 40)
        #expect(after.width == 80)
        func offset(_ node: ViewNode) -> OffsetViewNodeModifier? {
            if let node = node as? OffsetViewNodeModifier {
                return node
            }
            return node.transientEnvironmentChildren.lazy.compactMap(offset).first
        }
        let first = try #require(offset(container.viewTree.rootNode))
        let initialX = first.frame.minX
        #expect(first.offsetByX == 15)
        publish(width: 80, x: 30)
        for _ in 0..<12 {
            await Task.yield()
            container.updateHierarchy(1.0 / 60)
        }
        container.layoutSubviews()
        let moved = try #require(offset(container.viewTree.rootNode))
        #expect(moved.offsetByX == 30)
        #expect(moved.frame.minX == initialX + 15)
        #expect(moved.frame.width == 80)
        #expect(data.context.revision > revision)
        let fullRebuild = rebuilt.load(ordering: .relaxed)
        #expect(!fullRebuild, "A numeric HUD modifier invalidated the entire scene")
    }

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
