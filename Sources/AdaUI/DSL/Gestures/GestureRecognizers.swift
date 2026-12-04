//
//  GestureRecognizers.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 25.03.2025.
//

import AdaInput
import AdaUtils
import Math

// MARK: - TapGestureRecognizer

@MainActor
final class TapGestureRecognizer: GestureRecognizer {
    private let requiredCount: Int
    private var tapCount: Int = 0
    private let onEnded: () -> Void

    init(count: Int, onEnded: @escaping () -> Void) {
        self.requiredCount = count
        self.onEnded = onEnded
    }

    override func mouseEventBegan(_ event: MouseEvent) {
        guard event.button == .left else {
            return
        }
        setState(.began)
    }

    override func mouseEventEnded(_ event: MouseEvent) {
        guard event.button == .left else {
            return
        }
        tapCount += 1
        if tapCount >= requiredCount {
            onEnded()
            tapCount = 0
            reset()
        }
    }

    override func mouseEventCancelled(_: MouseEvent) {
        tapCount = 0
        reset()
    }

    override func touchesBegan(_: Set<TouchEvent>) {
        setState(.began)
    }

    override func touchesEnded(_: Set<TouchEvent>) {
        tapCount += 1
        if tapCount >= requiredCount {
            onEnded()
            tapCount = 0
            reset()
        }
    }

    override func touchesCancelled(_: Set<TouchEvent>) {
        tapCount = 0
        reset()
    }

    override func onCancelled() {
        tapCount = 0
    }
}

// MARK: - LongPressGestureRecognizer

@MainActor
final class LongPressGestureRecognizer: GestureRecognizer {
    private let minimumDuration: TimeInterval
    private let onEnded: () -> Void

    private var pressStartTime: TimeInterval?
    private var elapsed: TimeInterval = 0
    private var fired: Bool = false

    override var needsFrameUpdates: Bool {
        (state == .began || state == .changed) && !fired
    }

    init(minimumDuration: TimeInterval, onEnded: @escaping () -> Void) {
        self.minimumDuration = minimumDuration
        self.onEnded = onEnded
    }

    override func mouseEventBegan(_ event: MouseEvent) {
        guard event.button == .left else {
            return
        }
        pressStartTime = event.time
        elapsed = 0
        fired = false
        setState(.began)
    }

    override func mouseEventEnded(_: MouseEvent) {
        pressStartTime = nil
        elapsed = 0
        reset()
    }

    override func mouseEventCancelled(_: MouseEvent) {
        pressStartTime = nil
        elapsed = 0
        reset()
    }

    override func touchesBegan(_ touches: Set<TouchEvent>) {
        guard let first = touches.first else {
            return
        }
        pressStartTime = first.time
        elapsed = 0
        fired = false
        setState(.began)
    }

    override func touchesEnded(_: Set<TouchEvent>) {
        pressStartTime = nil
        elapsed = 0
        reset()
    }

    override func touchesCancelled(_: Set<TouchEvent>) {
        pressStartTime = nil
        elapsed = 0
        reset()
    }

    override func update(_ deltaTime: TimeInterval) {
        guard state == .began || state == .changed, !fired else {
            return
        }
        elapsed += deltaTime
        if elapsed >= minimumDuration {
            fired = true
            setState(.ended)
            onEnded()
            reset()
        }
    }

    override func onCancelled() {
        pressStartTime = nil
        elapsed = 0
        fired = false
    }
}

// MARK: - DragGestureRecognizer

@MainActor
final class DragGestureRecognizer: GestureRecognizer {
    private let minimumDistance: Float
    private let minimumPressDuration: TimeInterval
    private var touchStart: TouchEvent?
    private var touchElapsed: TimeInterval = 0

    var isHeldTouchDrag: Bool { minimumPressDuration > 0 && touchStart != nil && state == .changed }

    override var needsFrameUpdates: Bool {
        minimumPressDuration > 0 && touchStart != nil && state == .began
    }

    func shouldYieldToScroll(_ touch: TouchEvent) -> Bool {
        guard minimumPressDuration > 0, state == .began, let touchStart else {
            return false
        }
        let dx = touch.location.x - touchStart.location.x, dy = touch.location.y - touchStart.location.y
        return touch.time - touchStart.time < minimumPressDuration && dx * dx + dy * dy >= minimumDistance * minimumDistance
    }
    let coalescesMouseMoves: Bool
    private let requiresMouseRelease: Bool
    private let onChanged: ((DragGesture.Value) -> Void)?
    private let onEnded: ((DragGesture.Value) -> Void)?

    private var startLocation: Point?
    private var lastLocation: Point?

    init(
        minimumDistance: Float,
        minimumPressDuration: TimeInterval = 0,
        coalescesMouseMoves: Bool = false,
        requiresMouseRelease: Bool = false,
        onChanged: ((DragGesture.Value) -> Void)?,
        onEnded: ((DragGesture.Value) -> Void)?
    ) {
        self.minimumDistance = minimumDistance
        self.minimumPressDuration = minimumPressDuration
        self.coalescesMouseMoves = coalescesMouseMoves
        self.requiresMouseRelease = requiresMouseRelease
        self.onChanged = onChanged
        self.onEnded = onEnded
    }

    override func mouseEventBegan(_ event: MouseEvent) {
        guard event.button == .left else {
            return
        }
        startLocation = event.mousePosition
        lastLocation = event.mousePosition
        setState(.began)
    }

    override func mouseEventChanged(_ event: MouseEvent) {
        // A plain hover after capture means the platform missed the mouse-up
        // (for example, because it happened outside the window). End the drag
        // so it cannot keep consuming cursor movement without a pressed button.
        if event.button == .none, startLocation != nil {
            if requiresMouseRelease {
                mouseEventCancelled(event)
            } else {
                finishMouseDrag()
            }
            return
        }
        guard event.button == .left else {
            return
        }
        guard let start = startLocation else {
            return
        }

        let current = event.mousePosition
        lastLocation = current

        let dx = current.x - start.x
        let dy = current.y - start.y
        let distance = (dx * dx + dy * dy).squareRoot()

        // The threshold only starts a drag; returning near its origin must still update it.
        guard state == .changed || distance >= minimumDistance else {
            return
        }

        if state == .began {
            setState(.changed)
        }
        let value = DragGesture.Value(startLocation: start, location: current)
        onChanged?(value)
    }

    override func mouseEventEnded(_ event: MouseEvent) {
        guard event.button == .left else {
            return
        }
        if requiresMouseRelease {
            lastLocation = event.mousePosition
        }
        finishMouseDrag()
    }

    private func finishMouseDrag() {
        defer {
            startLocation = nil
            lastLocation = nil
            reset()
        }
        guard let start = startLocation, let current = lastLocation else {
            return
        }
        let value = DragGesture.Value(startLocation: start, location: current)
        onEnded?(value)
    }

    override func mouseEventCancelled(_: MouseEvent) {
        cancellationAction?()
        startLocation = nil
        lastLocation = nil
        reset()
    }

    override func touchesBegan(_ touches: Set<TouchEvent>) {
        guard let first = touches.first else {
            return
        }
        startLocation = first.location
        lastLocation = first.location
        touchStart = first
        touchElapsed = 0
        setState(.began)
    }

    override func touchesMoved(_ touches: Set<TouchEvent>) {
        guard let first = touches.first, let start = startLocation else {
            return
        }
        let current = first.location
        lastLocation = current
        touchElapsed = max(touchElapsed, first.time - (touchStart?.time ?? first.time))
        if minimumPressDuration > 0, touchElapsed < minimumPressDuration {
            return
        }

        let dx = current.x - start.x
        let dy = current.y - start.y
        let distance = (dx * dx + dy * dy).squareRoot()
        // The threshold only starts a drag; returning near its origin must still update it.
        guard state == .changed || distance >= minimumDistance else {
            return
        }

        if state == .began {
            setState(.changed)
        }
        let value = DragGesture.Value(startLocation: start, location: current)
        onChanged?(value)
    }

    override func touchesEnded(_ touches: Set<TouchEvent>) {
        defer {
            touchStart = nil
            startLocation = nil
            lastLocation = nil
            reset()
        }
        let finalLocation = requiresMouseRelease ? touches.first?.location ?? lastLocation : lastLocation
        guard let start = startLocation, let current = finalLocation else {
            return
        }
        if minimumPressDuration > 0, state != .changed {
            return
        }
        let value = DragGesture.Value(startLocation: start, location: current)
        onEnded?(value)
    }

    override func touchesCancelled(_: Set<TouchEvent>) {
        cancellationAction?()
        touchStart = nil
        startLocation = nil
        lastLocation = nil
        reset()
    }

    override func onCancelled() {
        touchStart = nil
        startLocation = nil
        lastLocation = nil
    }

    override func update(_ deltaTime: TimeInterval) {
        guard minimumPressDuration > 0, touchStart != nil, state == .began, let start = startLocation, let current = lastLocation else {
            return
        }
        touchElapsed += deltaTime
        if touchElapsed >= minimumPressDuration {
            setState(.changed)
            onChanged?(DragGesture.Value(startLocation: start, location: current))
        }
    }
}
