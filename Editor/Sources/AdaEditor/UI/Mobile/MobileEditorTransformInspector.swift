@_spi(AdaEngine) import AdaEngine

/// Use the same validated numeric commits, axis drafts and terrain staging as the editor.
struct MobileEditorTransformInspector: View {
    private static let horizontalInset: Float = 12
    private static let columnSpacing: Float = 6

    @Environment(\.theme) private var theme
    let inspector: EditorInspectorSidebarViewModel
    let isReadOnly: Bool
    let showHierarchy: () -> Void

    var body: some View {
        GeometryReader { geometry in
            // Leave room for the axis badge and signed decimal values.
            let contentWidth = geometry.size.width - 2 * Self.horizontalInset
            let fittingColumns = max(1, Int((contentWidth + Self.columnSpacing) / (94 + Self.columnSpacing)))
            let compactEmptyState = geometry.size.height < 220
            ScrollView(.vertical, showsIndicators: true, respectsSafeArea: false) {
                if let selection = inspector.selectedEntity {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Text("\u{E9FE}").font(AdaEditorMaterialSymbolFont.font(size: 20))
                            Text(selection.name)
                                .font(.system(size: 16, weight: .semibold))
                                .lineLimit(2)
                            Spacer(minLength: 0)
                            if !selection.transformFields.isEmpty {
                                Text(L10n.text("Transform"))
                                    .font(MobileEditorFont.font(size: 12))
                                    .foregroundColor(theme.editorColors.muted)
                            }
                        }
                        if selection.transformFields.isEmpty {
                            Text(L10n.text("This object has no transform."))
                                .font(.system(size: 14))
                                .foregroundColor(theme.editorColors.muted)
                        }
                        ForEach(selection.transformFields, id: \.field.key) { field in
                            component(field, fittingColumns: fittingColumns)
                        }
                        .id(selection.editorID)
                        .disabled(isReadOnly)
                    }
                    .padding(.horizontal, Self.horizontalInset)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    emptySelection(compact: compactEmptyState)
                        .padding(.horizontal, Self.horizontalInset)
                        .padding(.vertical, compactEmptyState ? 8 : 12)
                        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
            }
        }
        .foregroundColor(theme.editorColors.text)
        .accessibilityIdentifier("AdaEditor.Mobile.Scene.Inspector")
    }

    private func emptySelection(compact: Bool) -> some View {
        let colors = theme.editorColors
        let iconSize: Float = compact ? 36 : 48
        let icon = RoundedRectangleShape(cornerRadius: 14)
        return VStack(spacing: compact ? 6 : 8) {
            Text("\u{E429}")
                .font(AdaEditorMaterialSymbolFont.font(size: 23))
                .foregroundColor(colors.controlInfo)
                .frame(width: iconSize, height: iconSize)
                .background(icon.fill(colors.surface))
                .overlay { icon.stroke(colors.border, lineWidth: 1).allowsHitTesting(false) }
            Text(L10n.text("No object selected"))
                .font(.system(size: 17, weight: .semibold))
                .multilineTextAlignment(.center)
            Text(L10n.text("Select an object in the scene to edit its properties."))
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .foregroundColor(colors.muted)
                .frame(maxWidth: 260)
            Button(action: showHierarchy) {
                Text(L10n.text("Return to scene"))
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 16)
                    .frame(minWidth: 44, minHeight: 44)
                    .glassEffect(.regular, in: .capsule)
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 22))
            .accessibilityIdentifier("AdaEditor.Mobile.Scene.ShowHierarchy")
            .padding(.top, 4)
        }
    }

    private func component(_ field: EditorInspectorSidebarViewModel.TransformField, fittingColumns: Int) -> some View {
        let count = field.field.kind.vectorComponentCount
        let axes = ["X", "Y", "Z", "W"]
        let columns = count == axes.count && fittingColumns == 3 ? 2 : min(fittingColumns, max(1, count))
        return VStack(alignment: .leading, spacing: 3) {
            Text(L10n.tr(field.label))
                .font(.system(size: 13, weight: .semibold))
            Grid(columns: columns, horizontalSpacing: Self.columnSpacing, verticalSpacing: 6) {
                ForEach(Array(0..<count), id: \.self) { index in
                    EditorNumericField.bound(
                        L10n.tr(field.label),
                        text: inspector.transformVectorAxisBinding(field: field, axisIndex: index),
                        axis: axes[index],
                        context: { inspector.selectedEntity?.editorID ?? "" },
                        height: 44,
                        appearance: .mobileInspector,
                        onSubmit: { _ = inspector.submitTerrainTransformIfStaged(field.field) }
                    )
                    .disabled(!field.field.isEditable)
                    .accessibilityLabel(L10n.tr(field.label) + " " + axes[index])
                    .accessibilityIdentifier("AdaEditor.Mobile.Transform.\(field.field.key).\(axes[index])")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
