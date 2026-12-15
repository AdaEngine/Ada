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
                Text(L10n.tr(session.sharedTextEnabled ? "Collaboration session" : "View only"))
                    .font(.system(size: 14, weight: .semibold))
                Text(L10n.tr("This project copy is temporary.")).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                Spacer()
                EditorSessionButton("Leave session", action: close)
            }
            .padding(.horizontal, 10)
            .frame(width: size.width, height: bannerHeight)
            .background(theme.editorColors.surface)
            HStack(spacing: 6) {
                if let path = session.activeTextPath {
                    EditorSessionButton("Undo") { session.moveTextHistory(path, undo: true) }
                        .disabled(!session.canWriteText || session.sharedText?.canUndo != true)
                    EditorSessionButton("Redo") { session.moveTextHistory(path, undo: false) }
                        .disabled(!session.canWriteText || session.sharedText?.canRedo != true)
                } else if !session.sharedTextEnabled {
                    ForEach(["Save", "Run", "Terminal", "Agent"], id: \.self) { label in
                        EditorSessionButton(label) {}
                            .disabled(true)
                            .accessibilityLabel(L10n.tr(label) + " · " + L10n.tr("Unavailable in a view-only session"))
                    }
                    Text(L10n.tr("Unavailable in a view-only session")).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                }
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(width: size.width, height: actionsHeight)
            HStack(spacing: 0) {
                Group {
                    if let text = session.sharedTextDocument {
                        textPane(text)
                    } else {
                        scenePane(document, directories: directories)
                    }
                }
                .frame(width: max(0, size.width - sidebarWidth), height: viewportHeight)
                ScrollView(.vertical, showsIndicators: true) {
                    sidebar
                }
                .frame(width: sidebarWidth, height: viewportHeight)
                .background(theme.editorColors.surface)
            }
        }
    }

    private func scenePane(_ document: EditorSceneDocument, directories: ProjectDirectories) -> some View {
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
                    .disabled(session.activeTextPath != nil || person.presence?.scene != session.document?.relativePath)
                }
            }
            Text(L10n.tr("Scenes")).font(.system(size: 13, weight: .semibold))
            ForEach(session.scenes, id: \.self) { scene in
                fileRow(scene, selected: session.activeTextPath == nil && session.document?.relativePath == scene) {
                    session.showScene(scene)
                }
            }
            Text(L10n.tr("Project files")).font(.system(size: 13, weight: .semibold))
            ForEach(session.files, id: \.self) { file in
                if session.canOpenText(file) {
                    fileRow(file, selected: session.activeTextPath == file) { session.openText(file) }
                } else {
                    Text(file).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                }
            }
        }
        .padding(12)
    }

    private func fileRow(_ name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).font(.system(size: 12)).padding(5).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(EditorPickerRowButtonStyle(theme: theme, selectionColor: selected ? theme.editorColors.blue.opacity(0.18) : .clear))
    }

    private func textPane(_ document: EditorTextDocument) -> some View {
        let path = document.relativePath
        return VStack(alignment: .leading, spacing: 0) {
            if let textLockOwner = session.textLockOwner {
                textNotice(L10n.text("\(textLockOwner)’s agent is editing this file. You can edit other files."))
            } else if session.textLock != nil {
                textNotice(L10n.tr("An agent is editing this file. You can edit other files."))
            } else if session.sharedText?.unavailable == true {
                textNotice(L10n.tr("This shared file cannot be edited."))
            } else if session.sharedText?.ready != true {
                textNotice(L10n.tr("Syncing shared file…"))
            }
            if let state = session.sharedText, let conflict = state.conflict {
                EditorSessionTextRecoveryView(
                    shared: state.acceptedText ?? "",
                    proposed: conflict.proposed,
                    disabled: session.textLock != nil || !state.ready,
                    remember: { session.rememberTextResolution(path, text: $0) },
                    resolve: { session.resolveText(path, revision: state.revision, resolution: $0) }
                )
                .id(path)
            } else {
                sourceEditor(document)
                    .id(path)
            }
        }
    }

    private func sourceEditor(_ document: EditorTextDocument) -> some View {
        let path = document.relativePath
        return EditorCodeFileView(
            document: document,
            text: Binding(get: { session.sharedTextDocument?.content ?? document.content }, set: { _ in }),
            fontSize: 14,
            fontFamily: .firaCode,
            fontWeight: .medium,
            keywordFontWeight: .bold,
            colorPalette: .godot,
            onSourceHover: nil,
            onGoToDefinition: nil,
            onCompletionPosition: nil,
            onCompletionRequest: nil,
            onApplyCompletion: nil,
            onMoveCompletionSelection: nil,
            onAcceptCompletion: nil,
            onTextSelection: nil,
            onChatSelection: nil,
            sourceContextMenuItems: nil,
            sessionEditText: { session.editText(path, base: $0, replacements: $1) },
            sessionUndoText: { undo in
                session.moveTextHistory(path, undo: undo)
                return true
            }
        )
    }

    private func textNotice(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 12))
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.editorColors.blue.opacity(0.14))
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
                    if let interruptedText = session.interruptedText {
                        EditorSessionButton("Copy pending text") { UIClipboard.setString(interruptedText) }
                    }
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

private struct EditorSessionTextRecoveryView: View {
    let shared: String
    let disabled: Bool
    let remember: (String) -> Void
    let resolve: (String?) -> Void
    @State private var draft: String
    @Environment(\.theme) private var theme

    init(
        shared: String, proposed: String, disabled: Bool, remember: @escaping (String) -> Void, resolve: @escaping (String?) -> Void
    ) {
        self.shared = shared
        self.disabled = disabled
        self.remember = remember
        self.resolve = resolve
        self._draft = State(wrappedValue: proposed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.tr("Your pending edit needs review."))
                .font(.system(size: 13, weight: .semibold))
            textArea("Shared text", text: .constant(shared), editable: false)
            textArea(
                "Your edit",
                text: Binding(
                    get: { draft },
                    set: {
                        draft = $0
                        remember($0)
                    }
                ),
                editable: true
            )
            HStack(spacing: 8) {
                EditorSessionButton("Keep shared text") { resolve(nil) }
                EditorSessionButton("Apply resolution") { resolve(draft) }
            }
            .disabled(disabled)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func textArea(_ label: String, text: Binding<String>, editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.tr(label)).font(.system(size: 12))
            TextEditor(text: text, showsLineNumbers: false)
                .font(AdaEditorCodeFont.font(family: .firaCode, weight: .medium, size: 12))
                .foregroundColor(theme.editorColors.text)
                .textEditorEditable(editable)
                .textEditorColors(.init(
                    background: theme.editorColors.surfaceElevated,
                    border: theme.editorColors.border,
                    focusedBorder: theme.editorColors.blue,
                    gutter: theme.editorColors.muted,
                    gutterRule: theme.editorColors.border,
                    currentLineBackground: theme.editorColors.surface,
                    selection: theme.editorColors.blue.opacity(0.24)
                ))
                .frame(minHeight: 50, idealHeight: 90, maxHeight: .infinity)
                .accessibilityLabel(L10n.tr(label))
        }
    }
}

@MainActor
enum EditorSessionRouter {
    private static var openedLaunchInvite = false
    private final class WindowHolder { weak var window: UIWindow? }

    static func receive(_ url: URL) -> Bool {
        guard EditorSessionInvite.isSessionLink(url) else {
            return false
        }
        if let invite = EditorSessionInvite(url: url) { open(invite) }
        return true
    }

    static func openAtLaunch(_ invite: EditorSessionInvite) {
        guard !openedLaunchInvite else {
            return
        }
        openedLaunchInvite = true
        open(invite)
    }

    static func open(_ invite: EditorSessionInvite? = nil) {
        Task { @MainActor in
            for _ in 0..<50 where UIWindowManager.shared == nil {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard let manager = UIWindowManager.shared else {
                return
            }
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
