#if os(Windows) && arch(x86_64)
@_spi(AdaEngine) import AdaEngine
import Foundation

struct EditorNativeExtensionsSettingsView: View {
    let editor: EditorViewModel
    let project: URL
    let steamSDK: URL?
    let steamConfigurationSaved: UInt32?
    let review: (EditorNativeExtensionReview) -> Void

    @Environment(\.theme) private var theme
    @State private var records: [EditorNativeExtensions.Receipt] = []
    @State private var approved: Set<String> = []
    @State private var error: String?
    @State private var picking = false

    private enum Confirmation {
        case enable(EditorNativeExtensions.Receipt)
        case replace(EditorNativeExtensions.Candidate)
        case remove(EditorNativeExtensions.Receipt)

        var record: EditorNativeExtensions.Receipt {
            switch self {
            case let .enable(record), let .remove(record): record
            case let .replace(candidate): candidate.record
            }
        }

        var isRemoval: Bool {
            if case .remove = self {
                return true
            }
            return false
        }
    }

    private var canEdit: Bool {
        editor.projectURL == project && editor.windowPlayer == nil && !editor.buildingWindowPlayer && !editor.playModeState.isPlaying
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.text("Native Extensions")).font(.system(size: 14, weight: .semibold))
                Spacer()
                Button(L10n.text("Install Plugin ZIP…"), action: install)
                    .font(.system(size: 12))
                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                    .disabled(picking || !canEdit)
                    .accessibilityIdentifier("studio.native-extensions.install")
            }
            if records.isEmpty {
                Text(L10n.text("No native extensions installed."))
                    .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            }
            ForEach(records) { record in row(record) }
            Text(L10n.text("Changes apply the next time the game starts."))
                .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            if let error {
                Text(error).font(.system(size: 12)).foregroundColor(theme.editorColors.controlDestructive)
            }
        }
        .padding(12)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
        .onAppear(perform: refresh)
        .onChange(of: steamSDK) { _, _ in refresh() }
        .onChange(of: steamConfigurationSaved) { _, _ in refresh() }
        .onChange(of: editor.studioTools.nativeSteamworksAddonInstalled) { _, _ in refresh() }
    }

    private func row(_ record: EditorNativeExtensions.Receipt) -> some View {
        let isApproved = approved.contains(record.id)
        return VStack(alignment: .leading, spacing: 6) {
            Toggle(record.name, isOn: Binding(
                get: { record.enabled },
                set: { enabled in
                    if enabled && !isApproved {
                        request(.enable(record))
                    } else {
                        perform { try EditorNativeExtensions.setEnabled(enabled, record: record, in: project) }
                    }
                }
            ))
            .toggleStyle(SwitchToggleStyle(rowHeight: 32))
            .disabled(!canEdit)
            .accessibilityIdentifier("studio.native-extensions.\(record.id).enabled")
            Text(L10n.text("\(record.id) · \(record.version) · Windows x64"))
                .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            HStack(spacing: 8) {
                Text(L10n.tr(!isApproved ? "Approval required for this package" : record.enabled ? "Enabled" : "Disabled"))
                    .font(.system(size: 11))
                    .foregroundColor(!isApproved ? theme.editorColors.controlWarning : theme.editorColors.muted)
                Spacer()
                if !isApproved {
                    Button(L10n.text("Review…")) { request(.enable(record)) }
                        .font(.system(size: 12))
                        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                        .disabled(!canEdit)
                }
                Button(L10n.text("Remove…")) { request(.remove(record)) }
                    .font(.system(size: 12))
                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                    .disabled(!canEdit)
            }
        }
        .padding(10)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.background))
    }

    private func refresh() {
        do {
            records = try EditorNativeExtensions.receipts(in: project)
            approved = Set(records.filter { EditorNativeExtensions.isApproved($0, in: project) }.map(\.id))
        } catch { show(error) }
    }

    private func install() {
        guard canEdit, !picking else {
            return
        }
        picking = true
        Task {
            defer { picking = false }
            guard let archive = await EditorStudioPluginPicker.pick(title: "Install Plugin ZIP", extensions: ["zip"]),
                  canEdit else { return }
            perform {
                let candidate = try EditorNativeExtensions.preview(zip: archive)
                if let old = records.first(where: { $0.id == candidate.record.id }),
                   old.enabled && old.fingerprint != candidate.record.fingerprint {
                    request(.replace(candidate))
                } else {
                    try EditorNativeExtensions.install(candidate, in: project)
                }
            }
        }
    }

    private func request(_ confirmation: Confirmation) {
        do {
            let fingerprint: String?
            switch confirmation {
            case let .enable(record):
                fingerprint = try EditorNativeExtensions.approvalFingerprint(record, in: project)
            case let .replace(package):
                fingerprint = try EditorNativeExtensions.approvalFingerprint(package, in: project)
            case .remove:
                fingerprint = nil
            }
            review(EditorNativeExtensionReview(record: confirmation.record, isRemoval: confirmation.isRemoval) {
                confirm(confirmation, fingerprint: fingerprint)
            })
        } catch { show(error) }
    }

    private func confirm(_ confirmation: Confirmation, fingerprint: String?) {
        perform {
            switch confirmation {
            case let .enable(record):
                try EditorNativeExtensions.setEnabled(true, record: record, in: project, approveNew: true, approvedFingerprint: fingerprint)
            case let .replace(candidate):
                try EditorNativeExtensions.install(candidate, in: project, approveReplacement: true, approvedFingerprint: fingerprint)
            case let .remove(record):
                try EditorNativeExtensions.remove(record, in: project)
            }
        }
    }

    private func perform(_ action: () throws -> Void) {
        guard canEdit else {
            error = L10n.tr("Stop the game before changing native extensions.")
            return
        }
        error = nil
        do {
            try action()
            editor.studioTools.reloadSteamworksAddon()
            refresh()
        } catch { show(error) }
    }

    private func show(_ error: any Error) {
        self.error = (error as? EditorNativeExtensions.Failure).map { L10n.text($0.message) } ?? L10n.tr(error.localizedDescription)
    }
}

struct EditorNativeExtensionReview {
    let record: EditorNativeExtensions.Receipt
    let isRemoval: Bool
    let confirm: @MainActor () -> Void
}

struct EditorNativeExtensionReviewDialog: View {
    let review: EditorNativeExtensionReview
    let dismiss: @MainActor () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let record = review.record
        let title = review.isRemoval ? "Remove Native Extension?" : "Review Native Extension"
        let action = review.isRemoval ? "Remove" : "Approve and Enable"
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.45)
                VStack(alignment: .leading, spacing: 12) {
                    Text(L10n.tr(title)).font(.system(size: 16, weight: .semibold))
                    if review.isRemoval {
                        Text(L10n.text("Remove \(record.name) from this project?"))
                    } else {
                        Text(L10n.text("\(record.name) (\(record.id)), version \(record.version), Windows x64."))
                        Text(record.library).foregroundColor(theme.editorColors.muted)
                        if record.id == EditorSteamworksAddon.nativeID {
                            Text(L10n.text("Includes steam_api64.dll from the selected Steamworks SDK."))
                        }
                        Text(L10n.text("This package contains native code. It runs with the game's permissions. Approval applies to this package in this project on this computer."))
                    }
                    HStack(spacing: 8) {
                        Spacer()
                        Button(L10n.text("Cancel")) { dismiss() }
                            .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                            .accessibilityIdentifier("studio.native-extensions.cancel")
                        Button(L10n.tr(action)) {
                            dismiss()
                            review.confirm()
                        }
                        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: true))
                        .accessibilityIdentifier("studio.native-extensions.confirm")
                    }
                }
                .font(.system(size: 12))
                .padding(16)
                .frame(width: max(0, min(470, geometry.size.width - 32)), alignment: .leading)
                .foregroundColor(theme.editorColors.text)
                .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surfaceElevated))
                .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 8) }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .keyboardShortcuts([KeyboardShortcutAction(.escape) { dismiss() }])
    }
}
#endif
