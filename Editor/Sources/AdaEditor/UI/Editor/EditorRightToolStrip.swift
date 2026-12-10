@_spi(AdaEngine) import AdaEngine

struct EditorRightToolStrip: View {
    let viewModel: EditorViewModel
    let onSelectTool: (EditorToolStripItem) -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 4 : 8) {
            ForEach(viewModel.toolStrip.rightTools, id: \.identifier) { item in
                adaEditorStripButton(
                    item,
                    active: viewModel.isRightToolPresented(item),
                    theme: theme,
                    accent: item.identifier == "swiftPackageTasks" ? theme.editorColors.purple : nil,
                    tooltipEdge: .right,
                    action: {
                        onSelectTool(item)
                    }
                )
                .overlay(anchor: .topTrailing) {
                    // A group the agent saved that the user has not opened the tab for yet.
                    if item.identifier == "tweaks" && viewModel.tweaks.hasUnseenGroups {
                        Circle()
                            .fill(theme.editorColors.purple)
                            .frame(width: 8, height: 8)
                            .allowsHitTesting(false)
                            .accessibilityIdentifier("AdaEditor.ToolStrip.tweaks.Badge")
                    }
                }
            }
            ForEach(viewModel.studioToolLaunchers.filter { $0.placement == .panelRight }) { launcher in
                adaEditorStripButton(launcher.stripItem, active: viewModel.isRightToolPresented(launcher.stripItem), theme: theme, tooltipEdge: .right) {
                    viewModel.openStudioTool(launcher)
                }
                .disabled(!launcher.isAvailable)
            }
            Spacer()
        }
        .padding(.vertical, AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 5 : 9)
        .background(theme.editorColors.background)
        .overlay(anchor: .leading) {
            if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
                RectangleShape().fill(theme.editorColors.border).frame(width: 1).allowsHitTesting(false)
            }
        }
    }
}

struct EditorLeftToolStrip: View {
    let viewModel: EditorViewModel
    let onSelectTopTool: (EditorToolStripItem) -> Void
    let onSelectBottomTool: (EditorToolStripItem) -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 4 : 8) {
            ForEach(viewModel.toolStrip.leftTopTools, id: \.identifier) { item in
                adaEditorStripButton(
                    item,
                    active: viewModel.isLeftTopToolPresented(item),
                    theme: theme,
                    action: {
                        onSelectTopTool(item)
                    }
                )
            }
            ForEach(viewModel.studioToolLaunchers.filter { $0.placement == .panelLeft }) { launcher in
                adaEditorStripButton(launcher.stripItem, active: viewModel.isLeftTopToolPresented(launcher.stripItem), theme: theme) {
                    viewModel.openStudioTool(launcher)
                }
                .disabled(!launcher.isAvailable)
            }
            Spacer()
            ForEach(viewModel.toolStrip.leftBottomTools, id: \.identifier) { item in
                adaEditorStripButton(
                    item,
                    active: viewModel.isLeftBottomToolPresented(item),
                    theme: theme,
                    action: {
                        onSelectBottomTool(item)
                    }
                )
            }
        }
        .padding(.vertical, AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 5 : 9)
        .background(theme.editorColors.background)
        .overlay(anchor: .trailing) {
            if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
                RectangleShape().fill(theme.editorColors.border).frame(width: 1).allowsHitTesting(false)
            }
        }
    }
}
