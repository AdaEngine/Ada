import AdaInput
import AdaUtils
import Math

/// A window layer composited after the window's cameras.
package final class UIWindowOverlayView: UIView {
    let capturesBackgroundInput: Bool
    package var onViewportScroll: (@MainActor () -> Void)?
    private let closesOnWindowResize: Bool
    private let onClose: (@MainActor () -> Void)?
    private var mountedWindowSize: Size?

    package init(
        content: UIView,
        interactive: Bool = false,
        capturesBackgroundInput: Bool = false,
        closesOnWindowResize: Bool = false,
        onClose: (@MainActor () -> Void)? = nil
    ) {
        self.capturesBackgroundInput = capturesBackgroundInput
        self.closesOnWindowResize = closesOnWindowResize
        self.onClose = onClose
        super.init()
        isInteractionEnabled = interactive
        backgroundColor = .clear
        autoresizingRules = [.flexibleWidth, .flexibleHeight]
        content.autoresizingRules = [.flexibleWidth, .flexibleHeight]
        addSubview(content)
    }

    package required init(frame: Rect) {
        self.capturesBackgroundInput = false
        self.closesOnWindowResize = false
        self.onClose = nil
        super.init(frame: frame)
        isInteractionEnabled = false
        backgroundColor = .clear
    }

    override package func canRespondToAction(_ event: any InputEvent) -> Bool {
        isInteractionEnabled && (!capturesBackgroundInput || event is MouseEvent || event is TouchEvent || event is PinchEvent)
    }

    override package func hitTest(_ point: Point, with event: any InputEvent) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self && !capturesBackgroundInput ? nil : hit
    }

    override package func layoutSubviews() {
        if closesOnWindowResize, let size = window?.bounds.size {
            if let mountedWindowSize, mountedWindowSize != size {
                closeWithWindow()
                return
            }
            mountedWindowSize = size
        }
        for subview in subviews {
            subview.safeAreaInsets = safeAreaInsets
        }
        super.layoutSubviews()
    }

    func closeWithWindow() {
        removeFromParentView()
        onClose?()
    }

    // The window compositor collects this layer separately from camera UI.
    override package func draw(with _: UIGraphicsContext) {}

    func drawOverlay(with context: UIGraphicsContext) {
        super.draw(with: context)
    }
}
