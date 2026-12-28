@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Math

/// Per-view navigation only. A free camera has no persistent orbit target.
struct EditorViewportNavigation {
    enum Reading: Equatable {
        case speed(Float)
        case travel(Float)

        var fill: Float {
            switch self {
            case let .speed(value): min(1, max(0, Float(log2(Double(value / 0.1))) / Float(log2(20480.0))))
            case let .travel(value): min(1, Float(log2(Double(1 + abs(value)))) / Float(log2(1025.0)))
            }
        }

        var symbol: String {
            switch self {
            case .speed: "\u{E566}"
            case let .travel(value): value < 0 ? "\u{E900}" : "\u{E8FF}"
            }
        }

        func label(language: EditorLanguage) -> String {
            let russian = language == .russian
            let units: String
            let magnitude: Float
            switch self {
            case let .speed(value):
                units = russian ? "м/с" : "m/s"
                magnitude = value
            case let .travel(value):
                units = russian ? "м" : "m"
                magnitude = abs(value)
            }
            let format = magnitude > 0 && magnitude < 0.1 ? "%.2g" : "%.1f"
            let number = String(format: format, Double(magnitude))
            return (russian ? number.replacingOccurrences(of: ".", with: ",") : number) + " " + units
        }
    }

    private(set) var speed: Float = 8
    private(set) var revision: UInt64 = 0
    private var boosted = false
    var effectiveSpeed: Float { speed * (boosted ? 4 : 1) }

    private var reading: Reading?
    private var deadline: ContinuousClock.Instant?

    // Let the retained canvas discard its commands on the first idle frame.
    var drawingRevision: UInt64 { visible() == nil ? 0 : revision }

    func visible(at now: ContinuousClock.Instant = .now) -> Reading? {
        guard let deadline, now < deadline else {
            return nil
        }
        return reading
    }

    mutating func clearReading() {
        reading = nil
        deadline = nil
        revision &+= 1
    }

    mutating func setBoost(_ boosted: Bool) {
        guard self.boosted != boosted else {
            return
        }
        self.boosted = boosted
        guard case .speed = visible() else {
            return
        }
        reading = .speed(effectiveSpeed)
        revision &+= 1
    }

    /// Returns the signed dolly distance. Speed changes never move the camera.
    mutating func scroll(_ delta: Float, adjustingSpeed: Bool, boosted: Bool, now: ContinuousClock.Instant = .now) -> Float {
        guard delta.isFinite, delta != 0 else {
            return 0
        }
        self.boosted = boosted
        let distance: Float
        if adjustingSpeed {
            speed = min(2048, max(0.1, speed * Float(exp2(Double(delta / 3)))))
            reading = .speed(effectiveSpeed)
            distance = 0
        } else {
            distance = delta * (boosted ? 4 : 1)
            var total = distance
            if case let .travel(previous) = visible(at: now) { total += previous }
            guard total.isFinite else {
                return 0
            }
            reading = .travel(total)
        }
        deadline = now.advanced(by: .seconds(1))
        revision &+= 1
        return distance
    }
}

struct EditorNavigationGauge: View {
    let viewport: EditorSceneViewportModel
    let floatingTools: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        let language = EditorLocalization.shared.language
        return Canvas(drawingRevision: { viewport.navigation.drawingRevision }) { context, size in
            guard let reading = viewport.navigation.visible() else {
                return
            }
            let colors = theme.editorColors
            let tint: Color
            switch reading {
            case .speed: tint = colors.controlWarning
            case .travel: tint = colors.controlInfo
            }
            let top: Float = floatingTools ? 54 : 26
            let height = max(0, size.height - top - 96)
            let bottom = top + height
            if height > 12 {
                let rail = Rect(x: 18, y: top, width: 9, height: height)
                context.fill(RoundedRectangleShape(cornerRadius: 4).path(in: rail), with: colors.surfaceElevated.opacity(0.82))
                let filled = (height - 4) * reading.fill
                if filled > 0 {
                    let bar = Rect(x: 20, y: bottom - 2 - filled, width: 5, height: filled)
                    context.fill(RoundedRectangleShape(cornerRadius: 2).path(in: bar), with: tint)
                }
            }
            let caption = layout(reading.label(language: language), font: .system(size: 15), color: tint)
            let icon = layout(reading.symbol, font: AdaEditorMaterialSymbolFont.font(size: 20), color: tint)
            let labelY = min(bottom + 6, max(0, size.height - 78))
            guard let line = caption.textLines.first else {
                return
            }
            let bounds = caption.visualBounds(for: line)
            let badge = Rect(x: 9, y: labelY, width: 40 + bounds.maxX - bounds.minX, height: 32)
            context.fill(RoundedRectangleShape(cornerRadius: 5).path(in: badge), with: colors.surfaceElevated.opacity(0.94))
            draw(icon, x: 14, centerY: labelY + 16, context: context)
            draw(caption, x: 39, centerY: labelY + 16, context: context)
        }
        .allowsHitTesting(false)
    }

    private func layout(_ string: String, font: Font, color: Color) -> TextLayoutManager {
        var attributes = TextAttributeContainer()
        attributes.font = font
        attributes.foregroundColor = color
        let layout = TextLayoutManager()
        layout.setTextContainer(TextContainer(text: AttributedText(string, attributes: attributes)))
        layout.fitToSize(Size(width: 350, height: 32))
        return layout
    }

    private func draw(_ layout: TextLayoutManager, x: Float, centerY: Float, context: UIGraphicsContext) {
        guard let line = layout.textLines.first else {
            return
        }
        var top: Float = -.infinity
        var bottom: Float = .infinity
        for run in line {
            for glyph in run {
                top = max(top, glyph.position.w)
                bottom = min(bottom, glyph.position.y)
            }
        }
        guard top.isFinite, bottom.isFinite else {
            return
        }
        var context = context
        context.translateBy(x: x - layout.visualBounds(for: line).minX, y: -centerY - (top + bottom) / 2)
        context.draw(line)
    }
}

extension EditorSceneViewportModel {
    func rotate3D(by delta: Vector2) {
        threeDYaw += delta.x * 0.008
        threeDPitch = min(1.45, max(-1.45, threeDPitch - delta.y * 0.008))
        applyCamera()
    }

    func advancePerspectiveTransition(deltaTime: Float) -> Bool {
        let target: Float = displayMode == .threeD ? 1 : 0
        guard perspectiveBlend != target else {
            return false
        }

        let step = max(0, deltaTime) / 0.5
        if target > perspectiveBlend {
            perspectiveBlend = min(target, perspectiveBlend + step)
        } else {
            perspectiveBlend = max(target, perspectiveBlend - step)
        }
        return true
    }

    var smoothPerspectiveBlend: Float {
        let value = min(max(perspectiveBlend, 0), 1)
        return value * value * (3 - 2 * value)
    }

    var front3D: Vector3 {
        Vector3(
            Math.sin(threeDYaw) * Math.cos(threeDPitch),
            Math.sin(threeDPitch),
            Math.cos(threeDYaw) * Math.cos(threeDPitch)
        )
        .normalized
    }

    var right3D: Vector3 {
        Vector3(Math.cos(threeDYaw), 0, -Math.sin(threeDYaw)).normalized
    }

    var up3D: Vector3 {
        front3D.cross(right3D).normalized
    }
}
