@_spi(AdaEngine) import AdaEngine

/// Keeps hover updates and cached drawing within one mounted list row.
struct EditorHoverRow<Content: View>: View {
    let content: (Bool) -> Content

    @State private var isHovered = false

    init(@ViewBuilder content: @escaping (Bool) -> Content) {
        self.content = content
    }

    var body: some View {
        content(isHovered)
            .drawingGroup()
            .onHover { hovering in
                if isHovered != hovering { isHovered = hovering }
            }
    }
}

/// Keep the hover dependency in the background. The row's buttons, gestures
/// and context menu do not change when the pointer crosses the label.
struct EditorHoverBackground<Content: View>: View {
    @State private var isHovered = false
    let content: (Bool) -> Content

    init(@ViewBuilder content: @escaping (Bool) -> Content) {
        self.content = content
    }

    func setHovered(_ value: Bool) {
        if isHovered != value { isHovered = value }
    }

    var body: some View {
        content(isHovered)
    }
}
