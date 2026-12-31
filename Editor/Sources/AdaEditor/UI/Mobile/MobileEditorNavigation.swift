@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI

/// Keep changes to the control axis local to the toolbar. Rotating a phone
/// should not reconstruct the library, workspace and presentation stack.
struct MobileEditorNavigationControls<Content: View>: View {
    @Environment(\.navigationBarControlsAxis) private var axis
    @ViewBuilder let content: (Axis) -> Content

    var body: some View {
        let layout = axis == .vertical ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout { content(axis) }
    }
}

/// Keep the system's rail and its reserved regions. Only a bottom bar uses the icon row.
struct MobileEditorNavigation: TabViewStyle {
    static let rowHeight: Float = 56
    let sideStyle: LiquidGlassTabBarStyle
    var showsTabBar = true

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if !showsTabBar {
            configuration.content
        } else if configuration.position == .bottom || configuration.position == .automatic {
            VStack(spacing: 0) {
                configuration.content.frame(maxWidth: .infinity, maxHeight: .infinity)
                MobileEditorIconRow(configuration: configuration, style: sideStyle)
            }
        } else {
            sideStyle.makeBody(configuration: configuration)
        }
    }
}

private struct MobileEditorIconRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.keyboardSafeAreaInset) private var keyboard
    let configuration: TabViewStyleConfiguration
    let style: LiquidGlassTabBarStyle

    var body: some View {
        GeometryReader(projecting: { $0.width }) { availableWidth in
            let count = max(1, configuration.tabs.count)
            let width = min(86, max(44, (availableWidth - 16) / Float(count)))
            HStack(spacing: 0) {
                ForEach(configuration.tabs) { tab in
                    MobileEditorTabButton(
                        tab: tab,
                        symbol: style.symbols[tab.label ?? ""] ?? "\u{E86F}",
                        width: width
                    )
                }
            }
            .frame(width: availableWidth, height: 54)
        }
        .frame(height: keyboard > 0 ? 0 : MobileEditorNavigation.rowHeight)
        .opacity(keyboard > 0 ? 0 : 1)
        .disabled(keyboard > 0)
        .allowsHitTesting(keyboard <= 0)
        .background(theme.editorColors.background)
    }
}

private struct MobileEditorTabButton: View {
    @Environment(\.theme) private var theme
    @State private var showingLabel = false
    @State private var hovered = false
    let tab: TabViewStyleConfiguration.Tab
    let symbol: String
    let width: Float

    var body: some View {
        Button {
            if !showingLabel { tab.action() }
        } label: {
            Text(symbol)
                .font(AdaEditorMaterialSymbolFont.font(size: 25))
                .foregroundColor(tab.isSelected ? .white : theme.editorColors.muted)
                .frame(width: min(66, width - 4), height: 41)
                .background(CapsuleShape().fill(tab.isSelected ? theme.editorColors.surface : .clear))
                .frame(width: width, height: 52)
        }
        .buttonStyle(MobileEditorTabPressStyle())
        .gesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in showingLabel = true }
                .simultaneously(with: DragGesture(minimumDistance: 0)
                    .onEnded { _ in
                        // The recognizer ends before the underlying button receives release.
                        if showingLabel { Task { @MainActor in showingLabel = false } }
                    }
                    .onCancelled { showingLabel = false })
        )
        .accessibilityLabel(tab.label ?? "")
        .accessibilityIdentifier("AdaUI.TabView.Tab.\(tab.id)")
        .onHover { hovered = $0 }
        .onDisappear { showingLabel = false }
        .overlay(anchor: .top) {
            if (showingLabel || hovered), let label = tab.label {
                Text(label)
                    .font(.system(size: 13))
                    .foregroundColor(theme.editorColors.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(CapsuleShape().fill(theme.editorColors.surface))
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityIdentifier("MobileTab.Label.\(tab.id)")
                    .offset(y: -36)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct MobileEditorTabPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .background(CapsuleShape().fill(configuration.isHighlighted ? Color.white.opacity(0.08) : .clear))
            .overlay {
                if configuration.state.contains(.focused) {
                    CapsuleShape().stroke(Color.white, lineWidth: 1).allowsHitTesting(false)
                }
            }
    }
}
