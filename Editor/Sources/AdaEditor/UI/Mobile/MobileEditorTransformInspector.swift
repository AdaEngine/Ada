@_spi(AdaEngine) import AdaEngine

/// Use the same validated numeric commits, axis drafts and terrain staging as the editor.
struct MobileEditorTransformInspector: View {
    @Environment(\.theme) private var theme
    let inspector: EditorInspectorSidebarViewModel
    let isReadOnly: Bool

    var body: some View {
        ScrollView(.vertical, showsIndicators: true, respectsSafeArea: false) {
            VStack(alignment: .leading, spacing: 5) {
                if let selection = inspector.selectedEntity {
                    HStack(spacing: 8) {
                        Text("\u{E8F1}").font(AdaEditorMaterialSymbolFont.font(size: 20))
                        Text(selection.name).font(.system(size: 17)).lineLimit(2)
                        Spacer(minLength: 0)
                        Text(L10n.text("Transform"))
                            .font(.system(size: 12))
                            .foregroundColor(theme.editorColors.muted)
                    }
                    if selection.transformFields.isEmpty {
                        Text(L10n.text("This object has no transform."))
                    }
                    ForEach(selection.transformFields, id: \.field.key) { field in
                        component(field)
                    }
                    .id(selection.editorID)
                    .disabled(isReadOnly)
                } else {
                    Text(L10n.text("Select an object in the scene to edit its properties."))
                }
            }
            .foregroundColor(theme.editorColors.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("AdaEditor.Mobile.Scene.Inspector")
    }

    private func component(_ field: EditorInspectorSidebarViewModel.TransformField) -> some View {
        let count = field.field.kind.vectorComponentCount
        let axes = ["X", "Y", "Z", "W"]
        return VStack(alignment: .leading, spacing: 3) {
            Text(L10n.tr(field.label)).font(.system(size: 14))
            Grid(columns: max(1, count), horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(Array(0..<count), id: \.self) { index in
                    EditorNumericField.bound(
                        L10n.tr(field.label),
                        text: inspector.transformVectorAxisBinding(field: field, axisIndex: index),
                        axis: axes[index],
                        context: { inspector.selectedEntity?.editorID ?? "" },
                        height: 44,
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
