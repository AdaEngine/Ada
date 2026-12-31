import AdaEngine
import Foundation

/// Used in both the first review and Settings, from exactly the same resource list.
struct EditorSystemAccessView: View {
    let host: EditorStudioToolHost?
    let manifest: EditorSystemManifest
    let selections: [String: EditorSystemGrant.Selection]
    var requestID: UUID?
    var select: ((String) async -> Void)?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !manifest.permissions.isDisjoint(with: ["process", "native"]) {
                HStack(alignment: .top, spacing: 10) {
                    theme.editorColors.controlWarning.frame(width: 2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.text("This code runs with your account’s permissions."))
                            .font(.system(size: 13, weight: .semibold)).foregroundColor(theme.editorColors.controlWarning)
                        Text(L10n.text("It can access files and the network beyond the script’s permissions. Only approve code you trust."))
                            .font(.system(size: 12)).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            ForEach(manifest.programs ?? [], id: \.id) { program in
                resource(icon: "\u{E8B8}", title: program.file == nil ? "Run a local program" : "Run a program from the signed package", id: program.id) {
                    if let file = program.file {
                        Text(file).font(.system(size: 12))
                    } else {
                        picker(program.id)
                    }
                    Text(L10n.text("Allowed arguments")).font(.system(size: 12, weight: .semibold))
                    ForEach(Array(program.arguments.enumerated()), id: \.offset) { pair in
                        Text(String(describing: pair.element)).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                            .lineBreakMode(.byCharWrapping).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            ForEach(manifest.modules ?? [], id: \.id) { module in
                resource(icon: "\u{E86F}", title: "Load a native library", id: module.id) {
                    Text(([module.library] + module.dependencies).joined(separator: " · ")).font(.system(size: 12))
                }
            }
            ForEach(manifest.endpoints ?? [], id: \.id) { endpoint in
                resource(icon: "\u{E894}", title: endpoint.isLocal ? "Local service" : "HTTPS service", id: endpoint.id) {
                    Text(endpoint.method + "  " + endpoint.url).font(.system(size: 12))
                        .lineBreakMode(.byCharWrapping).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    if let credential = endpoint.credential {
                        Text(L10n.tr("Bearer token file") + " · " + credential).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                        picker(credential)
                    }
                }
            }
            ForEach(manifest.peers ?? [], id: \.id) { peer in
                resource(icon: "\u{E894}", title: "Network socket", id: peer.id) {
                    Text("\(peer.direction.rawValue)  \(peer.transport.rawValue)://\(peer.host):\(peer.port)\(peer.path ?? "")")
                        .font(.system(size: 12))
                }
            }
            if manifest.permissions.contains("workspace.read") && !manifest.permissions.isDisjoint(with: ["network", "sockets"]) {
                Text(L10n.text("The plugin can send data from the approved files to these services."))
                    .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            }
            ForEach(manifest.roots ?? [], id: \.id) { root in
                resource(icon: "\u{E2C7}", title: rootTitle(root.kind), id: root.id) {
                    Text(root.access.map { right($0) }.joined(separator: " · ")).font(.system(size: 12))
                    if root.needsSelection {
                        picker(root.id)
                    } else if let path = root.path {
                        Text(path).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func resource<Content: View>(icon: String, title: String, id: String, @ViewBuilder details: @escaping () -> Content) -> some View {
        HStack(alignment: .top, spacing: 10) {
            symbol(icon)
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr(title) + " · " + id).font(.system(size: 13, weight: .semibold))
                details()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func symbol(_ code: String) -> some View {
        var attributes = TextAttributeContainer()
        attributes.font = AdaEditorMaterialSymbolFont.font(size: 18)
        attributes.foregroundColor = theme.editorColors.controlInfo
        return Text(AttributedText(code, attributes: attributes)).frame(width: 18, height: 18)
    }

    @ViewBuilder
    private func picker(_ id: String) -> some View {
        let selection = selections[id]
        HStack(spacing: 8) {
            Text(selection?.path ?? L10n.tr("Nothing selected"))
                .lineBreakMode(.byCharWrapping).lineLimit(nil).multilineTextAlignment(.leading)
                .font(.system(size: 12)).foregroundColor(selection == nil ? theme.editorColors.muted : theme.editorColors.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.background))
                .overlay { RoundedRectangleShape(cornerRadius: 4).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
            if requestID != nil || select != nil {
                Button(selection == nil ? L10n.text("Choose…") : L10n.text("Change…")) {
                    Task {
                        if let requestID {
                            await host?.chooseResource(id, requestID: requestID)
                        } else { await select?(id) }
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                .fixedSize().layoutPriority(1)
                .disabled(host?.permissionRequest?.picking != nil)
                .accessibilityIdentifier("studio.tools.permissions.choose." + id)
            }
        }
    }

    private func rootTitle(_ kind: EditorSystemManifest.RootKind) -> String {
        switch kind {
        case .workspace: "Project folder"
        case .package: "Plugin package"
        case .storage: "Private plugin storage"
        case .file: "Selected file"
        case .folder: "Selected folder"
        }
    }

    private func right(_ access: EditorSystemManifest.Right) -> String {
        switch access {
        case .read: L10n.tr("Read files")
        case .write: L10n.tr("Create files and folders")
        case .delete: L10n.tr("Replace, move or remove files")
        }
    }
}
