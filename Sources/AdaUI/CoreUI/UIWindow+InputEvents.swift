@_spi(Internal) import AdaInput
import Math

extension UIWindow {
    /// Routes this frame's input while retaining the raw event stream for scene consumers.
    ///
    /// - Parameter acceptsEveryWindow: Takes events of any window identifier, for a surface that is the only
    ///   destination of its world's input.
    func sendPendingInput(_ input: inout Input, acceptsEveryWindow: Bool = false) {
        let events = input.eventsPool
        var previousWheel: MouseEvent?
        defer { if previousWheel != nil { ScrollViewNode.finishWheelBatch() } }
        for index in events.indices {
            let event = events[index]
            let wheel = event as? MouseEvent
            let isBatchableWheel = (acceptsEveryWindow || wheel?.window == id) && wheel?.button == .scrollWheel && wheel?.phase == .changed
            if let preceding = previousWheel, !isBatchableWheel
                || preceding.mousePosition != wheel?.mousePosition
                || preceding.modifierKeys != wheel?.modifierKeys {
                ScrollViewNode.finishWheelBatch()
                previousWheel = nil
            }
            guard acceptsEveryWindow || event.window == id else { continue }
            if isBatchableWheel, let wheel {
                if previousWheel == nil, index + 1 < events.count,
                   let next = events[index + 1] as? MouseEvent, next.window == wheel.window,
                   next.button == .scrollWheel, next.phase == .changed,
                   next.mousePosition == wheel.mousePosition, next.modifierKeys == wheel.modifierKeys {
                    ScrollViewNode.beginWheelBatch()
                    previousWheel = wheel
                }
            }
            if blocksScenePicking(for: event) {
                input.blockScenePicking(for: event)
            }
            if let mouse = event as? MouseEvent, mouse.phase == .changed,
                index + 1 < events.count,
                let next = events[index + 1] as? MouseEvent,
                next.window == mouse.window, next.phase == .changed, next.button == mouse.button,
                next.modifierKeys == mouse.modifierKeys {
                let isCaptured = windowManager.pointerIsCaptured(in: id)
                if !isCaptured && (mouse.button == .none || coalescesTextSelection(for: mouse)) {
                    continue
                }
                // Keep direction changes: crossing a divider's collapse threshold may
                // matter even if the pointer returns before the window draws again.
                if !isCaptured, coalescesCapturedDrag(for: mouse), index > 0, let previous = events[index - 1] as? MouseEvent,
                    previous.window == mouse.window, previous.phase == .changed, previous.button == mouse.button,
                    previous.modifierKeys == mouse.modifierKeys,
                    isBetween(mouse.mousePosition.x, previous.mousePosition.x, next.mousePosition.x),
                    isBetween(mouse.mousePosition.y, previous.mousePosition.y, next.mousePosition.y) {
                    continue
                }
            }
            sendEvent(event)
        }
    }

    private func isBetween(_ point: Float, _ start: Float, _ end: Float) -> Bool {
        if start == end {
            return point == start
        }
        return point > min(start, end) && point < max(start, end)
    }
}
