@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

struct EditorRunDestinationMenu: View {
    let selectedDestination: EditorRunDestination
    let onSelect: (EditorRunDestination) -> Void
    var androidTargets: [EditorAndroidTarget] = []
    var selectedAndroidTargetID: String?
    var androidStatus = ""
    var onSelectAndroid: ((EditorAndroidTarget) -> Void)?
    var onRefreshAndroid: (() -> Void)?
    var onAndroidSettings: (() -> Void)?
    var destinations = EditorRunDestination.toolbarDestinations
    var canSelect = true
    var onDismiss: () -> Void = {}
    var availableSize: Size?
    var toolbarHeight: Float = 0
    var onForgetAndroidRun: (() -> Void)?
    var canInstallAPK = false
    var onInstallAPK: (() -> Void)?
    var onOpenXRSettings: (() -> Void)?

    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy
    @State private var query = ""
    @State private var highlighted: String?

    private struct Choice: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let detail: String
        let selected: Bool
        let available: Bool
        let select: () -> Void
    }

    private var platformChoices: [Choice] {
        let local = EditorRunDestination.local
        return (destinations.filter { $0 == local } + destinations.filter { $0 != local && $0 != .android }).map { destination in
            Choice(
                id: "AdaEditor.RunDestination." + destination.rawValue,
                title: destination.pickerLabel,
                symbol: destination.pickerSymbol,
                detail: destination == local ? destination.rawValue : "",
                selected: selectedDestination == destination,
                available: true,
                select: { onSelect(destination) }
            )
        }
    }

    private var androidChoices: [Choice] {
        let duplicates = Dictionary(grouping: androidTargets, by: \.name)
        return androidTargets.map { target in
            let detail = (duplicates[target.name]?.count ?? 0) > 1
                ? target.pickerDetail + " · " + (target.serial ?? target.id)
                : target.pickerDetail
            return Choice(
                id: "AdaEditor.Android.Target." + target.id,
                title: target.name,
                symbol: target.pickerSymbol,
                detail: detail,
                selected: selectedDestination == .android && selectedAndroidTargetID == target.id,
                available: target.isAvailable,
                select: { onSelectAndroid?(target) }
            )
        }
    }

    private var includesAndroid: Bool {
        onRefreshAndroid != nil || !androidTargets.isEmpty
    }

    var body: some View {
        let platforms = platformChoices.filter(matches)
        let local = platforms.filter { $0.id == "AdaEditor.RunDestination." + EditorRunDestination.local.rawValue }
        let other = platforms.filter { choice in !local.contains(where: { $0.id == choice.id }) }
        let android = androidChoices.filter(matches)
        let choices = (local + android + other).filter(\.available)
        let rowHeight: Float = EditorRunDestination.local == .iPadOS ? 44 : 34
        let width = min(360, max(1, (availableSize?.width ?? 376) - 16))
        let contentHeight = Float(platforms.count + android.count) * rowHeight
            + (includesAndroid ? (androidStatus.isEmpty ? 28 : 74) : 0)
        let commandsHeight: Float = onInstallAPK != nil || onOpenXRSettings != nil ? 33 : 0
        let availableHeight = max(rowHeight, (availableSize?.height ?? 500) - toolbarHeight - 106 - commandsHeight)
        let shape = RoundedRectangleShape(cornerRadius: 10)
        return VStack(alignment: .leading, spacing: 5) {
            if includesAndroid {
                EditorHierarchySearchField(
                    placeholder: L10n.tr("Filter"),
                    identifier: "AdaEditor.Destination.Filter",
                    clearIdentifier: "AdaEditor.Destination.Clear",
                    height: 30,
                    text: Binding(get: { query }, set: { query = $0; highlighted = nil }),
                    autofocus: true,
                    onSubmit: {
                        if let choice = choices.first(where: { $0.id == highlighted }) ?? choices.first, canSelect {
                            choice.select()
                        }
                    },
                    onMove: { step in
                        guard !choices.isEmpty else {
                            return
                        }
                        let index = choices.firstIndex { $0.id == highlighted } ?? (step > 0 ? -1 : 0)
                        highlighted = choices[(index + step + choices.count) % choices.count].id
                    },
                    onEscape: onDismiss
                )
            }
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(local) { choice in row(choice, height: rowHeight).id(choice.id) }
                        if includesAndroid {
                            notice("Android").frame(height: 28)
                            if !androidStatus.isEmpty { notice(androidStatus).frame(minHeight: 24) }
                            ForEach(android) { choice in row(choice, height: rowHeight).id(choice.id) }
                        }
                        ForEach(other) { choice in row(choice, height: rowHeight).id(choice.id) }
                        if platforms.isEmpty, android.isEmpty { notice(L10n.tr("No matching destinations")) }
                    }
                }
                .frame(height: min(availableHeight, max(rowHeight, contentHeight)))
                .onChange(of: highlighted) { _, value in
                    if let value { proxy.scrollTo(value) }
                }
            }
            if let onForgetAndroidRun {
                notice(L10n.tr("Reconnect the device to stop the game, or clear this run from Studio."))
                action("Forget Android run", perform: onForgetAndroidRun)
            } else if !canSelect {
                notice(L10n.tr("Finish the current run before changing destinations."))
            }
            if includesAndroid {
                theme.editorColors.border.frame(height: 1)
                HStack(spacing: 12) {
                    if let onRefreshAndroid { action("Refresh", perform: onRefreshAndroid) }
                    if let onAndroidSettings { action("Android Settings…", perform: onAndroidSettings) }
                }
                if onInstallAPK != nil || onOpenXRSettings != nil {
                    HStack(spacing: 12) {
                        if let onInstallAPK {
                            action("Install APK…", perform: onInstallAPK)
                                .accessibilityIdentifier("AdaEditor.Android.InstallAPK")
                                .disabled(!canInstallAPK)
                                .opacity(canInstallAPK ? 1 : 0.55)
                        }
                        if let onOpenXRSettings { action("OpenXR settings", perform: onOpenXRSettings) }
                    }
                }
            }
        }
        .padding(8)
        .frame(width: width)
        .background(shape.fill(theme.editorColors.surface))
        .overlay { shape.stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false) }
        .accessibilityIdentifier("AdaEditor.RunDestination.Menu")
        .onAppear {
            if !includesAndroid { viewProxy.focusFirstControl() }
        }
    }

    private func matches(_ choice: Choice) -> Bool {
        query.isEmpty || choice.title.localizedCaseInsensitiveContains(query) || choice.detail.localizedCaseInsensitiveContains(query)
    }

    private func notice(_ title: String) -> some View {
        Text(title).font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            .padding(.horizontal, 8)
    }

    private func action(_ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(L10n.tr(title)).font(.system(size: 12)).foregroundColor(theme.editorColors.controlInfo)
                .padding(.horizontal, 8).frame(minHeight: 28)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
    }

    private func row(_ choice: Choice, height: Float) -> some View {
        Button(action: choice.select) {
            HStack(spacing: 6) {
                Text(choice.selected ? "\u{E5CA}" : "")
                    .font(AdaEditorMaterialSymbolFont.font(size: 15))
                    .foregroundColor(theme.editorColors.controlInfo).frame(width: 16)
                Text(choice.symbol)
                    .font(AdaEditorMaterialSymbolFont.font(size: 17))
                    .foregroundColor(theme.editorColors.muted).frame(width: 19)
                Text(choice.title).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 4)
                Text(choice.detail).font(.system(size: 11)).lineLimit(2)
                    .foregroundColor(choice.available ? theme.editorColors.muted : theme.editorColors.controlWarning)
            }
            .foregroundColor(choice.available ? theme.editorColors.text : theme.editorColors.muted)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background {
                if choice.id == highlighted {
                    RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.blue.opacity(0.35))
                }
            }
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
        .disabled(!canSelect || !choice.available)
        .accessibilityLabel(choice.selected
            ? L10n.text("Selected destination: \(choice.title)") + " " + choice.detail
            : choice.title + " " + choice.detail)
        .accessibilityIdentifier(choice.id)
    }
}
