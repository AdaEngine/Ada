import AdaA2UI
@_spi(AdaEngine) import AdaEngine
import Foundation

struct EditorAgentA2UISurfaceCard: View {
    var viewModel: EditorAgentViewModel?
    let session: EditorAgentA2UISession
    let surfaceID: String
    var presentation: EditorAgentA2UIPresentation?
    @Environment(\.theme) private var theme
    @Environment(\.editorAgentTextScale) private var textScale

    private var record: EditorAgentA2UISurfaceRecord? { session.records[surfaceID] }
    private var canInteract: Bool {
        guard record?.state == .ready else {
            return false
        }
        if let viewModel {
            return !viewModel.isSending && !viewModel.isSubmittingA2UI && viewModel.agentEnabled
                && record?.agentIdentity == viewModel.a2uiOwnerIdentity
        }
        return presentation?.isEnabled == true && record?.agentIdentity == presentation?.agentIdentity
    }

    private var canExport: Bool {
        if let viewModel {
            return !viewModel.isSending && !viewModel.isSubmittingA2UI
        }
        return presentation?.isEnabled == true
    }

    private var controlHeight: Float {
        #if os(iOS) || os(Android) || os(visionOS)
            EditorAgentControlSize.height(compact: true)
        #else
            30
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            EditorAgentCardHeader(
                kind: "Form",
                title: surfaceID.replacingOccurrences(of: "-", with: " ").capitalized,
                icon: "\u{E264}",
                status: stateTitle,
                statusColor: stateColor
            )
            if let error = record?.error {
                Text(error).font(.system(size: 12 * textScale)).foregroundColor(theme.editorColors.controlDestructive)
            }
            A2UISurfaceView(
                client: session.client,
                surfaceID: surfaceID,
                primaryButtonStyle: AnyButtonStyle(erasing: EditorAgentCardButtonStyle(height: controlHeight, prominent: true))
            )
                .font(.system(size: 14 * textScale))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textFieldStyle(EditorAgentA2UIFieldStyle(minimumHeight: controlHeight))
                .toggleStyle(.editorSettings(colors: theme.editorColors, rowHeight: controlHeight, labelFont: .system(size: 13 * textScale)))
                .sliderMinimumHeight(controlHeight)
                .buttonStyle(EditorAgentCardButtonStyle(height: controlHeight))
                .disabled(!canInteract)
            if let result = record?.lastApplication {
                Text(result.message).font(.system(size: 12 * textScale)).foregroundColor(theme.editorColors.muted)
                Button(L10n.text("Undo")) {
                    if let viewModel {
                        viewModel.undoA2UITool(surfaceID: surfaceID)
                    } else {
                        presentation?.onUndo(surfaceID)
                    }
                }
                .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true, height: controlHeight))
                .disabled(!canInteract)
                .accessibilityIdentifier("AdaEditor.Agent.A2UI.Undo.\(surfaceID)")
            }
            EditorAgentCardActions {
                Button {
                    if let viewModel {
                        viewModel.openA2UIPreview(surfaceID: surfaceID)
                    } else {
                        presentation?.onOpenPreview(surfaceID)
                    }
                } label: {
                    EditorUIDesignerSymbol(code: "\u{E86F}", size: 16)
                }
                .buttonStyle(EditorAgentCardButtonStyle(height: controlHeight, quiet: true))
                .accessibilityLabel(L10n.tr(viewModel == nil ? "Open UI Source" : "Open in UI Designer"))
                .disabled(!canExport || session.client.surfaces[surfaceID]?.scene.document.root.type == "EmptyView")
                .accessibilityIdentifier("AdaEditor.Agent.A2UI.OpenDesigner.\(surfaceID)")
            }
        }
        .foregroundColor(theme.editorColors.text)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(EditorAgentCardSurface())
        .accessibilityIdentifier("AdaEditor.Agent.A2UI.Surface.\(surfaceID)")
    }

    private var stateColor: Color {
        switch record?.state {
        case .submitted: theme.editorColors.controlPositive
        case .failed, .cancelled: theme.editorColors.controlDestructive
        case .receiving, .submitting: theme.editorColors.controlInfo
        default: theme.editorColors.muted
        }
    }

    private var stateTitle: String {
        if record?.agentIdentity != (viewModel?.a2uiOwnerIdentity ?? presentation?.agentIdentity) {
            return "Reconnect the original agent"
        }
        switch record?.state {
        case .receiving: return "Preparing form…"
        case .ready: return viewModel?.isSending == true ? "Agent is working…" : "Ready"
        case .submitting: return "Submitting…"
        case .submitted: return "Submitted"
        case .cancelled: return "Interrupted"
        case .failed: return "Agent failed"
        case nil: return "Unavailable"
        }
    }
}

struct EditorAgentA2UIFieldStyle: TextFieldStyle {
    var minimumHeight: Float = 30
    @Environment(\.theme) private var theme
    func _body(configuration: TextField) -> some View {
        PlainTextFieldStyle()._body(configuration: configuration)
            .padding(.horizontal, 8)
            .frame(minHeight: minimumHeight)
            .background(theme.editorColors.background)
            .border(theme.editorColors.border, lineWidth: 1)
    }
}

/// The mobile chat uses the same cards without owning the desktop ACP view model.
@MainActor
struct EditorAgentA2UIPresentation {
    let session: EditorAgentA2UISession
    let isEnabled: Bool
    let agentIdentity: String?
    var onOpenPreview: (String) -> Void = { _ in }
    var onUndo: (String) -> Void = { _ in }
}
