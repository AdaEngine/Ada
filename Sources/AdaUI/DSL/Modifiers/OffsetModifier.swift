//
//  OffsetModifier.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 28.07.2024.
//

import Math

extension View {
    /// Offset this view by the specified horizontal and vertical distances.
    /// - Parameter x: The horizontal distance to offset this view.
    /// - Parameter y: The vertical distance to offset this view.
    /// - Returns: A view that offsets this view by x and y.
    public func offset(x: Float = 0, y: Float = 0) -> some View {
        modifier(OffsetViewModifier(x: x, y: y, content: self))
    }

    /// Offset this view by the specified horizontal and vertical distances.
    /// - Parameter point: The distance to offset this view by vertical and horizontal.
    /// - Returns: A view that offsets this view by x and y.
    public func offset(_ point: Point) -> some View {
        modifier(OffsetViewModifier(x: point.x, y: point.y, content: self))
    }

    /// Samples a presentation offset when drawn, without requesting layout.
    /// Use for drawing-only content. The caller requests display when the offset changes.
    @_spi(Internal)
    public func drawingOffset(_ offset: @escaping () -> Point) -> some View {
        modifier(DrawingOffsetModifier(content: self, offset: offset))
    }
}

private struct DrawingOffsetModifier<Content: View>: ViewModifier, ViewNodeBuilder {
    typealias Body = Never

    let content: Content
    let offset: () -> Point

    func buildViewNode(in context: BuildContext) -> ViewNode {
        DrawingOffsetViewNode(contentNode: context.makeNode(from: content), content: content, offset: offset)
    }
}

final class DrawingOffsetViewNode: ViewModifierNode {
    private var offset: () -> Point
    var drawingOffset: Point { offset() }

    init<Content: View>(contentNode: ViewNode, content: Content, offset: @escaping () -> Point) {
        self.offset = offset
        super.init(contentNode: contentNode, content: content)
    }

    override func update(from newNode: ViewNode) {
        if let drawingNode = newNode as? DrawingOffsetViewNode {
            offset = drawingNode.offset
        }
        super.update(from: newNode)
    }

    override func draw(with context: UIGraphicsContext) {
        contentNode.draw(with: inspectionLocalContext(from: context))
    }

    override func inspectionLocalContext(from context: UIGraphicsContext) -> UIGraphicsContext {
        var context = super.inspectionLocalContext(from: context)
        let offset = drawingOffset
        context.translateBy(x: offset.x, y: -offset.y)
        return context
    }
}

struct OffsetViewModifier<Content: View>: ViewModifier, ViewNodeBuilder {
    typealias Body = Never

    let x: Float
    let y: Float
    let content: Content

    func buildViewNode(in context: BuildContext) -> ViewNode {
        let node = OffsetViewNodeModifier(
            contentNode: context.makeNode(from: content),
            content: content
        )
        node.offsetByX = x
        node.offsetByY = y

        return node
    }
}

final class OffsetViewNodeModifier: ViewModifierNode {
    var offsetByX: Float = 0
    var offsetByY: Float = 0

    override func place(in origin: Point, anchor: AnchorPoint, proposal: ProposedViewSize, measuredSize size: Size) {
        var origin = origin
        origin.x += offsetByX
        origin.y += offsetByY

        super.place(in: origin, anchor: anchor, proposal: proposal, measuredSize: size)
    }

    override func update(from newNode: ViewNode) {
        super.update(from: newNode)

        guard let node = newNode as? OffsetViewNodeModifier else {
            return
        }

        let oldOffsetX = self.offsetByX
        let oldOffsetY = self.offsetByY
        self.offsetByX = node.offsetByX
        self.offsetByY = node.offsetByY

        if oldOffsetX != offsetByX || oldOffsetY != offsetByY {
            Self.recordLayoutMutationRequiringAncestorPass()
            self.markNeedsLayout()
            owner?.containerView?.setNeedsLayout()
        }
    }
}
