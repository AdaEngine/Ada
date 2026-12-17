@_spi(AdaEngine) import AdaEngine
import Foundation

struct EditorPlaytestOverlay: View {
    let controls: EditorGameWindowControls
    let size: Size

    var body: some View {
        ZStack(anchor: .topTrailing) {
            if let mode = controls.inputMode.pickingMode {
                EditorPlayPickingLayer(
                    picking: controls.picking,
                    mode: mode,
                    selectedID: controls.inspection.selectedID,
                    showsIndicator: controls.showsSelectionIndicator,
                    onSelection: controls.selectEntity
                )
                .frame(width: size.width, height: size.height)
            }
            if controls.isCustomSizeEditorPresented {
                EditorPlaytestCustomSize(controls: controls)
                    .frame(width: min(295, max(1, size.width - 16)))
                    .padding(8)
            } else if controls.stats.isPresented {
                EditorPlaytestStatsPanel(controls: controls, height: max(1, size.height - 16))
                    .frame(width: min(285, max(1, size.width - 16)))
                    .padding(8)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topTrailing)
        .onAppear { controls.updateViewportSize(size) }
        .onChange(of: size) { _, value in controls.updateViewportSize(value) }
    }
}

private struct EditorPlaytestStatsPanel: View {
    let controls: EditorGameWindowControls
    let height: Float
    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy

    private var stats: EditorPlaytestStats { controls.stats }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(L10n.text("Game statistics")).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                EditorPlaytestToolbarButton(
                    name: "Close statistics",
                    icon: "\u{E5CD}",
                    tint: theme.editorColors.muted,
                    id: "Stats.Close",
                    inGroup: true
                ) { controls.setStatsPresented(false) }
            }
            if stats.isPaused || stats.snapshot == nil {
                Text(L10n.tr(stats.isPaused ? "Paused" : "Collecting game statistics…"))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
            }
            ScrollView(.vertical, showsIndicators: true, respectsSafeArea: false) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(EditorPlaytestStats.Section.allCases, id: \.rawValue) { section in
                        sectionHeader(section)
                        if stats.expanded.contains(section) {
                            VStack(alignment: .leading, spacing: 2) { sectionRows(section) }
                        }
                    }
                }
                .padding(.trailing, 7)
            }
            .frame(height: min(sectionsHeight, max(1, height - chromeHeight)))
            if controls.performanceTarget != nil {
                EditorPlaytestToolbarButton(
                    name: "Open Performance",
                    label: L10n.tr("Open Performance"),
                    icon: "\u{E89E}",
                    tint: theme.editorColors.controlInfo,
                    id: "Stats.Performance",
                    perform: controls.openPerformance
                )
            }
        }
        .padding(9)
        .foregroundColor(theme.editorColors.text)
        .background {
            RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.background)
                .onTapGesture {}
        }
        .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 6).allowsHitTesting(false) }
        .onAppear { viewProxy.focusFirstControl() }
        .accessibilityIdentifier("AdaEditor.GameWindow.Stats.Panel")
    }

    private var sectionsHeight: Float {
        var height: Float = 108
        if stats.expanded.contains(.frame) { height += 75 }
        if stats.expanded.contains(.scene) { height += 93 }
        if stats.expanded.contains(.memory) { height += 39 }
        if stats.expanded.contains(.animation) { height += 57 }
        return height
    }

    private var chromeHeight: Float {
        var height: Float = 51
        if controls.performanceTarget != nil { height += 33 }
        if stats.isPaused || stats.snapshot == nil { height += 20 }
        return height
    }

    private func sectionHeader(_ section: EditorPlaytestStats.Section) -> some View {
        let isExpanded = stats.expanded.contains(section)
        return Button {
            if isExpanded {
                stats.expanded.remove(section)
            } else {
                stats.expanded.insert(section)
            }
        } label: {
            HStack(spacing: 4) {
                Text(isExpanded ? "\u{E5CF}" : "\u{E5CC}").font(AdaEditorMaterialSymbolFont.font(size: 16)).foregroundColor(theme.editorColors.muted)
                Text(L10n.tr(section.rawValue)).font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .frame(height: 23)
        }
        .buttonStyle(EditorPickerRowButtonStyle(theme: theme, selectionColor: theme.editorColors.surface))
        .accessibilityLabel(L10n.tr(section.rawValue))
        .accessibilityIdentifier("AdaEditor.GameWindow.Stats.\(section.rawValue)")
    }

    @ViewBuilder
    private func sectionRows(_ section: EditorPlaytestStats.Section) -> some View {
        let snapshot = stats.snapshot
        switch section {
        case .frame:
            row("FPS", snapshot.map { format($0.cadence.framesPerSecond) })
            row("Frame interval", milliseconds(snapshot?.cadence.frameIntervalMilliseconds))
            row("CPU simulation", milliseconds(snapshot?.mainSimulationMilliseconds))
            row("GPU frame", nil)
        case .scene:
            row("Entities", snapshot?.scene.map { format($0.entities) })
            row("Render size", snapshot.map { "\($0.renderWidth) × \($0.renderHeight) \(L10n.tr("px"))" })
            row("Draw calls", snapshot?.render.map { format($0.drawCommands) })
            row("Triangles", renderValue(snapshot?.render?.submittedTriangles, partial: snapshot?.render?.hasPartialGeometry == true))
            row("Vertex references", renderValue(snapshot?.render?.submittedVertexReferences, partial: snapshot?.render?.hasPartialGeometry == true))
        case .memory:
            row(controls.isSeparateProcess ? "Game process memory" : "Studio process memory", snapshot?.residentBytes.map {
                L10n.text("\(format(Double($0) / 1_048_576)) MiB")
            })
            row("Tracked GPU memory", snapshot?.trackedGPUBytes.map {
                L10n.text("\(format(Double($0) / 1_048_576)) MiB")
            })
        case .animation:
            row("Playing model animators", snapshot?.scene.map { format($0.modelAnimators) })
            row("Playing sprite animators", snapshot?.scene.map { format($0.spriteAnimators) })
            row("Skinned meshes", snapshot?.scene.map { format($0.skinnedMeshes) })
        }
    }

    private func row(_ name: String, _ value: String?) -> some View {
        HStack(spacing: 8) {
            Text(L10n.tr(name)).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            Spacer(minLength: 0)
            Text(value ?? (stats.snapshot == nil ? "—" : L10n.tr("Unavailable"))).font(.system(size: 11))
                .foregroundColor(value == nil ? theme.editorColors.muted : theme.editorColors.text)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 5)
        .frame(minHeight: 16)
    }

    private func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(locale))
    }

    private func format(_ value: Int) -> String {
        value.formatted(.number.locale(locale))
    }

    private var locale: Locale { Locale(identifier: EditorLocalization.shared.language.rawValue) }

    private func milliseconds(_ value: Double?) -> String? {
        value.map { L10n.text("\(format($0)) ms") }
    }

    private func renderValue(_ value: Int?, partial: Bool) -> String? {
        value.map { partial ? L10n.text("\(format($0)) (partial)") : format($0) }
    }
}

private struct EditorPlaytestCustomSize: View {
    let controls: EditorGameWindowControls
    @Environment(\.theme) private var theme
    @Environment(\.viewProxy) private var viewProxy

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.text("Custom game window size")).font(.system(size: 12, weight: .semibold))
            sizeField("Width", value: Binding(get: { controls.customWidth }, set: { controls.customWidth = $0 }))
            sizeField("Height", value: Binding(get: { controls.customHeight }, set: { controls.customHeight = $0 }))
            Text(controls.customSizeIsValid ? "" : L10n.tr("Enter a width from 320 to 4096 and a height from 240 to 4096."))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.controlDestructive)
                .frame(minHeight: 28, alignment: .leading)
            HStack(spacing: 6) {
                Spacer()
                Button(L10n.text("Cancel")) { controls.isCustomSizeEditorPresented = false }
                    .buttonStyle(EditorFieldButtonStyle(theme: theme))
                Button(L10n.text("Apply"), action: controls.applyCustomSize)
                .buttonStyle(EditorFieldButtonStyle(theme: theme))
                .disabled(!controls.customSizeIsValid)
            }
        }
        .padding(10)
        .foregroundColor(theme.editorColors.text)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.background).onTapGesture {})
        .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 6).allowsHitTesting(false) }
        .onAppear { viewProxy.focusFirstControl() }
        .accessibilityIdentifier("AdaEditor.GameWindow.CustomSize")
    }

    private func sizeField(_ title: String, value: Binding<String>) -> some View {
        HStack(spacing: 6) {
            Text(L10n.tr(title)).font(.system(size: 11)).frame(width: 76, alignment: .leading)
            TextField(L10n.tr(title), text: value)
                .padding(.horizontal, 6)
                .frame(height: 27)
                .background(theme.editorColors.surfaceElevated)
                .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4).allowsHitTesting(false) }
                .accessibilityIdentifier("AdaEditor.GameWindow.\(title)")
        }
    }
}
