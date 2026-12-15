@testable import AdaEditor
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaUI
import Testing

@MainActor @Suite("Node canvas geometry", .serialized) struct EditorNodeCanvasTests {
    init() {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World()))
        }
    }

    @Test func renderedCanvasPicksAndPansAfterZoomAndAncestorRelayout() async throws {
        let state = EditorNodeCanvasState()
        let interaction = EditorNodeCanvasInteraction()
        var selected: Set<String> = []
        var moves = 0
        interaction.select = { selected = $0 }
        interaction.move = { _ in moves += 1 }
        let container = UIContainerView(
            rootView: HStack(spacing: 0) {
                Color.clear.frame(width: 180)
                VStack(spacing: 0) {
                    Color.clear.frame(height: 72)
                    EditorNodeCanvas(items: [node], wires: [], selection: [], state: state, interaction: interaction)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
        container.frame = Rect(x: 0, y: 0, width: 1000, height: 700)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        for zoom in [Float(0.5), 1.3, 2] {
            state.zoom(by: zoom / state.zoom, around: .zero)
            state.setPan([70, 45])
            for _ in 0..<10 { await Task.yield(); container.update(1 / 60); container.layoutIfNeeded() }
            let frame = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.NodeCanvas")).absoluteFrame
            #expect(frame.minX == 180 && frame.minY == 72)
            let geometry = EditorNodeCanvasGeometry(nodes: [node], pan: state.pan, zoom: state.zoom)
            let bounds = geometry.bounds(node)
            let context = UIGraphicsContext()
            container.viewTree.rootNode.draw(with: context)
            let coversCanvas = context.getDrawCommands().contains { command in
                if case let .drawQuad(transform, _, color) = command {
                    return abs(transform.scale.x - frame.width) < 0.1
                        && abs(transform.scale.y - frame.height) < 0.1 && color == .white
                }
                return false
            }
            #expect(!coversCanvas)
            let headers = context.getDrawCommands().compactMap { command -> Transform3D? in
                if case let .drawQuad(transform, _, _) = command,
                    abs(transform.scale.x - 208 * zoom) < 0.1, abs(transform.scale.y - 34 * zoom) < 0.1 {
                    return transform
                }
                return nil
            }
            let header = try #require(headers.first)
            // Use the actually rendered header, not a second calculation of the picking geometry.
            let point = Point(header.origin.x, -header.origin.y)
            #expect(abs(point.x - frame.minX - bounds.midX) < 0.1)
            #expect(abs(point.y - frame.minY - bounds.minY - 17 * zoom) < 0.1)
            selected = []
            mouse(container, point, .left, .began)
            mouse(container, point, .left, .ended)
            #expect(selected == ["node"])
            let oldPan = state.pan
            let delta = Vector2(50, 30)
            // Middle drag starts over a node, so it must take priority over selection and moving nodes.
            mouse(container, point, .middle, .began)
            mouse(container, point + Point(50, 30), .middle, .changed)
            mouse(container, point + Point(50, 30), .middle, .ended)
            #expect(state.pan == oldPan + delta)
            #expect(selected == ["node"])
            #expect(moves == 0)
            container.frame.size.width -= 20
            container.bounds.size = container.frame.size
        }
    }

    private func mouse(_ view: UIView, _ point: Point, _ button: MouseButton, _ phase: MouseEvent.Phase) {
        view.onMouseEvent(.init(window: .empty, button: button, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
    }

    @Test func panningMovesDrawnCardsWithoutRebuildingOrLayingOutTheCanvas() async throws {
        let state = EditorNodeCanvasState()
        let interaction = EditorNodeCanvasInteraction()
        let container = UIContainerView(
            rootView: EditorNodeCanvas(items: [node], wires: [], selection: [], state: state, interaction: interaction)
        )
        container.frame = Rect(x: 0, y: 0, width: 960, height: 600)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()

        func headerCenter() throws -> Vector3 {
            let context = UIGraphicsContext()
            container.viewTree.rootNode.draw(with: context)
            return try #require(
                context.getDrawCommands().compactMap { command -> Vector3? in
                    guard case let .drawQuad(transform, _, _) = command,
                        transform.scale.x == 208, transform.scale.y == 34
                    else {
                        return nil
                    }
                    return transform.origin
                }.first
            )
        }

        let start = Point(400, 220)
        let end = Point(440, 245)
        mouse(container, start, .middle, .began)
        for _ in 0..<5 {
            await Task.yield()
            container.update(1 / 60)
            container.layoutIfNeeded()
        }
        let original = try headerCenter()
        mouse(container, end, .middle, .changed)
        var rebuilds = 0
        var layoutPasses = 0
        for _ in 0..<5 {
            await Task.yield()
            let counts = canvasLayoutWork(container)
            rebuilds += counts.rebuilds
            layoutPasses += counts.layoutPasses
        }

        #expect(rebuilds == 0)
        #expect(layoutPasses == 0)
        #expect(try headerCenter() == original + Vector3(40, -25, 0))
        mouse(container, end, .middle, .ended)
    }

    private func canvasLayoutWork<Content: View>(_ container: UIContainerView<Content>) -> UILayoutDebugCounters.Snapshot {
        let wasCounting = UILayoutDebugCounters.isEnabled
        UILayoutDebugCounters.isEnabled = true
        UILayoutDebugCounters.reset()
        defer {
            UILayoutDebugCounters.reset()
            UILayoutDebugCounters.isEnabled = wasCounting
        }
        container.update(1 / 60)
        container.layoutIfNeeded()
        return UILayoutDebugCounters.snapshot
    }

    @Test func nodeDragKeepsTheGridAndStationaryCardsCached() throws {
        var other = node
        other.id = "stationary"
        other.position = [440, 160]
        let wire = EditorNodeCanvasWire(
            source: .init(node: node.id, port: "value", isOutput: true),
            target: .init(node: other.id, port: "a", isOutput: false),
            type: "float"
        )
        let state = EditorNodeCanvasState()
        let interaction = EditorNodeCanvasInteraction()
        interaction.move = { state.setPreviewPositions($0) }
        let root = UIContainerView(
            rootView: EditorNodeCanvas(
                items: [node, other],
                wires: [wire],
                selection: [node.id],
                state: state,
                interaction: interaction
            )
        )
        root.frame = Rect(x: 0, y: 0, width: 960, height: 600)
        root.bounds.size = root.frame.size
        root.layoutIfNeeded()

        func capture() -> (grid: [UInt64]?, stationaryCard: [UInt64]?, wireStart: Float?) {
            let context = UIGraphicsContext()
            root.viewTree.rootNode.draw(with: context)
            var layers: [[UInt64]?] = []
            var grid: [UInt64]?
            var stationaryCard: [UInt64]?
            var wireStart: Float?
            let wireColor = EditorNodeCanvas.portColor(wire.type)
            for command in context.getDrawCommands() {
                switch command {
                case let .beginLayer(id, version, cacheable):
                    layers.append(cacheable ? [id, version] : nil)
                case .endLayer:
                    _ = layers.popLast()
                case let .drawLine(start, end, _, color):
                    if start.x == end.x, abs(start.y - end.y) == 600 {
                        grid = layers.last.flatMap { $0 }
                    }
                    if color == wireColor, wireStart == nil {
                        wireStart = start.x
                    }
                case let .drawQuad(transform, _, _):
                    if transform.scale.x == 208, transform.scale.y == 34, transform.origin.x > 500 {
                        stationaryCard = layers.last.flatMap { $0 }
                    }
                default: break
                }
            }
            return (grid, stationaryCard, wireStart)
        }

        let before = capture()
        mouse(root, Point(168, 117), .left, .began)
        mouse(root, Point(208, 137), .left, .changed)
        root.update(1 / 60)
        let after = capture()
        #expect(before.grid != nil)
        #expect(after.grid == before.grid)
        #expect(before.stationaryCard != nil)
        #expect(after.stationaryCard == before.stationaryCard)
        let beforeWire = try #require(before.wireStart)
        #expect(after.wireStart == beforeWire + 40)
        mouse(root, Point(208, 137), .left, .cancelled)
    }

    @Test func wireDrawingUsesTheSameLocalEndpointsAsPicking() throws {
        var context = UIGraphicsContext()
        context.translateBy(x: 10, y: -20)
        EditorNodeCanvas.drawWire(context: &context, start: [40, 60], end: [100, 200], color: .white)
        let lines = context.getDrawCommands().compactMap { command -> (Vector3, Vector3)? in
            if case let .drawLine(start, end, _, _) = command {
                return (start, end)
            }
            return nil
        }
        #expect(lines.count == 24)
        #expect(lines.first?.0 == [50, -80, 0])
        #expect(lines.last?.1 == [110, -220, 0])
    }

    @Test func renderedWireMeetsTheCardEdgeSocketsAfterWheelZoom() async throws {
        var source = node
        source.inputs = []
        var target = node
        target.id = "target"
        target.position = [400, 150]
        target.outputs = []
        let wire = EditorNodeCanvasWire(
            source: .init(node: source.id, port: "value", isOutput: true),
            target: .init(node: target.id, port: "a", isOutput: false),
            type: "float"
        )
        let state = EditorNodeCanvasState()
        let interaction = EditorNodeCanvasInteraction()
        var connected: EditorNodeCanvasWire?
        interaction.connect = { connected = .init(source: $0, target: $1, type: wire.type) }
        let container = UIContainerView(
            rootView: HStack(spacing: 0) {
                Color.clear.frame(width: 160)
                EditorNodeCanvas(items: [source, target], wires: [wire], selection: [], state: state, interaction: interaction)
            }
        )
        container.frame = Rect(x: 0, y: 0, width: 1500, height: 720)
        container.bounds.size = container.frame.size
        let pointer = Point(510, 225)
        for wheel: Float in [1, 3, -5] {
            container.layoutIfNeeded()
            let localPointer = Vector2(pointer.x - 160, pointer.y)
            let originalZoom = state.zoom
            let world = (localPointer - state.pan) / originalZoom
            container.onMouseEvent(
                .init(
                    window: .empty,
                    button: .scrollWheel,
                    scrollDelta: Point(0, wheel),
                    mousePosition: pointer,
                    phase: .changed,
                    modifierKeys: [],
                    time: 0
                )
            )
            #expect(wheel > 0 ? state.zoom > originalZoom : state.zoom < originalZoom)
            let scaledWorld: Vector2 = world * state.zoom
            let movedPointer: Vector2 = scaledWorld + state.pan
            let pointerOffset: Vector2 = movedPointer - localPointer
            #expect(pointerOffset.squaredLength < 0.01)
            _ = try renderedSockets(in: container, wireType: wire.type)
            for _ in 0..<10 {
                await Task.yield()
                container.update(1 / 60)
                container.layoutIfNeeded()
            }

            let (output, input) = try renderedSockets(in: container, wireType: wire.type)
            let geometry = EditorNodeCanvasGeometry(nodes: [source, target], pan: state.pan, zoom: state.zoom)
            #expect(abs(output.x - 160 - geometry.bounds(source).maxX) < 0.1)
            #expect(abs(input.x - 160 - geometry.bounds(target).minX) < 0.1)
            connected = nil
            mouse(container, Point(output.x, -output.y), .left, .began)
            mouse(container, Point(input.x, -input.y), .left, .changed)
            mouse(container, Point(input.x, -input.y), .left, .ended)
            #expect(connected == wire)
        }
    }

    private func renderedSockets<Content: View>(in container: UIContainerView<Content>, wireType: String) throws -> (Vector3, Vector3) {
        let context = UIGraphicsContext()
        container.viewTree.rootNode.draw(with: context)
        let color = EditorNodeCanvas.portColor(wireType)
        let commands = context.getDrawCommands()
        let circles = commands.compactMap { command -> Vector3? in
            guard case let .drawPath(_, transform, .fill(tint)) = command, tint == color else {
                return nil
            }
            let center = transform * Vector4(5, -5, 0, 1)
            return Vector3(center.x, center.y, center.z)
        }
        let segments = commands.compactMap { command -> (Vector3, Vector3)? in
            if case let .drawLine(start, end, _, tint) = command, tint == color {
                return (start, end)
            }
            return nil
        }
        let output = try #require(circles.min(by: { $0.x < $1.x }))
        let input = try #require(circles.max(by: { $0.x < $1.x }))
        let first = try #require(segments.first)
        let last = try #require(segments.last)
        let startOffset = (first.0 - output).length
        let endOffset = (last.1 - input).length
        #expect(startOffset < 0.1)
        #expect(endOffset < 0.1)
        return (output, input)
    }

    @Test func wireSnapsToTheNearestInputWhenZoomedOut() throws {
        var target = node
        target.id = "target"
        target.position = [400, 150]
        target.inputs.append(.init(id: "b", title: "B", type: "float"))
        let geometry = EditorNodeCanvasGeometry(nodes: [node, target], pan: [40, 20], zoom: 0.25)
        let source = EditorNodeCanvasEndpoint(node: node.id, port: "value", isOutput: true)
        let second = EditorNodeCanvasEndpoint(node: target.id, port: "b", isOutput: false)
        let start = try #require(geometry.port(source))
        let center = try #require(geometry.port(second))
        let nearSecond = center - Vector2(0, 1)
        let interaction = EditorNodeCanvasInteraction()
        var connected: EditorNodeCanvasEndpoint?
        interaction.connect = { _, input in connected = input }
        interaction.drag(from: start, to: nearSecond, geometry: geometry, wires: [], selection: [], state: .init())
        #expect(interaction.cursor == center)
        interaction.end(at: nearSecond, geometry: geometry)
        #expect(connected == second)
    }

    @Test func socketPickingPrefersTheFrontmostOverlappingCard() {
        var back = node
        back.id = "back"
        back.position = [305, 100]
        var front = node
        front.id = "front"
        front.position = [300, 100]
        let geometry = EditorNodeCanvasGeometry(nodes: [back, front], pan: .zero, zoom: 1)
        let visible = EditorNodeCanvasEndpoint(node: front.id, port: "a", isOutput: false)
        #expect(geometry.hitPort([303, 146], outputsOnly: false) == visible)
    }

    @Test func editableCanvasOmitsHiddenWiresButRetainsCrossings() {
        var left = node
        left.id = "left"
        left.position = [-700, 80]
        var right = node
        right.id = "right"
        right.position = [1_500, 80]
        var distant = node
        distant.id = "distant"
        distant.position = [2_000, 80]
        func wire(_ from: String, _ to: String) -> EditorNodeCanvasWire {
            .init(
                source: .init(node: from, port: "value", isOutput: true),
                target: .init(node: to, port: "a", isOutput: false),
                type: "float"
            )
        }
        let canvas = EditorNodeCanvas(
            items: [left, right, distant],
            wires: [wire("left", "right"), wire("right", "distant")],
            selection: [],
            state: EditorNodeCanvasState(),
            cullsOffscreenNodes: true
        )
        let root = UIContainerView(rootView: canvas)
        root.frame = Rect(x: 0, y: 0, width: 800, height: 600)
        root.bounds.size = root.frame.size
        root.layoutIfNeeded()
        let context = UIGraphicsContext()
        root.viewTree.rootNode.draw(with: context)
        let segments = context.getDrawCommands().filter { command in
            if case let .drawLine(_, _, _, color) = command {
                return color == EditorNodeCanvas.portColor("float")
            }
            return false
        }
        #expect(segments.count == 24)
    }

    @Test func escapeCancelsUntilNextMouseDown() {
        let state = EditorNodeCanvasState()
        let interaction = EditorNodeCanvasInteraction()
        let view = EditorNodeCanvasInputView(frame: Rect(x: 0, y: 0, width: 600, height: 300))
        let geometry = EditorNodeCanvasGeometry(nodes: [node], pan: state.pan, zoom: state.zoom)
        view.input = .init(geometry: geometry, wires: [], selection: [], state: state, interaction: interaction)
        var commits = 0
        var cancellations = 0
        interaction.commit = { commits += 1 }
        interaction.cancel = { cancellations += 1 }
        let start = geometry.bounds(node).origin + Point(30, 12)
        mouse(view, start, .left, .began)
        mouse(view, start + Point(40, 0), .left, .changed)
        interaction.abort()
        mouse(view, start + Point(60, 0), .left, .changed)
        mouse(view, start + Point(60, 0), .left, .ended)
        #expect(cancellations == 1)
        #expect(commits == 0)
        mouse(view, start, .left, .began)
        mouse(view, start + Point(60, 0), .left, .ended)
        #expect(commits == 1)
    }

    @Test func animationDragReusesDocumentLayoutUntilRelease() throws {
        let model = EditorAnimationGraphModel()
        model.graph = EditorAnimationGraphModel.defaultGraph(clip: "Walk")
        let pointer = model.canvasInteraction()
        let geometry = EditorNodeCanvasGeometry(nodes: model.canvasItems, pan: .zero, zoom: 1)
        let revision = model.layoutRevision
        let history = model.undoStack.count
        let start = Vector2(32, 12)
        let output = EditorNodeCanvasEndpoint(node: "Clip1", port: "pose", isOutput: true)
        let socket = try #require(geometry.port(output))
        for offset in [Float(60), 120, 180] {
            pointer.drag(from: start, to: start + [offset, 0], geometry: geometry, wires: model.canvasWires, selection: [], state: model.canvas)
        }
        #expect(model.layoutRevision == revision)
        #expect(model.canvas.currentGeometry(geometry).port(output) == model.canvas.pan + socket + [180, 0])
        pointer.abort()
        #expect(model.canvas.previewPositions.isEmpty)
        #expect(model.positions.isEmpty)
        #expect(model.undoStack.count == history)
        pointer.drag(from: start, to: start + [70, 0], geometry: geometry, wires: model.canvasWires, selection: [], state: model.canvas)
        pointer.end(at: start + [70, 0], geometry: geometry)
        #expect(model.positions["Clip1"] == [70, 0])
        #expect(model.canvas.previewPositions.isEmpty)
        #expect(model.undoStack.count == history + 1)
        model.undoCanvas()
        #expect(model.positions.isEmpty)
    }

    @Test func animationCanvasBoundsGestureHistory() {
        let model = EditorAnimationGraphModel()
        model.graph = EditorAnimationGraphModel.defaultGraph(clip: "Walk")
        model.undoStack.removeAll()
        for step in 1...105 {
            model.beginCanvasTransaction()
            model.positions["Clip1"] = [Float(step), 0]
            model.endCanvasTransaction()
        }
        #expect(model.undoStack.count == 100)
        model.beginCanvasTransaction()
        model.positions["Clip1"] = .zero
        model.cancelCanvasTransaction()
        #expect(model.positions["Clip1"] == Vector2(105, 0))
        model.undoCanvas()
        #expect(model.positions["Clip1"] == Vector2(104, 0))
        model.redoCanvas()
        #expect(model.positions["Clip1"] == Vector2(105, 0))
    }

    private var node: EditorNodeCanvasItem {
        .init(
            id: "node",
            title: "Node",
            position: [100, 80],
            inputs: [.init(id: "a", title: "A", type: "float")],
            outputs: [.init(id: "value", title: "Value", type: "float")]
        )
    }

    @Test func portsAndNodePickingShareTheDisplayedScaleAndPan() throws {
        let geometry = EditorNodeCanvasGeometry(nodes: [node], pan: [60, -20], zoom: 0.5)
        let endpoint = EditorNodeCanvasEndpoint(node: "node", port: "value", isOutput: true)
        let point = try #require(geometry.port(endpoint))
        #expect(geometry.hitPort(point) == endpoint)
        #expect(geometry.hitNode(geometry.screen([140, 100])) == "node")
        #expect(geometry.world(geometry.screen([140, 100])) == [140, 100])
        #expect(geometry.hitNode([-200, -200]) == nil)
    }

    @Test func zoomKeepsItsAnchorAndFitKeepsNodesOnScreen() {
        let state = EditorNodeCanvasState()
        let anchor = Vector2(320, 240)
        let before = (anchor - state.pan) / state.zoom
        state.zoom(by: 1.5, around: anchor)
        #expect(((anchor - state.pan) / state.zoom - before).squaredLength < 0.001)
        state.fit([node], in: Size(width: 640, height: 480))
        let geometry = EditorNodeCanvasGeometry(nodes: [node], pan: state.pan, zoom: state.zoom)
        let bounds = geometry.bounds(node)
        #expect(bounds.minX >= 0 && bounds.maxX <= 640)
        #expect(bounds.minY >= 0 && bounds.maxY <= 480)
        #expect(geometry.selected(in: bounds) == ["node"])
    }

    @Test func dragGroupsMovementIntoOneTransactionAndCancellationRestoresIt() {
        let state = EditorNodeCanvasState()
        let geometry = EditorNodeCanvasGeometry(nodes: [node], pan: .zero, zoom: 0.5)
        let interaction = EditorNodeCanvasInteraction()
        var begins = 0, commits = 0, cancels = 0
        var positions: [String: Vector2] = [:]
        interaction.begin = { begins += 1 }
        interaction.commit = { commits += 1 }
        interaction.cancel = { cancels += 1 }
        interaction.move = { positions = $0 }
        interaction.drag(from: [70, 45], to: [80, 55], geometry: geometry, wires: [], selection: [], state: state)
        interaction.drag(from: [70, 45], to: [90, 65], geometry: geometry, wires: [], selection: ["node"], state: state)
        #expect(positions["node"] == [140, 120])
        interaction.end(at: [90, 65], geometry: geometry)
        #expect(begins == 1 && commits == 1 && cancels == 0)
        interaction.drag(from: [70, 45], to: [80, 55], geometry: geometry, wires: [], selection: [], state: state)
        interaction.abort()
        #expect(begins == 2 && commits == 1 && cancels == 1)
    }

    @Test func wireCaptureUsesPortsAtCurrentZoomAndEmptyDropDoesNotConnect() throws {
        var other = node
        other.id = "other"
        other.position = [450, 100]
        let state = EditorNodeCanvasState()
        let geometry = EditorNodeCanvasGeometry(nodes: [node, other], pan: [30, -5], zoom: 0.75)
        let source = EditorNodeCanvasEndpoint(node: "node", port: "value", isOutput: true)
        let target = EditorNodeCanvasEndpoint(node: "other", port: "a", isOutput: false)
        let start = try #require(geometry.port(source)), end = try #require(geometry.port(target))
        let interaction = EditorNodeCanvasInteraction()
        var pairs: [EditorNodeCanvasWire] = []
        interaction.connect = { pairs.append(.init(source: $0, target: $1, type: "float")) }
        interaction.drag(from: start, to: end, geometry: geometry, wires: [], selection: [], state: state)
        interaction.end(at: end, geometry: geometry)
        #expect(pairs == [.init(source: source, target: target, type: "float")])
        interaction.drag(from: start, to: .zero, geometry: geometry, wires: [], selection: [], state: state)
        interaction.end(at: .zero, geometry: geometry)
        #expect(pairs.count == 1)
    }

    @Test func retainedCanvasRequestsAFrameForWireMotionAndRelease() throws {
        let interaction = EditorNodeCanvasInteraction()
        let state = EditorNodeCanvasState()
        let root = UIContainerView(rootView: EditorNodeCanvas(items: [node], wires: [], selection: [], state: state, interaction: interaction))
        root.frame = Rect(x: 0, y: 0, width: 800, height: 600)
        root.bounds.size = root.frame.size
        root.layoutIfNeeded()
        root.update(1 / 60)
        _ = root.consumeNeedsDisplay()
        let geometry = EditorNodeCanvasGeometry(nodes: [node], pan: state.pan, zoom: state.zoom)
        let source = try #require(geometry.port(.init(node: "node", port: "value", isOutput: true)))
        mouse(root, Point(source.x, source.y), .left, .began)
        root.update(1 / 60)
        #expect(root.consumeNeedsDisplay())
        mouse(root, Point(600, 300), .left, .changed)
        root.update(1 / 60)
        #expect(root.consumeNeedsDisplay())
        #expect(interaction.anchor != nil)
        mouse(root, Point(600, 300), .left, .ended)
        root.update(1 / 60)
        #expect(root.consumeNeedsDisplay())
        #expect(interaction.anchor == nil)
    }

    @Test func wiresCanBePickedAlongTheirRenderedCurveAtDifferentZooms() throws {
        var other = node
        other.id = "other"
        other.position = [500, 300]
        let wire = EditorNodeCanvasWire(source: .init(node: "node", port: "value", isOutput: true), target: .init(node: "other", port: "a", isOutput: false), type: "float")
        for zoom in [Float(0.25), 1, 2.5] {
            let geometry = EditorNodeCanvasGeometry(nodes: [node, other], pan: [60, 30], zoom: zoom)
            let start = try #require(geometry.port(wire.source)), end = try #require(geometry.port(wire.target))
            for t in [Float(0.25), 0.5, 0.75] {
                let point = EditorNodeCanvasGeometry.wirePoint(from: start, to: end, t: t)
                #expect(geometry.hitWire(point + Vector2(0, 4), wires: [wire]) == wire)
            }
            #expect(geometry.hitWire([-100, -100], wires: [wire]) == nil)
        }
    }
}
