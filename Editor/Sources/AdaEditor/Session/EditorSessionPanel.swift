@_spi(AdaEngine) import AdaEngine
import Foundation

#if os(macOS) || os(Windows)

struct EditorSessionPanel: View {
    let project: URL?
    let workbench: EditorWorkbenchViewModel
    let openSignIn: () -> Void
    let close: () -> Void
    @Environment(\.theme) private var theme
    @State private var displayName = "Studio"
    private let session = EditorSessionController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(L10n.tr("Session")).font(.system(size: 14, weight: .semibold))
                Spacer()
                EditorSessionButton("Close", symbol: "\u{E5CD}", action: close)
            }
            if session.ownerProject == project, session.hosting {
                activeSession
            } else {
                field(label: "Your name", value: $displayName)
                HStack(spacing: 6) {
                    EditorSessionButton("Share session") { session.startHosting(project: project, name: displayName, workbench: workbench) }
                    EditorSessionButton("Join a session") { EditorSessionRouter.open() }
                }
            }
            if let notice = session.notice {
                Text(L10n.tr(notice.message)).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                if notice == .end(.notSignedIn) {
                    EditorSessionButton("Sign in", action: openSignIn)
                }
            }
        }
        .padding(12)
        .foregroundColor(theme.editorColors.text)
        .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
        .overlay {
            RoundedRectangleShape(cornerRadius: 8).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false)
        }
        .accessibilityIdentifier("AdaEditor.Session.Panel")
    }

    private var activeSession: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let invite = session.invite {
                HStack {
                    Text(invite.formattedCode).font(.system(size: 16, weight: .semibold))
                    Spacer()
                    EditorSessionButton("Copy code") { UIClipboard.setString(invite.formattedCode) }
                    EditorSessionButton("Copy link") { UIClipboard.setString("adaeditor://session/join?code=" + invite.code) }
                }
                Text(L10n.tr("Only people you let in receive the project. Ada Cloud does not store a copy."))
                    .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                if session.skippedFiles > 0 {
                    Text(String(format: L10n.tr("%d files left out"), session.skippedFiles))
                        .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                }
                HStack(spacing: 6) {
                    CircleShape().fill(theme.editorColors.blue).frame(width: 8, height: 8)
                    Text(EditorSessionGuest.cleanName(displayName) ?? "Studio")
                    Text(L10n.tr("Host")).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                    Spacer()
                }
            } else {
                Text(L10n.tr("Starting session…")).font(.system(size: 12))
            }
            ForEach(session.requests.keys.sorted(by: { $0.uuidString < $1.uuidString }), id: \.self) { guest in
                VStack(alignment: .leading, spacing: 5) {
                    Text(String(format: L10n.tr("%@ asks to join"), session.requests[guest] ?? ""))
                    Text(L10n.tr("The guest chose this name. Letting them in shares the project and allows supported clients to edit."))
                        .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
                    HStack(spacing: 6) {
                        EditorSessionButton("Let in") { session.admit(guest) }
                        EditorSessionButton("Decline") { session.decline(guest) }
                    }
                }
            }
            ForEach(session.participants, id: \.id) { guest in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        CircleShape().fill(EditorSessionCameraOverlay.color(guest.color)).frame(width: 8, height: 8)
                        Text(guest.name)
                        Spacer()
                        if guest.presence?.playing == true { Text(L10n.tr("Playing")) }
                    }
                    if let scene = guest.presence?.scene {
                        Text(scene).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                    }
                    if let fraction = session.transferProgress[guest.id] {
                        Text(String(format: L10n.tr("Sending project (%d%%)"), Int(fraction * 100)))
                            .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                    }
                    HStack(spacing: 6) {
                        EditorSessionButton(session.following == guest.id ? "Stop following" : "Follow") { session.follow(guest.id) }
                            .disabled(guest.presence == nil)
                        EditorSessionButton("Remove") { session.remove(guest.id) }
                    }
                }
            }
            EditorSessionButton("End session") { session.endHosting(project: project) }
        }
    }

    private func field(label: String, value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.tr(label)).font(.system(size: 12))
            TextField(L10n.tr(label), text: value)
                .textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors))
                .accessibilityLabel(L10n.tr(label))
        }
    }
}

struct EditorSessionButton: View {
    let label: String
    let symbol: String?
    let action: () -> Void
    @Environment(\.theme) private var theme

    init(_ label: String, symbol: String? = nil, action: @escaping () -> Void) {
        self.label = label
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let symbol {
                    Text(symbol).font(AdaEditorMaterialSymbolFont.font(size: 16))
                } else {
                    Text(L10n.tr(label)).font(.system(size: 12))
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .accessibilityLabel(L10n.tr(label))
    }
}

extension EditorSessionController.Notice {
    var message: String {
        switch self {
        case .alreadyInSession: "Leave the current session to start or join another."
        case .saveProject: "Save the project before sharing it."
        case .unsupportedProject: "This project needs portable AdaScript sources and assets."
        case .projectLimits: "The project exceeds the session file limits."
        case .invalidProject: "The project could not be read. Wait for saving to finish and try again."
        case let .end(reason): reason.message
        }
    }
}

extension EditorSessionEndReason {
    var message: String {
        switch self {
        case .left: "You left the session."
        case .hostLeft: "The host ended the session."
        case .removed: "The host removed you from the session."
        case .declined: "The host declined your request."
        case .expired: "The session reached its two-hour limit."
        case .full: "There are no places left in this session."
        case .connectionLost: "The connection to the session was lost."
        case .invalidData: "The session sent invalid data"
        case .relayUnavailable: "The session service is unavailable."
        case .notSignedIn: "Sign in to Ada Cloud before starting or joining a session."
        case .noSessionWithCode: "No session has this code."
        case .diskFull: "The temporary project copy could not be written. Check the available disk space."
        }
    }
}

#endif
