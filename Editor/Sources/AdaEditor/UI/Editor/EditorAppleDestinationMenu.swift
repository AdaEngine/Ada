#if os(macOS) && canImport(GravityAOT)
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation

struct EditorAppleDestinationMenu: View {
    typealias Target = EditorAppleDestination
    let model: EditorViewModel
    let dismiss: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.metrics) private var metrics
    @State private var query = ""
    @State private var highlighted: String?
    private var store: EditorAppleDestinations { model.appleDestinations }

    private struct Row: Identifiable {
        let id: String
        let title: String
        var target: Target?
        var other: EditorRunDestination?
        var android: EditorAndroidTarget?
        var detail = ""
        var enabled: Bool { target?.available ?? android?.isAvailable ?? true }
        var header: Bool { target == nil && other == nil && android == nil }
    }

    private var rows: [Row] {
        var known = store.targets
        if let selected = store.selected, !selected.available, !known.contains(where: { $0.id == selected.id }) {
            known.append(selected)
        }
        let targets = known.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let counts = Dictionary(grouping: targets, by: { $0.kind.rawValue + $0.title })
        var rows: [Row] = []
        func group(_ label: String, _ items: [Target]) {
            let shown = items.filter { $0.matches(query) || (!query.isEmpty && label.localizedCaseInsensitiveContains(query)) }
            guard !shown.isEmpty else {
                return
            }
            rows.append(Row(id: label, title: label))
            for item in shown {
                let duplicate = (counts[item.kind.rawValue + item.title]?.count ?? 0) > 1
                let extra = duplicate ? " · " + item.udid.suffix(6) : ""
                let name = item.displayName
                let detail = item.buildOnly ? L10n.tr("Build only") : item.available ? item.version + extra : L10n.tr("Unavailable")
                rows.append(Row(id: label + item.id, title: name, target: item, detail: detail))
            }
        }
        group(L10n.tr("Recent"), store.recent.compactMap { id in targets.first { $0.id == id } })
        group(L10n.tr("Macs"), [.mac])
        group(L10n.tr("iOS Devices"), targets.filter { $0.platform == .iOS && $0.kind == .device })
        group(L10n.tr("visionOS Devices"), targets.filter { $0.platform == .visionOS && $0.kind == .device })
        group(L10n.tr("Build"), targets.filter(\.buildOnly))
        group(L10n.tr("iOS Simulators"), targets.filter { $0.platform == .iOS && $0.simulated && !$0.buildOnly })
        group(L10n.tr("visionOS Simulators"), targets.filter { $0.platform == .visionOS && $0.simulated && !$0.buildOnly })
        let others = EditorRunDestination.toolbarDestinations.filter {
            ![.iPadOS, .visionOS, .macOS].contains($0) && ($0 == .android || query.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(query))
        }
        if !others.isEmpty { rows.append(Row(id: "other", title: L10n.tr("Other"))) }
        for item in others {
            if item == .android {
                let matchesGroup = query.isEmpty || "Android".localizedCaseInsensitiveContains(query)
                let targets = model.availableAndSelectedAndroidTargets
                let matching = targets.filter {
                    matchesGroup || $0.name.localizedCaseInsensitiveContains(query)
                }
                if matchesGroup || !matching.isEmpty { rows.append(Row(id: "android", title: "Android")) }
                let duplicates = Dictionary(grouping: targets, by: \.name)
                for device in matching {
                    let detail = (duplicates[device.name]?.count ?? 0) > 1
                        ? device.pickerDetail + " · " + (device.serial ?? device.id) : device.pickerDetail
                    rows.append(Row(id: "android/" + device.id, title: device.name, android: device, detail: detail))
                }
            } else {
                rows.append(Row(id: item.rawValue, title: item.pickerLabel, other: item))
            }
        }
        return rows
    }

    private func select(_ row: Row) {
        guard row.enabled, model.canChangeBuildTarget else {
            return
        }
        dismiss()
        if let target = row.target { model.selectAppleDestination(target) }
        if let other = row.other { model.selectRunDestination(other) }
        if let android = row.android { model.selectAndroidTarget(android) }
    }

    var body: some View {
        let shown = rows
        let choices = shown.filter { !$0.header && $0.enabled }
        let index = choices.firstIndex { $0.id == highlighted } ?? 0
        let width = min(388, max(1, metrics.size.width - 16))
        let android = model.supportsAndroidDestinations
        // Search, divider and action list stay pinned as the device list scrolls.
        let recoverAndroid = model.androidStopNeedsRecovery && model.workspaceTask == nil
        let chrome: Float = 18 + 30 + 3 * 5 + 1 + (android ? 6 : 3) * 28 + (recoverAndroid ? 28 : 0)
        let chrome: Float = 18 + 30 + 3 * 5 + 1 + (android ? 4 : 3) * 28 + (recoverAndroid ? 28 : 0)
        let height = max(28, metrics.size.height - metrics.topToolbarHeight - 8 - chrome)
        let shape = RoundedRectangleShape(cornerRadius: 12)
        return VStack(alignment: .leading, spacing: 5) {
            EditorHierarchySearchField(
                placeholder: L10n.tr("Filter"),
                identifier: "AdaEditor.Destination.Filter",
                clearIdentifier: "AdaEditor.Destination.Clear",
                height: 30,
                text: Binding(get: { query }, set: { query = $0; highlighted = nil }),
                autofocus: true,
                onSubmit: { if !choices.isEmpty { select(choices[index]) } },
                onMove: { step in
                    guard !choices.isEmpty else {
                        return
                    }
                    let start = highlighted == nil && step > 0 ? -1 : index
                    highlighted = choices[(start + step + choices.count) % choices.count].id
                },
                onEscape: dismiss
            )
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        if store.pending > 0 { notice(L10n.tr("Looking for devices…")) }
                        if store.failed { notice(L10n.tr("Check Xcode and installed platforms in Build & Export.")) }
                        if store.selected?.available == false { notice(L10n.tr("Reconnect the device or choose another destination.")) }
                        if store.selected?.buildOnly == true { notice(L10n.tr("Build only. Choose a device or simulator to play.")) }
                        if shown.isEmpty { notice(L10n.tr("No matching destinations")) }
                        if android, !model.androidStatus.isEmpty { notice(model.androidStatus) }
                        if recoverAndroid {
                            notice(L10n.tr("Reconnect the device to stop the game, or clear this run from Studio."))
                        } else if !model.canChangeBuildTarget {
                            notice(L10n.tr("Finish the current run before changing destinations."))
                        }
                        ForEach(shown, id: \.id) { row in
                            if row.header {
                                notice(row.title)
                            } else {
                                option(row).id(row.id)
                            }
                        }
                    }
                }
                .frame(height: height)
                .onChange(of: highlighted) { _, value in
                    if let value { proxy.scrollTo(value) }
                }
            }
            theme.editorColors.border.frame(height: 1)
            VStack(alignment: .leading, spacing: 0) {
                if recoverAndroid {
                    action(L10n.tr("Forget Android run"), perform: model.forgetAndroidRun)
                }
                if android {
                    action(L10n.tr("Install APK…")) {
                        dismiss()
                        model.installAndroidAPK()
                    }
                    .disabled(!model.canInstallAPK)
                    .opacity(model.canInstallAPK ? 1 : 0.55)
                    action(L10n.tr("OpenXR settings")) {
                        dismiss()
                        model.presentSettings(.project, page: EditorSettingsPage.openXR)
                    }
                    action(L10n.tr("Android Settings…")) { dismiss(); model.presentSettings(.buildExport, page: "ANDROID") }
                }
                action(L10n.tr("Manage Run Destinations…")) {
                    dismiss()
                    model.appendOutput(L10n.tr("Open Xcode → Window → Devices and Simulators to manage destinations."))
                    model.presentSettings(.buildExport, page: model.selectedRunDestination == .visionOS ? "VR / XR" : "IOS")
                }
                action(L10n.tr("Refresh")) {
                    store.refresh()
                    if android { model.refreshAndroidTargets() }
                }
                action(L10n.tr("Clear Recent")) { store.clearRecent() }.disabled(store.recent.isEmpty)
            }
        }
        .padding(9)
        .frame(width: width)
        .background(shape.fill(theme.editorColors.surface))
        .overlay { shape.stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
        .accessibilityIdentifier("AdaEditor.RunDestination.Menu")
    }

    private func notice(_ label: String) -> some View {
        Text(label).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            .padding(.horizontal, 8).frame(minHeight: 28, alignment: .leading)
    }

    private func action(_ label: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(label).font(.system(size: 13)).foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28, alignment: .leading)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
    }

    private func option(_ row: Row) -> some View {
        let selected = row.target.map { $0.id == (store.selected?.id ?? (model.selectedRunDestination == .macOS ? Target.mac.id : "")) }
            ?? row.other.map { $0 == model.selectedRunDestination } ?? (model.selectedRunDestination == .android && row.android?.id == model.selectedAndroidTargetID)
        return Button(action: { select(row) }) {
            HStack(spacing: 6) {
                Text(selected ? "\u{E5CA}" : "").font(AdaEditorMaterialSymbolFont.font(size: 15))
                    .foregroundColor(theme.editorColors.controlInfo).frame(width: 16)
                Text(row.target?.icon ?? row.android?.pickerSymbol ?? row.other?.pickerSymbol ?? EditorRunDestination.local.pickerSymbol).font(AdaEditorMaterialSymbolFont.font(size: 17))
                    .foregroundColor(selected ? theme.editorColors.controlInfo : theme.editorColors.muted).frame(width: 19)
                Text(row.title).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 0)
                if row.target?.wireless == true { Text("\u{E894}").font(AdaEditorMaterialSymbolFont.font(size: 15)) }
                Text(row.detail).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            }
            .foregroundColor(theme.editorColors.text)
            .padding(.leading, 6).padding(.trailing, 15)
            .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28)
            .background(RoundedRectangleShape(cornerRadius: 5).fill(highlighted == row.id ? theme.editorColors.blue.opacity(0.35) : .clear))
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
        .disabled(!model.canChangeBuildTarget || !row.enabled)
        .accessibilityLabel((selected ? L10n.tr("Selected") + " " : "") + row.title + " " + row.detail)
        .accessibilityIdentifier("AdaEditor.Destination." + row.id)
    }
}
#endif
