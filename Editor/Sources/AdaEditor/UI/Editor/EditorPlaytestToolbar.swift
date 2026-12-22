@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation

struct EditorPlaytestToolbar: View {
    let controls: EditorGameWindowControls
    var onStop: (() -> Void)?
    var bonesVisible = false
    var onToggleBones: (() -> Void)?
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let compact = width < (controls.hasWindow ? 670 : 620)
            HStack(spacing: 4) {
                action(
                    controls.isPaused ? "Resume" : "Pause",
                    icon: controls.isPaused ? "\u{E037}" : "\u{E034}",
                    tint: controls.isPaused ? theme.editorColors.controlPositive : theme.editorColors.controlWarning,
                    id: "Pause",
                    selected: controls.isPaused,
                    enabled: controls.isReady,
                    perform: controls.togglePause
                )
                if !compact {
                    action("Step", icon: "\u{E044}", tint: theme.editorColors.controlInfo, id: "Step", enabled: controls.isPaused, perform: controls.step)
                }
                if width >= 340 { speedMenu }
                if !compact {
                    modeControl
                    indicatorButton
                    muteButton
                    EditorPlaytestEntityMenu(controls: controls)
                    if let onStop {
                        action("Stop", icon: "\u{E047}", tint: theme.editorColors.controlDestructive, id: "Stop", perform: onStop)
                    }
                }
                Spacer(minLength: 0)
                if !compact, !controls.hasWindow { dimensions }
                EditorPlaytestStatsButton(controls: controls, iconOnly: width < 285)
                if controls.hasWindow, width >= 365 {
                    windowSizeMenu
                    if !compact { windowModeMenu }
                } else if compact && width >= 260 {
                    dimensions
                }
                if compact || onToggleBones != nil { overflow(includeSize: width < 365, compact: compact) }
            }
            .padding(.horizontal, 8)
            .frame(width: width, height: EditorGameWindowToolbar.height, alignment: .leading)
        }
        .frame(height: EditorGameWindowToolbar.height)
        .background(theme.editorColors.surface)
        .accessibilityIdentifier("AdaEditor.GameWindow.Toolbar")
        .keyboardShortcuts(
            [KeyboardShortcutAction(.escape, modifiers: [.shift], action: controls.releaseGamePointer)]
                + (controls.stats.isPresented ? [.init(.escape) { controls.setStatsPresented(false) }] : [])
                + (controls.isCustomSizeEditorPresented ? [.init(.escape) { controls.isCustomSizeEditorPresented = false }] : [])
        )
    }

    private var speedMenu: some View {
        DropDown(
            selection: Binding(
                get: { String(controls.speed) },
                set: { value in if let speed = Float(value) { controls.setSpeed(speed) } }
            ),
            options: EditorGameWindowControls.speeds.map { .init(label: speedLabel($0), value: String($0)) },
            identifier: "AdaEditor.GameWindow.Speed"
        ) {
            disclosure(speedLabel(controls.speed), width: 60)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .accessibilityLabel(L10n.tr("Game speed"))
    }

    private var modeControl: some View {
        HStack(spacing: 0) {
            ForEach(EditorPlayInputMode.allCases, id: \.rawValue) { mode in
                EditorPlaytestToolbarButton(
                    name: mode.rawValue,
                    label: L10n.tr(mode.rawValue),
                    icon: modeIcon(mode),
                    tint: modeTint(mode),
                    id: "Mode.\(mode.rawValue)",
                    selected: controls.inputMode == mode,
                    inGroup: true
                ) { controls.setInputMode(mode) }
            }
        }
        .padding(2)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
        .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 6).allowsHitTesting(false) }
        .accessibilityIdentifier("AdaEditor.GameWindow.InputMode")
    }

    private var indicatorTitle: String {
        controls.showsSelectionIndicator ? "Hide selection indicator" : "Show selection indicator"
    }

    private var indicatorButton: some View {
        action(
            indicatorTitle,
            icon: controls.showsSelectionIndicator ? "\u{E8F4}" : "\u{E8F5}",
            tint: theme.editorColors.controlInfo,
            id: "SelectionIndicator",
            selected: controls.showsSelectionIndicator && controls.inputMode != .input,
            enabled: controls.inputMode != .input
        ) { controls.showsSelectionIndicator.toggle() }
    }

    private var muteTitle: String { controls.isMuted ? "Unmute game" : "Mute game" }

    private var muteButton: some View {
        action(
            muteTitle,
            icon: controls.isMuted ? "\u{E04F}" : "\u{E050}",
            tint: controls.isMuted ? theme.editorColors.controlDestructive : theme.editorColors.controlPositive,
            id: "Mute",
            selected: controls.isMuted,
            enabled: controls.hasAudio,
            perform: controls.toggleMute
        )
    }

    private var dimensions: some View {
        Text(sizeLabel)
            .font(.system(size: 11))
            .foregroundColor(theme.editorColors.text)
            .lineLimit(1)
            .accessibilityIdentifier("AdaEditor.GameWindow.Dimensions")
    }

    private var sizeLabel: String {
        "\(Int(controls.windowSize.width)) × \(Int(controls.windowSize.height))"
    }

    private var windowSizeMenu: some View {
        DropDown(
            selection: Binding(get: { controls.selectedSize.rawValue }, set: {
                if let size = EditorGameWindowSize(rawValue: $0) { controls.selectSize(size, presentsCustomEditor: true) }
            }),
            options: EditorGameWindowSize.allCases.map { .init(label: L10n.tr($0.rawValue), value: $0.rawValue) },
            identifier: "AdaEditor.GameWindow.Size"
        ) {
            disclosure(sizeLabel, width: 102)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .disabled(controls.windowMode != .windowed)
        .accessibilityLabel(L10n.tr("Game window size"))
    }

    private var windowModeMenu: some View {
        DropDown(
            selection: Binding(get: { controls.windowMode.rawValue }, set: {
                if let mode = EditorPlayWindowMode(rawValue: $0) { controls.setWindowMode(mode) }
            }),
            options: EditorPlayWindowMode.supported.map { .init(label: L10n.tr($0.rawValue), value: $0.rawValue) },
            identifier: "AdaEditor.GameWindow.WindowMode"
        ) {
            HStack(spacing: 2) {
                symbol(windowIcon, tint: theme.editorColors.controlInfo)
                symbol("\u{E5CF}", tint: theme.editorColors.muted)
            }
            .frame(width: 42, height: 28)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .accessibilityLabel(L10n.tr(controls.windowMode.rawValue))
        .modifier(EditorPlaytestTooltip(title: "Window mode"))
    }

    private func overflow(includeSize: Bool, compact: Bool) -> some View {
        ContextMenuButton(items: overflowCommands(includeSize: includeSize, compact: compact)) {
            HStack(spacing: 3) {
                symbol("\u{E5D3}", tint: theme.editorColors.controlInfo)
                if !includeSize {
                    Text(L10n.text("More")).font(.system(size: 11)).foregroundColor(theme.editorColors.text)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 27)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .accessibilityLabel(L10n.tr("More game controls"))
        .accessibilityIdentifier("AdaEditor.GameWindow.More")
        .modifier(EditorPlaytestTooltip(title: includeSize ? "More game controls" : nil))
    }

    private func overflowCommands(includeSize: Bool, compact: Bool) -> [ContextMenuCommand] {
        var commands: [ContextMenuCommand] = []
        if compact {
            let modes = EditorPlayInputMode.allCases.map { mode in
                ContextMenuCommand(title: L10n.tr(mode.rawValue), isSelected: controls.inputMode == mode) { controls.setInputMode(mode) }
            }
            let speeds = EditorGameWindowControls.speeds.map { speed in
                ContextMenuCommand(title: speedLabel(speed), isSelected: controls.speed == speed) { controls.setSpeed(speed) }
            }
            commands += [.init(title: L10n.tr("Game input mode"), submenu: modes), .init(title: L10n.tr("Game speed"), submenu: speeds)]
            if controls.isPaused { commands.append(.init(title: L10n.tr("Step"), action: controls.step)) }
            if controls.inputMode != .input {
                commands.append(.init(title: L10n.tr(indicatorTitle), isSelected: controls.showsSelectionIndicator) { controls.showsSelectionIndicator.toggle() })
            }
            if controls.hasAudio {
                commands.append(.init(title: L10n.tr(muteTitle), isSelected: controls.isMuted, action: controls.toggleMute))
            }
            let none = ContextMenuCommand(title: L10n.tr("None"), isSelected: controls.inspection.selectedID == nil) { controls.selectEntity(nil) }
            let entities = controls.inspection.items.map { item in
                ContextMenuCommand(title: "\(item.name) (#\(item.id))", isSelected: controls.inspection.selectedID == item.id) {
                    controls.selectEntity(item.id)
                }
            }
            commands.append(.init(title: L10n.tr("Select entity"), submenu: [none] + entities))
            if let onStop { commands.append(.init(title: L10n.tr("Stop"), action: onStop)) }
            if controls.hasWindow {
                let windowModes = EditorPlayWindowMode.supported.map { mode in
                    ContextMenuCommand(title: L10n.tr(mode.rawValue), isSelected: controls.windowMode == mode) { controls.setWindowMode(mode) }
                }
                commands.append(.init(title: L10n.tr("Window mode"), submenu: windowModes))
                if includeSize && controls.windowMode == .windowed {
                    let sizes = EditorGameWindowSize.allCases.map { size in
                        ContextMenuCommand(title: L10n.tr(size.rawValue), isSelected: controls.selectedSize == size) {
                            controls.selectSize(size, presentsCustomEditor: true)
                        }
                    }
                    commands.append(.init(title: L10n.tr("Game window size"), submenu: sizes))
                }
            }
        }
        if let onToggleBones {
            commands.append(.init(title: L10n.tr("Show bones"), isSelected: bonesVisible, action: onToggleBones))
        }
        return commands
    }

    private func action(
        _ name: String, icon: String, tint: Color, id: String, selected: Bool = false, enabled: Bool = true, perform: @escaping () -> Void
    ) -> some View {
        EditorPlaytestToolbarButton(name: name, icon: icon, tint: tint, id: id, selected: selected, enabled: enabled, perform: perform)
    }

    private func disclosure(_ value: String, width: Float) -> some View {
        HStack(spacing: 1) {
            Text(value).font(.system(size: 11)).lineLimit(1).foregroundColor(theme.editorColors.text)
            Spacer(minLength: 0)
            symbol("\u{E5CF}", tint: theme.editorColors.muted)
        }
        .padding(.horizontal, 6)
        .frame(width: width, height: 28)
    }

    private func speedLabel(_ value: Float) -> String {
        let locale = Locale(identifier: EditorLocalization.shared.language.rawValue)
        return "\(value.formatted(.number.precision(.fractionLength(0...2)).locale(locale)))×"
    }

    private var windowIcon: String {
        switch controls.windowMode {
        case .windowed: "\u{E30C}"
        case .maximized: "\u{E56B}"
        case .fullScreen: "\u{E5D0}"
        }
    }

    private func modeIcon(_ mode: EditorPlayInputMode) -> String {
        switch mode {
        case .input: "\u{E312}"
        case .twoD: "\u{E53B}"
        case .threeD: "\u{EFC9}"
        }
    }

    private func modeTint(_ mode: EditorPlayInputMode) -> Color {
        switch mode {
        case .input: theme.editorColors.controlInfo
        case .twoD: theme.editorColors.controlPositive
        case .threeD: theme.editorColors.controlInspect
        }
    }

    private func symbol(_ symbol: String, tint: Color) -> some View {
        Text(verbatim: symbol).font(AdaEditorMaterialSymbolFont.font(size: 16)).foregroundColor(tint)
    }
}

// Entity spawns and removals must only invalidate the picker, not the toolbar layout.
private struct EditorPlaytestEntityMenu: View {
    let controls: EditorGameWindowControls
    @Environment(\.theme) private var theme

    var body: some View {
        DropDown(
            selection: Binding(
                get: { controls.inspection.selectedID.map { String($0) } ?? "" },
                set: { controls.selectEntity(Entity.ID($0)) }
            ),
            options: [.init(label: L10n.tr("None"), value: "")] + controls.inspection.items.map {
                .init(label: "\($0.name) (#\($0.id))", value: String($0.id))
            },
            identifier: "AdaEditor.GameWindow.EntityPicker"
        ) {
            Text(verbatim: "\u{E896}")
                .font(AdaEditorMaterialSymbolFont.font(size: 16))
                .foregroundColor(theme.editorColors.controlInfo)
                .frame(width: 29, height: 28)
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .accessibilityLabel(L10n.tr("Select entity"))
        .modifier(EditorPlaytestTooltip(title: "Select entity"))
    }
}

private struct EditorPlaytestStatsButton: View {
    let controls: EditorGameWindowControls
    let iconOnly: Bool
    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy

    var body: some View {
        EditorPlaytestToolbarButton(
            name: "Game statistics",
            label: iconOnly ? nil : L10n.tr("Stats"),
            icon: "\u{E24B}",
            tint: theme.editorColors.controlInfo,
            id: "Stats",
            selected: controls.stats.isPresented
        ) { controls.setStatsPresented(!controls.stats.isPresented) }
            .onAppear { controls.statsTrigger = viewProxy }
    }
}

struct EditorPlaytestToolbarButton: View {
    let name: String
    var label: String?
    let icon: String
    let tint: Color
    let id: String
    var selected = false
    var enabled = true
    var inGroup = false
    let perform: () -> Void
    @Environment(\.theme) private var theme
    @State private var focused = false

    var body: some View {
        Button(action: perform) {
            HStack(spacing: 4) {
                Text(verbatim: icon)
                    .font(AdaEditorMaterialSymbolFont.font(size: 16))
                    .foregroundColor(enabled ? tint : theme.editorColors.muted)
                if let label {
                    Text(label).font(.system(size: 11)).foregroundColor(theme.editorColors.text).lineLimit(1)
                }
            }
            .padding(.horizontal, label == nil ? 5 : 6)
            .frame(height: inGroup ? 24 : 28)
            .frame(minWidth: 27)
            .opacity(enabled ? 1 : 0.6)
        }
        .buttonStyle(EditorPickerRowButtonStyle(theme: theme, selectionColor: fill, cornerRadius: 5))
        .overlay {
            if focused || selected || !inGroup {
                RoundedRectangleShape(cornerRadius: 5)
                    .stroke(focused ? theme.editorColors.controlInfo : selected ? theme.editorColors.blue : theme.editorColors.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .disabled(!enabled)
        .onContainedFocusChange { focused = $0 }
        .accessibilityLabel(L10n.tr(name))
        .accessibilityIdentifier("AdaEditor.GameWindow.\(id)")
        .modifier(EditorPlaytestTooltip(title: label == nil ? name : nil))
    }

    private var fill: Color {
        if selected {
            return theme.editorColors.blue.opacity(0.22)
        }
        return inGroup ? .clear : theme.editorColors.surface
    }
}

@MainActor
struct EditorPlaytestTooltip: ViewModifier {
    let title: String?
    @Environment(\.theme) private var theme
    @State private var hovered = false
    @State private var focused = false

    func body(content: Content) -> some View {
        content
            .overlay(anchor: .topTrailing) {
                if let title, hovered || focused {
                    Text(L10n.tr(title))
                        .font(.system(size: 11))
                        .foregroundColor(theme.editorColors.text)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(6)
                        .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.surfaceElevated))
                        .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 5) }
                        .offset(y: 32)
                        .allowsHitTesting(false)
                }
            }
            .onHover { hovered = $0 }
            .onContainedFocusChange { focused = $0 }
    }
}

struct EditorGameWindowToolbar: View {
    static let height: Float = 40
    let controls: EditorGameWindowControls
    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy

    var body: some View {
        HStack(spacing: 9) {
            Button(controls.inputEnabled ? L10n.text("Input") : L10n.text("Inspect")) {
                controls.inputEnabled.toggle()
                viewProxy.redraw()
            }
                .foregroundColor(controls.inputEnabled ? theme.editorColors.blue : theme.editorColors.text)
                .accessibilityIdentifier("AdaEditor.GameWindow.InputMode")
            entityPicker
            Spacer()
            #if !os(visionOS)
                Text("\(Int(controls.windowSize.width)) × \(Int(controls.windowSize.height))")
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .accessibilityIdentifier("AdaEditor.GameWindow.Dimensions")
                EditorEnumField(
                    cases: EditorGameWindowSize.allCases.map(\.rawValue),
                    selection: Binding(
                        get: { controls.selectedSize.rawValue },
                        set: {
                            controls.selectSize(EditorGameWindowSize(rawValue: $0) ?? .project)
                            viewProxy.redraw()
                        }
                    ),
                    accessibilityID: "AdaEditor.GameWindow.Size"
                )
                .frame(width: 128)
                if controls.selectedSize == .custom {
                    EditorNumericField.bound(
                        "Width",
                        text: Binding(
                            get: { controls.customWidth },
                            set: {
                                controls.customWidth = $0; controls.applySize(); viewProxy.redraw()
                            }
                        ),
                        rule: .init(minimum: 320, maximum: 4096, step: 1),
                        height: 28
                    )
                    .frame(width: 58)
                    .accessibilityIdentifier("AdaEditor.GameWindow.Width")
                    Text("×").foregroundColor(theme.editorColors.muted)
                    EditorNumericField.bound(
                        "Height",
                        text: Binding(
                            get: { controls.customHeight },
                            set: {
                                controls.customHeight = $0; controls.applySize(); viewProxy.redraw()
                            }
                        ),
                        rule: .init(minimum: 240, maximum: 4096, step: 1),
                        height: 28
                    )
                    .frame(width: 58)
                    .accessibilityIdentifier("AdaEditor.GameWindow.Height")
                }
            #endif
        }
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .background(theme.editorColors.surface)
        .accessibilityIdentifier("AdaEditor.GameWindow.Toolbar")
    }

    private var entityPicker: some View {
        HStack(spacing: 5) {
            Text(controls.inspection.selection?.name ?? L10n.text("Select entity"))
                .lineLimit(1)
            Text("\u{E5CF}").font(AdaEditorMaterialSymbolFont.font(size: 16))
        }
        .font(.system(size: 11))
        .foregroundColor(theme.editorColors.text)
        .padding(.horizontal, 8)
        .frame(width: 150, height: 28)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
        .contextMenu(opensOnPrimaryAction: true) {
            ContextMenuOption(L10n.text("None"), isSelected: controls.inspection.selectedID == nil) {
                controls.selectEntity(nil)
                viewProxy.redraw()
            }
            ForEach(controls.inspection.items) { item in
                ContextMenuOption("\(item.name) (#\(item.id))", isSelected: controls.inspection.selectedID == item.id) {
                    controls.selectEntity(item.id)
                    viewProxy.redraw()
                }
            }
        }
        .accessibilityIdentifier("AdaEditor.GameWindow.EntityPicker")
    }
}
