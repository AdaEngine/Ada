//
//  TextViewNode.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 07.06.2024.
//

import AdaInput
import AdaText
import AdaUtils
import Math

final class TextViewNode: ViewNode {
    var selectionEnabled = false
    var selectionAnchor: String.Index?
    var selectionHead: String.Index?
    var selectionIsDragging = false
    var selectionIsFocused = false
    var selectionAction: Text.SelectionAction?
    private var selectionActionIsPresented = false
    private var pressedLink: String?
    var drawnTextOffset: Point = .zero
    var selectableText: String { textContainer.text.text }
    var selectionLayout: TextLayoutManager { drawLayoutManager }
    // Reconciliation can consume a newly built node's content without ever
    // measuring or drawing the temporary node.
    lazy var layoutManager = makeLayoutManager()
    private lazy var drawLayoutManager = makeLayoutManager()
    private var drawingMetrics: DrawingMetrics?

    private struct DrawingMetrics {
        let revision: UInt64
        let offset: Point
        let clipsToBounds: Bool
        let hasDecorations: Bool
    }

    private var textContainer: TextContainer {
        didSet {
            guard !self.textContainer.hasSameLayoutContent(as: oldValue) else {
                return
            }

            self.layoutManager.setTextContainer(self.textContainer)
            self.drawLayoutManager.setTextContainer(self.textContainer)
            self.sizeCache = [:]
            self.primaryMeasurement = nil
            Self.recordLayoutMutationRequiringAncestorPass()
            self.markNeedsLayout()
            self.invalidateNearestLayer()
            owner?.containerView?.setNeedsLayout()
        }
    }

    /// Text marks itself when its string, attributes or renderer change measurement; see `textContainer`.
    override var requiresLayoutOnEveryUpdate: Bool {
        false
    }

    private var textRenderer: any TextRenderer

    init(inputs: _ViewInputs, content: Text) {
        self.textContainer = Self.makeTextContainer(content: content, environment: inputs.environment)
        self.textRenderer = inputs.environment.textRenderer ?? DefaultRichTextRenderer()
        self.selectionEnabled = content.storage.selectionEnabled
        self.selectionAction = content.storage.selectionAction

        super.init(content: content)
        self.applyResolvedEnvironmentSilently(inputs.environment)
    }

    private func makeLayoutManager() -> TextLayoutManager {
        let manager = TextLayoutManager()
        manager.setTextContainer(textContainer)
        return manager
    }

    // Single-proposal labels need no dictionary. Bound extra proposals on
    // continuously resized text to the same working set as layout containers.
    private var primaryMeasurement: (proposal: ProposedViewSize, size: Size)?
    private var sizeCache: [ProposedViewSize: Size] = [:]

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        if let primaryMeasurement, primaryMeasurement.proposal == proposal {
            return primaryMeasurement.size
        }
        if let size = sizeCache[proposal] {
            return size
        }

        let size = self.textRenderer.sizeThatFits(
            proposal: proposal,
            text: Text.Proxy(layoutManager: self.layoutManager)
        )
        if primaryMeasurement == nil {
            primaryMeasurement = (proposal, size)
        } else {
            if sizeCache.count >= 7 { sizeCache.removeAll(keepingCapacity: true) }
            sizeCache[proposal] = size
        }
        return size
    }

    override func draw(with context: UIGraphicsContext) {
        var context = context
        context.environment = environment
        super.draw(with: context)
        self.drawLayoutManager.fitToSize(self.frame.size, reusingShapingFrom: layoutManager)

        let scale = max(environment.scaleFactor, 1)
        func snapToPixel(_ value: Float) -> Float {
            ((value * scale).rounded()) / scale
        }

        context.translateBy(
            x: snapToPixel(self.frame.origin.x),
            y: -snapToPixel(self.frame.origin.y)
        )

        // The layout revision includes the fitted size and any changed text or attributes.
        // Pixel snapping, selection and the inherited transform still apply on every draw.
        let metrics = resolvedDrawingMetrics()
        drawLayout(
            in: &context,
            offset: Point(x: snapToPixel(metrics.offset.x), y: snapToPixel(metrics.offset.y)),
            metrics: metrics
        )
    }

    private func resolvedDrawingMetrics() -> DrawingMetrics {
        let revision = drawLayoutManager.layoutRevision
        if let drawingMetrics, drawingMetrics.revision == revision {
            return drawingMetrics
        }

        // Preserve the layout manager's horizontal alignment and side bearings.
        // Optical centering is only appropriate for explicitly centered text.
        var horizontalOffset: Float = 0
        var verticalOffset: Float = 0
        var exceedsBounds = self.drawLayoutManager.boundingSize().height > self.frame.height
        var hasDecorations = false
        if !self.drawLayoutManager.textLines.isEmpty {
            var minX: Float = .infinity
            var maxX: Float = -.infinity
            var maxTopY: Float = -Float.infinity
            var minBottomY: Float = Float.infinity

            for line in self.drawLayoutManager.textLines {
                for run in line {
                    for glyph in run.glyphs {
                        exceedsBounds = exceedsBounds || glyph.advanceX > self.frame.width
                        hasDecorations = hasDecorations || glyph.appearance.hasDecorations
                        minX = min(minX, glyph.position.x)
                        maxX = max(maxX, glyph.position.z)
                        maxTopY = max(maxTopY, glyph.position.w)
                        minBottomY = min(minBottomY, glyph.position.y)
                    }
                }
            }

            if self.drawLayoutManager.resolvedTextAlignment == .center, minX.isFinite, maxX.isFinite {
                let textCenterX = (minX + maxX) / 2
                let frameCenterX = self.frame.size.width / 2
                horizontalOffset = frameCenterX - textCenterX
            }

            if maxTopY.isFinite, minBottomY.isFinite {
                let textCenterY = (maxTopY + minBottomY) / 2
                let frameCenterY = -self.frame.size.height / 2
                verticalOffset = frameCenterY - textCenterY
            }
        }

        let metrics = DrawingMetrics(
            revision: revision,
            offset: Point(x: horizontalOffset, y: verticalOffset),
            clipsToBounds: exceedsBounds,
            hasDecorations: hasDecorations
        )
        self.drawingMetrics = metrics
        return metrics
    }

    private func drawLayout(in context: inout UIGraphicsContext, offset: Point, metrics: DrawingMetrics) {
        // A proposal can be smaller than one glyph or one line. Keep drawing
        // within that constraint without treating atlas padding as overflow.
        let clipBounds = Rect(origin: .zero, size: self.frame.size)
        let usesClipRect = metrics.clipsToBounds && context.pushTransformedClipRect(clipBounds)
        let usesClipPath = metrics.clipsToBounds && !usesClipRect
        if usesClipPath {
            context.pushClipPath(RectangleShape().path(in: clipBounds))
        }
        context.translateBy(x: offset.x, y: offset.y)
        self.drawnTextOffset = offset
        self.drawSelection(in: &context)

        if !metrics.hasDecorations && textRenderer is DefaultRichTextRenderer {
            for line in drawLayoutManager.textLines {
                context.draw(line)
            }
        } else {
            let layout = Text.Layout(lines: drawLayoutManager.textLines)
            textRenderer.draw(layout: layout, in: &context)
        }
        if usesClipRect {
            context.popClipRect()
        } else if usesClipPath {
            context.popClipPath()
        }
    }

    override func update(from newNode: ViewNode) {
        super.update(from: newNode)

        guard let textNode = newNode as? TextViewNode else {
            return
        }

        // A renderer measures the text, so a different kind of renderer can change its size.
        if type(of: self.textRenderer) != type(of: textNode.textRenderer) || !(textNode.textRenderer is DefaultRichTextRenderer) {
            self.sizeCache = [:]
            self.primaryMeasurement = nil
            self.markNeedsLayout()
        }
        self.textRenderer = textNode.textRenderer
        self.selectionEnabled = textNode.selectionEnabled
        self.selectionAction = textNode.selectionAction
        if !self.selectableText.utf8.elementsEqual(textNode.selectableText.utf8) {
            dismissSelectionAction()
            self.selectionAnchor = nil
            self.selectionHead = nil
        }
        self.textContainer = textNode.textContainer
    }

    override func updateEnvironment(_ environment: EnvironmentValues) {
        let previousEnvironment = self.environment
        super.updateEnvironment(environment)
        guard Self.textEnvironmentDidChange(from: previousEnvironment, to: self.environment) else {
            return
        }

        self.refreshTextContainer()
    }

    override func hitTest(_ point: Point, with event: any InputEvent) -> ViewNode? {
        if self.point(inside: point, with: event) {
            return self
        }
        return nil
    }

    override var canBecomeFocused: Bool { selectionEnabled && environment.isEnabled }

    override func onFocusChanged(isFocused: Bool) {
        selectionIsFocused = isFocused
        if !isFocused {
            selectionIsDragging = false
            pressedLink = nil
        }
        invalidateSelection()
    }

    override func onMouseEvent(_ event: MouseEvent) {
        guard selectionEnabled, environment.isEnabled else {
            return
        }
        owner?.window?.windowManager.setCursorShape(.iBeam)
        if event.button == .right, event.phase == .began {
            presentSelectionAction(explicit: true)
            return
        }
        guard event.button == .left || selectionIsDragging else {
            return
        }
        let point = selectionPointFromRoot(event.mousePosition)
        let index = closestTextIndex(to: point)
        switch event.phase {
        case .began:
            selectionIsDragging = true
            pressedLink = event.modifierKeys.contains(.shift) ? nil : link(at: point)
            if !event.modifierKeys.contains(.shift) || selectionAnchor == nil { selectionAnchor = index }
            selectionHead = index
        case .changed:
            guard selectionIsDragging else {
                return
            }
            selectionHead = index
        case .ended, .cancelled:
            guard selectionIsDragging else {
                return
            }
            selectionHead = index
            selectionIsDragging = false
            let destination = pressedLink
            pressedLink = nil
            if event.phase == .ended, selectedSourceRange == nil,
               let destination, destination == link(at: point) {
                environment.openURL.openTextLink(destination)
            } else if event.phase == .ended {
                presentSelectionAction()
            }
        }
        invalidateSelection()
    }

    override func onMouseLeave() {
        if selectionEnabled { owner?.window?.windowManager.setCursorShape(.arrow) }
    }

    override func onKeyEvent(_ event: KeyEvent) {
        guard selectionEnabled, selectionIsFocused, event.status == .down else {
            return
        }
        if event.modifiers.contains(.main) || event.modifiers.contains(.control) {
            switch event.keyCode {
            case .a: _ = performSelectionCommand(.selectAll)
            case .c: _ = performSelectionCommand(.copy)
            default: break
            }
            return
        } else if event.keyCode == .f10, event.modifiers.contains(.shift) {
            presentSelectionAction(explicit: true)
        } else if event.keyCode == .escape {
            dismissSelectionAction()
            selectionAnchor = nil
            selectionHead = nil
        }
        invalidateSelection()
    }

    func performSelectionCommand(_ command: UITextEditingCommand) -> Bool {
        guard selectionEnabled, selectionIsFocused else {
            return false
        }
        switch command {
        case .selectAll:
            selectionAnchor = selectableText.startIndex
            selectionHead = selectableText.endIndex
            presentSelectionAction()
            invalidateSelection()
        case .copy:
            if let range = selectedSourceRange { UIClipboard.setString(String(selectableText[range])) }
        case .undo, .redo, .cut, .paste:
            return false
        }
        return true
    }

    private func presentSelectionAction(explicit: Bool = false) {
        guard selectionIsFocused, let action = selectionAction, let range = selectedSourceRange,
              let present = ContextMenuPresentationCenter.present else {
            return
        }
        let text = String(selectableText[range])
        guard text.contains(where: { !$0.isWhitespace }) else {
            return
        }
        let visible = calculateVisibleFrame()
        guard let geometry = selectionGeometry(for: range), visible.width > 0, visible.height > 0 else {
            return
        }
        let selection = geometry.bounds.intersection(visible)
        guard selection.width > 0, selection.height > 0, explicit || geometry.head.intersects(visible) else {
            return
        }
        let container = owner?.containerView
        let window = owner?.window
        func convertToWindow(_ point: Point) -> Point { container?.convert(point, to: window) ?? point }

        var viewport = visible
        var ancestor = parent
        while let node = ancestor {
            if node is ScrollViewNode {
                viewport = node.calculateVisibleFrame()
                break
            }
            ancestor = node.parent
        }
        let bounds = Rect(origin: convertToWindow(viewport.origin), size: viewport.size)
        let location = convertToWindow(Point(geometry.head.midX, selection.maxY + 4))
        dismissSelectionAction()
        selectionActionIsPresented = true
        let item = ContextMenuPresentation.Item(id: 0, title: action.title, action: { [weak self] in
            guard let self, let current = selectedSourceRange, String(selectableText[current]) == text else {
                return
            }
            action.perform(text)
        })
        present(.init(
            sourceWindow: window,
            location: location,
            items: [item],
            onDismiss: { [weak self] in self?.selectionActionIsPresented = false },
            isSelectionMenu: true,
            placementBounds: bounds,
            avoidanceBounds: explicit ? nil : Rect(origin: convertToWindow(selection.origin), size: selection.size)
        ))
    }

    private func dismissSelectionAction() {
        guard selectionActionIsPresented else {
            return
        }
        selectionActionIsPresented = false
        ContextMenuPresentationCenter.dismissForViewportChange?(owner?.window)
    }

    private func refreshTextContainer() {
        guard let content = self.content as? Text else {
            return
        }

        self.textContainer = Self.makeTextContainer(content: content, environment: self.environment)
        self.invalidateNearestLayer()
        owner?.containerView?.setNeedsLayout()
    }

    private static func makeTextContainer(content: Text, environment: EnvironmentValues) -> TextContainer {
        let text = content.storage.applyingEnvironment(environment)
        var container = TextContainer(text: text)
        container.numberOfLines = content.storage.lineLimit
        container.lineBreakMode = content.storage.lineBreakMode ?? .byWordWrapping
        container.textAlignment = content.storage.multilineTextAlignment ?? .center
        container.writingDirection = environment.layoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
        return container
    }

    private static func textEnvironmentDidChange(
        from previous: EnvironmentValues,
        to current: EnvironmentValues
    ) -> Bool {
        previous.font != current.font
            || previous.foregroundColor != current.foregroundColor
            || previous.lineLimit != current.lineLimit
            || previous.lineBreakMode != current.lineBreakMode
            || previous.multilineTextAlignment != current.multilineTextAlignment
            || previous.layoutDirection != current.layoutDirection
    }
}

struct DefaultRichTextRenderer: TextRenderer {
    func draw(layout: Text.Layout, in context: inout UIGraphicsContext) {
        for line in layout {
            for run in line {
                for glyph in run where glyph.attributes.fontTraits.contains(.code) {
                    let size = Float(glyph.attributes.font.pointSize)
                    context.drawRect(
                        Rect(
                            x: min(glyph.penOrigin.x, glyph.advanceX),
                            y: -glyph.penOrigin.y - size * 0.9,
                            width: max(1, abs(glyph.advanceX - glyph.penOrigin.x)),
                            height: size * 1.25
                        ),
                        color: glyph.attributes.foregroundColor.opacity(0.07)
                    )
                }
            }
            context.draw(line)
            for run in line {
                for glyph in run where glyph.attributes.link != nil {
                    context.drawRect(Rect(
                        x: min(glyph.penOrigin.x, glyph.advanceX),
                        y: -glyph.penOrigin.y + 2,
                        width: abs(glyph.advanceX - glyph.penOrigin.x),
                        height: 1
                    ), color: context.environment.accentColor)
                }
            }
        }
    }
}
