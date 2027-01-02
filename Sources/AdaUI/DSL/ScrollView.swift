//
//  ScrollView.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 24.06.2024.
//

import AdaInput
import AdaUtils
import Math

/// A scrollable view.
@MainActor @preconcurrency
public struct ScrollView<Content: View>: View, ViewNodeBuilder {
    public typealias Body = Never
    public var body: Never { fatalError("Unreachable code") }

    let axis: Axis
    let showsIndicators: Bool
    let contentInsets: EdgeInsets?
    let respectsSafeArea: Bool
    let extendsUnderNavigationBar: Bool
    let content: () -> Content

    /// Creates a scroll view, optionally showing viewport indicators when content overflows.
    /// `contentInsets` overrides automatic safe-area insets inside the scroll content.
    /// Set `respectsSafeArea` to false to omit automatic device safe-area content insets.
    /// `extendsUnderNavigationBar` keeps the viewport behind navigation chrome and reserves its height inside scrolling content.
    /// Combine both options to scroll under the bar without counting the host's device safe area again.
    public init(
        _ axis: Axis = .vertical,
        showsIndicators: Bool = false,
        contentInsets: EdgeInsets? = nil,
        respectsSafeArea: Bool = true,
        extendsUnderNavigationBar: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.axis = axis
        self.showsIndicators = showsIndicators
        self.contentInsets = contentInsets
        self.respectsSafeArea = respectsSafeArea
        self.extendsUnderNavigationBar = extendsUnderNavigationBar
        self.content = content
    }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        let node = ScrollViewNode(layout: ZStackLayout(anchor: .topLeading), content: content)
        node.axis = self.axis
        node.showsIndicators = self.showsIndicators
        node.contentInsets = self.contentInsets
        node.respectsSafeArea = self.respectsSafeArea
        node.extendsUnderNavigationBar = self.extendsUnderNavigationBar
        node.updateEnvironment(context.environment)
        context.environment.scrollViewProxy?.subsribe(node)
        node.invalidateContent()

        return node
    }
}

final class ScrollViewNode: LayoutViewContainerNode {
    override static var updatesEveryFrame: Bool { true }

    var axis: Axis = .vertical
    var showsIndicators = false
    var contentInsets: EdgeInsets?
    var respectsSafeArea = true
    var extendsUnderNavigationBar = false

    override func update(from newNode: ViewNode) {
        super.update(from: newNode)
        guard let scroll = newNode as? ScrollViewNode else {
            return
        }
        axis = scroll.axis
        showsIndicators = scroll.showsIndicators
        contentInsets = scroll.contentInsets
        respectsSafeArea = scroll.respectsSafeArea
        extendsUnderNavigationBar = scroll.extendsUnderNavigationBar
    }

    override var isClipping: Bool {
        return true
    }

    private(set) var contentOffset: Point = .zero
    private var contentSize: Size = .zero

    override func performLayout() {
        let viewportSize = self.frame.size
        let contentInsets = resolvedContentInsets()
        let proposedWidth: Float? = axis.contains(.horizontal) ? nil : viewportSize.width
        let proposedHeight: Float? = axis.contains(.vertical) ? nil : viewportSize.height
        let proposal = ProposedViewSize(width: proposedWidth, height: proposedHeight)
        let measuredContentSize = super.sizeThatFits(proposal)

        let measuredWidth = measuredContentSize.width.isFinite ? measuredContentSize.width : viewportSize.width
        let measuredHeight = measuredContentSize.height.isFinite ? measuredContentSize.height : viewportSize.height

        let insetWidth = contentInsets.leading + contentInsets.trailing
        let insetHeight = contentInsets.top + contentInsets.bottom
        let contentWidth = axis.contains(.horizontal) ? max(measuredWidth + insetWidth, viewportSize.width) : viewportSize.width
        let contentHeight = axis.contains(.vertical) ? max(measuredHeight + insetHeight, viewportSize.height) : viewportSize.height
        self.contentSize = Size(width: contentWidth, height: contentHeight)

        let width = max(0, contentSize.width - viewportSize.width)
        let height = max(0, contentSize.height - viewportSize.height)
        self.contentOffsetBounds = Rect(x: 0, y: 0, width: width, height: height)
        if case .idle = state {
            self.contentOffset = clampOffset(self.contentOffset)
        }

        let contentOrigin = Point(
            x: crossAxisOrigin(
                scrollsOnAxis: axis.contains(.horizontal),
                measured: measuredWidth,
                viewport: viewportSize.width
            ),
            y: crossAxisOrigin(
                scrollsOnAxis: axis.contains(.vertical),
                measured: measuredHeight,
                viewport: viewportSize.height
            )
        )

        let insetContentSize = Size(
            width: max(0, contentSize.width - insetWidth),
            height: max(0, contentSize.height - insetHeight)
        )

        super
            .performLayout(
                in: Rect(
                    origin: Point(
                        x: contentOrigin.x + contentInsets.leading,
                        y: contentOrigin.y + contentInsets.top
                    ),
                    size: insetContentSize
                ),
                proposal: ProposedViewSize(insetContentSize)
            )
    }

    override func hitTest(_ point: Point, with event: any InputEvent) -> ViewNode? {
        guard self.point(inside: point, with: event) else {
            return nil
        }

        let contentPoint = point + contentOffset
        if let mouse = event as? MouseEvent {
            if mouse.button == .scrollWheel {
                if let nested = super.hitTest(contentPoint, with: mouse) as? ScrollViewNode,
                   nested.acceptsWheelEvent(mouse) {
                    return nested
                }
                return self
            }
            if (mouse.button == .left && mouse.phase == .began || mouse.button == .none),
               scrollIndicator(at: point) != nil {
                return self
            }
        }

        if let childHit = super.hitTest(contentPoint, with: event) {
            // Static text has no touch action. Capture its drag in the scroll view,
            // while buttons, editors and gesture nodes keep their own hit targets.
            if event is TouchEvent, childHit is TextViewNode {
                return self
            }
            return childHit
        }

        // For touch events, claim the hit ourselves so drag-to-scroll works
        if event is TouchEvent {
            return self
        }

        return nil
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        if proposal == .zero {
            return .zero
        }

        let proposedWidth = finiteDimension(proposal.width)
        let proposedHeight = finiteDimension(proposal.height)
        let contentProposal = ProposedViewSize(
            width: axis.contains(.horizontal) ? nil : proposedWidth,
            height: axis.contains(.vertical) ? nil : proposedHeight
        )
        // A scrolling axis has zero ideal extent. Only an unspecified cross axis
        // needs content measurement here. Layout still computes the full scroll range.
        let needsWidth = !axis.contains(.horizontal) && proposedWidth == nil && proposal.width != .infinity
        let needsHeight = !axis.contains(.vertical) && proposedHeight == nil && proposal.height != .infinity
        let measuredContentSize = needsWidth || needsHeight ? super.sizeThatFits(contentProposal) : .zero

        let width = resolvedDimension(
            proposed: proposal.width,
            measured: measuredContentSize.width,
            isScrollAxis: axis.contains(.horizontal)
        )
        let height = resolvedDimension(
            proposed: proposal.height,
            measured: measuredContentSize.height,
            isScrollAxis: axis.contains(.vertical)
        )

        return Size(width: max(0, width), height: max(0, height))
    }

    enum State {
        case idle
        case dragging(initialOffset: Point)
        case animating
    }

    private var accumulativePoint: Point = .zero
    private var state: State = .idle
    private var velocity: Point = .zero
    private var velocityTracker: [(time: TimeInterval, position: Point)] = []
    private var timeSinceLastScroll: Float = 0

    static let decelerationFriction: Float = 1.0
    static let scrollTimeout: Float = 0.05
    static let springStiffness: Float = 400
    static let springDamping: Float = 40
    #if os(iOS)
        static let rubberBandCoefficient: Float = 0.55
    #else
        static let rubberBandCoefficient: Float = 0.02
    #endif
    static let animationThreshold: Float = 0.5

    private var lastScrollEvent: TimeInterval?
    private var wheelInteractionUsesExplicitPhases = false
    private static let wheelStep: Float = 100

    override func onMouseEvent(_ event: MouseEvent) {
        guard event.button == .scrollWheel else {
            handleIndicatorMouseEvent(event)
            return
        }
        guard indicatorDrag == nil else {
            return
        }

        if event.phase == .changed && !event.hasPreciseScrollingDeltas && !wheelInteractionUsesExplicitPhases {
            stopScrolling()
            setContentOffset(clampOffset(contentOffset - event.scrollDelta * Self.wheelStep), deferringWheelRefresh: true)
            return
        }

        switch event.phase {
        case .began:
            beginWheelInteraction(explicitPhases: true)
            recordWheelEvent(at: event.time)
            applyWheelDelta(event.scrollDelta)
        case .changed:
            if !isWheelInteractionActive {
                beginWheelInteraction(explicitPhases: false)
            }
            recordWheelEvent(at: event.time)
            applyWheelDelta(event.scrollDelta)
        case .ended,
            .cancelled:
            finishWheelInteraction()
        }
    }

    override func onTouchesEvent(_ touches: Set<TouchEvent>) {
        guard let touch = touches.first else {
            return
        }

        switch touch.phase {
        case .began:
            velocity = .zero
            lastScrollEvent = nil
            timeSinceLastScroll = 0
            accumulativePoint = .zero
            velocityTracker = []
            state = .dragging(initialOffset: self.contentOffset)
        case .moved:
            guard case let .dragging(initialOffset) = state else {
                return
            }
            accumulativePoint.x += touch.location.x - (lastTouchLocation?.x ?? touch.location.x)
            accumulativePoint.y += touch.location.y - (lastTouchLocation?.y ?? touch.location.y)
            let rawOffset = Point(
                x: initialOffset.x - accumulativePoint.x,
                y: initialOffset.y - accumulativePoint.y
            )
            setContentOffset(rubberBandOffset(rawOffset))

            velocityTracker.append((time: touch.time, position: touch.location))
            if velocityTracker.count > 5 {
                velocityTracker.removeFirst()
            }
        case .ended,
            .cancelled:
            let releaseVelocity = calculateReleaseVelocity()
            let overscroll = calculateOverscroll(contentOffset)

            if overscroll != .zero || (releaseVelocity.x * releaseVelocity.x + releaseVelocity.y * releaseVelocity.y) > 1 {
                velocity = releaseVelocity
                state = .animating
            } else {
                state = .idle
            }

            accumulativePoint = .zero
            velocityTracker = []
        }

        lastTouchLocation = touch.location
        if touch.phase == .ended || touch.phase == .cancelled {
            lastTouchLocation = nil
        }
    }

    private var lastTouchLocation: Point?

    // MARK: - Bounce Animation

    override func update(_ deltaTime: TimeInterval) {
        super.update(deltaTime)

        if !wheelInteractionUsesExplicitPhases, lastScrollEvent != nil, case .dragging = state {
            timeSinceLastScroll += deltaTime
            if timeSinceLastScroll >= Self.scrollTimeout {
                finishWheelInteraction()
            }
        }

        guard case .animating = state, deltaTime > 0 else {
            return
        }

        var newOffset = contentOffset
        var finished = true

        if axis.contains(.vertical) {
            if !updateBounceAxis(
                offset: &newOffset.y,
                velocity: &velocity.y,
                minBound: contentOffsetBounds.minY,
                maxBound: contentOffsetBounds.maxY,
                dimension: frame.size.height,
                dt: deltaTime
            ) {
                finished = false
            }
        }

        if axis.contains(.horizontal) {
            if !updateBounceAxis(
                offset: &newOffset.x,
                velocity: &velocity.x,
                minBound: contentOffsetBounds.minX,
                maxBound: contentOffsetBounds.maxX,
                dimension: frame.size.width,
                dt: deltaTime
            ) {
                finished = false
            }
        }

        setContentOffset(newOffset)

        if finished {
            setContentOffset(clampOffset(contentOffset))
            velocity = .zero
            state = .idle
        }
    }

    private func updateBounceAxis(
        offset: inout Float,
        velocity: inout Float,
        minBound: Float,
        maxBound: Float,
        dimension _: Float,
        dt: Float
    ) -> Bool {
        let overscroll: Float
        if offset < minBound {
            overscroll = offset - minBound
        } else if offset > maxBound {
            overscroll = offset - maxBound
        } else {
            overscroll = 0
        }
        let startedBelowBounds = offset < minBound
        let startedAboveBounds = offset > maxBound

        if overscroll != 0 {
            let springForce = -Self.springStiffness * overscroll
            let dampingForce = -Self.springDamping * velocity
            velocity += (springForce + dampingForce) * dt
        } else {
            velocity *= max(0, 1 - Self.decelerationFriction * dt)
        }

        offset += velocity * dt

        if startedBelowBounds && offset >= minBound {
            offset = minBound
            velocity = .zero
            return true
        }

        if startedAboveBounds && offset <= maxBound {
            offset = maxBound
            velocity = .zero
            return true
        }

        if overscroll == 0 {
            if offset < minBound {
                offset = minBound
                velocity = .zero
                return true
            }
            if offset > maxBound {
                offset = maxBound
                velocity = .zero
                return true
            }
        }

        let currentOverscroll: Float
        if offset < minBound {
            currentOverscroll = minBound - offset
        } else if offset > maxBound {
            currentOverscroll = offset - maxBound
        } else {
            currentOverscroll = 0
        }

        return abs(velocity) < Self.animationThreshold && currentOverscroll < Self.animationThreshold
    }

    private func acceptsWheelEvent(_ event: MouseEvent) -> Bool {
        let horizontal = contentOffsetBounds.width > 0
        let vertical = contentOffsetBounds.height > 0
        if event.scrollDelta == .zero {
            return horizontal || vertical
        }
        return (horizontal && canScroll(offset: contentOffset.x, limit: contentOffsetBounds.maxX, delta: event.scrollDelta.x))
            || (vertical && canScroll(offset: contentOffset.y, limit: contentOffsetBounds.maxY, delta: event.scrollDelta.y))
    }

    private func canScroll(offset: Float, limit: Float, delta: Float) -> Bool {
        if delta < 0 {
            return offset < limit
        }
        if delta > 0 {
            return offset > 0
        }
        return false
    }

    private var isWheelInteractionActive: Bool {
        if case .dragging = state {
            return true
        }

        return false
    }

    private func beginWheelInteraction(explicitPhases: Bool) {
        accumulativePoint = .zero
        velocity = .zero
        timeSinceLastScroll = 0
        lastScrollEvent = nil
        wheelInteractionUsesExplicitPhases = explicitPhases
        state = .dragging(initialOffset: self.contentOffset)
    }

    private func recordWheelEvent(at time: TimeInterval) {
        timeSinceLastScroll = 0
        lastScrollEvent = time
    }

    private func applyWheelDelta(_ delta: Point) {
        guard case let .dragging(initialOffset) = state else {
            return
        }

        accumulativePoint += delta * Self.wheelStep
        setContentOffset(rubberBandOffset(initialOffset - accumulativePoint), deferringWheelRefresh: true)
    }

    private func finishWheelInteraction() {
        lastScrollEvent = nil
        timeSinceLastScroll = 0
        accumulativePoint = .zero
        wheelInteractionUsesExplicitPhases = false

        if calculateOverscroll(contentOffset) != .zero {
            velocity = .zero
            state = .animating
        } else if case .dragging = state {
            state = .idle
        }
    }

    private func stopScrolling() {
        finishWheelInteraction()
        velocity = .zero
        state = .idle
    }

    func cancelCapturedWheel() {
        stopScrolling()
        setContentOffset(clampOffset(contentOffset))
    }

    // MARK: - Rubber Band

    private func rubberBandOffset(_ offset: Point) -> Point {
        var result = contentOffset
        if axis.contains(.vertical) {
            result.y = rubberBandClamp(
                offset.y,
                min: contentOffsetBounds.minY,
                max: contentOffsetBounds.maxY,
                dimension: frame.size.height
            )
        }
        if axis.contains(.horizontal) {
            result.x = rubberBandClamp(
                offset.x,
                min: contentOffsetBounds.minX,
                max: contentOffsetBounds.maxX,
                dimension: frame.size.width
            )
        }
        return result
    }

    private func rubberBandClamp(_ value: Float, min minBound: Float, max maxBound: Float, dimension: Float) -> Float {
        if value < minBound {
            return minBound - rubberBandDistance(minBound - value, dimension: dimension)
        } else if value > maxBound {
            return maxBound + rubberBandDistance(value - maxBound, dimension: dimension)
        }
        return value
    }

    @inline(__always)
    private func rubberBandDistance(_ distance: Float, dimension: Float) -> Float {
        guard dimension > 0 else {
            return 0
        }
        let c = Self.rubberBandCoefficient
        return (1 - 1 / (distance * c / dimension + 1)) * dimension
    }

    // MARK: - Velocity Tracking

    private func calculateReleaseVelocity() -> Point {
        guard
            velocityTracker.count >= 2,
            let first = velocityTracker.first,
            let last = velocityTracker.last
        else {
            return .zero
        }
        let dt = last.time - first.time
        guard dt > 0.001 else {
            return .zero
        }
        return Point(
            x: axis.contains(.horizontal) ? -(last.position.x - first.position.x) / dt : 0,
            y: axis.contains(.vertical) ? -(last.position.y - first.position.y) / dt : 0
        )
    }

    private func calculateOverscroll(_ offset: Point) -> Point {
        var result = Point.zero
        if axis.contains(.vertical) {
            if offset.y < contentOffsetBounds.minY {
                result.y = offset.y - contentOffsetBounds.minY
            } else if offset.y > contentOffsetBounds.maxY {
                result.y = offset.y - contentOffsetBounds.maxY
            }
        }
        if axis.contains(.horizontal) {
            if offset.x < contentOffsetBounds.minX {
                result.x = offset.x - contentOffsetBounds.minX
            } else if offset.x > contentOffsetBounds.maxX {
                result.x = offset.x - contentOffsetBounds.maxX
            }
        }
        return result
    }

    private var contentOffsetBounds: Rect = .zero

    private func clampOffset(_ offset: Point) -> Point {
        var clamped = self.contentOffset
        if axis.contains(.vertical) {
            clamped.y = clamp(offset.y, contentOffsetBounds.minY, contentOffsetBounds.maxY)
        }

        if axis.contains(.horizontal) {
            clamped.x = clamp(offset.x, contentOffsetBounds.minX, contentOffsetBounds.maxX)
        }

        return clamped
    }

    // Wheel offsets still advance for every input. A consecutive wheel run only
    // needs to mount the rows and invalidate drawing for its final offset.
    private static var deferredWheelScrolls: [ObjectIdentifier: ScrollViewNode]?

    static func beginWheelBatch() {
        precondition(deferredWheelScrolls == nil)
        deferredWheelScrolls = [:]
    }

    static func finishWheelBatch() {
        guard let scrolls = deferredWheelScrolls else {
            return
        }
        deferredWheelScrolls = nil
        for scroll in scrolls.values {
            scroll.refreshAfterContentOffsetChange()
        }
    }

    private func setContentOffset(_ newValue: Point, deferringWheelRefresh: Bool = false) {
        guard contentOffset != newValue else {
            return
        }

        contentOffset = newValue
        ContextMenuPresentationCenter.viewportDidChange(in: owner)
        if deferringWheelRefresh, Self.deferredWheelScrolls != nil {
            Self.deferredWheelScrolls?[ObjectIdentifier(self)] = self
        } else {
            refreshAfterContentOffsetChange()
        }
    }

    private func refreshAfterContentOffsetChange() {
        _ = refreshLazyScrollContent()
        invalidateViewport()
    }

    private func invalidateViewport() {
        invalidateNearestLayer()
        owner?.containerView?.setNeedsDisplay(in: visualAbsoluteFrame())
    }

    private func resolvedContentInsets() -> EdgeInsets {
        if let contentInsets {
            return contentInsets
        }
        if extendsUnderNavigationBar, !respectsSafeArea || !environment._scrollViewRespectsSafeArea {
            return EdgeInsets(top: axis.contains(.vertical) ? resolvedNavigationInset() : 0, leading: 0, bottom: 0, trailing: 0)
        }
        guard respectsSafeArea && environment._scrollViewRespectsSafeArea else {
            return EdgeInsets()
        }
        let safeAreaInsets = environment.safeAreaInsets
        return EdgeInsets(
            top: axis.contains(.vertical) ? safeAreaInsets.top : 0,
            leading: axis.contains(.horizontal) ? safeAreaInsets.leading : 0,
            bottom: axis.contains(.vertical) ? safeAreaInsets.bottom : 0,
            trailing: axis.contains(.horizontal) ? safeAreaInsets.trailing : 0
        )
    }

    private func resolvedNavigationInset() -> Float {
        var ancestor = parent
        while let node = ancestor {
            if let navigation = node as? NavigationStackNode {
                return navigation.scrollContentNavigationInset
            }
            ancestor = node.parent
        }
        return environment.navigationBarContentInset
    }

    override func draw(with context: UIGraphicsContext) {
        var context = context
        context.environment = environment
        drawClippedContent(in: &context) { contentContext in
            super.draw(with: contentContext)
        }
        context.translateBy(x: frame.origin.x, y: -frame.origin.y)
        for indicator in scrollIndicators {
            let rect = indicator.rect
            let shape = RoundedRectangleShape(cornerRadius: min(rect.width, rect.height) * 0.5)
            let opacity: Float
            if indicatorDrag?.axis == indicator.axis {
                opacity = 0.8
            } else {
                opacity = hoveredIndicator == indicator.axis ? 0.65 : 0.45
            }
            context.fill(shape.path(in: rect), with: .white.opacity(opacity))
        }
    }

    private func drawClippedContent(in context: inout UIGraphicsContext, draw: (UIGraphicsContext) -> Void) {
        // The viewport follows the containing view and ancestor scrolling.
        let usesScissor = context.pushTransformedClipRect(frame)
        if !usesScissor {
            context.pushClipPath(RectangleShape().path(in: frame))
        }
        var contentContext = context
        contentContext.translateBy(x: -contentOffset.x, y: contentOffset.y)
        draw(contentContext)
        if usesScissor {
            context.popClipRect()
        } else {
            context.popClipPath()
        }
    }

    private struct ScrollIndicator {
        static let inset: Float = 3
        static let thickness: Float = 4

        let axis: Axis
        let rect: Rect
        let travel: Float
        let offsetRange: Float

        init(axis: Axis, viewport: Size, offsetRange: Float, offset: Float, reservesCorner: Bool) {
            self.axis = axis
            self.offsetRange = offsetRange
            let vertical = axis == .vertical
            let length = vertical ? viewport.height : viewport.width
            let breadth = vertical ? viewport.width : viewport.height
            let corner = reservesCorner ? Self.inset + Self.thickness : 0
            let track = max(0, length - Self.inset * 2 - corner)
            let minimumThumb = min(24, track * 0.75)
            let thumb = max(minimumThumb, track * length / (length + offsetRange))
            travel = track - thumb
            let along = Self.inset + travel * clamp(offset / offsetRange, 0, 1)
            let across = breadth - Self.inset - Self.thickness
            rect = vertical
                ? Rect(x: across, y: along, width: Self.thickness, height: thumb)
                : Rect(x: along, y: across, width: thumb, height: Self.thickness)
        }

        func contains(_ point: Point) -> Bool {
            let crossAxisSlop: Float = 3
            if axis == .vertical {
                return point.x >= rect.minX - crossAxisSlop && point.x <= rect.maxX + crossAxisSlop
                    && point.y >= rect.minY && point.y <= rect.maxY
            }
            return point.y >= rect.minY - crossAxisSlop && point.y <= rect.maxY + crossAxisSlop
                && point.x >= rect.minX && point.x <= rect.maxX
        }

        func grabOffset(at point: Point) -> Float {
            axis == .vertical ? point.y - rect.minY : point.x - rect.minX
        }

        func contentOffset(at point: Point, grabOffset: Float) -> Float {
            let along = axis == .vertical ? point.y : point.x
            return clamp((along - Self.inset - grabOffset) / travel, 0, 1) * offsetRange
        }
    }

    private var hoveredIndicator: Axis?
    private var indicatorDrag: (axis: Axis, grabOffset: Float)?

    /// Indicator bounds remain in viewport coordinates, independent of content translation.
    var scrollIndicatorRects: [Rect] {
        scrollIndicators.map(\.rect)
    }

    private var scrollIndicators: [ScrollIndicator] {
        guard showsIndicators, frame.width >= 10, frame.height >= 10 else {
            return []
        }
        let vertical = contentOffsetBounds.height > 0.5
        let horizontal = contentOffsetBounds.width > 0.5
        var indicators: [ScrollIndicator] = []
        if vertical {
            indicators.append(ScrollIndicator(
                axis: .vertical,
                viewport: frame.size,
                offsetRange: contentOffsetBounds.height,
                offset: contentOffset.y,
                reservesCorner: horizontal
            ))
        }
        if horizontal {
            indicators.append(ScrollIndicator(
                axis: .horizontal,
                viewport: frame.size,
                offsetRange: contentOffsetBounds.width,
                offset: contentOffset.x,
                reservesCorner: vertical
            ))
        }
        return indicators
    }

    private func scrollIndicator(at point: Point) -> ScrollIndicator? {
        guard environment.isEnabled else {
            return nil
        }
        return scrollIndicators.first { $0.travel > 0 && $0.contains(point) }
    }

    private func setHoveredIndicator(_ axis: Axis?) {
        guard hoveredIndicator != axis else {
            return
        }
        hoveredIndicator = axis
        invalidateViewport()
    }

    override func onMouseLeave() {
        setHoveredIndicator(nil)
    }

    func cancelIndicatorDrag() {
        guard indicatorDrag != nil else {
            return
        }
        indicatorDrag = nil
        invalidateViewport()
    }

    private func handleIndicatorMouseEvent(_ event: MouseEvent) {
        guard event.button == .none || event.button == .left else {
            return
        }
        let container = owner?.containerView
        let position = container?.convert(event.mousePosition, from: container?.window) ?? event.mousePosition
        let point = position - visualAbsoluteFrame().origin

        if event.button == .none {
            cancelIndicatorDrag()
            setHoveredIndicator(scrollIndicator(at: point)?.axis)
            return
        }

        switch event.phase {
        case .began:
            guard let indicator = scrollIndicator(at: point) else {
                return
            }
            cancelCapturedWheel()
            indicatorDrag = (indicator.axis, indicator.grabOffset(at: point))
            invalidateViewport()
        case .changed, .ended, .cancelled:
            guard let drag = indicatorDrag else {
                return
            }
            if event.phase != .cancelled,
               let indicator = scrollIndicators.first(where: { $0.axis == drag.axis && $0.travel > 0 }) {
                let value = indicator.contentOffset(at: point, grabOffset: drag.grabOffset)
                let offset = drag.axis == .vertical ? Point(contentOffset.x, value) : Point(value, contentOffset.y)
                setContentOffset(offset)
            }
            if event.phase != .changed {
                cancelIndicatorDrag()
                setHoveredIndicator(event.phase == .ended ? scrollIndicator(at: point)?.axis : nil)
            }
        }
    }

    override func drawInspectionLayoutBounds(with context: UIGraphicsContext) {
        let viewportContext = inspectionLocalContext(from: context)
        drawInspectionLayoutBorder(with: viewportContext)

        var contentContext = context
        contentContext.environment = environment
        drawClippedContent(in: &contentContext) { context in
            var context = context
            context.translateBy(x: frame.origin.x, y: -frame.origin.y)
            super.drawInspectionChildLayoutBounds(with: context)
        }
    }

    override func drawInspectionSelectionBounds(
        with context: UIGraphicsContext,
        mode: UIDebugOverlayMode,
        focusedNode: ViewNode?,
        hitTestNode: ViewNode?
    ) {
        let viewportContext = inspectionLocalContext(from: context)
        drawInspectionSelectionBorderIfNeeded(
            with: viewportContext,
            mode: mode,
            focusedNode: focusedNode,
            hitTestNode: hitTestNode
        )

        var contentContext = context
        contentContext.environment = environment
        drawClippedContent(in: &contentContext) { context in
            var context = context
            context.translateBy(x: frame.origin.x, y: -frame.origin.y)
            super.drawInspectionChildSelectionBounds(
                with: context,
                mode: mode,
                focusedNode: focusedNode,
                hitTestNode: hitTestNode
            )
        }
    }

    override func drawInspectionRedrawFlashes(
        with context: UIGraphicsContext,
        baselineRevision: UInt64
    ) {
        let viewportContext = inspectionLocalContext(from: context)
        drawInspectionRedrawFlashIfNeeded(
            with: viewportContext,
            baselineRevision: baselineRevision
        )

        var contentContext = context
        contentContext.environment = environment
        drawClippedContent(in: &contentContext) { context in
            var context = context
            context.translateBy(x: frame.origin.x, y: -frame.origin.y)
            super.drawInspectionChildRedrawFlashes(
                with: context,
                baselineRevision: baselineRevision
            )
        }
    }

    func scrollToViewNodeIfFoundIt(_ id: AnyHashable, anchor: AnchorPoint? = nil) {
        if refreshLazyScrollContent() {
            performLayout()
        }

        if let foundedNode = self.findNodeById(id) {
            let targetFrame = frameInScrollContent(for: foundedNode)
            scrollToContentFrame(targetFrame, anchor: anchor)
            return
        }

        guard let targetFrame = lazyScrollTargetFrame(for: id) else {
            return
        }

        scrollToContentFrame(targetFrame, anchor: anchor)
    }

    func scrollToNodeIfDescendant(_ node: ViewNode, anchor: AnchorPoint? = nil) -> Bool {
        guard self.containsDescendant(node) else {
            return false
        }

        scrollToContentFrame(frameInScrollContent(for: node), anchor: anchor)
        return true
    }

    func scrollToVisibleRect(_ rect: Rect, in node: ViewNode, padding: EdgeInsets = .zero) -> Bool {
        guard self.containsDescendant(node) else {
            return false
        }

        var origin = rect.origin + node.frame.origin
        var current = node.parent
        while let currentNode = current, currentNode !== self {
            origin += currentNode.frame.origin
            current = currentNode.parent
        }

        let target = Rect(origin: origin, size: rect.size)
        var offset = contentOffset

        if axis.contains(.horizontal) {
            let visibleMinX = contentOffset.x + padding.leading
            let visibleMaxX = contentOffset.x + frame.width - padding.trailing

            if target.minX < visibleMinX {
                offset.x = target.minX - padding.leading
            } else if target.maxX > visibleMaxX {
                offset.x = target.maxX - frame.width + padding.trailing
            }
        }

        if axis.contains(.vertical) {
            let visibleMinY = contentOffset.y + padding.top
            let visibleMaxY = contentOffset.y + frame.height - padding.bottom

            if target.minY < visibleMinY {
                offset.y = target.minY - padding.top
            } else if target.maxY > visibleMaxY {
                offset.y = target.maxY - frame.height + padding.bottom
            }
        }

        setContentOffset(clampOffset(offset))
        return true
    }

    func adjustVerticalOffset(by delta: Float, from previous: Point) {
        guard axis.contains(.vertical), contentOffset == previous else {
            return
        }
        setContentOffset(clampOffset(Point(previous.x, previous.y + delta)))
    }

    func isNearBottom(threshold: Float) -> Bool {
        let remaining = contentSize.height - frame.height - contentOffset.y
        return remaining <= threshold
    }

    private func containsDescendant(_ node: ViewNode) -> Bool {
        var current: ViewNode? = node
        while let currentNode = current {
            if currentNode === self {
                return true
            }
            current = currentNode.parent
        }
        return false
    }

    @inline(__always)
    private func finiteDimension(_ value: Float?) -> Float? {
        guard let value, value.isFinite else {
            return nil
        }

        return value
    }

    @inline(__always)
    private func resolvedDimension(
        proposed: Float?,
        measured: Float,
        isScrollAxis: Bool
    ) -> Float {
        if proposed == .infinity {
            return .infinity
        }

        if let proposed, proposed.isFinite {
            return proposed
        }

        // ScrollView should not claim content size as "ideal" along scrolling axis.
        // Otherwise parent stacks size it to content and overflow becomes zero.
        if isScrollAxis {
            return 0
        }

        return measured.isFinite ? measured : 0
    }

    private func crossAxisOrigin(
        scrollsOnAxis: Bool,
        measured: Float,
        viewport: Float
    ) -> Float {
        guard !scrollsOnAxis, measured.isFinite, measured < viewport else {
            return 0
        }

        return (viewport - measured) * 0.5
    }

    private func scrollToContentFrame(_ frame: Rect, anchor: AnchorPoint?) {
        let anchor = anchor ?? .zero
        let offset = Point(
            x: frame.minX + frame.width * anchor.x - self.frame.width * anchor.x,
            y: frame.minY + frame.height * anchor.y - self.frame.height * anchor.y
        )

        setContentOffset(clampOffset(offset))
    }

    private func frameInScrollContent(for node: ViewNode) -> Rect {
        var origin = node.frame.origin
        var current = node.parent
        while let currentNode = current, currentNode !== self {
            origin += currentNode.frame.origin
            current = currentNode.parent
        }

        return Rect(origin: origin, size: node.frame.size)
    }

    private func lazyScrollTargetFrame(for id: AnyHashable) -> Rect? {
        lazyScrollTargetFrame(in: self, for: id)
    }

    private func lazyScrollTargetFrame(in node: ViewNode, for id: AnyHashable) -> Rect? {
        if let resolver = node as? LazyScrollTargetResolving,
            let frame = resolver.estimatedFrameForScrollTarget(id: id) {
            var origin = frame.origin
            var current: ViewNode? = node
            while let currentNode = current, currentNode !== self {
                origin += currentNode.frame.origin
                current = currentNode.parent
            }
            return Rect(origin: origin, size: frame.size)
        }

        guard let container = node as? ViewContainerNode else {
            if let modifier = node as? ViewModifierNode {
                return lazyScrollTargetFrame(in: modifier.contentNode, for: id)
            }
            return nil
        }

        for child in container.nodes {
            if let frame = lazyScrollTargetFrame(in: child, for: id) {
                return frame
            }
        }

        return nil
    }

    private func refreshLazyScrollContent() -> Bool {
        refreshLazyScrollContent(in: self)
    }

    private func refreshLazyScrollContent(in node: ViewNode) -> Bool {
        if node !== self, let resolver = node as? LazyScrollTargetResolving {
            resolver.refreshVisibleContent()
            return true
        }

        guard let container = node as? ViewContainerNode else {
            if let modifier = node as? ViewModifierNode {
                return refreshLazyScrollContent(in: modifier.contentNode)
            }
            return false
        }

        var didRefresh = false
        for child in container.nodes {
            didRefresh = refreshLazyScrollContent(in: child) || didRefresh
        }
        return didRefresh
    }
}
