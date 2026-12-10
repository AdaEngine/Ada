@_spi(AdaEngine) import AdaEngine
import Foundation

#if os(macOS) || os(Windows)

struct EditorSessionViewerView: View {
    let session: EditorSessionViewerModel
    let close: () -> Void
    @State private var inspector = EditorInspectorSidebarViewModel()
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { geometry in
            if let document = session.document, let directories = session.directories {
                viewer(document, directories: directories, size: geometry.size)
            } else {
                status
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
        .foregroundColor(theme.editorColors.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.editorColors.background)
        .accessibilityIdentifier("AdaEditor.Session.Viewer")
    }

    private func viewer(_ document: EditorSceneDocument, directories: ProjectDirectories, size: Size) -> some View {
        let bannerHeight: Float = 46
        let actionsHeight: Float = 38
        let sidebarWidth = min(240, size.width * 0.35)
        let viewportHeight = max(0, size.height - bannerHeight - actionsHeight)
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(L10n.tr("View only")).font(.system(size: 14, weight: .semibold))
                Text(L10n.tr("This project copy is temporary.")).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                Spacer()
                EditorSessionButton("Leave session", action: close)
            }
            .padding(.horizontal, 10)
            .frame(width: size.width, height: bannerHeight)
            .background(theme.editorColors.surface)
            HStack(spacing: 6) {
                ForEach(["Save", "Run", "Terminal", "Agent"], id: \.self) { label in
                    EditorSessionButton(label) {}
                        .disabled(true)
                        .accessibilityLabel(L10n.tr(label) + " · " + L10n.tr("Unavailable in a view-only session"))
                }
                Text(L10n.tr("Unavailable in a view-only session")).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(width: size.width, height: actionsHeight)
            HStack(spacing: 0) {
                EditorSceneViewportView(
                    document: document,
                    resourceRootURL: directories.assetsDirectory,
                    inspectorViewModel: inspector,
                    playModeState: .editing,
                    playRuntime: nil,
                    onEntitySelected: nil,
                    onPlay: nil,
                    onStop: nil,
                    onDocumentChanged: { _ in },
                    sessionViewer: session
                )
                .frame(width: max(0, size.width - sidebarWidth), height: viewportHeight)
                ScrollView(.vertical, showsIndicators: true) {
                    sidebar
                }
                .frame(width: sidebarWidth, height: viewportHeight)
                .background(theme.editorColors.surface)
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.tr("Participants")).font(.system(size: 13, weight: .semibold))
            ForEach(session.participants, id: \.id) { person in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        CircleShape().fill(EditorSessionCameraOverlay.color(person.color)).frame(width: 8, height: 8)
                        Text(person.name)
                        Spacer()
                        if person.isHost { Text(L10n.tr("Host")).font(.system(size: 11)) }
                        if person.presence?.playing == true { Text(L10n.tr("Playing")).font(.system(size: 11)) }
                    }
                    if let scene = person.presence?.scene {
                        Text(scene).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                    }
                    EditorSessionButton(session.following == person.id ? "Stop following" : "Follow") {
                        session.follow(person.id)
                    }
                    .disabled(person.presence?.scene != session.document?.relativePath)
                }
            }
            Text(L10n.tr("Scenes")).font(.system(size: 13, weight: .semibold))
            ForEach(session.scenes, id: \.self) { scene in
                Button(action: { session.selectScene(scene) }) {
                    Text(scene).font(.system(size: 12)).padding(5).frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(EditorPickerRowButtonStyle(theme: theme, selectionColor: session.document?.relativePath == scene ? theme.editorColors.blue.opacity(0.18) : .clear))
            }
            Text(L10n.tr("Project files")).font(.system(size: 13, weight: .semibold))
            ForEach(session.files, id: \.self) { file in
                Text(file).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            }
        }
        .padding(12)
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.tr("Join a session")).font(.system(size: 16, weight: .semibold))
            switch session.phase {
            case .confirm, .ended:
                field("Code", value: Binding(get: { session.code }, set: { session.code = $0 }))
                field("Your name", value: Binding(get: { session.name }, set: { session.name = $0 }))
                if case let .ended(reason) = session.phase {
                    Text(L10n.tr(reason.message)).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                    if reason == .notSignedIn {
                        EditorSessionButton("Sign in") { EditorSettingsWindowController.open(selectedSection: .general) }
                    }
                }
                if let notice = EditorSessionController.shared.notice, notice == .alreadyInSession {
                    Text(L10n.tr(notice.message)).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                }
                HStack(spacing: 8) {
                    Spacer()
                    EditorSessionButton("Cancel", action: close)
                    EditorSessionButton("Join", action: session.join).disabled(!session.mayJoin)
                }
            case .connecting:
                Text(L10n.tr("Connecting…"))
                EditorSessionButton("Cancel", action: close)
            case .waiting:
                Text(L10n.tr("Waiting for the host to let you in…"))
                EditorSessionButton("Cancel", action: close)
            case .receiving, .live:
                Text(L10n.tr("Receiving the project"))
                if let transfer = session.transfer {
                    let percentage = transfer.total == 0 ? 0 : Int(Double(transfer.received) / Double(transfer.total) * 100)
                    Text(String(format: L10n.tr("Received %d%%"), percentage)).font(.system(size: 12))
                }
                EditorSessionButton("Cancel", action: close)
            }
        }
        .padding(16)
        .frame(width: 340)
        .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
        .overlay {
            RoundedRectangleShape(cornerRadius: 8).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false)
        }
    }

    private func field(_ label: String, value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.tr(label)).font(.system(size: 12))
            TextField(L10n.tr(label), text: value)
                .textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors, height: 32))
                .accessibilityLabel(L10n.tr(label))
        }
    }
}

@MainActor
enum EditorSessionRouter {
    private static var openedLaunchInvite = false
    private final class WindowHolder { weak var window: UIWindow? }

    static func receive(_ url: URL) -> Bool {
        guard EditorSessionInvite.isSessionLink(url) else { return false }
        if let invite = EditorSessionInvite(url: url) { open(invite) }
        return true
    }

    static func openAtLaunch(_ invite: EditorSessionInvite) {
        guard !openedLaunchInvite else { return }
        openedLaunchInvite = true
        open(invite)
    }

    static func open(_ invite: EditorSessionInvite? = nil) {
        Task { @MainActor in
            for _ in 0..<50 where UIWindowManager.shared == nil {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard let manager = UIWindowManager.shared else { return }
            let holder = WindowHolder()
            let model = EditorSessionViewerModel(invite: invite)
            let window = manager.spawnWindow(configuration: .init(
                title: L10n.tr("Collaboration session"),
                frame: Rect(x: 0, y: 0, width: 1060, height: 690),
                showsImmediately: false
            )) {
                EditorSessionViewerView(session: model, close: {
                    model.leave()
                    holder.window?.close()
                }).theme(.adaEditor)
            }
            holder.window = window
            window.onDidDisappear = { [weak model] in model?.leave() }
            window.showWindow(makeFocused: true)
        }
    }
}
#endif
