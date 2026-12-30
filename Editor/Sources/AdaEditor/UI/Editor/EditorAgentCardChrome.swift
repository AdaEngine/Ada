@_spi(AdaEngine) import AdaEngine
import AdaUtils
import Math

extension EnvironmentValues {
    @Entry var editorAgentTextScale: Double = 1
}

enum EditorAgentControlSize {
    static func height(compact: Bool) -> Float {
        guard compact else {
            return 32
        }
        #if os(iOS) || os(visionOS)
            return 44
        #else
            return 48
        #endif
    }
}

@MainActor
struct EditorAgentCardSurface: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        #if os(iOS) || os(Android) || os(visionOS)
            MobileEditorCard { content }
        #else
            content
                .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
                .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 8) }
        #endif
    }
}

struct EditorAgentCardHeader: View {
    let kind: String
    let title: String
    let icon: String
    let status: String?
    let statusColor: Color
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            EditorUIDesignerSymbol(code: icon, size: 16)
                .foregroundColor(theme.editorColors.controlInfo)
                .frame(width: 30, height: 30)
                .background(RoundedRectangleShape(cornerRadius: 9).fill(theme.editorColors.blue.opacity(0.12)))
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.tr(kind))
                    .font(.system(size: 11 * textScale, weight: .semibold))
                    .foregroundColor(theme.editorColors.muted)
                Text(verbatim: title)
                    .font(.system(size: 15 * textScale, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let status {
                    HStack(alignment: .top, spacing: 5) {
                        Circle().fill(statusColor).frame(width: 6, height: 6).padding(.top, 4)
                        Text(L10n.tr(status)).font(.system(size: 11 * textScale)).foregroundColor(statusColor)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct EditorAgentCardButtonStyle: ButtonStyle {
    let height: Float
    var prominent = false
    var quiet = false
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale

    func makeBody(configuration: Configuration) -> some View {
        let colors = theme.editorColors
        let radius: Float = height >= 44 ? 13 : 6
        let emphasized = configuration.state.isHighlighted || configuration.state.contains(.focused)
        let background = prominent ? colors.blue.opacity(configuration.isPressed ? 0.62 : emphasized ? 0.94 : 0.80)
            : emphasized || configuration.isPressed ? colors.border.opacity(configuration.isPressed ? 0.75 : 0.50)
            : quiet ? .clear : colors.surfaceElevated
        let rim = emphasized ? colors.controlInfo : prominent ? colors.blue : quiet ? .clear : colors.border

        return configuration.label
            .font(.system(size: 12 * textScale, weight: prominent ? .semibold : .regular))
            .foregroundColor(prominent ? .white : colors.text)
            .padding(.horizontal, quiet ? 4 : height >= 44 ? 5 : 9)
            .padding(.vertical, 4)
            .frame(minWidth: height, minHeight: height)
            .background(RoundedRectangleShape(cornerRadius: radius).fill(background))
            .overlay {
                RoundedRectangleShape(cornerRadius: radius).stroke(rim, lineWidth: 1).allowsHitTesting(false)
            }
            .opacity(configuration.state.isEnabled ? 1 : 0.45)
    }
}

/// Keep reading and keyboard order when a localized action row needs a second line.
struct EditorAgentCardActions: Layout {
    var trailing = true
    var leadingMenu = false
    private let gap: Float = 8

    func sizeThatFits(_ proposal: ProposedViewSize, subviews: Subviews, cache _: inout Void) -> Size {
        let groups = rows(subviews, width: proposal.width ?? .greatestFiniteMagnitude)
        let width = groups.map(rowWidth).max() ?? 0
        let height = groups.map(rowHeight).reduce(0, +) + gap * Float(max(0, groups.count - 1))
        return Size(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: Rect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout Void) {
        var top = bounds.minY
        var index = subviews.startIndex
        for row in rows(subviews, width: bounds.width) {
            let height = rowHeight(row)
            var left = trailing ? bounds.maxX - rowWidth(row) : bounds.minX
            for size in row {
                var proposal = ProposedViewSize.unspecified
                proposal.width = size.width
                proposal.height = size.height
                let menu = leadingMenu && index == subviews.startIndex
                subviews[index].place(
                    at: Point(menu ? bounds.minX : left, top + (height - size.height) / 2),
                    anchor: .topLeading,
                    proposal: proposal
                )
                left += size.width + gap
                index += 1
            }
            top += height + gap
        }
    }

    private func rows(_ subviews: Subviews, width: Float) -> [[Size]] {
        var groups: [[Size]] = []
        var row: [Size] = []
        var occupied: Float = 0
        for view in subviews {
            let ideal = view.sizeThatFits(.unspecified)
            var proposal = ProposedViewSize.unspecified
            proposal.width = min(ideal.width, width)
            let measured = view.sizeThatFits(proposal)
            let size = Size(width: min(measured.width, width), height: measured.height)
            if !row.isEmpty, occupied + gap + size.width > width {
                groups.append(row)
                row = []
                occupied = 0
            }
            occupied += (row.isEmpty ? 0 : gap) + size.width
            row.append(size)
        }
        if !row.isEmpty {
            groups.append(row)
        }
        return groups
    }

    private func rowWidth(_ row: [Size]) -> Float { row.map(\.width).reduce(0, +) + gap * Float(max(0, row.count - 1)) }
    private func rowHeight(_ row: [Size]) -> Float { row.map(\.height).max() ?? 0 }
}
