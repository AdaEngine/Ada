@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation

enum EditorAnimationModelMetrics {
    #if IOS || VISIONOS || ANDROID
        static let buttonSize: Float = 44
        static let rowHeight: Float = 44
        static let disclosureWidth: Float = 44
        static let dividerHeight: Float = 44
        static let minimumWidth: Float = 142
        static let minimumModelHeight: Float = 178
    #else
        static let buttonSize: Float = 28
        static let rowHeight: Float = 24
        static let disclosureWidth: Float = 16
        static let dividerHeight = AdaEngineStyleLayoutSpec.dividerHitSize
        static let minimumWidth: Float = 100
        static let minimumModelHeight: Float = 146
    #endif
}

struct EditorAnimationModelWorkspace: View {
    let workspace: EditorAnimationAssetWorkspace
    var scenePlacement: EditorModelScenePlacement?
    @State private var startWidth: Float?
    @State private var hoverHelp: String?
    @Environment(\.theme) private var theme

    var body: some View {
        let minimumWidth = EditorAnimationModelMetrics.minimumWidth
        let preferred = workspace.timeline.showsModelPanel ? max(minimumWidth, workspace.timeline.modelPanelWidth) : 0
        GeometryReader(projecting: { min(preferred, max(minimumWidth, $0.width * 0.45)) }) { width in
            HStack(spacing: width > 0 ? 6 : 0) {
                EditorAnimationModelPanel(workspace: workspace, compact: width < 170)
                    .frame(width: width)
                    .mask(RectangleShape()).allowsHitTesting(width > 0).disabled(width <= 0)
                VStack(spacing: 0) {
                    viewportToolbar
                    EditorModelPreviewViewport(
                        model: workspace.preview,
                        camera: workspace.camera,
                        isFlush: true,
                        showsNavigationHelp: false,
                        showsRigMoveGizmo: workspace.canShowRigMoveGizmo
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay(anchor: .topLeading) {
                if width > 0 {
                    GeometryReader { geometry in
                        let maximumWidth = max(minimumWidth, geometry.size.width * 0.45)
                        RectangleShape().fill(theme.editorColors.border)
                            .frame(width: 6, height: geometry.size.height)
                            .gesture(
                                DragGesture(minimumDistance: 0).requiringMouseRelease().onChanged { value in
                                    if startWidth == nil { startWidth = width }
                                    workspace.timeline.modelPanelWidth = max(minimumWidth, min(maximumWidth, (startWidth ?? width) + value.translation.width))
                                }.onEnded { value in
                                    if let startWidth {
                                        workspace.timeline.modelPanelWidth = max(minimumWidth, min(maximumWidth, startWidth + value.translation.width))
                                    }
                                    startWidth = nil
                                }.onCancelled { startWidth = nil }
                            )
                            .offset(x: width)
                            .accessibilityIdentifier("AdaEditor.Model.Hierarchy.Divider")
                    }
                }
                if let hoverHelp {
                    Text(hoverHelp).font(.system(size: 11)).padding(6).background(theme.editorColors.surfaceElevated)
                        .offset(x: width + 6, y: EditorAnimationModelMetrics.buttonSize + 10).allowsHitTesting(false)
                }
            }
        }
    }

    private var viewportToolbar: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: true) {
                toolbarControls.fixedSize(horizontal: true, vertical: false).padding(4)
            }
            if let scenePlacement {
                scenePlacement.padding(.horizontal, 4)
            }
        }
        .frame(height: EditorAnimationModelMetrics.buttonSize + 8)
        .background(theme.editorColors.surface)
    }

    private var toolbarControls: some View {
        HStack(spacing: 4) {
            control("Model", glyph: "\u{E5D2}", selected: workspace.timeline.showsModelPanel) { workspace.timeline.showsModelPanel.toggle() }
            control("Frame model", glyph: "\u{E3B4}") { workspace.camera.reset() }
            control("Frame Selection", glyph: "\u{E55C}", enabled: !workspace.preview.selectedNodeIndices.isEmpty) {
                workspace.camera.frameSelection(workspace.preview.selectedWorldPoints())
            }
            control(
                workspace.camera.isOrthographic ? "Orthographic" : "Perspective",
                glyph: "\u{E3A5}",
                selected: workspace.camera.isOrthographic
            ) { workspace.camera.isOrthographic.toggle() }
            toolbarDivider
            control(workspace.preview.showsBones ? "Hide bones" : "Show bones", glyph: "\u{F897}", selected: workspace.preview.showsBones) {
                workspace.preview.showsBones.toggle()
            }
            if workspace.rigDocument != nil {
                control("Rig Controls", glyph: "\u{E836}", selected: workspace.preview.showsRigControls) {
                    workspace.preview.showsRigControls.toggle()
                }
                if workspace.mode == .rig || workspace.mode == .rigKeys {
                    toolbarDivider
                    control("Move Rig Controls", glyph: "\u{E89F}", selected: !workspace.rotatesRigControls) {
                        workspace.rotatesRigControls = false
                    }
                    control("Rotate Rig Controls", glyph: "\u{E863}", selected: workspace.rotatesRigControls) {
                        workspace.rotatesRigControls = true
                    }
                }
            }
            toolbarDivider
            control("Preview Settings", glyph: "\u{E8B8}") {
                workspace.timeline.inspectorMode = "preview"
                workspace.revealInspector?()
            }
        }
    }

    private var toolbarDivider: some View {
        RectangleShape().fill(theme.editorColors.border).frame(width: 1, height: 22).padding(.horizontal, 4)
    }

    private func control(_ title: String, glyph: String, selected: Bool = false, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(glyph).font(AdaEditorMaterialSymbolFont.font(size: 16))
                .frame(width: EditorAnimationModelMetrics.buttonSize, height: EditorAnimationModelMetrics.buttonSize)
        }
        .buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors, selected: selected, horizontalPadding: 0))
        .onHover { hoverHelp = $0 ? L10n.tr(title) : nil }
        .disabled(!enabled)
        .accessibilityLabel(L10n.tr(title))
        .accessibilityIdentifier("AdaEditor.Animation.View.\(title)")
    }
}

struct EditorAnimationModelPanel: View {
    let workspace: EditorAnimationAssetWorkspace
    let compact: Bool
    private var model: EditorAnimationTimelineModel { workspace.timeline }
    @Environment(\.theme) private var theme
    @State private var splitStart: Float?
    @State private var splitterFocused = false
    @State private var showsAddHelp = false
    @State private var modifierHelp: String?

    var body: some View {
        GeometryReader(projecting: { $0.height }) { panelHeight in
            VStack(alignment: .leading, spacing: 0) {
                if let rig = workspace.rigDocument?.value {
                    let room = max(0, panelHeight - EditorAnimationModelMetrics.dividerHeight)
                    let height = controlsHeight(room * model.rigControlsPanelFraction, room: room)
                    rigControls(rig).frame(height: height, alignment: .topLeading)
                    splitHandle(height: height, room: room)
                }
                EditorAnimationModelHierarchy(workspace: workspace, compact: compact)
                if workspace.mode != .rig && workspace.mode != .rigKeys { modifierList }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(theme.editorColors.surface)
        .accessibilityIdentifier("AdaEditor.Model.Hierarchy")
    }

    private func controlsHeight(_ proposed: Float, room: Float) -> Float {
        let minimum = min(74, room / 3)
        let maximum = max(minimum, room - EditorAnimationModelMetrics.minimumModelHeight)
        return min(max(minimum, proposed), maximum)
    }

    private func splitHandle(height: Float, room: Float) -> some View {
        EditorResizeHandle(
            axis: .vertical,
            onResize: { translation in
                if splitStart == nil { splitStart = height }
                resizeControls(to: (splitStart ?? height) + translation.height, room: room)
            },
            onResizeEnded: { splitStart = nil },
            showsGrip: true,
            showsDivider: true,
            hitSize: EditorAnimationModelMetrics.dividerHeight
        )
        .overlay {
            if splitterFocused {
                RectangleShape().fill(theme.editorColors.blue).frame(height: 2)
                    .allowsHitTesting(false)
            }
        }
        .onFocusedKeyEvent(onFocusChanged: { splitterFocused = $0 }) { event in
            guard event.status == .down else {
                return
            }
            switch event.keyCode {
            case .arrowUp: resizeControls(to: height - 12, room: room)
            case .arrowDown: resizeControls(to: height + 12, room: room)
            default: break
            }
        }
        .accessibilityLabel(L10n.tr("Resize Rig Controls and Model"))
        .accessibilityIdentifier("AdaEditor.Model.PanelDivider")
    }

    private func resizeControls(to height: Float, room: Float) {
        guard room > 0 else {
            return
        }
        model.rigControlsPanelFraction = controlsHeight(height, room: room) / room
    }

    private func rigControls(_ rig: AnimationRigGraph) -> some View {
        let effectors = Dictionary(uniqueKeysWithValues: rig.solver.effectors.map { ($0.control, $0) })
        let boneNames = Dictionary(uniqueKeysWithValues: rig.binding.nodes.map { ($0.id, $0.name ?? $0.id) })
        let groups = Dictionary(grouping: rig.controls) { control in
            EditorRigControlSide(boneName: effectors[control.id].flatMap { boneNames[$0.bone] } ?? control.name)
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(L10n.tr("Rig Controls")).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    workspace.run { try workspace.addRigControl() }
                } label: {
                    Text("\u{E145}").font(AdaEditorMaterialSymbolFont.font(size: 16))
                        .frame(width: EditorAnimationModelMetrics.buttonSize, height: EditorAnimationModelMetrics.buttonSize)
                }
                .buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors, horizontalPadding: 0))
                .onHover { showsAddHelp = $0 }
                .accessibilityLabel(L10n.tr("Add Control"))
                .accessibilityIdentifier("AdaEditor.Rig.AddControl")
            }
            .overlay(anchor: .trailing) {
                if showsAddHelp {
                    Text(L10n.tr("Add Control"))
                        .font(.system(size: 10)).padding(4).background(theme.editorColors.surfaceElevated)
                        .offset(x: -EditorAnimationModelMetrics.buttonSize - 2).allowsHitTesting(false)
                }
            }
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(EditorRigControlSide.allCases, id: \.self) { side in
                        if let controls = groups[side] {
                            Text(L10n.tr(side.title)).font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
                            ForEach(controls) { control in
                                rigControlRow(control, side: side, pinned: effectors[control.id]?.pinned == true)
                            }
                        }
                    }
                }
            }.frame(maxHeight: .infinity)
        }.padding(6)
    }

    private func rigControlRow(_ control: AnimationRigGraph.Control, side: EditorRigControlSide, pinned: Bool) -> some View {
        Button {
            workspace.selectedRigControl = control.id
            model.inspectorMode = "rig"
            workspace.revealInspector?()
        } label: {
            HStack(spacing: 6) {
                Text(pinned ? "\u{E897}" : "\u{E836}").font(AdaEditorMaterialSymbolFont.font(size: 13)).foregroundColor(side.color)
                Text(verbatim: control.name).font(.system(size: 11)).lineLimit(1)
                Spacer(minLength: 0)
            }.frame(minHeight: EditorAnimationModelMetrics.rowHeight)
        }.buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors, selected: workspace.selectedRigControl == control.id))
            .accessibilityIdentifier("AdaEditor.Rig.Control.\(control.id)")
    }

    private var modifierList: some View {
        VStack(alignment: .leading, spacing: 0) {
            RectangleShape().fill(theme.editorColors.border).frame(height: 1)
            HStack(spacing: 4) {
                Button {
                    model.inspectorMode = "modifiers"
                    workspace.revealInspector?()
                } label: {
                    if compact {
                        Text("\u{E429}").font(AdaEditorMaterialSymbolFont.font(size: 16))
                            .frame(width: EditorAnimationModelMetrics.buttonSize, height: EditorAnimationModelMetrics.buttonSize)
                    } else {
                        Text(L10n.tr("Pose modifiers")).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            .frame(minHeight: EditorAnimationModelMetrics.buttonSize)
                    }
                }
                .buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors, selected: model.inspectorMode == "modifiers", horizontalPadding: compact ? 0 : 5))
                .onHover { modifierHelp = $0 && compact ? L10n.tr("Pose modifiers") : nil }
                .accessibilityLabel(L10n.tr("Pose modifiers"))
                Spacer(minLength: 0)
                modifierAddMenu
            }
            .padding(6)
            .overlay(anchor: .leading) {
                if let modifierHelp {
                    Text(modifierHelp)
                        .font(.system(size: 10)).padding(4).background(theme.editorColors.surfaceElevated)
                        .offset(x: 6, y: -EditorAnimationModelMetrics.buttonSize)
                        .allowsHitTesting(false)
                }
            }
            if let modifiers = workspace.modifiers?.stack.modifiers, !modifiers.isEmpty {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(modifiers, id: \.id) { modifier in
                            Button {
                                workspace.selectedModifierID = modifier.id
                                model.inspectorMode = "modifiers"
                                workspace.revealInspector?()
                            } label: {
                                Text((modifier.enabled ? "● " : "○ ") + (modifier.name ?? L10n.tr(modifier.kind == .twoBone ? "Two-bone IK" : "FABRIK")))
                                    .font(.system(size: 11)).lineLimit(1)
                                    .frame(maxWidth: .infinity, minHeight: EditorAnimationModelMetrics.buttonSize, alignment: .leading)
                            }.buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors, selected: workspace.selectedModifierID == modifier.id))
                                .accessibilityIdentifier("AdaEditor.Animation.Modifier.\(modifier.id)")
                        }
                    }
                    .padding(.horizontal, 6)
                }
                .frame(height: min(3, Float(modifiers.count)) * (EditorAnimationModelMetrics.buttonSize + 3))
                .padding(.bottom, 6)
            }
        }
        .accessibilityIdentifier("AdaEditor.Animation.Modifiers")
    }

    private var modifierAddMenu: some View {
        ContextMenuButton(items: [
            ContextMenuCommand(title: L10n.tr("Two-bone IK")) { model.perform { try workspace.addModifier(.twoBone) } },
            ContextMenuCommand(title: L10n.tr("FABRIK")) { model.perform { try workspace.addModifier(.fabrik) } }
        ]) {
            Text("\u{E145}").font(AdaEditorMaterialSymbolFont.font(size: 16))
                .frame(width: EditorAnimationModelMetrics.buttonSize, height: EditorAnimationModelMetrics.buttonSize)
        }
        .buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors, horizontalPadding: 0))
        .onHover { modifierHelp = $0 ? L10n.tr("Add pose modifier") : nil }
        .disabled(workspace.sourceLibrary == nil)
        .accessibilityLabel(L10n.tr("Add pose modifier"))
        .accessibilityIdentifier("AdaEditor.Animation.Modifier.Add")
    }
}

struct EditorAnimationHierarchyRowInput: UIViewRepresentable {
    let model: EditorAnimationTimelineModel
    let nodeID: String
    let visibleOrder: [String]
    func makeUIView(in _: Context) -> EditorAnimationHierarchyRowView {
        let view = EditorAnimationHierarchyRowView(frame: .zero)
        view.backgroundColor = .clear
        return view
    }
    func updateUIView(_ view: EditorAnimationHierarchyRowView, in _: Context) {
        view.model = model
        view.nodeID = nodeID
        view.visibleOrder = visibleOrder
    }
}

final class EditorAnimationHierarchyRowView: UIView {
    weak var model: EditorAnimationTimelineModel?
    var nodeID = ""
    var visibleOrder: [String] = []
    override func point(inside point: Point, with event: any InputEvent) -> Bool {
        event is MouseEvent && super.point(inside: point, with: event)
    }

    override func onMouseEvent(_ event: MouseEvent) {
        guard event.button == .left, event.phase == .began else {
            return
        }
        model?.selectNode(
            nodeID,
            additive: event.modifierKeys.contains(.main) || event.modifierKeys.contains(.control),
            range: event.modifierKeys.contains(.shift),
            visibleOrder: visibleOrder
        )
    }
}
