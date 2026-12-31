@_spi(AdaEngine) import AdaEngine

extension ToggleStyle where Self == SwitchToggleStyle {
    static func editorSettings(
        colors: EditorThemeColors,
        minimumLabelControlSpacing: Float = 8,
        rowHeight: Float = 44,
        labelFont: Font? = nil
    ) -> Self {
        SwitchToggleStyle(
            tint: colors.blue,
            offTint: colors.border,
            labelColor: colors.text,
            statusColor: colors.muted,
            rowBackground: colors.surface,
            rowBorder: colors.border,
            minimumLabelControlSpacing: minimumLabelControlSpacing,
            rowHeight: rowHeight,
            horizontalPadding: 12,
            labelFont: labelFont
        )
    }
}
