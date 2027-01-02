@_spi(AdaEngine) import AdaEngine
import Foundation

enum EditorNotificationTab { case notifications, activity }

struct EditorNotificationBell: View {
    let model: EditorViewModel
    var center = EditorNotificationCenter.shared

    var body: some View {
        Button {
            model.showsNotifications.toggle()
        } label: {
            Text("\u{E7F4}")
                .font(AdaEditorMaterialSymbolFont.font(size: 18))
                .foregroundColor(.white)
                .frame(width: 30, height: 24)
                .overlay(anchor: .topTrailing) {
                    if center.unreadCount > 0 {
                        RoundedRectangleShape(cornerRadius: 3.5).fill(Color(red: 0.95, green: 0.22, blue: 0.25))
                            .frame(width: 7, height: 7)
                            .accessibilityIdentifier("AdaEditor.Notifications.UnreadBadge")
                    }
                }
        }
        .buttonStyle(DefaultButtonStyle())
        .accessibilityIdentifier("AdaEditor.Notifications.Bell")
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
    }
}

struct EditorNotificationOverlay: View {
    let model: EditorViewModel
    let size: Size
    var workbenchID: UUID? = nil
    var center = EditorNotificationCenter.shared
    @State
    private var owner = UUID()
    @Environment(\.theme)
    private var theme

    private var width: Float { max(0, min(420, size.width - 24)) }
    private var height: Float { max(0, min(560, size.height - 64)) }

    private var visibleToasts: [EditorNotification] {
        #if os(macOS) || os(Windows) || os(Linux)
        return center.toasts.filter {
            $0.id != EditorCLISetup.notificationID || workbenchID.map(EditorCLISetup.shared.ownsWarning) == true
        }
        #else
        return center.toasts
        #endif
    }

    private var toastHeight: Float {
        visibleToasts.reduce(40) { height, item in
            height + (center.recoveries[item.id] == nil ? 150 : (width < 395 ? 238 : 196))
        }
    }

    @ViewBuilder private func notificationCard(_ item: EditorNotification) -> some View {
        if let recovery = center.recoveries[item.id] {
            EditorRecoveryCard(model: model, center: center, item: item, recovery: recovery, width: width)
        } else {
            EditorNotificationCard(item: item, center: center)
        }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if model.showsNotifications {
                panel
                    .frame(width: width, height: height)
                    .accessibilityIdentifier("AdaEditor.Notifications.Panel")
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(visibleToasts) { item in
                            notificationCard(item)
                        }
                    }
                    .padding(.all, 20)
                }
                .frame(
                    width: min(width + 40, max(0, size.width - 16)),
                    height: visibleToasts.isEmpty ? 0 : min(height, toastHeight)
                )
            }
        }
        .padding(.trailing, 8)
        .padding(.bottom, 32)
        // Flush earlier panel geometry before drawing the notification surface.
        .drawingGroup()
        .onAppear { center.setPanelVisible(model.showsNotifications, owner: owner) }
        .onChange(of: model.showsNotifications) { _, visible in center.setPanelVisible(visible, owner: owner) }
        .onDisappear { center.setPanelVisible(false, owner: owner) }
    }

    private var displayedActivities: [EditorOperationActivity] {
        center.activities.active
            + model.activeActivities
            .filter {
                $0.kind != .agent && ($0.id != "workspace" || model.notificationWorkspaceRunID == nil)
            }
            .map { item in
                EditorOperationActivity(
                    id: "editor:\(item.id)",
                    source: .project,
                    title: item.title,
                    projectName: model.project?.name,
                    detail: item.detail ?? "Running",
                    completedUnits: item.fractionCompleted.map { Int64($0 * 1000) },
                    totalUnits: item.fractionCompleted == nil ? nil : 1000
                )
            }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button(L10n.text("Notifications (\(center.unreadCount))")) { model.notificationTab = .notifications }
                    .foregroundColor(model.notificationTab == .notifications ? theme.editorColors.blue : theme.editorColors.text)
                Button(L10n.text("Activity (\(displayedActivities.count))")) { model.notificationTab = .activity }
                    .foregroundColor(model.notificationTab == .activity ? theme.editorColors.blue : theme.editorColors.text)
                Spacer()
                Button("×") { model.showsNotifications = false }
            }
            .font(.system(size: 13))
            .foregroundColor(theme.editorColors.text)
            if let error = center.storageError {
                Text(error).foregroundColor(theme.editorColors.text).font(.system(size: 11))
            }
            ScrollView { eventList }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if model.notificationTab == .notifications {
                HStack(spacing: 14) {
                    Button(L10n.text("Mark all read")) { center.markAllRead() }
                    Button(L10n.text("Clear history")) { center.clear() }
                    Spacer()
                    Button(L10n.text("Settings")) { model.presentSettings(.notifications) }
                }
                .font(.system(size: 12))
            }
        }
        .padding(.all, 12)
        .foregroundColor(theme.editorColors.text)
        .background(RoundedRectangleShape(cornerRadius: 10).fill(theme.editorColors.background))
        .overlay { RoundedRectangleShape(cornerRadius: 10).stroke(theme.editorColors.border, lineWidth: 1) }
        .shadow(color: .black.opacity(0.4), radius: 10, y: 5, shape: .roundedRectangle(cornerRadius: 10))
    }

    private var eventList: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.notificationTab == .notifications {
                if center.notifications.isEmpty {
                    Text(L10n.text("No notifications")).padding(.all, 12)
                }
                ForEach(center.notifications) { item in notificationCard(item) }
            } else {
                if displayedActivities.isEmpty {
                    Text(L10n.text("No active work")).padding(.all, 12)
                }
                ForEach(displayedActivities) { item in activityCard(item) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func activityCard(_ item: EditorOperationActivity) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.tr(item.title)).font(.system(size: 14))
            Text([item.projectName, item.state == .needsAttention ? L10n.text("Needs attention") : item.detail].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 12))
            if let fraction = item.fractionCompleted {
                Text("\(Int(fraction * 100))%").font(.system(size: 12))
            }
            if let status = item.backgroundStatus {
                Text(status).font(.system(size: 11))
            }
            HStack(spacing: 12) {
                if let action = item.action {
                    Button(action.title) { center.perform(action) }
                }
                if center.activities.canCancel(item.id) {
                    Button(L10n.text("Cancel")) { center.activities.cancel(item.id) }
                }
            }
        }
        .padding(.all, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
    }
}

struct EditorNotificationCard: View {
    let item: EditorNotification
    let center: EditorNotificationCenter
    @Environment(\.theme)
    private var theme

    private var isCLISetup: Bool { item.actions.contains { $0.destination == .cliInstall } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if isCLISetup {
                    Text("\u{E002}")
                        .font(AdaEditorMaterialSymbolFont.font(size: 15))
                        .foregroundColor(theme.editorColors.controlWarning)
                } else {
                    Text(item.importance == .error || item.importance == .warning ? "!" : "●")
                        .foregroundColor(item.importance.isPersistent ? Color.fromHex(0xEAB856) : theme.editorColors.blue)
                }
                Text(item.isRead ? L10n.tr(item.source.rawValue) : L10n.text("\(L10n.tr(item.source.rawValue)) · New")).font(.system(size: 11))
                Spacer()
                Text(item.createdAt.formatted(date: .omitted, time: .shortened)).font(.system(size: 11))
                Button("×") { center.dismiss(item.id) }.accessibilityIdentifier("AdaEditor.Notification.Close.\(item.id)")
            }
            Text(L10n.tr(item.title)).font(.system(size: 14)).lineLimit(3)
            if let name = item.projectName {
                Text(name).font(.system(size: 11))
            }
            if !item.detail.isEmpty {
                Text(L10n.tr(item.detail)).font(.system(size: 12)).lineLimit(4)
            }
            HStack(spacing: 12) {
                ForEach(Array(item.actions.enumerated()), id: \.offset) { entry in
                    if isCLISetup {
                        actionButton(entry.element, index: entry.offset)
                            .buttonStyle(EditorBuildToolButtonStyle(theme: theme, prominent: entry.element.destination == .cliInstall))
                    } else {
                        actionButton(entry.element, index: entry.offset)
                    }
                }
                if !item.isRead, !isCLISetup {
                    Button(L10n.text("Mark read")) { center.markRead(item.id) }
                }
            }
            .foregroundColor(theme.editorColors.blue)
            .font(.system(size: 12))
        }
        .foregroundColor(theme.editorColors.text)
        .padding(.all, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
        .shadow(color: .black.opacity(0.4), radius: 10, y: 5, shape: .roundedRectangle(cornerRadius: 8))
        .onMiddleClick { center.dismiss(item.id) }
        .onHover { center.setHovered(item.id, $0) }
        .onDisappear { center.setHovered(item.id, false) }
        .accessibilityIdentifier("AdaEditor.Notification.\(item.id)")
    }

    private func actionButton(_ action: EditorNotificationAction, index: Int) -> some View {
        Button(isCLISetup ? L10n.tr(action.title) : action.title) { center.perform(action, notificationID: item.id) }
            .accessibilityIdentifier("AdaEditor.Notification.Action.\(item.id).\(index)")
    }
}

private struct EditorRecoveryCard: View {
    let model: EditorViewModel
    let center: EditorNotificationCenter
    let item: EditorNotification
    let recovery: EditorProjectRecovery
    let width: Float
    @Environment(\.theme) private var theme
    @State private var copied = false
    @State private var hoveredAction: String?

    private var running: Bool { model.retryingFailure === recovery }
    private var local: Bool { recovery.belongs(to: model) }
    private var needsCopy: Bool {
        if case .failed = model.agent.currentConnectionState {
            return true
        }
        return !local || !model.agent.settings.configuration.enabled || model.agent.currentConnectionState == .disconnected
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(running ? "\u{E863}" : "\u{E000}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 18))
                    .foregroundColor(running ? theme.editorColors.controlInfo : theme.editorColors.controlDestructive)
                Text([L10n.tr(item.source.rawValue), item.projectName].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11)).lineLimit(1)
                Spacer()
                Text(item.createdAt.formatted(date: .omitted, time: .shortened)).font(.system(size: 11))
                if !item.isRead {
                    EditorTweakIconButton(icon: "\u{E5CA}", title: L10n.tr("Mark read"), identifier: "AdaEditor.Recovery.Read.\(item.id)") {
                        center.markRead(item.id)
                    }
                }
                EditorTweakIconButton(icon: "\u{E5CD}", title: L10n.tr("Close"), identifier: "AdaEditor.Notification.Close.\(item.id)") {
                    center.dismiss(item.id)
                }
            }
            Text(running ? L10n.tr("Retrying project operation") : recovery.failure.title)
                .font(.system(size: 14))
            Text(message).font(.system(size: 12))
            if !local {
                copy
            } else if width < 325 || (needsCopy && width < 375) {
                primary
                HStack(spacing: 6) {
                    assistant
                    log
                }
                if needsCopy { copy }
            } else if width < 395 || needsCopy {
                HStack(spacing: 6) {
                    primary
                    assistant
                }
                HStack(spacing: 6) {
                    log
                    if needsCopy { copy }
                }
            } else {
                HStack(spacing: 6) {
                    primary
                    tools
                }
            }
        }
        .foregroundColor(theme.editorColors.text)
        .padding(.all, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangleShape(cornerRadius: 8).fill(theme.editorColors.surface))
        .shadow(color: .black.opacity(0.4), radius: 10, y: 5, shape: .roundedRectangle(cornerRadius: 8))
        .overlay {
            if let hint = hoverHint {
                Text(hint).font(.system(size: 11))
                    .foregroundColor(theme.editorColors.text)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated))
                    .allowsHitTesting(false)
            }
        }
        .onMiddleClick { center.dismiss(item.id) }
        .accessibilityIdentifier("AdaEditor.Notification.\(item.id)")
    }

    private var hoverHint: String? {
        switch hoveredAction {
        case "Agent": L10n.tr("Review a draft before sending it to the assistant")
        case "Retry": L10n.tr("Retry once with temporary settings")
        case "Log": L10n.tr("Open the failed command in Build")
        case "Setup": L10n.tr("Set up AI")
        case "Copy": L10n.tr("Copy summary")
        default: nil
        }
    }

    private var message: String {
        if !local {
            return L10n.tr("Open this notification in the original project window.")
        }
        if running {
            return L10n.tr("Checking the project again with temporary settings.")
        }
        return recovery.failure.advice(hasToolset: recovery.option == .visualCpp)
    }

    @ViewBuilder private var primary: some View {
        if let option = recovery.option {
            let title = option == .bypassCache ? "Retry without cache" : "Build with MSVC 14.44"
            action(running ? "Retrying…" : title, id: "Retry", prominent: true) { recovery.retry(in: model) }
                .disabled(model.workspaceTask != nil || running)
                .opacity(model.workspaceTask != nil || running ? 0.55 : 1)
        }
    }

    private var tools: some View {
        HStack(spacing: 6) {
            assistant
            log
            if needsCopy { copy }
        }
    }

    @ViewBuilder private var assistant: some View {
        if !running {
            action("Fix with AI", id: "Agent", prominent: recovery.option == nil) { recovery.draft(in: model) }
        }
    }

    private var log: some View {
        action("Show log", id: "Log") { recovery.showLog(in: model) }
    }

    private var copy: some View {
        HStack(spacing: 6) {
            action(copied ? "Copied" : "Copy summary", id: "Copy") {
                copied = EditorPlatformFileActions.copyToClipboard(recovery.failure.request)
            }
            if local && !model.agent.settings.configuration.enabled {
                action("Set up AI", id: "Setup") {
                    model.showsNotifications = false
                    model.presentSettings(.agent)
                }
            }
        }
    }

    private func action(_ key: String, id: String, prominent: Bool = false, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(L10n.tr(key))
                .font(.system(size: 12))
                .padding(.horizontal, 9)
                .frame(minHeight: 28)
                .background(RoundedRectangleShape(cornerRadius: 5).fill(prominent ? theme.editorColors.blue.opacity(0.3) : theme.editorColors.background))
                .overlay {
                    RoundedRectangleShape(cornerRadius: 5).stroke(prominent ? theme.editorColors.blue : theme.editorColors.border, lineWidth: 1)
                        .allowsHitTesting(false)
                }
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
        .overlay {
            if hoveredAction == id {
                RoundedRectangleShape(cornerRadius: 5)
                    .fill(theme.editorColors.text.opacity(0.10))
                    .allowsHitTesting(false)
            }
        }
        .onHover { inside in
            if inside { hoveredAction = id } else if hoveredAction == id { hoveredAction = nil }
        }
        .accessibilityLabel(L10n.tr(key))
        .accessibilityIdentifier("AdaEditor.Recovery.\(id).\(item.id)")
    }
}

struct EditorNotificationSettings: View {
    var center = EditorNotificationCenter.shared
    @State private var isRequestingPermission = false
    @Environment(\.theme)
    private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L10n.text("SYSTEM NOTIFICATIONS")).font(.system(size: 14))
            #if DEBUG && os(iOS)
                if ProcessInfo.processInfo.environment["ADA_EDITOR_BACKGROUND_TEST"] == "1" {
                    Button(L10n.text("Run background diagnostic")) { EditorBackgroundDiagnostic.shared.start() }
                        .accessibilityIdentifier("AdaEditor.Notifications.BackgroundDiagnostic")
                }
            #endif
            Toggle(L10n.text("System notifications"), isOn: Binding(
                get: { center.preferences.systemEnabled },
                set: { isOn in
                    isRequestingPermission = true
                    Task {
                        await center.setSystemEnabled(isOn)
                        isRequestingPermission = false
                    }
                }
            ))
            .toggleStyle(.editorSettings(colors: theme.editorColors, minimumLabelControlSpacing: 40))
            .disabled(isRequestingPermission)
            .accessibilityIdentifier("AdaEditor.Notifications.System")
            Text(center.authorizationStatus).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            Toggle(L10n.text("Sound"), isOn: Binding(
                get: { center.preferences.soundEnabled },
                set: { isOn in
                    center.preferences.soundEnabled = isOn
                    center.persist()
                }
            ))
            .toggleStyle(.editorSettings(colors: theme.editorColors, minimumLabelControlSpacing: 40))
            .accessibilityIdentifier("AdaEditor.Notifications.Sound")
            Text(L10n.text("NOTIFICATION SOURCES")).font(.system(size: 12, weight: .semibold)).padding(.top, 10)
            Text(L10n.text("Choose which events can send system notifications."))
                .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            VStack(spacing: 6) {
                ForEach(EditorNotificationSource.allCases, id: \.self) { source in
                    Toggle(source.rawValue, isOn: Binding(
                        get: { center.preferences.enabledSources.contains(source) },
                        set: { isOn in
                            if isOn {
                                center.preferences.enabledSources.insert(source)
                            } else {
                                center.preferences.enabledSources.remove(source)
                            }
                            center.persist()
                        }
                    ))
                    .toggleStyle(.editorSettings(colors: theme.editorColors, minimumLabelControlSpacing: 40))
                    .accessibilityIdentifier("AdaEditor.Notifications.Source.\(source.rawValue)")
                }
            }
            Text(L10n.text("Results and requests for attention appear in the system while AdaEditor is inactive. The editor keeps notification history for the current session."))
                .font(.system(size: 12))
        }
        .foregroundColor(theme.editorColors.text)
    }
}
