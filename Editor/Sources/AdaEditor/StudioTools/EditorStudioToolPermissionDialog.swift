import AdaEngine
import AdaScriptCompilerCore
import Foundation

struct EditorStudioToolPermissionRequest: Identifiable, Hashable {
    enum Presentation { case workspace, settings }
    let id = UUID()
    let definition: EditorStudioToolDefinition
    let presentation: Presentation

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension AdaScriptToolPermission {
    var studioAccessTitle: String {
        switch self {
        case .animationRead: "Read animation resources"
        case .animationWrite: "Edit animation resources"
        case .animationPreview: "Control animation previews"
        case .documentRead: "Read open scenes"
        case .documentWrite: "Change open scenes"
        case .workspaceRead: "Read project files"
        case .workspaceWrite: "Change project files"
        case .clipboardRead: "Read the clipboard"
        case .clipboardWrite: "Write to the clipboard"
        case .network: "Access the network"
        case .pluginLibrary: "Manage this plugin's asset library"
        case .process: "Run external processes"
        }
    }

    var studioAccessDetail: String {
        switch self {
        case .animationRead: "Inspect project animation drafts, bindings, keys and sampled poses."
        case .animationWrite: "Create, edit and explicitly save animation libraries through their Undo history."
        case .animationPreview: "Open animation library previews and seek their viewport."
        case .documentRead: "Read the active scene's path, revision and entity count."
        case .documentWrite: "Create entities in the active scene through its Undo history."
        case .network: "Send requests to the approved HTTPS URLs."
        case .pluginLibrary: "Save listings and manage the model and cover files selected for this plugin."
        default: "This capability is not available to Studio tools in this version."
        }
    }
}

struct EditorStudioToolPermissionDialog: View {
    let host: EditorStudioToolHost
    let request: EditorStudioToolPermissionRequest
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.45)
                VStack(alignment: .leading, spacing: 16) {
                    Text(L10n.text("Allow \(request.definition.schema.name)?"))
                        .font(.system(size: 20, weight: .semibold))
                    Text(L10n.text("This project tool will run inside Studio. Review its access before enabling it."))
                        .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                    Text("\(request.definition.schema.id) · \(request.definition.schema.version)")
                        .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                    if request.definition.schema.permissions.isEmpty {
                        Text(L10n.text("This tool requests no document access.")).font(.system(size: 12))
                    }
                    ForEach(request.definition.schema.permissions, id: \.rawValue) { permission in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.tr(permission.studioAccessTitle)).font(.system(size: 13, weight: .semibold))
                            Text(L10n.tr(permission.studioAccessDetail)).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                        }
                    }
                    if let network = request.definition.manifest?.network, !network.rules.isEmpty {
                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(network.rules.enumerated()), id: \.offset) { entry in
                                    Text(entry.element.display).font(.system(size: 12)).foregroundColor(theme.editorColors.text)
                                }
                            }
                        }
                        .frame(height: Float(min(120, max(52, network.rules.count * 34))))
                    }
                    if let provider = request.definition.manifest?.network?.authentication {
                        // Sign-in consent names where tokens are obtained and which origins receive them.
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.text("Sign in to \(provider.title)")).font(.system(size: 13, weight: .semibold))
                            Text(L10n.text("Tokens are requested from \(provider.token) for client \(provider.clientID)."))
                                .font(.system(size: 12)).foregroundColor(theme.editorColors.muted).lineLimit(4)
                            Text(L10n.text("Tokens are sent only to \(provider.origins.joined(separator: ", ")) and stored in secure system storage."))
                                .font(.system(size: 12)).foregroundColor(theme.editorColors.muted).lineLimit(4)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.text("You can revoke access in")).font(.system(size: 11))
                        HStack(spacing: 4) {
                            Text(L10n.text("Settings")).font(.system(size: 11))
                            settingsPathArrow
                            Text(L10n.text("Project")).font(.system(size: 11))
                            settingsPathArrow
                            Text(L10n.text("Studio Tools")).font(.system(size: 11))
                        }
                    }
                    .foregroundColor(theme.editorColors.muted)
                    HStack(spacing: 8) {
                        Spacer()
                        dialogButton(title: "Not Now", isPrimary: false) { host.cancelPermissionRequest(request.id) }
                            .accessibilityIdentifier("studio.tools.permissions.cancel")
                        dialogButton(title: "Allow and Enable", isPrimary: true) { host.approve(request.id) }
                            .accessibilityIdentifier("studio.tools.permissions.allow")
                    }
                }
                .padding(24)
                .frame(width: min(500, max(0, geometry.size.width - 32)), alignment: .leading)
                .background(RoundedRectangleShape(cornerRadius: 12).fill(theme.editorColors.surfaceElevated))
                .foregroundColor(theme.editorColors.text)
                .accessibilityIdentifier("studio.tools.permissions.dialog")
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .keyboardShortcuts([KeyboardShortcutAction(.escape) { host.cancelPermissionRequest(request.id) }])
    }

    private var settingsPathArrow: some View {
        var attributes = TextAttributeContainer()
        attributes.font = AdaEditorMaterialSymbolFont.font(size: 12)
        attributes.foregroundColor = theme.editorColors.muted
        return Text(AttributedText("\u{E5CC}", attributes: attributes))
            .frame(width: 12, height: 12)
    }

    private func dialogButton(title: String, isPrimary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.tr(title))
                .font(.system(size: 12))
                .padding(.horizontal, 6)
        }
        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: isPrimary))
    }
}

struct EditorStudioToolPermissionPresentation: ViewModifier {
    let host: EditorStudioToolHost?
    let presentation: EditorStudioToolPermissionRequest.Presentation

    @ViewBuilder
    func body(content: Content) -> some View {
        if let host {
            content.fullScreenCover(
                item: Binding(
                    get: { host.permissionRequest?.presentation == presentation ? host.permissionRequest : nil },
                    set: { value in
                        if value == nil, let request = host.permissionRequest, request.presentation == presentation {
                            host.cancelPermissionRequest(request.id)
                        }
                    }
                )
            ) { request in
                EditorStudioToolPermissionDialog(host: host, request: request)
            }
        } else {
            content
        }
    }
}
