@_spi(AdaEngine) import AdaEngine

/// Shared native action appearance for the animation workspace and scene Animator.
struct EditorAnimationButtonStyle: ButtonStyle {
    let colors: EditorThemeColors
    var prominent = false
    var selected = false
    var horizontalPadding: Float = 8
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let enabled = isEnabled && configuration.state.isEnabled
        let focused = enabled && configuration.state.contains(.focused)
        let hovered = enabled && configuration.isHighlighted
        let pressed = enabled && configuration.isPressed
        let accented = enabled && (prominent || selected)
        return configuration.label
            .foregroundColor(accented ? colors.blue : colors.text)
            .padding(.horizontal, horizontalPadding)
            .frame(minHeight: 28)
            .background(RoundedRectangleShape(cornerRadius: 5).fill(
                accented ? colors.blue.opacity(pressed ? 0.32 : hovered ? 0.24 : 0.16)
                    : pressed ? colors.border : hovered ? colors.border.opacity(0.65) : colors.surface
            ))
            .overlay {
                RoundedRectangleShape(cornerRadius: 5)
                    .stroke(focused || accented ? colors.blue : colors.border.opacity(0.92), lineWidth: focused ? 2 : 1)
            }
            .opacity(enabled ? 1 : 0.38)
    }
}

/// Suppresses the primitive platform background, then supplies the Inspector's themed field.
struct EditorAnimationFieldStyle: TextFieldStyle {
    let colors: EditorThemeColors
    var height: Float = 28

    func _body(configuration: TextField) -> some View {
        PlainTextFieldStyle()._body(configuration: configuration)
            .font(.system(size: 11))
            .foregroundColor(colors.text)
            .padding(.horizontal, 7)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background(RoundedRectangleShape(cornerRadius: 5).fill(colors.surface))
            .overlay { RoundedRectangleShape(cornerRadius: 5).stroke(colors.border.opacity(0.92), lineWidth: 1) }
    }
}

/// Uses the established scene Transform Inspector's inline axis colors and geometry.
struct EditorAnimationAxisField: View {
    let axis: String
    let text: Binding<String>
    let identifier: String
    var sourceRevision: () -> String = { "" }

    var body: some View {
        EditorNumericField(
            title: axis,
            value: "",
            readValue: { text.wrappedValue },
            liveRevision: { "\(sourceRevision())|\(text.wrappedValue)" },
            axis: axis,
            identity: identifier,
            commit: { text.wrappedValue = $0 }
        )
        .accessibilityIdentifier(identifier)
    }
}
