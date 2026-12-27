@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI

struct EditorInspectorComponentCard<Content: View>: View {
    let component: EditorInspectorSidebarViewModel.ComponentSection
    let isCollapsed: Bool
    let toggle: () -> Void
    let remove: () -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangleShape(cornerRadius: 5)
        VStack(alignment: .leading, spacing: 0) {
            header
            if !isCollapsed {
                VStack(alignment: .leading, spacing: 8, content: content)
                    .padding(9)
            }
        }
        .background(shape.fill(theme.editorColors.surfaceElevated))
        .overlay { shape.stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
        .accessibilityIdentifier("AdaEditor.Inspector.ComponentCard.\(component.typeName)")
        .padding(.vertical, 4)
    }

    private var header: some View {
        let colors = theme.editorColors
        let appearance = headerAppearance
        let shape = RoundedRectangleShape(cornerRadius: 5)
        let title = L10n.tr(component.displayName)
        return ZStack(anchor: .topTrailing) {
            Button(action: toggle) {
                ZStack(anchor: .topLeading) {
                    Text(title)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(colors.text)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, appearance.symbol == nil ? 21 : 42)
                        .padding(.vertical, 5)
                    HStack(spacing: 5) {
                        editorUIComponentSymbol(
                            isCollapsed ? EditorProjectTreeIcon.chevronRight : EditorProjectTreeIcon.expandMore,
                            color: colors.muted
                        )
                        if let symbol = appearance.symbol {
                            editorUIComponentSymbol(symbol, color: appearance.tint)
                        }
                    }
                    .fixedSize()
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 3))
            .accessibilityLabel(title)
            .accessibilityIdentifier("AdaEditor.Inspector.ToggleComponent.\(component.typeName)")
            .padding(.trailing, component.canRemove ? 32 : 0)

            if component.canRemove {
                Button(action: remove) {
                    editorUIComponentSymbol("\u{E872}", color: colors.controlDestructive)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(EditorFieldButtonStyle(theme: theme))
                .editorCommandHelp("Remove component", identifier: "AdaEditor.Inspector.RemoveComponent.\(component.typeName).Tooltip")
                .accessibilityLabel(L10n.tr("Remove component"))
                .accessibilityIdentifier("AdaEditor.Inspector.RemoveComponent.\(component.typeName)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background {
            shape.fill(colors.surface)
                .overlay { shape.fill(appearance.tint.opacity(0.17)).allowsHitTesting(false) }
        }
    }

    private var headerAppearance: (tint: Color, symbol: String?) {
        let colors = theme.editorColors
        switch component.category {
        case "Core": return (colors.controlInfo, "\u{E89F}")
        case "UI": return (colors.controlInspect, EditorProjectTreeIcon.ui)
        case "Rendering": return (colors.controlPositive, "\u{E3AF}")
        case "Physics": return (colors.controlWarning, EditorProjectTreeIcon.mesh)
        case "2D": return (colors.controlPositive, EditorProjectTreeIcon.image)
        case "3D": return (colors.controlPositive, EditorProjectTreeIcon.mesh)
        case "Audio": return (colors.controlInfo, EditorProjectTreeIcon.audioFile)
        case "Scene": return (colors.controlInfo, EditorProjectTreeIcon.scene)
        case "Script": return (colors.controlInspect, EditorProjectTreeIcon.code)
        default: return (.clear, nil)
        }
    }
}
