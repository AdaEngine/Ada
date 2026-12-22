import AdaInput
import AdaUtils
import struct Foundation.UUID
import Math

final class TextFieldAdjustmentViewNode: TextFieldViewNode {
    private struct Press {
        enum Direction { case pending, horizontal, vertical }

        let origin: Point
        let touch: TouchEvent?
        var lastX: Float
        var direction = Direction.pending
        var receivedRelativeMotion = false
    }

    private var adjustment: TextFieldHorizontalAdjustment
    private var press: Press?
    private var ownsFocus = false
    private var isEndingEditing = false
    private var hovered = false
    private var lastState = TextFieldHorizontalAdjustment.State.idle
    private weak var scrollingAncestor: ScrollViewNode?
    private weak var captureManager: UIWindowManager?
    private lazy var captureOwner = UUID()

    init(inputs: _ViewInputs, content: TextField, adjustment: TextFieldHorizontalAdjustment) {
        self.adjustment = adjustment
        super.init(inputs: inputs, content: content)
    }

    override var canBecomeFocused: Bool { environment.isEnabled }
    override var additionalLeadingTextInset: Float { adjustment.leadingInset }

    override func update(from newNode: ViewNode) {
        if let node = newNode as? TextFieldAdjustmentViewNode {
            let revisionChanged = node.adjustment.revision != adjustment.revision
            let editingOrAdjusting = isFocused || press?.direction == .horizontal
            if node.adjustment.identity != adjustment.identity || !node.environment.isEnabled || (revisionChanged && editingOrAdjusting) {
                interrupt()
            }
            adjustment = node.adjustment
        }
        super.update(from: newNode)
    }

    override func update(_ deltaTime: TimeInterval) {
        if (press?.direction == .horizontal || isFocused), !adjustment.isCurrent() { interrupt() }
        cancelLostCapture()
        super.update(deltaTime)
    }

    override func willMove(to parent: ViewNode?) {
        if parent == nil { interrupt() }
        super.willMove(to: parent)
    }

    override func onFocusChanged(isFocused: Bool) {
        ownsFocus = isFocused
        if !isFocused {
            if self.isFocused { endEditing(.focusLost) }
            cancelPress()
        }
        reportState()
    }

    override func onMouseEvent(_ event: MouseEvent) {
        guard environment.isEnabled else {
            return
        }
        if isFocused {
            super.onMouseEvent(event)
            return
        }
        guard event.button == .left || (event.phase == .changed && event.button == .none) else {
            return
        }
        cancelLostCapture()
        if captureManager == nil {
            hovered = visualAbsoluteFrame().contains(point: event.mousePosition)
            owner?.window?.windowManager.setCursorShape(hovered || press != nil ? .resizeLeftRight : .arrow)
        }
        if event.button == .none, press == nil {
            reportState()
            return
        }

        switch event.phase {
        case .began: startPress(at: event.mousePosition, touch: nil)
        case .changed:
            if captureManager != nil {
                moveCapturedMouse(event)
            } else {
                movePress(to: event.mousePosition, touch: nil, canCaptureMouse: event.button == .left)
            }
        case .ended: finishPress(at: event.mousePosition, touch: nil)
        case .cancelled: cancelPress()
        }
    }

    override func onMouseLeave() {
        hovered = false
        if press?.touch == nil { cancelPress() }
        reportState()
        super.onMouseLeave()
    }

    override func onTouchesEvent(_ touches: Set<TouchEvent>) {
        guard environment.isEnabled else {
            return
        }
        if isFocused {
            super.onTouchesEvent(touches)
            return
        }
        for touch in touches {
            if touch.phase == .began {
                startPress(at: touch.location, touch: touch)
                continue
            }
            guard press?.touch?.contactID == touch.contactID else { continue }
            switch touch.phase {
            case .began: break
            case .moved: movePress(to: touch.location, touch: touch)
            case .ended: finishPress(at: touch.location, touch: touch)
            case .cancelled: cancelPress(touch: touch)
            }
        }
    }

    override func onKeyEvent(_ event: KeyEvent) {
        guard ownsFocus, environment.isEnabled, event.status == .down else {
            return
        }
        if !adjustment.isCurrent() {
            interrupt()
            return
        }
        if isFocused {
            switch event.keyCode {
            case .enter: endEditing(.submit)
            case .escape: endEditing(.cancelled)
            default: super.onKeyEvent(event)
            }
            return
        }
        if press != nil {
            if event.keyCode == .escape { cancelPress() }
            return
        }
        switch event.keyCode {
        case .enter:
            if !adjustment.activate() { startEditing() }
        case .space: startEditing()
        case .arrowLeft, .arrowDown: adjustment.onAdjustment(.step(-1))
        case .arrowRight, .arrowUp: adjustment.onAdjustment(.step(1))
        default: break
        }
    }

    func claimsKeyBeforeShortcuts(_ event: KeyEvent) -> Bool {
        event.status == .down && ((event.keyCode == .escape && (isFocused || press != nil)) || (event.keyCode == .enter && isFocused))
    }

    private func startPress(at point: Point, touch: TouchEvent?) {
        guard press == nil else {
            return
        }
        press = Press(origin: point, touch: touch, lastX: point.x)
        reportState()
    }

    private func movePress(to point: Point, touch: TouchEvent?, canCaptureMouse: Bool = false) {
        guard var press, (press.touch == nil) == (touch == nil) else {
            return
        }
        guard adjustment.isCurrent() else {
            if press.direction != .pending { cancelPress(touch: touch) }
            return
        }
        let dx = point.x - press.origin.x
        let dy = point.y - press.origin.y
        let threshold: Float = touch == nil ? 5 : 9
        if press.direction == .pending {
            guard max(abs(dx), abs(dy)) >= threshold else {
                return
            }
            if abs(dy) >= abs(dx) {
                press.direction = .vertical
                if let firstTouch = press.touch {
                    scrollingAncestor = verticalScrollAncestor()
                    scrollingAncestor?.onTouchesEvent([firstTouch])
                }
            } else {
                press.direction = .horizontal
                press.lastX = press.origin.x + (dx < 0 ? -threshold : threshold)
                if canCaptureMouse { beginMouseCapture() }
            }
        }

        let delta = point.x - press.lastX
        press.lastX = point.x
        self.press = press
        reportState()
        if press.direction == .horizontal { adjustment.onAdjustment(.moved(delta: delta)) }
        if press.direction == .vertical, let touch, touch.phase == .moved { scrollingAncestor?.onTouchesEvent([touch]) }
    }

    private func finishPress(at point: Point, touch: TouchEvent?) {
        if captureManager == nil, let press, press.direction == .pending || (press.direction == .horizontal && press.lastX != point.x) {
            movePress(to: point, touch: touch)
        }
        guard let press, (press.touch == nil) == (touch == nil) else {
            return
        }
        self.press = nil
        endMouseCapture()
        guard adjustment.isCurrent() else {
            if press.direction == .horizontal { adjustment.onAdjustment(.cancelled) }
            reportState()
            return
        }
        switch press.direction {
        case .pending:
            if visualAbsoluteFrame().contains(point: point) { startEditing() }
        case .horizontal: adjustment.onAdjustment(.committed)
        case .vertical:
            if let touch { scrollingAncestor?.onTouchesEvent([touch]) }
        }
        scrollingAncestor = nil
        reportState()
    }

    private func cancelPress(touch: TouchEvent? = nil) {
        guard let press else {
            return
        }
        self.press = nil
        endMouseCapture()
        if press.direction == .horizontal { adjustment.onAdjustment(.cancelled) }
        if let scroll = scrollingAncestor, let contact = touch ?? press.touch {
            scroll.onTouchesEvent([
                TouchEvent(window: contact.window, location: contact.location, phase: .cancelled, time: contact.time, contactID: contact.contactID),
            ])
        }
        scrollingAncestor = nil
        reportState()
    }

    private func moveCapturedMouse(_ event: MouseEvent) {
        guard let press, event.button == .left else {
            return
        }
        guard adjustment.isCurrent() else {
            cancelPress()
            return
        }
        guard let delta = event.motionDelta?.x else {
            // The input batch can still contain absolute samples collected before native capture began.
            if !press.receivedRelativeMotion { movePress(to: event.mousePosition, touch: nil) }
            return
        }
        self.press?.receivedRelativeMotion = true
        if delta.isFinite, delta != 0 { adjustment.onAdjustment(.moved(delta: delta)) }
    }

    private func beginMouseCapture() {
        guard let window = owner?.window else {
            return
        }
        let manager = window.windowManager
        if manager.beginRelativeMouseCapture(in: window, owner: captureOwner, onEnd: { [weak self] in self?.cancelPress() }) {
            captureManager = manager
        }
    }

    private func endMouseCapture() {
        guard let manager = captureManager else {
            return
        }
        captureManager = nil
        manager.releaseMouseMode(owner: captureOwner)
    }

    private func cancelLostCapture() {
        if let manager = captureManager, manager.mouseMode(owner: captureOwner) != .captured {
            cancelPress()
        }
    }

    private func startEditing() {
        text = adjustment.beginEditing()
        super.onFocusChanged(isFocused: true)
        owner?.window?.windowManager.setCursorShape(.iBeam)
        selectAll()
        reportState()
    }

    private func endEditing(_ reason: TextFieldHorizontalAdjustment.EditingEnd) {
        // The completion callback can synchronously reconcile this node with a new revision.
        guard !isEndingEditing else {
            return
        }
        isEndingEditing = true
        defer { isEndingEditing = false }
        let result = adjustment.endEditing(text, adjustment.isCurrent() ? reason : .cancelled)
        guard result || reason != .submit else {
            return
        }
        super.onFocusChanged(isFocused: false)
        if hovered { owner?.window?.windowManager.setCursorShape(.resizeLeftRight) }
        reportState()
    }

    private func interrupt() {
        cancelPress()
        if isFocused { endEditing(.cancelled) }
    }

    private func verticalScrollAncestor() -> ScrollViewNode? {
        var current = parent
        while let node = current {
            if let scroll = node as? ScrollViewNode, scroll.axis.contains(.vertical) {
                return scroll
            }
            current = node.parent
        }
        return nil
    }

    private func reportState() {
        let state: TextFieldHorizontalAdjustment.State
        if isFocused {
            state = .editing
        } else if press?.direction == .horizontal {
            state = .adjusting
        } else if press?.direction == .pending {
            state = .pressed
        } else if ownsFocus {
            state = .focused
        } else {
            state = hovered ? .hover : .idle
        }
        guard lastState != state else {
            return
        }
        lastState = state
        adjustment.onStateChange(state)
    }
}
