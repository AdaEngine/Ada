//
//  EditorBottomPanel.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 17.05.2026.
//

import AdaEngine
import Foundation

struct EditorBottomPanel: View {
    private enum ScrollTarget {
        static let top = "AdaEditor.Output.Top"
        static let bottom = "AdaEditor.Output.Bottom"
    }

    let viewModel: EditorViewModel
    var showsTabs = true
    @Environment(\.metrics) private var metrics
    @Environment(\.theme) private var theme
    private var compact: Bool { AdaEngineStyleLayoutSpec.usesCompactWorkspace }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsTabs && (viewModel.activeOutputTab != "Terminal" || EditorDistribution.current != .standalone) {
                ScrollView(.horizontal) {
                    HStack(spacing: compact ? 0 : 8) {
                        ForEach(metrics.outputTabs, id: \.self) { tab in
                            outputTab(tab)
                        }
                    }
                    .padding(.horizontal, compact ? 0 : 8)
                }
                .frame(height: AdaEngineStyleLayoutSpec.workspaceHeaderHeight)
                .background(theme.editorColors.surface)
            }

            if viewModel.activeOutputTab == "Output" {
                HStack(spacing: 8) {
                    ForEach(["Game", "Editor"], id: \.self) { source in
                        commandButton(source) { viewModel.activeLogSource = source }
                            .foregroundColor(viewModel.activeLogSource == source ? theme.editorColors.text : theme.editorColors.muted)
                            .background(RoundedRectangleShape(cornerRadius: 5).fill(viewModel.activeLogSource == source ? theme.editorColors.blue.opacity(0.22) : .clear))
                            .accessibilityIdentifier("AdaEditor.Logs.Tab.\(source)")
                    }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }

            if viewModel.activeOutputTab == "Terminal", EditorDistribution.current == .standalone {
                EditorTerminalPanel(viewModel: viewModel)
            } else if viewModel.activeOutputTab == "Performance" {
                EditorPerformancePanel(model: viewModel.performance)
            } else {
                ScrollViewReader { proxy in
                    HStack(spacing: 0) {
                        ScrollView([.horizontal, .vertical]) {
                            VStack(alignment: .leading, spacing: 6) {
                                RectangleShape()
                                    .fill(Color.clear)
                                    .frame(width: 1, height: 1)
                                    .id(ScrollTarget.top)
                                panelContent
                                RectangleShape()
                                    .fill(Color.clear)
                                    .frame(width: 1, height: 1)
                                    .id(ScrollTarget.bottom)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                        }

                        if showsOutputControls {
                            outputControlRail(proxy)
                        }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .background {
            RoundedRectangleShape(cornerRadius: metrics.panelsRoundedCorner)
                .fill(theme.editorColors.surfaceElevated)
        }
        .modifier(EditorPanelClip(cornerRadius: metrics.panelsRoundedCorner))
        .overlay {
            adaEditorPanelBorder(theme: theme, cornerRadius: metrics.panelsRoundedCorner)
        }
    }

    @ViewBuilder
    private var panelContent: some View {
        switch viewModel.activeOutputTab {
        case "Problems":
            if viewModel.problems.isEmpty {
                outputLine("No problems. \(viewModel.workspaceStatus.title)")
            } else {
                problemLog
            }
        case "Build":
            commandButton("Build All") { viewModel.buildAll() }
            ForEach(viewModel.packageModel?.targets.map(\.name).sorted() ?? [], id: \.self) { target in
                commandButton(L10n.text("Build \(target)")) { viewModel.buildTarget(target) }
            }
            if let activity = viewModel.buildActivity {
                outputSectionTitle(activity.title)
                ForEach(activity.steps) { step in
                    buildStepRow(step)
                }
            }
            outputSectionTitle("Build Output")
            outputLog
        case "Tests":
            EditorTestsPanel(viewModel: viewModel)
        case "References":
            if viewModel.symbolReferences.isEmpty {
                outputLine("No references.")
            } else {
                ForEach(viewModel.symbolReferences, id: \.self) { reference in
                    outputLine("\(reference.filePath):\(reference.range.start.line + 1):\(reference.range.start.character + 1)")
                }
            }
        default:
            outputLog
        }
    }

    private var outputLog: some View {
        LazyVStack(
            visibleLogLines,
            alignment: .leading,
            spacing: 6,
            estimatedRowHeight: 19,
            overscan: 12,
            reuseRowsWithStableIDs: true
        ) { line in
            outputLine(line.text, selectable: viewModel.activeOutputTab == "Build")
        }
    }

    private var problemLog: some View {
        LazyVStack(
            viewModel.problems,
            id: \.self,
            alignment: .leading,
            spacing: 6,
            estimatedRowHeight: 19,
            overscan: 12,
            reuseRowsWithStableIDs: true
        ) { problem in
            outputLine(
                problemText(problem),
                color: diagnosticColor(for: problem.severity),
                selectable: true
            )
        }
    }

    private var visibleLogLines: [EditorWorkspaceLogLine] {
        if viewModel.activeOutputTab == "Output", viewModel.activeLogSource == "Game" {
            return viewModel.gameLogLines
        }
        return viewModel.recoveryLog ?? viewModel.outputLines
    }

    private func problemText(_ problem: EditorDiagnostic) -> String {
        let location = problem.range.start
        return "\(problem.severity.rawValue.uppercased()) \(problem.filePath):\(location.line + 1):\(location.character + 1) \(problem.displayMessage)"
    }

    private func outputLine(_ line: String, color: Color? = nil, selectable: Bool = false) -> some View {
        Text(line)
            .textSelection(selectable && supportsPanelCopy ? .enabled : .disabled)
            .font(.system(size: 13))
            .foregroundColor(color ?? logColor(for: line))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }

    private func outputSectionTitle(_ title: String) -> some View {
        Text(L10n.tr(title))
            .font(.system(size: 12))
            .foregroundColor(theme.editorColors.text)
            .padding(.top, 8)
    }

    private func buildStepRow(_ step: EditorBuildStep) -> some View {
        HStack(spacing: 8) {
            Text(buildStepGlyph(for: step.state))
                .font(.system(size: 12))
                .foregroundColor(buildStepColor(for: step.state))
                .frame(width: 14)
            Text(L10n.tr(step.title))
                .font(.system(size: 13))
                .foregroundColor(step.state == .running ? theme.editorColors.text : theme.editorColors.muted)
            if let detail = step.detail {
                Text(L10n.tr(detail))
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(1)
            }
            if let fractionCompleted = step.fractionCompleted {
                Text("\(Int((fractionCompleted * 100).rounded()))%")
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.blue)
            }
        }
        .frame(height: 20)
        .accessibilityIdentifier("AdaEditor.BuildStep.\(step.id)")
    }

    private func buildStepGlyph(for state: EditorBuildStepState) -> String {
        switch state {
        case .completed:
            "✓"
        case .failed:
            "×"
        case .running:
            "●"
        }
    }

    private func buildStepColor(for state: EditorBuildStepState) -> Color {
        switch state {
        case .completed:
            Color(red: 110 / 255, green: 205 / 255, blue: 126 / 255)
        case .failed:
            Color(red: 245 / 255, green: 110 / 255, blue: 110 / 255)
        case .running:
            theme.editorColors.blue
        }
    }

    private func diagnosticColor(for severity: EditorDiagnosticSeverity) -> Color {
        switch severity {
        case .error:
            return Color(red: 245 / 255, green: 110 / 255, blue: 110 / 255)
        case .warning:
            return Color(red: 234 / 255, green: 192 / 255, blue: 102 / 255)
        case .information:
            return Color(red: 114 / 255, green: 180 / 255, blue: 255 / 255)
        case .hint:
            return theme.editorColors.purple.opacity(0.92)
        }
    }

    private func logColor(for line: String) -> Color {
        let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowercasedLine = trimmedLine.lowercased()

        if trimmedLine.hasPrefix("$ ") {
            return theme.editorColors.blue.opacity(0.88)
        }
        if lowercasedLine.hasPrefix("exited with code 0") || lowercasedLine.contains("succeeded") || lowercasedLine.contains("completed") {
            return Color(red: 110 / 255, green: 205 / 255, blue: 126 / 255)
        }
        if lowercasedLine.contains("error:") || lowercasedLine.hasPrefix("error") || lowercasedLine.contains(" failed") || lowercasedLine.hasPrefix("failed") {
            return Color(red: 245 / 255, green: 110 / 255, blue: 110 / 255)
        }
        if lowercasedLine.contains("warning:") || lowercasedLine.hasPrefix("warning") {
            return Color(red: 234 / 255, green: 192 / 255, blue: 102 / 255)
        }
        if lowercasedLine.hasPrefix("information") || lowercasedLine.hasPrefix("info") || lowercasedLine.hasPrefix("note:") || lowercasedLine.contains(" note:") {
            return Color(red: 114 / 255, green: 180 / 255, blue: 255 / 255)
        }
        if lowercasedLine.hasPrefix("debug") || lowercasedLine.hasPrefix("trace") {
            return theme.editorColors.purple.opacity(0.86)
        }
        if lowercasedLine.hasPrefix("exited with code") {
            return Color(red: 245 / 255, green: 110 / 255, blue: 110 / 255)
        }

        return theme.editorColors.muted
    }

    private func commandButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.tr(title))
                .font(.system(size: 11))
                .foregroundColor(theme.editorColors.blue)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.blue.opacity(0.12)))
        }
        .buttonStyle(DefaultButtonStyle())
    }

    @ViewBuilder
    private func outputTab(_ tab: String) -> some View {
        let active = tab == viewModel.activeOutputTab
        let button = Button(action: { viewModel.selectOutputTab(tab) }) {
            Text(L10n.tr(tab))
                .font(.system(size: 12))
                .foregroundColor(active ? theme.editorColors.text : theme.editorColors.muted)
                .padding(.horizontal, metrics.outputTabHorizontalPadding)
                .frame(width: outputTabWidth(tab), height: compact ? AdaEngineStyleLayoutSpec.workspaceHeaderHeight : 24)
        }
        if compact {
            button
                .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 0))
                .modifier(EditorWorkspaceTabChrome(isSelected: active))
                .accessibilityIdentifier("AdaEditor.Output.Tab.\(tab)")
        } else {
            button
                .buttonStyle(DefaultButtonStyle())
                .background(
                    RoundedRectangleShape(cornerRadius: 5)
                        .fill(active ? theme.editorColors.surfaceElevated : theme.editorColors.surface.opacity(0.55))
                )
                .overlay {
                    RoundedRectangleShape(cornerRadius: 5)
                        .stroke(active ? theme.editorColors.blue.opacity(0.68) : theme.editorColors.border.opacity(0.36), lineWidth: 1)
                }
                .accessibilityIdentifier("AdaEditor.Output.Tab.\(tab)")
        }
    }

    private func outputTabWidth(_ tab: String) -> Float {
        Float(L10n.tr(tab).count) * 8 + metrics.outputTabHorizontalPadding * 2
    }

    private var showsOutputControls: Bool {
        viewModel.activeOutputTab == "Build" || viewModel.activeOutputTab == "Output" ||
            (supportsPanelCopy && viewModel.activeOutputTab == "Problems")
    }

    private var supportsPanelCopy: Bool {
        #if os(macOS) || os(Windows) || os(Linux)
        true
        #else
        false
        #endif
    }

    private var copyOutputButton: some View {
        let isProblems = viewModel.activeOutputTab == "Problems"
        let title = isProblems ? "Copy All Problems" : "Copy All Build Output"
        return outputControlButton(glyph: "\u{E14D}", identifier: "AdaEditor.Output.CopyAll") {
            let lines = isProblems ? viewModel.problems.map { problemText($0) } : visibleLogLines.map(\.text)
            if !lines.isEmpty {
                UIClipboard.setString(lines.joined(separator: "\n"))
            }
        }
        .disabled(isProblems ? viewModel.problems.isEmpty : visibleLogLines.isEmpty)
        .accessibilityLabel(L10n.tr(title))
        .modifier(EditorPlaytestTooltip(title: title))
    }

    private func outputControlRail(_ proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 6) {
            if supportsPanelCopy && viewModel.activeOutputTab != "Output" {
                copyOutputButton
            }
            if viewModel.activeOutputTab != "Problems" {
                outputControlButton(
                    glyph: "\u{E25A}",
                    identifier: "AdaEditor.Output.ScrollToTop"
                ) {
                    proxy.scrollTo(ScrollTarget.top, anchor: .top)
                }
                outputControlButton(
                    glyph: "\u{E258}",
                    identifier: "AdaEditor.Output.ScrollToBottom"
                ) {
                    proxy.scrollTo(ScrollTarget.bottom, anchor: .bottom)
                }
                RectangleShape()
                    .fill(theme.editorColors.border.opacity(0.55))
                    .frame(width: 20, height: 1)
                outputControlButton(
                    glyph: "\u{E872}",
                    identifier: "AdaEditor.Output.Clear"
                ) {
                    viewModel.clearVisibleLog()
                }
            }
            Spacer()
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 8)
        .frame(width: 38)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(theme.editorColors.surface.opacity(0.72))
    }

    private func outputControlButton(
        glyph: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(glyph)
                .font(AdaEditorMaterialSymbolFont.font(size: 16))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(EditorOutputControlButtonStyle(theme: theme))
        .accessibilityIdentifier(identifier)
    }
}

private struct EditorOutputControlButtonStyle: ButtonStyle {
    let theme: Theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(configuration.state.isHighlighted ? theme.editorColors.text : theme.editorColors.muted)
            .opacity(isEnabled ? 1 : 0.45)
            .background(
                RoundedRectangleShape(cornerRadius: 5)
                    .fill(configuration.state.isHighlighted ? theme.editorColors.surfaceElevated : Color.clear)
            )
    }
}

/// The surrounding workspace owns resizing, including the drag-to-collapse gesture.
struct EditorAuthoringDock: View {
    let viewModel: EditorViewModel
    @Environment(\.metrics) private var metrics
    @Environment(\.theme) private var theme
    private var tool: String { viewModel.toolStrip.activeLeftBottomTool }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        tab("Animation", "\u{E02C}", active: tool == "animator") {
                            viewModel.openCinematicPanel()
                        }
                        ForEach(["Output", "Problems"] + metrics.outputTabs.filter { !["Output", "Problems"].contains($0) }, id: \.self) { name in
                            tab(
                                name,
                                name == "Output" ? "\u{E89E}" : name == "Problems" ? "\u{E001}" : "",
                                active: tool != "animator" && viewModel.activeOutputTab == name
                            ) {
                                viewModel.leaveAuthoringTool()
                                viewModel.toolStrip.activeLeftBottomTool = "build"
                                viewModel.selectOutputTab(name)
                            }
                        }
                    }
                }
                EditorSceneToolbarButton(title: "Close", symbol: "\u{E5CD}", identifier: "AdaEditor.Dock.Close", isSelected: false, compact: true) {
                    viewModel.showBottomPanel = false
                }
            }.frame(height: 32).background(theme.editorColors.surfaceElevated)
            if tool == "animator" {
                EditorAnimationPanel(viewModel: viewModel)
            } else {
                EditorBottomPanel(viewModel: viewModel, showsTabs: false)
            }
        }
        .background(theme.editorColors.background)
    }

    private func tab(_ title: String, _ symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if !symbol.isEmpty {
                    Text(symbol).font(AdaEditorMaterialSymbolFont.font(size: 15))
                }
                Text(L10n.tr(title)).font(.system(size: 12, weight: .semibold)).fixedSize(horizontal: true, vertical: false)
            }
            .foregroundColor(active ? theme.editorColors.text : theme.editorColors.muted)
            .padding(.horizontal, 12).frame(height: 32)
        }
        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 0))
        .modifier(EditorWorkspaceTabChrome(isSelected: active))
        .accessibilityIdentifier("AdaEditor.Output.Tab.\(title)")
    }
}

enum EditorStudioAuthoringTool: String, CaseIterable {
    case audioMixer = "Audio Mixer"
    case shaderEditor = "Shader Editor"
    case terrain = "Terrain"
}

struct EditorStudioToolsDock: View {
    let viewModel: EditorViewModel
    @Environment(\.theme) private var theme
    @State private var shaderGraphChoice = ""

    var body: some View {
        GeometryReader { area in
            let contentHeight = max(0, area.size.height - 32)
            VStack(alignment: .leading, spacing: 0) {
                tabs
                toolBody(width: area.size.width, height: contentHeight)
                    .frame(width: area.size.width, height: contentHeight, alignment: .topLeading)
            }
            .frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
        }
        .background(theme.editorColors.background)
        .accessibilityIdentifier("AdaEditor.Tools.Dock")
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    Text(L10n.tr("Tools"))
                        .font(.system(size: 12))
                        .foregroundColor(theme.editorColors.muted)
                        .padding(.horizontal, 12)
                    ForEach(EditorStudioAuthoringTool.allCases, id: \.self) { tool in
                        let selected = tool == viewModel.studioAuthoringTool
                        Button(action: { viewModel.showStudioTools(tool) }) {
                            Text(L10n.tr(tool.rawValue))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(selected ? theme.editorColors.text : theme.editorColors.muted)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                        }
                        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 0))
                        .modifier(EditorWorkspaceTabChrome(isSelected: selected))
                        .accessibilityIdentifier("AdaEditor.Tools.Tab.\(tool.rawValue)")
                    }
                }
            }
            EditorSceneToolbarButton(title: "Close", symbol: "\u{E5CD}", identifier: "AdaEditor.Tools.Close", isSelected: false, compact: true) {
                viewModel.showBottomPanel = false
            }
        }
        .frame(height: 32)
        .background(theme.editorColors.surfaceElevated)
    }

    @ViewBuilder private func toolBody(width: Float, height: Float) -> some View {
        switch viewModel.studioAuthoringTool {
        case .audioMixer:
            EditorAudioMixerPanel(viewModel: viewModel)
        case .shaderEditor:
            #if os(macOS) || os(Windows) || os(Linux)
                let graphs = viewModel.projectSidebar.items.filter { !$0.isFolder && $0.title.hasSuffix(".shadergraph") }
                let pickerHeight: Float = graphs.isEmpty ? 0 : 34
                VStack(alignment: .leading, spacing: 0) {
                    if !graphs.isEmpty {
                        shaderGraphPicker(graphs)
                            .frame(height: pickerHeight)
                    }
                    EditorShaderEditor(viewModel: viewModel, width: width, height: max(0, height - pickerHeight))
                }
            #endif
        case .terrain:
            if let viewport = viewModel.inspectorSidebar.numericViewport {
                EditorTerrainDockPanel(state: viewport.terrainEditing, onChange: viewport.invalidatePreviewFrame, viewport: viewport) {
                    viewModel.showBottomPanel = false
                }
                .id(ObjectIdentifier(viewport))
            } else {
                Text(L10n.tr("Open a scene to edit its terrain.")).padding(12)
            }
        }
    }

    #if os(macOS) || os(Windows) || os(Linux)
        private func shaderGraphPicker(_ graphs: [EditorProjectSidebarViewModel.Item]) -> some View {
            EditorEnumField(cases: [""] + graphs.map(\.relativePath), selection: Binding(
                get: { shaderGraphChoice }, set: { path in
                    guard let item = graphs.first(where: { $0.relativePath == path }) else { return }
                    viewModel.workbench.open(.asset(EditorViewModel.assetDocument(for: item)))
                    shaderGraphChoice = ""
                }
            ), accessibilityID: "AdaEditor.Tools.OpenShaderGraph", labels: ["": L10n.tr("Open Shader Graph")], localizesValues: false)
            .frame(width: 235)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
        }
    #endif
}
