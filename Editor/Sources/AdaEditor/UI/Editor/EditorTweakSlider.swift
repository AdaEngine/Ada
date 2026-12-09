@_spi(AdaEngine) import AdaEngine
import Foundation

/// A Studio slider that tells a drag from its end and works with the keyboard.
struct EditorTweakSlider: UIViewRepresentable {
    /// Nil while the targets have different values.
    let value: Double?
    let range: ClosedRange<Double>
    let step: Double?
    let onChange: (Double) -> Void
    let onEnd: (Double) -> Void
    let onCancel: () -> Void
    @Environment(\.theme) private var theme

    func makeUIView(in _: Context) -> EditorTweakSliderView {
        let view = EditorTweakSliderView(frame: .zero)
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: EditorTweakSliderView, in context: Context) {
        view.value = value
        view.range = range
        view.step = step
        view.colors = theme.editorColors
        view.isEnabled = context.environment.isEnabled
        view.onChange = onChange
        view.onEnd = onEnd
        view.onCancel = onCancel
        view.setNeedsDisplay()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, view _: EditorTweakSliderView, context _: Context) -> Size {
        Size(width: proposal.width ?? 120, height: 22)
    }
}

final class EditorTweakSliderView: UIView {
    var value: Double?
    var range: ClosedRange<Double> = 0...1
    var step: Double?
    var colors: EditorThemeColors?
    var isEnabled = true
    var onChange: ((Double) -> Void)?
    var onEnd: ((Double) -> Void)?
    var onCancel: (() -> Void)?

    private static let knobRadius: Float = 6
    private var dragged: Double?
    private var isKeyboardFocused = false

    override var acceptsKeyboardFocus: Bool { isEnabled }

    /// The value at about the precision the slider can show, so a drag writes short numbers.
    static func rounded(_ value: Double, span: Double) -> Double {
        let exponent = (log10(span / 200)).rounded(.down)
        let factor = pow(10, abs(exponent))
        return exponent < 0 ? (value * factor).rounded() / factor : (value / factor).rounded() * factor
    }

    override func draw(in rect: Rect, with context: UIGraphicsContext) {
        guard let colors else {
            return
        }
        let inset = Self.knobRadius + 2
        let width = max(0, rect.width - inset * 2)
        let track = Rect(x: rect.minX + inset, y: rect.midY - 2, width: width, height: 4)
        // A mixed slider has no knob, so its track shows keyboard focus.
        context.drawRect(track, color: isKeyboardFocused && (dragged ?? value) == nil ? colors.blue : colors.border)
        guard let shown = dragged ?? value else {
            return
        }
        let span = range.upperBound - range.lowerBound
        let fraction = span > 0 ? Float(min(1, max(0, (shown - range.lowerBound) / span))) : 0
        let x = track.minX + fraction * width
        context.drawRect(Rect(x: track.minX, y: track.minY, width: x - track.minX, height: 4), color: isEnabled ? colors.blue : colors.muted)
        if isKeyboardFocused {
            let ring = Self.knobRadius + 2
            context.drawEllipse(in: Rect(x: x - ring, y: rect.midY - ring, width: ring * 2, height: ring * 2), color: colors.blue)
        }
        context.drawEllipse(
            in: Rect(x: x - Self.knobRadius, y: rect.midY - Self.knobRadius, width: Self.knobRadius * 2, height: Self.knobRadius * 2),
            color: isEnabled ? colors.text : colors.muted
        )
    }

    override func onMouseEvent(_ event: MouseEvent) {
        guard isEnabled else {
            return
        }
        switch event.phase {
        case .began where event.button == .left:
            move(to: event.mousePosition)
        case .changed:
            if dragged != nil { move(to: event.mousePosition) }
        case .ended:
            finish()
        case .cancelled:
            guard dragged != nil else {
                return
            }
            dragged = nil
            onCancel?()
            setNeedsDisplay()
        default:
            break
        }
    }

    override func onKeyEvent(_ event: KeyEvent) {
        guard isEnabled, event.status == .down else {
            return
        }
        let start = value ?? range.lowerBound
        let amount = step ?? (range.upperBound - range.lowerBound) / 100
        let next: Double
        switch event.keyCode {
        case .arrowLeft, .arrowDown: next = start - amount
        case .arrowRight, .arrowUp: next = start + amount
        case .home: next = range.lowerBound
        case .end: next = range.upperBound
        default: return
        }
        onEnd?(clamped(next))
    }

    override func onFocusChanged(isFocused: Bool) {
        isKeyboardFocused = isFocused
        if !isFocused { finish() }
        setNeedsDisplay()
    }

    override func viewWillMove(to window: UIWindow?) {
        if window == nil { finish() }
    }

    private func finish() {
        guard let value = dragged else {
            return
        }
        dragged = nil
        onEnd?(value)
        setNeedsDisplay()
    }

    private func move(to point: Point) {
        let inset = Self.knobRadius + 2
        let span = range.upperBound - range.lowerBound
        guard point.x.isFinite, bounds.width > inset * 2, span > 0 else {
            return
        }
        var next = range.lowerBound + Double(min(1, max(0, (point.x - inset) / (bounds.width - inset * 2)))) * span
        if let step, step > 0 {
            next = range.lowerBound + ((next - range.lowerBound) / step).rounded() * step
        } else {
            next = Self.rounded(next, span: span)
        }
        next = clamped(next)
        guard next != dragged else {
            return
        }
        dragged = next
        onChange?(next)
        setNeedsDisplay()
    }

    private func clamped(_ value: Double) -> Double {
        min(range.upperBound, max(range.lowerBound, value))
    }
}
