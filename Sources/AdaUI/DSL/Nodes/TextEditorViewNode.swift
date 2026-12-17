//
//  TextEditorViewNode.swift
//  AdaEngine
//
//  Created by Codex on 18.05.2026.
//

import AdaInput
import AdaText
import AdaUtils
import Math

final class TextEditorViewNode: ViewNode {
    override static var updatesEveryFrame: Bool { true }

    struct Snapshot: Equatable {
        var text: String
        var selectionAnchor: Int
        var selectionHead: Int
        /// UTF-8 bytes to replace with `text`. A nil range restores an entire external revision.
        var replacingBytes: Range<Int>?

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.selectionAnchor == rhs.selectionAnchor && lhs.selectionHead == rhs.selectionHead
                && lhs.replacingBytes == rhs.replacingBytes && lhs.text.utf8.elementsEqual(rhs.text.utf8)
        }
    }

    struct TextPosition: Equatable {
        var line: Int
        var column: Int
    }

    struct LineInfo {
        var text: String
        var startOffset: Int
        /// Character count of `text`, measured once when the line table is built.
        var length: Int
        /// Byte offsets can be shifted after an edit without retaining indices into an older string.
        var startByte: Int

        init(text: String, startOffset: Int, startByte: Int = 0) {
            self.text = text
            self.startOffset = startOffset
            self.length = text.count
            self.startByte = startByte
        }
    }

    struct TokenSpanLineIndex {
        var sorted: [Int: [TextEditorTokenSpan]] = [:]
        var documentOrder: [Int: [TextEditorTokenSpan]] = [:]
    }

    final class CachedTextLayout {
        let layout: TextLayoutManager
        var lastAccess: UInt64

        init(layout: TextLayoutManager, lastAccess: UInt64) {
            self.layout = layout
            self.lastAccess = lastAccess
        }
    }

    struct TextLayoutCacheKey: Hashable {
        var text: AttributedText
        var lineHeight: Float
    }

    enum Constants {
        static let horizontalInset: Float = 10
        static let verticalInset: Float = 8
        static let gutterWidth: Float = 64
        static let gutterSpacing: Float = 10
        static let gutterShadowWidth: Float = 16
        static let minimumWidth: Float = 260
        static let minimumHeight: Float = 120
        static let placeholderOpacity: Float = 0.45
        static let maxUndoDepth = 128
        static let caretLineWidth: Float = 3
        static let caretBlinkInterval: AdaUtils.TimeInterval = 1.15
        static let tapMovementToleranceSquared: Float = 36
        static let doubleTapMovementToleranceSquared: Float = 100
        static let doubleTapMaxInterval: AdaUtils.TimeInterval = 0.35
        static let caretScrollPadding: Float = 24
    }

    var placeholder: String
    var textBinding: Binding<String>
    var tokenSpans: [TextEditorTokenSpan] { didSet { tokenSpansByLineCache = nil } }
    var sourceInteraction: TextEditorSourceInteraction?
    var showsLineNumbers: Bool
    var wrapsLines: Bool
    var wrappedRowsCache: WrappedRowsCache?
    private var lastWrappedLayoutWidth: Float?
    var appliedAutofocusRequestID: Int?
    var foldingStyle: TextEditorFoldingStyle
    var showsIndentationGuides: Bool
    var showsTabMarkers: Bool
    var showsSpaceMarkers: Bool
    var showsIndentationMarkers: Bool {
        showsIndentationGuides || showsTabMarkers || showsSpaceMarkers
    }
    var highlightsSelectedIdentifier: Bool
    /// External text replacement invalidates the previous line table.
    var text: String {
        didSet {
            if !oldValue.utf8.elementsEqual(text.utf8) {
                lineCache = nil
                invalidateInputComposition()
            }
        }
    }

    var isFocused = false
    var isCursorActive = false
    var isSourceCursorActive = false
    var isSelectingWithMouse = false
    var inlineRemovalPress: Int?
    var isSelectingWithTouch = false
    var showsTouchSelectionHandles = false
    var touchSession: TouchSession?
    var gutterTouchLine: Int?
    var foldTouchLine: Int?
    var foldMouseLine: Int?
    var hoveredGutterLine: Int?
    var mousePressStartPoint: Point?
    var touchPressStartPoint: Point?
    var lastTapTime: AdaUtils.TimeInterval?
    var lastTapPosition: Point?
    var lastHoveredSourcePosition: TextEditorSourcePosition?
    var appliedFocusedRange: TextEditorSourceRange?
    var appliedFocusRevision: UInt64 = 0
    var preferredColumn: Int? {
        didSet { if preferredColumn == nil { preferredWrappedX = nil } }
    }
    var preferredWrappedX: Float?
    var caretVisible = true
    var caretBlinkElapsed: AdaUtils.TimeInterval = 0
    var selectionAnchor = 0 { didSet { if oldValue != selectionAnchor { invalidateInputComposition() } } }
    var selectionHead = 0 { didSet { if oldValue != selectionHead { invalidateInputComposition() } } }

    var inputComposition = TextInputComposition()
    var sharedComposition: TextEditorSharedComposition?
    var nativeInputSession: TextInputEvent.Session?
    var hasNativeInputSession = false
    var isApplyingInputComposition = false

    var undoStack: [Snapshot] = []
    var redoStack: [Snapshot] = []
    private var appliedInlineUndoRevision: UInt64?

    var textLayoutCache: [TextLayoutCacheKey: CachedTextLayout] = [:]
    var textLayoutCacheAccess: UInt64 = 0
    var textLayoutCacheHits = 0
    var textLayoutCacheMisses = 0
    var caretLayoutCache: [CaretLayoutCacheKey: CachedCaretLayout] = [:]
    var caretLayoutCacheAccess: UInt64 = 0
    var caretLayoutCacheHits = 0
    var caretLayoutCacheMisses = 0
    var renderedLineCache: [Int: CachedRenderedLine] = [:]
    var renderedLineCacheAccess: UInt64 = 0
    var renderedLineCacheHits = 0
    var renderedLineCacheMisses = 0
    var lineCache: [LineInfo]?
    var lineCacheBuilds = 0
    var tokenSpansByLineCache: TokenSpanLineIndex?
    var tokenSpanIndexBuilds = 0
    var foldRangesCache: [Int: Range<Int>]?
    var displayedLinesCache: [Int]?
    var annotationsLayoutCache: TextEditorAnnotationLayout?
    var lastAnnotationPlacements: [TextEditorLineAnnotationPlacement] = []
    var lastVisibleSourceLines: Range<Int>?
    var collapsedFoldLines: Set<Int> = []
    var cachedOccurrenceSelectionRange: Range<Int>?
    var cachedOccurrenceWord: String?
    var cachedOccurrencesByLine: [Int: [Range<Int>]] = [:]

    init(inputs: _ViewInputs, content: TextEditorPrimitive) {
        self.placeholder = content.placeholder
        self.textBinding = content.text
        self.tokenSpans = content.tokenSpans
        self.sourceInteraction = content.sourceInteraction
        self.showsLineNumbers = content.showsLineNumbers
        self.wrapsLines = content.wrapsLines
        self.foldingStyle = content.foldingStyle
        self.showsIndentationGuides = content.showsIndentationGuides
        self.showsTabMarkers = content.showsTabMarkers
        self.showsSpaceMarkers = content.showsSpaceMarkers
        self.highlightsSelectedIdentifier = content.highlightsSelectedIdentifier
        self.text = Self.normalizeInputText(content.text.wrappedValue)
        super.init(content: content)
        self.updateEnvironment(inputs.environment)
        // The initial selection is zero. A focused range clamps itself. During
        // reconciliation a temporary node may never be laid out or displayed.
        self.applyFocusedRangeIfNeeded()
        applyInlineUndoSeed()
    }

    override var canBecomeFocused: Bool {
        true
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        let pointSize = self.resolvedFontPointSize()
        let lineHeight = self.lineHeight(for: pointSize)
        let lines = self.lines()
        let displayedLines = self.displayedLines()
        let maxLineCharacterCount = wrapsLines ? 1 : max(displayedLines.map { lines[$0].length }.max() ?? 0, self.placeholder.count, 1)
        let maxLineWidth = Float(maxLineCharacterCount) * self.characterAdvance(for: pointSize)
        let ideal = Size(
            width: max(Constants.minimumWidth, Constants.horizontalInset * 2 + self.gutterInset + maxLineWidth),
            height: max(Constants.minimumHeight, Constants.verticalInset * 2 + lineHeight * Float(max(annotationLayout()?.rows.count ?? displayedLines.count, 1)))
        )

        var result = proposal.replacingUnspecifiedDimensions(by: ideal)
        if result.width == .infinity {
            result.width = ideal.width
        }
        if result.height == .infinity {
            result.height = ideal.height
        }

        if wrapsLines, result.width.isFinite {
            let rowCount = wrappedRows(width: result.width).count
            let displayedCount = wrappedRowsCache?.annotations?.rows.count ?? rowCount
            result.height = max(Constants.minimumHeight, Constants.verticalInset * 2 + lineHeight * Float(displayedCount))
            if let height = proposal.height, height.isFinite { result.height = height }
        }
        return result
    }

    override func performLayout() {
        super.performLayout()
        if wrapsLines, lastWrappedLayoutWidth != frame.width {
            lastWrappedLayoutWidth = frame.width
            ensureCaretVisibleIfNeeded()
        }
        requestAutofocusIfNeeded()
    }

    override func update(from newNode: ViewNode) {
        super.update(from: newNode)

        guard let node = newNode as? TextEditorViewNode else {
            return
        }

        self.placeholder = node.placeholder
        self.textBinding = node.textBinding
        if self.tokenSpans != node.tokenSpans {
            self.tokenSpans = node.tokenSpans
        }
        let oldInteraction = self.sourceInteraction
        let annotationsChanged = self.sourceInteraction?.lineAnnotations != node.sourceInteraction?.lineAnnotations
        let viewportAnchor = annotationsChanged && self.text == Self.normalizeInputText(node.textBinding.wrappedValue)
            ? self.annotationViewportAnchor() : nil
        self.sourceInteraction = node.sourceInteraction
        if annotationsChanged {
            self.annotationsLayoutCache = nil
            self.wrappedRowsCache = nil
            self.markNeedsLayout()
            self.requestDisplay()
            if let viewportAnchor { self.restoreAnnotationViewport(viewportAnchor) }
        }
        let historyScopeChanged = oldInteraction?.inlineHistoryScope != sourceInteraction?.inlineHistoryScope
        if historyScopeChanged {
            undoStack.removeAll(keepingCapacity: true)
            redoStack.removeAll(keepingCapacity: true)
            appliedFocusedRange = nil
            appliedInlineUndoRevision = nil
        }
        if oldInteraction?.inlineItems != node.sourceInteraction?.inlineItems {
            wrappedRowsCache = nil
            markNeedsLayout()
        }
        self.showsLineNumbers = node.showsLineNumbers
        if wrapsLines != node.wrapsLines {
            wrapsLines = node.wrapsLines
            wrappedRowsCache = nil
            lastWrappedLayoutWidth = nil
            markNeedsLayout()
        }
        if self.foldingStyle != node.foldingStyle {
            self.foldingStyle = node.foldingStyle
            self.foldRangesCache = nil
            self.displayedLinesCache = nil
            self.annotationsLayoutCache = nil
            self.collapsedFoldLines.removeAll()
            self.markNeedsLayout()
        }
        self.showsIndentationGuides = node.showsIndentationGuides
        self.showsTabMarkers = node.showsTabMarkers
        self.showsSpaceMarkers = node.showsSpaceMarkers
        self.highlightsSelectedIdentifier = node.highlightsSelectedIdentifier

        let externalText = Self.normalizeInputText(node.textBinding.wrappedValue)
        let hasInlineUndoSeed = sourceInteraction?.inlineEditRevision != nil && applyInlineUndoSeed()
        let textChanged = sharedComposition == nil && !externalText.utf8.elementsEqual(self.text.utf8)
        if textChanged {
            if !hasInlineUndoSeed {
                if !historyScopeChanged, let previous = oldInteraction?.inlineEditRevision,
                    let current = sourceInteraction?.inlineEditRevision, previous != current {
                    rememberUndoSnapshot(snapshot())
                } else {
                    self.undoStack.removeAll(keepingCapacity: true)
                }
            }
            self.text = externalText
            self.invalidateTextCaches()
            self.redoStack.removeAll(keepingCapacity: true)
            self.appliedFocusedRange = nil
        }

        self.clampSelectionToBounds()
        self.applyFocusedRangeIfNeeded()
        // Reference and caret overlays report their placement during scrolling.
        // Reconciliations from those reports must preserve the viewport.
        if textChanged {
            self.ensureCaretVisibleIfNeeded()
        }
        self.requestDisplay()
    }

    @discardableResult
    private func applyInlineUndoSeed() -> Bool {
        guard let sourceInteraction, let seed = sourceInteraction.inlineUndoOnMount else {
            return false
        }
        // A reconciliation pass can see the new binding value before it sees the
        // external edit metadata. Preserve the supplied pre-edit state once per revision.
        if sourceInteraction.inlineEditRevision == nil || sourceInteraction.inlineEditRevision != appliedInlineUndoRevision {
            rememberUndoSnapshot(Snapshot(text: seed.text, selectionAnchor: seed.selection.lowerBound, selectionHead: seed.selection.upperBound))
            appliedInlineUndoRevision = sourceInteraction.inlineEditRevision
        }
        return true
    }

    override func hitTest(_ point: Point, with event: any InputEvent) -> ViewNode? {
        guard self.point(inside: point, with: event) else {
            return nil
        }
        return self
    }

    override func onFocusChanged(isFocused: Bool) { self.updateTextEditorFocus(isFocused) }

    override func onMouseEvent(_ event: MouseEvent) {
        if event.phase == .began {
            sourceInteraction?.onInlineItemHelp?(nil, .zero)
            restartInputComposition()
        } else if event.phase == .changed, event.button == .none, sourceInteraction?.onInlineItemHelp != nil {
            showHoveredInlineItem(at: convertPointFromRoot(event.mousePosition))
        }
        if self.handleInlineRemoval(event) {
            return
        }
        self.showsTouchSelectionHandles = false
        if self.handleSourceInteractionMouseEvent(event) {
            return
        }

        self.activateTextCursorIfNeeded()

        let shouldHandleSelectionEvent: Bool =
            switch event.phase {
            case .began,
                .ended,
                .cancelled:
                event.button == .left
            case .changed:
                event.button == .left || self.isSelectingWithMouse
            }

        guard shouldHandleSelectionEvent else {
            return
        }

        let localPoint = self.convertPointFromRoot(event.mousePosition)
        let caretOffset = self.closestOffset(to: localPoint)

        switch event.phase {
        case .began:
            self.isSelectingWithMouse = true
            self.mousePressStartPoint = localPoint
            if event.modifierKeys.contains(.shift), self.isFocused {
                self.selectionHead = caretOffset
            } else {
                self.setSelection(to: caretOffset)
            }
            self.preferredColumn = nil
        case .changed:
            guard self.isSelectingWithMouse else {
                return
            }
            self.selectionHead = caretOffset
            self.preferredColumn = nil
        case .ended,
            .cancelled:
            self.isSelectingWithMouse = false
            if !self.isTap(at: localPoint, start: self.mousePressStartPoint) {
                self.selectionHead = caretOffset
                self.clearTapCandidate()
            } else if event.phase == .ended {
                self.handleTapCompletion(at: localPoint, time: event.time, caretOffset: caretOffset)
            }
            self.mousePressStartPoint = nil
            self.preferredColumn = nil
        }

        self.clampSelectionToBounds()
        self.notifyCaretChange(requestsCompletion: false)
        self.ensureCaretVisibleIfNeeded()
        self.resetCaretBlink()
        self.requestDisplay()
    }

    override func onTouchesEvent(_ touches: Set<TouchEvent>) { self.handleTextEditorTouches(touches) }

    override func onMouseLeave() {
        sourceInteraction?.onInlineItemHelp?(nil, .zero)
        self.handleTextEditorMouseLeave()
    }

    override func onTextInputEvent(_ event: TextInputEvent) {
        let finishingSharedComposition = sharedComposition != nil &&
            (event.action == .commitText || event.action == .finishComposingText)
        guard self.isFocused, environment.textEditorIsEditable || finishingSharedComposition, event.session?.isActive != false else {
            return
        }

        switch event.action {
        case .insert:
            self.insertText(event.text)
        case .deleteBackward:
            self.deleteBackward()
        default:
            self.applyInputComposition(event)
        }

        self.preferredColumn = nil
        self.notifyCaretChange()
        self.resetCaretBlink()
    }

    override func onKeyEvent(_ event: KeyEvent) {
        guard self.isFocused, event.status == .down else {
            return
        }

        if self.handleShortcut(event) {
            self.notifyCaretChange()
            self.resetCaretBlink()
            return
        }

        if event.modifiers.isEmpty {
            let completionCommandHandled =
                switch event.keyCode {
                case .arrowUp:
                    self.sourceInteraction?.onMoveCompletionSelection?(-1) == true
                case .arrowDown:
                    self.sourceInteraction?.onMoveCompletionSelection?(1) == true
                case .enter:
                    self.acceptCompletionOrPlaceholder()
                default:
                    false
                }
            if completionCommandHandled {
                self.resetCaretBlink()
                return
            }
        }

        if event.keyCode == .escape, let requestCompletion = self.sourceInteraction?.onRequestCompletion {
            let position = self.position(forOffset: self.selectionHead, lines: self.lines())
            requestCompletion(
                TextEditorSourcePosition(line: position.line, column: position.column),
                self.text
            )
            self.resetCaretBlink()
            return
        }

        let extendSelection = event.modifiers.contains(.shift)
        #if os(macOS) || os(iOS) || os(tvOS) || os(visionOS)
            let movesToLineBoundary = event.modifiers.contains(.main)
            let movesByWordBoundary = event.modifiers.contains(.alt)
        #else
            let movesToLineBoundary = false
            let movesByWordBoundary =
                event.modifiers.contains(.main)
                || event.modifiers.contains(.control)
        #endif

        switch event.keyCode {
        case .enter:
            self.insertNewlineWithIndentation()
        case .tab:
            self.insertText("    ")
        case .arrowLeft:
            if movesToLineBoundary {
                self.moveCaretToLineStart(extendSelection: extendSelection)
            } else if movesByWordBoundary {
                self.moveCaretByWordBoundary(direction: -1, extendSelection: extendSelection)
            } else {
                self.moveCaretHorizontally(delta: -1, extendSelection: extendSelection)
            }
        case .arrowRight:
            if movesToLineBoundary {
                self.moveCaretToLineEnd(extendSelection: extendSelection)
            } else if movesByWordBoundary {
                self.moveCaretByWordBoundary(direction: 1, extendSelection: extendSelection)
            } else {
                self.moveCaretHorizontally(delta: 1, extendSelection: extendSelection)
            }
        case .arrowUp:
            self.moveCaretVertically(delta: -1, extendSelection: extendSelection)
        case .arrowDown:
            self.moveCaretVertically(delta: 1, extendSelection: extendSelection)
        case .home:
            if event.modifiers.contains(.main) {
                self.moveCaretToDocumentStart(extendSelection: extendSelection)
            } else {
                self.moveCaretToLineStart(extendSelection: extendSelection)
            }
        case .pageUp:
            self.moveCaretByPage(delta: -1, extendSelection: extendSelection)
        case .pageDown:
            self.moveCaretByPage(delta: 1, extendSelection: extendSelection)
        case .delete:
            self.deleteForward()
        default:
            return
        }

        self.notifyCaretChange()
        self.resetCaretBlink()
    }

    private func acceptCompletionOrPlaceholder() -> Bool {
        if self.sourceInteraction?.onAcceptCompletion?() == true {
            return true
        }

        let selection = self.hasSelection ? self.selectedSourceRange() : nil
        let selectionEnd = self.selectionRange.upperBound
        guard self.sourceInteraction?.onAcceptPlaceholder?(selection) == true else {
            return false
        }
        self.setSelection(to: selectionEnd)
        self.notifyCaretChange(requestsCompletion: false)
        self.requestDisplay()
        return true
    }

    override func update(_ deltaTime: AdaUtils.TimeInterval) {
        updateAnnotationPlacements()
        advanceTouchHold(deltaTime)
        guard self.isFocused else {
            return
        }

        self.caretBlinkElapsed += deltaTime
        guard self.caretBlinkElapsed >= Constants.caretBlinkInterval else {
            return
        }

        self.caretBlinkElapsed.formTruncatingRemainder(dividingBy: Constants.caretBlinkInterval)
        self.caretVisible.toggle()
        if !self.hasSelection {
            self.requestDisplay()
        }
    }

    override func draw(with context: UIGraphicsContext) {
        var context = context
        context.environment = environment
        super.draw(with: context)

        if wrapsLines {
            drawWrappedText(with: context)
            return
        }

        let bounds = Rect(x: 0, y: 0, width: self.frame.width, height: self.frame.height)
        let viewportBounds = self.viewportChromeRect()
        let contentRect = self.textContentRect()
        let textRect = self.textRect()
        let pointSize = self.resolvedFontPointSize()
        let lineHeight = self.lineHeight(for: pointSize)
        let editorColors = self.environment.textEditorColors
        let borderColor = self.isFocused ? editorColors.focusedBorder : editorColors.border

        context.translateBy(x: self.frame.origin.x, y: -self.frame.origin.y)
        context.drawRect(bounds, color: editorColors.background)
        self.drawBorder(in: &context, rect: viewportBounds, color: borderColor)

        guard contentRect.width > 0, contentRect.height > 0 else {
            return
        }

        let clipRect = self.visualAbsoluteContentRect()
        context.clip(to: clipRect) { clippedContext in
            var clippedContext = clippedContext
            let viewportHeight = min(contentRect.height, self.nearestScrollView()?.frame.height ?? contentRect.height)
            let visibleRows = self.visibleLineRange(lineHeight: lineHeight, viewportHeight: viewportHeight)
            let displayedLines = self.displayedLines()
            let annotations = self.annotationLayout()
            let lines = self.lines()
            let caretPosition = self.position(forOffset: self.selectionHead, lines: lines)
            let textColor = self.resolvedTextColor()
            let resolvedFont = self.resolvedFontForRendering()
            let occurrencesByLine = self.selectionOccurrences()

            let codeClipRect: Rect
            if self.showsLineNumbers {
                let minimumX = self.visualAbsoluteFrame().minX + self.gutterViewportRect().maxX
                codeClipRect = Rect(x: minimumX, y: clipRect.minY, width: max(0, clipRect.maxX - minimumX), height: clipRect.height)
            } else {
                codeClipRect = clipRect
            }
            clippedContext.clip(to: codeClipRect) { codeContext in
                var codeContext = codeContext
                for row in visibleRows {
                    guard let textRow = sourceRow(atVisualRow: row, count: displayedLines.count, layout: annotations) else { continue }
                    let lineIndex = displayedLines[textRow]
                    let line = lines[lineIndex]
                    let rowY = contentRect.origin.y + Float(row) * lineHeight
                    let rowRect = Rect(x: contentRect.minX, y: rowY, width: contentRect.width, height: lineHeight)

                    if self.isFocused, caretPosition.line == lineIndex {
                        codeContext.drawRect(rowRect, color: editorColors.currentLineBackground)
                    }

                    if self.sourceInteraction?.executionLine == lineIndex {
                        codeContext.drawRect(rowRect, color: self.environment.accentColor.opacity(0.20))
                    }

                    self.drawSourceHighlightsIfNeeded(
                        in: &codeContext,
                        line: line,
                        lineIndex: lineIndex,
                        rowY: rowY,
                        lineHeight: lineHeight,
                        pointSize: pointSize,
                        font: resolvedFont
                    )

                    if let occurrences = occurrencesByLine[lineIndex] {
                        self.drawSelectionOccurrences(
                            occurrences,
                            in: &codeContext,
                            line: line,
                            rowY: rowY,
                            lineHeight: lineHeight,
                            pointSize: pointSize,
                            font: resolvedFont
                        )
                    }

                    self.drawSelectionIfNeeded(
                        in: &codeContext,
                        line: line,
                        lineIndex: lineIndex,
                        rowY: rowY,
                        lineHeight: lineHeight,
                        pointSize: pointSize,
                        font: resolvedFont,
                        lineCount: lines.count
                    )

                    if let resolvedFont {
                        if self.showsIndentationMarkers {
                            self.drawIndentationMarkers(
                                in: &codeContext,
                                line: line,
                                rowY: rowY,
                                pointSize: pointSize,
                                font: resolvedFont,
                                showsIndentationGuides: self.showsIndentationGuides,
                                showsTabMarkers: self.showsTabMarkers,
                                showsSpaceMarkers: self.showsSpaceMarkers
                            )
                        }
                        self.drawLineText(
                            line.text,
                            lineIndex: lineIndex,
                            font: resolvedFont,
                            fallbackColor: textColor,
                            in: &codeContext,
                            at: Point(textRect.minX, rowY)
                        )
                    }
                }

                if self.text.isEmpty, !self.placeholder.isEmpty, !self.isFocused, let resolvedFont {
                    self.drawString(
                        self.placeholder,
                        font: resolvedFont,
                        color: textColor.opacity(Constants.placeholderOpacity),
                        in: &codeContext,
                        at: Point(textRect.minX, contentRect.minY)
                    )
                }

                self.drawSelectionHint(in: &codeContext)

                if self.isFocused, self.caretVisible, !self.hasSelection {
                    let caretLineText = lines.indices.contains(caretPosition.line) ? lines[caretPosition.line].text : ""
                    let caretX = textRect.minX + self.caretXOffset(forColumn: caretPosition.column, in: caretLineText, font: resolvedFont, pointSize: pointSize)
                    let caretY = contentRect.minY + Float(visualRow(forSourceRow: displayRow(forLine: caretPosition.line), layout: annotations)) * lineHeight
                    let caretPath = RoundedRectangleShape(cornerRadius: Constants.caretLineWidth * 0.5).path(
                        in: Rect(
                            x: caretX - Constants.caretLineWidth * 0.5,
                            y: caretY,
                            width: Constants.caretLineWidth,
                            height: lineHeight
                        )
                    )
                    codeContext.fill(
                        caretPath,
                        with: self.environment.theme.textInsertionPointColor ?? self.environment.accentColor
                    )
                }
            }

            if self.showsLineNumbers {
                self.drawPinnedGutter(
                    in: &clippedContext,
                    visibleRows: visibleRows,
                    displayedLines: displayedLines,
                    lines: lines,
                    contentRect: contentRect,
                    lineHeight: lineHeight,
                    pointSize: pointSize,
                    font: resolvedFont,
                    caretLine: caretPosition.line,
                    colors: editorColors
                )
            }
        }
        self.drawTouchSelectionHandles(in: &context)
    }
}
