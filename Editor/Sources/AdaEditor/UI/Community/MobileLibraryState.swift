@_spi(AdaEngine) import AdaEngine
import Math

/// Shared first-use and search states live directly on the mobile background.
struct MobileLibraryState<Action: View>: View {
    enum Kind { case projects, community, search, offline, busy }

    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale
    let kind: Kind
    let title: String
    let detail: String
    let action: Action
    private let horizontal: Bool

    init(
        _ kind: Kind,
        title: String,
        detail: String,
        viewport: Size? = nil,
        @ViewBuilder action: () -> Action
    ) {
        horizontal = viewport.map { $0.width >= 540 && $0.height < 440 } ?? false
        self.kind = kind
        self.title = title
        self.detail = detail
        self.action = action()
    }

    var body: some View {
        Group {
            if horizontal {
                HStack(spacing: 12) {
                    illustration
                    message
                        .frame(width: 312)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(spacing: 18) {
                    illustration
                    message
                }
                .padding(.vertical, 16)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var illustration: some View {
        switch kind {
        case .projects, .community:
            MobileLibraryIllustration(world: kind == .community)
                .frame(width: 196, height: 148)
        case .busy:
            EditorFlipLoadingIndicator(size: 24, color: theme.editorColors.blue)
                .frame(height: 76)
        case .search, .offline:
            Text(kind == .search ? "\u{E8B6}" : "\u{E2C1}")
                .font(AdaEditorMaterialSymbolFont.font(size: 40))
                .foregroundColor(theme.editorColors.blue)
                .frame(width: 84, height: 84)
                .background(Circle().fill(theme.editorColors.blue.opacity(0.16)))
        }
    }

    private var message: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(MobileEditorFont.navigationFont(size: 23 * textScale))
                .foregroundColor(theme.editorColors.text)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.system(size: 15 * textScale))
                .foregroundColor(theme.editorColors.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 292, minHeight: horizontal ? 36 * Float(textScale) : 0)
                .padding(.top, 10)
            action.padding(.top, horizontal ? 14 : 23)
        }
    }
}

struct MobileLibraryAction: View {
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale
    let label: String
    var symbol: String?
    var primary = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol {
                    Text(symbol).font(AdaEditorMaterialSymbolFont.font(size: 21))
                }
                Text(label).font(.system(size: 15 * textScale, weight: .semibold))
            }
            .foregroundColor(theme.editorColors.text)
            .padding(.horizontal, 20)
            .frame(minHeight: 46)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 24))
        .background(CapsuleShape().fill(primary ? theme.editorColors.blue : theme.editorColors.surface))
        .accessibilityLabel(label)
    }
}

private struct MobileLibraryIllustration: View {
    @Environment(\.theme) private var theme
    let world: Bool

    var body: some View {
        let blue = theme.editorColors.blue
        let light = theme.editorColors.text.opacity(0.78)
        return ZStack {
            if world {
                LibraryDrawing(.planet).fill(blue.opacity(0.55))
                LibraryDrawing(.meridians).stroke(light, lineWidth: 2.8)
                LibraryDrawing(.orbit).stroke(light, lineWidth: 3.6)
            } else {
                LibraryDrawing(.cube).fill(blue.opacity(0.32))
                LibraryDrawing(.lid).fill(blue.opacity(0.74))
                LibraryDrawing(.edges).stroke(light, lineWidth: 3.2)
                LibraryDrawing(.play).fill(theme.editorColors.text)
            }
            LibraryDrawing(.stars).fill(blue)
        }
        .allowsHitTesting(false)
    }
}

/// A common 220 × 166 coordinate space keeps the illustrations aligned.
private struct LibraryDrawing: Shape {
    typealias AnimatableData = EmptyAnimatableData
    enum Layer { case planet, meridians, orbit, cube, lid, edges, play, stars }
    let layer: Layer

    init(_ layer: Layer) { self.layer = layer }

    func path(in rect: Rect) -> Path {
        func p(_ x: Float, _ y: Float) -> Point {
            Point(rect.minX + x * rect.width / 220, rect.minY + y * rect.height / 166)
        }
        var path = Path()
        func line(_ points: Point...) {
            guard let start = points.first else {
                return
            }
            path.move(to: start)
            for point in points.dropFirst() { path.addLine(to: point) }
        }
        switch layer {
        case .planet, .meridians:
            let bounds = Rect(
                x: rect.width * 58 / 220,
                y: rect.height * 34 / 166,
                width: rect.width * 104 / 220,
                height: rect.height * 104 / 166
            )
            path.addEllipse(in: bounds)
            if layer == .meridians {
                path.move(to: p(96, 36))
                path.addCurve(to: p(124, 136), control1: p(55, 55), control2: p(91, 147))
                path.addCurve(to: p(96, 36), control1: p(160, 121), control2: p(132, 25))
                line(p(60, 100), p(160, 72))
                path.move(to: p(61, 68))
                path.addQuadCurve(to: p(143, 45), control: p(105, 70))
                path.move(to: p(77, 126))
                path.addQuadCurve(to: p(159, 104), control: p(114, 100))
            }
        case .orbit:
            path.move(to: p(58, 84))
            path.addCurve(to: p(160, 61), control1: p(-100, 175), control2: p(320, 52))
        case .cube, .edges:
            line(p(111, 22), p(165, 51), p(165, 110), p(111, 140), p(57, 110), p(57, 51))
            path.closeSubpath()
            if layer == .edges {
                line(p(57, 51), p(111, 80), p(165, 51))
                line(p(111, 80), p(111, 140))
                line(p(84, 37), p(138, 66), p(138, 87))
            }
        case .lid:
            line(p(111, 22), p(165, 51), p(111, 80), p(57, 51))
            path.closeSubpath()
        case .play:
            line(p(76, 77), p(76, 101), p(94, 99))
            path.closeSubpath()
        case .stars:
            for (x, y, r): (Float, Float, Float) in [(42, 33, 9), (178, 117, 8), (179, 34, 5), (37, 118, 5)] {
                line(
                    p(x, y - r),
                    p(x + 2, y - 2),
                    p(x + r, y),
                    p(x + 2, y + 2),
                    p(x, y + r),
                    p(x - 2, y + 2),
                    p(x - r, y),
                    p(x - 2, y - 2)
                )
                path.closeSubpath()
            }
        }
        return path
    }
}
