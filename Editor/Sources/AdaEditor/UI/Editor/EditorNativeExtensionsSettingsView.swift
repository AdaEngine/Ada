#if (os(Windows) && arch(x86_64)) || (os(Linux) && arch(x86_64)) || os(macOS)
@_spi(AdaEngine) import AdaEngine
import Foundation
import AdaScripting

struct EditorNativeExtensionsSettingsView: View {
    let editor: EditorViewModel
    let project: URL
    let review: (EditorNativeExtensionReview) -> Void

    @Environment(\.theme) private var theme
    @State private var platform: EditorNativeExtensions.Platform = EditorNativeExtensions.defaultPlatform
    @State private var available: Set<String> = []
    @State private var records: [EditorNativeExtensions.Receipt] = []
    @State private var approved: Set<String> = []
    @State private var configurable: Set<String> = []
    @State private var editing: EditorNativeExtensions.Receipt?
    @State private var configuration: EditorNativeExtensions.Configuration?
    @State private var integerText: [String: String] = [:]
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

    private var platforms: [EditorNativeExtensions.Platform] {
        EditorNativeExtensions.Platform.allCases.filter { $0 != .windowsX64 || AdaScriptNativeExtensionSession.canInspectWindowsImage }
    }

    private func title(_ platform: EditorNativeExtensions.Platform) -> String {
        switch platform {
        case .windowsX64: L10n.tr("Windows x64")
        case .linuxX64: L10n.tr("Linux x64")
        case .androidArm64: L10n.tr("Android arm64")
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
            HStack(spacing: 6) {
                ForEach(platforms, id: \.self) { target in
                    Button(title(target)) {
                        stopConfiguring()
                        error = nil
                        platform = target
                        refresh()
                    }
                    .font(.system(size: 12))
                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: platform == target))
                    .disabled(picking)
                }
            }
            if records.isEmpty {
                Text(L10n.text("No native extensions installed."))
                    .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            }
            ForEach(records) { record in row(record) }
            if let editing, let configuration {
                settings(editing, configuration: configuration)
            }
            Text(L10n.text("Changes apply the next time the game starts."))
                .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            if let error {
                Text(error).font(.system(size: 12)).foregroundColor(theme.editorColors.controlDestructive)
            }
        }
        .padding(12)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
        .onAppear(perform: refresh)
        .onChange(of: editor.studioTools.pluginListRevision) { _, _ in refresh() }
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
                        perform { try EditorNativeExtensions.setEnabled(enabled, record: record, in: project, platform: platform) }
                    }
                }
            ))
            .toggleStyle(SwitchToggleStyle(rowHeight: 32))
            .disabled(!canEdit || (!available.contains(record.id) && !record.enabled))
            .accessibilityIdentifier("studio.native-extensions.\(record.id).enabled")
            Text(L10n.text("\(record.id) · \(record.version) · \(title(platform))"))
                .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            HStack(spacing: 8) {
                Text(L10n.tr(status(record, isApproved: isApproved)))
                    .font(.system(size: 11))
                    .foregroundColor(!isApproved ? theme.editorColors.controlWarning : theme.editorColors.muted)
                Spacer()
                if configurable.contains(record.id) {
                    Button(L10n.text("Configure…")) { startConfiguring(record) }
                        .font(.system(size: 12))
                        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                        .disabled(!canEdit)
                }
                if available.contains(record.id) && !isApproved {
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

    private func status(_ record: EditorNativeExtensions.Receipt, isApproved: Bool) -> String {
        guard available.contains(record.id) else { return "No payload for this target" }
        guard isApproved else { return "Approval required for this package" }
        return record.enabled ? "Enabled" : "Disabled"
    }

    private func refresh() {
        do {
            records = try EditorNativeExtensions.receipts(in: project)
            let manifests = records.compactMap { try? EditorNativeExtensions.manifest(for: $0, in: project) }
            available = Set(manifests.filter { $0.target(platform) != nil }.map(\.id))
            configurable = Set(manifests.filter { manifest in
                guard let target = manifest.target(platform) else { return false }
                return !manifest.integers.isEmpty || !target.localPaths.isEmpty
            }.map(\.id))
            if let editing, !records.contains(editing) { stopConfiguring() }
            approved = Set(records.filter { EditorNativeExtensions.isApproved($0, in: project, platform: platform) }.map(\.id))
        } catch { show(error) }
    }

    private func startConfiguring(_ record: EditorNativeExtensions.Receipt) {
        do {
            let draft = try EditorNativeExtensions.configuration(for: record, in: project, platform: platform)
            editing = record
            configuration = draft
            integerText = draft.values.mapValues { String($0) }
            error = nil
        } catch { show(error) }
    }

    private func stopConfiguring() {
        editing = nil
        configuration = nil
        integerText = [:]
    }

    private func display(_ label: EditorNativeExtensions.Label) -> String {
        EditorLocalization.shared.language == .russian ? label.ru ?? label.en : label.en
    }

    private func settings(
        _ record: EditorNativeExtensions.Receipt, configuration draft: EditorNativeExtensions.Configuration
    ) -> some View {
        let values = integerText.compactMapValues { Int64($0) }
        let ready = draft.integers.allSatisfy { field in values[field.id].map(field.accepts) == true }
            && draft.dependencies.allSatisfy { draft.sources[$0.id] != nil }
        return VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("\(record.name) settings")).font(.system(size: 16, weight: .semibold))
            ForEach(draft.integers) { field in
                Text(display(field.label)).foregroundColor(theme.editorColors.muted)
                TextField(display(field.label), text: Binding(
                    get: { integerText[field.id, default: ""] },
                    set: { integerText[field.id] = $0 }
                ))
                .font(.system(size: 12))
                .padding(.horizontal, 10)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .leading)
                .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surface))
                .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 6) }
                .textFieldStyle(PlainTextFieldStyle())
                .accessibilityLabel(display(field.label))
            }
            ForEach(draft.dependencies) { dependency in
                Text(display(dependency.label)).foregroundColor(theme.editorColors.muted)
                HStack(spacing: 8) {
                    Text(draft.sources[dependency.id]?.path ?? L10n.tr("No file or folder selected"))
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .leading)
                        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surface))
                        .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 6) }
                    Button(L10n.tr(dependency.sourcePath == nil ? "Choose File…" : "Choose Folder…")) {
                        chooseDependency(dependency, for: record)
                    }
                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                    .disabled(picking || !canEdit)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(L10n.text("Cancel"), action: stopConfiguring)
                    .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
                Button(L10n.text("Save Settings")) {
                    perform {
                        var settings = draft
                        settings.values = values
                        try EditorNativeExtensions.configure(settings, for: record, in: project, platform: platform)
                        stopConfiguring()
                    }
                }
                .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: true))
                .disabled(!ready || picking || !canEdit)
            }
        }
        .font(.system(size: 12))
        .padding(10)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.background))
    }

    private func chooseDependency(
        _ dependency: EditorNativeExtensions.LocalDependency, for record: EditorNativeExtensions.Receipt
    ) {
        guard !picking, canEdit else { return }
        picking = true
        Task {
            defer { picking = false }
            let selection: URL?
            if dependency.sourcePath == nil {
                selection = await EditorStudioPluginPicker.pick(title: display(dependency.label), extensions: [platform == .windowsX64 ? "dll" : "so"])
            } else {
                selection = await EditorStudioPluginPicker.pickFolder(title: display(dependency.label))
            }
            guard let selection, canEdit, editing == record else { return }
            configuration?.sources[dependency.id] = selection
        }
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
                    try EditorNativeExtensions.install(candidate, in: project, platform: platform)
                }
            }
        }
    }

    private func request(_ confirmation: Confirmation) {
        do {
            let fingerprint: String?
            let target: EditorNativeExtensions.Manifest.Target?
            let reviewedPlatform = platform
            switch confirmation {
            case let .enable(record):
                fingerprint = try EditorNativeExtensions.approvalFingerprint(record, in: project, platform: reviewedPlatform)
                target = try EditorNativeExtensions.manifest(for: record, in: project).requiredTarget(reviewedPlatform)
            case let .replace(package):
                fingerprint = try EditorNativeExtensions.approvalFingerprint(package, in: project, platform: reviewedPlatform)
                target = try package.manifest.requiredTarget(reviewedPlatform)
            case .remove:
                fingerprint = nil
                target = nil
            }
            review(EditorNativeExtensionReview(
                record: confirmation.record, platform: title(reviewedPlatform), library: target?.library,
                dependencyPaths: target?.dependencies ?? [], localDependencyPaths: target?.localPaths ?? [],
                isRemoval: confirmation.isRemoval
            ) {
                confirm(confirmation, fingerprint: fingerprint, platform: reviewedPlatform)
            })
        } catch { show(error) }
    }

    private func confirm(
        _ confirmation: Confirmation, fingerprint: String?, platform: EditorNativeExtensions.Platform
    ) {
        perform {
            switch confirmation {
            case let .enable(record):
                try EditorNativeExtensions.setEnabled(true, record: record, in: project, approveNew: true, approvedFingerprint: fingerprint, platform: platform)
            case let .replace(candidate):
                try EditorNativeExtensions.install(candidate, in: project, approveReplacement: true, approvedFingerprint: fingerprint, platform: platform)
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
            refresh()
        } catch { show(error) }
    }

    private func show(_ error: any Error) {
        self.error = (error as? EditorNativeExtensions.Failure).map { L10n.text($0.message) } ?? L10n.tr(error.localizedDescription)
    }
}

struct EditorNativeExtensionReview {
    let record: EditorNativeExtensions.Receipt
    let platform: String
    let library: String?
    let dependencyPaths: [String]
    let localDependencyPaths: [String]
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
                        Text(L10n.text("\(record.name) (\(record.id)), version \(record.version), \(review.platform)."))
                        if let library = review.library { Text(library).foregroundColor(theme.editorColors.muted) }
                        ForEach(review.dependencyPaths, id: \.self) { path in
                            Text(URL(fileURLWithPath: path).lastPathComponent)
                                .foregroundColor(theme.editorColors.muted)
                        }
                        ForEach(review.localDependencyPaths, id: \.self) { path in
                            Text(L10n.text("\(URL(fileURLWithPath: path).lastPathComponent) · Local dependency"))
                                .foregroundColor(theme.editorColors.muted)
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
