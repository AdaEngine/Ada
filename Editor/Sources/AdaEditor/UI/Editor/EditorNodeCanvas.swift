@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI

/// Drawing and geometry have no dependency on a shader/animation document schema.
struct EditorNodeCanvas: View {
    let items: [EditorNodeCanvasItem]
    let wires: [EditorNodeCanvasWire]
    let selection: Set<String>
    let state: EditorNodeCanvasState
    var revision: UInt64 = 0
    var interaction: EditorNodeCanvasInteraction?
    var decorations: [EditorNodeCanvasDecoration] = []
    var onKeyEvent: (KeyEvent) -> Void = { _ in }
    var viewportSizeChanged: (Size) -> Void = { _ in }
    var selectedWire: EditorNodeCanvasWire?
    // Large editable graphs cull cards. The fixed rig graph retains its four cards through a drag.
    var cullsOffscreenNodes = false
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { proxy in
            let index = state.index(items: items, wires: wires, selection: selection)
            let preview = cullsOffscreenNodes ? state.previewPositions : [:]
            let geometry = index.geometry.withViewport(pan: cullsOffscreenNodes ? state.pan : .zero, zoom: state.zoom, previewPositions: preview)
            let area = visibleArea(size: proxy.size, geometry: geometry)
            let visible = cullsOffscreenNodes ? index.visibleCards(in: area, preview: preview) : geometry.nodes
            let candidates = cullsOffscreenNodes ? index.candidateWires(in: area, preview: preview) : wires
            ZStack(anchor: .topLeading) {
                RectangleShape().fill(theme.editorColors.background)
                ForEach(cullsOffscreenNodes ? decorations.filter { $0.bounds.intersects(area) } : decorations) { item in
                    let point = geometry.screen([item.bounds.minX, item.bounds.minY])
                    VStack(alignment: .leading) {
                        Text(verbatim: item.title).font(.system(size: 12, weight: .semibold)).lineLimit(item.isNote ? 5 : 1).foregroundColor(theme.editorColors.text).padding(
                            8
                        )
                        Spacer(minLength: 0)
                    }.frame(width: item.bounds.width, height: item.bounds.height, alignment: .topLeading).background(
                        RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.blue.opacity(item.isNote ? 0.16 : 0.06))
                    ).overlay { RoundedRectangleShape(cornerRadius: 6).stroke(theme.editorColors.blue.opacity(0.35), lineWidth: 1) }.scaleEffect(
                        [state.zoom, state.zoom],
                        anchor: .topLeading
                    ).offset(x: point.x, y: point.y).allowsHitTesting(false)
                }
                if !cullsOffscreenNodes {
                    // Node drags do not move the grid. Give it its own retained geometry.
                    Canvas(drawingRevision: { state.viewportRevision }) { context, size in
                        drawGrid(context: &context, size: size, pan: state.pan, zoom: geometry.zoom)
                    }
                }
                Canvas(drawingRevision: { revision &+ state.revision &+ (interaction?.revision ?? 0) }) { context, size in
                    // The cards retain their mounted scale until the next layout.
                    let geometry = cullsOffscreenNodes ? geometry : state.currentGeometry(geometry, zoom: geometry.zoom)
                    if cullsOffscreenNodes {
                        drawGrid(context: &context, size: size, pan: geometry.pan, zoom: geometry.zoom)
                    }
                    for wire in candidates {
                        if let start = geometry.port(wire.source), let end = geometry.port(wire.target) {
                            let bounds = EditorNodeCanvasGeometry.wireBounds(from: start, to: end)
                            if bounds.maxX >= -20, bounds.minX <= size.width + 20, bounds.maxY >= -20, bounds.minY <= size.height + 20 {
                                Self.drawWire(
                                    context: &context,
                                    start: start,
                                    end: end,
                                    color: wire == selectedWire ? theme.editorColors.blue : Self.portColor(wire.type),
                                    lineWidth: wire == selectedWire ? 4 : 2
                                )
                            }
                        }
                    }
                    if let interaction, let anchor = interaction.anchor, let point = geometry.port(anchor) {
                        Self.drawWire(
                            context: &context,
                            start: anchor.isOutput ? point : interaction.cursor,
                            end: anchor.isOutput ? interaction.cursor : point,
                            color: theme.editorColors.blue
                        )
                    }
                    if let rect = interaction?.marquee { context.drawRect(rect, color: theme.editorColors.blue.opacity(0.18)) }
                }
                ForEach(visible) { item in
                    let bounds = geometry.bounds(item)
                    let positionedCard = cardContent(item)
                        .scaleEffect([geometry.zoom, geometry.zoom], anchor: .topLeading)
                        .offset(x: bounds.minX, y: bounds.minY)
                        .allowsHitTesting(false)
                    if cullsOffscreenNodes {
                        positionedCard
                    } else {
                        positionedCard.drawingOffset {
                            let rendered = state.currentGeometry(geometry, zoom: geometry.zoom).bounds(item)
                            return Point(rendered.minX - bounds.minX, rendered.minY - bounds.minY)
                        }
                    }
                }
                EditorNodeCanvasInput(
                    geometry: geometry,
                    wires: wires,
                    selection: selection,
                    state: state,
                    interaction: interaction
                )
            }.frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading).mask(RectangleShape()).accessibilityIdentifier("AdaEditor.NodeCanvas")
                .onFocusedKeyEvent(onKeyEvent)
                .onAppear { viewportSizeChanged(proxy.size) }
                .onChange(of: proxy.size) { _, size in viewportSizeChanged(size) }
        }
    }

    private func visibleArea(size: Size, geometry: EditorNodeCanvasGeometry) -> Rect {
        let origin = geometry.world([-80, -80])
        return Rect(x: origin.x, y: origin.y, width: (size.width + 160) / geometry.zoom, height: (size.height + 160) / geometry.zoom)
    }

    @ViewBuilder private func cardContent(_ item: EditorNodeCanvasItem) -> some View {
        if cullsOffscreenNodes {
            card(item)
        } else {
            // Record card geometry separately so dragging one card can reuse the others.
            card(item).drawingGroup()
        }
    }

    private func card(_ item: EditorNodeCanvasItem) -> some View {
        let selected = selection.contains(item.id)
        let borderWidth: Float = selected ? 2 : 1
        let borderColor = item.hasError ? Color.red : selected ? theme.editorColors.blue : theme.editorColors.border
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).foregroundColor(theme.editorColors.text).padding(.horizontal, 10).frame(
                width: EditorNodeCanvasGeometry.nodeWidth,
                height: EditorNodeCanvasGeometry.headerHeight,
                alignment: .leading
            ).background(theme.editorColors.blue.opacity(0.13))
            ForEach(0..<max(1, max(item.inputs.count, item.outputs.count)), id: \.self) { row in
                HStack(spacing: 5) {
                    if item.inputs.indices.contains(row) { portLabel(item.inputs[row]) }
                    Spacer(minLength: 4)
                    if item.outputs.indices.contains(row) { portLabel(item.outputs[row]) }
                }.padding(.horizontal, 12).frame(height: EditorNodeCanvasGeometry.portRowHeight)
            }
            if let subtitle = item.subtitle {
                Text(verbatim: subtitle).font(.system(size: 10)).foregroundColor(theme.editorColors.muted).padding(.horizontal, 10).frame(height: 18).lineLimit(1)
            }
            Spacer(minLength: 0)
        }.frame(width: EditorNodeCanvasGeometry.nodeWidth, height: item.height, alignment: .topLeading).background {
            // Keep the border in the same fill pass as the sockets so it cannot cut through them.
            ZStack {
                RoundedRectangleShape(cornerRadius: 7).fill(borderColor)
                RoundedRectangleShape(cornerRadius: 7 - borderWidth).fill(theme.editorColors.surfaceElevated).padding(borderWidth)
            }
        }.overlay(anchor: .topLeading) {
            ZStack(anchor: .topLeading) {
                sockets(item.inputs, isOutput: false)
                sockets(item.outputs, isOutput: true)
            }.frame(width: EditorNodeCanvasGeometry.nodeWidth, height: item.height, alignment: .topLeading)
        }.accessibilityIdentifier("AdaEditor.NodeCanvas.Node.\(item.id)")
    }

    private func portLabel(_ port: EditorNodeCanvasPort) -> some View {
        Text(verbatim: port.title).font(.system(size: 10)).foregroundColor(theme.editorColors.text).lineLimit(1)
    }

    private func sockets(_ ports: [EditorNodeCanvasPort], isOutput: Bool) -> some View {
        ForEach(Array(ports.enumerated()), id: \.element.id) { row, port in
            let center = EditorNodeCanvasGeometry.socketOffset(row: row, isOutput: isOutput)
            let diameter = EditorNodeCanvasGeometry.socketDiameter
            CircleShape().fill(Self.portColor(port.type)).frame(width: diameter, height: diameter)
                .offset(x: center.x - diameter * 0.5, y: center.y - diameter * 0.5)
        }
    }

    private func drawGrid(context: inout UIGraphicsContext, size: Size, pan: Vector2, zoom: Float) {
        let step = 24 * zoom
        guard size.width.isFinite, size.height.isFinite, step > 0 else {
            return
        }
        let color = theme.editorColors.border.opacity(0.25)
        var x = pan.x.truncatingRemainder(dividingBy: step)
        while x < size.width {
            context.drawLine(start: [x, 0], end: [x, -size.height], lineWidth: 1, color: color)
            x += step
        }
        var y = pan.y.truncatingRemainder(dividingBy: step)
        while y < size.height {
            context.drawLine(start: [0, -y], end: [size.width, -y], lineWidth: 1, color: color)
            y += step
        }
    }

    static func drawWire(context: inout UIGraphicsContext, start: Vector2, end: Vector2, color: Color, lineWidth: Float = 2) {
        var previous = start
        for index in 1...24 {
            let point = EditorNodeCanvasGeometry.wirePoint(from: start, to: end, t: Float(index) / 24)
            // Layout and picking use downward Y; primitive line commands use the renderer's upward Y.
            context.drawLine(start: [previous.x, -previous.y], end: [point.x, -point.y], lineWidth: lineWidth, color: color)
            previous = point
        }
    }

    static func portColor(_ type: String) -> Color {
        switch type {
        case "texture2D": Color(red: 0.3, green: 0.65, blue: 1)
        case "color": Color(red: 1, green: 0.65, blue: 0.3)
        case "vector2", "vector3", "vector4": Color(red: 0.65, green: 0.5, blue: 1)
        case "bool": Color(red: 1, green: 0.4, blue: 0.5)
        default: Color(red: 0.45, green: 0.85, blue: 0.65)
        }
    }
}
