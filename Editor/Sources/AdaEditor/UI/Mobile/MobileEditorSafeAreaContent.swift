@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI

extension View {
    /// Keeps modal controls within the physical safe area while covering the entire workspace.
    func mobileEditorSafeAreaContent(_ edges: Edge.Set = [.horizontal, .bottom]) -> some View {
        MobileEditorSafeAreaContent(content: self, edges: edges)
    }
}

private struct MobileEditorSafeAreaContent<Content: View>: View {
    @Environment(\.theme) private var theme
    let content: Content
    let edges: Edge.Set

    var body: some View {
        content
            .paddingForIgnoredSafeArea(edges)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .background(theme.editorColors.background.ignoresSafeArea())
    }
}
