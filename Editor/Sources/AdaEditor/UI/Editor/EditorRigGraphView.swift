@_spi(AdaEngine) import AdaEngine
import Math

struct EditorRigGraphView: View {
    let workspace: EditorAnimationAssetWorkspace
    @State private var canvas = EditorNodeCanvasState()
    @State private var interaction = EditorNodeCanvasInteraction()
    @State private var selection: Set<String> = [AnimationRigGraph.Node.fullBodyIK.rawValue]
    @State private var selectedWire: EditorNodeCanvasWire?
    @State private var size = Size.zero
    @State private var hoveredAction: String?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let document = workspace.rigDocument {
                editorActions(document)
                if !workspace.rigGraphError.isEmpty {
                    HStack(spacing: 6) {
                        Text(wireErrorMessage).font(.system(size: 11)).foregroundColor(.red).lineLimit(3)
                        action("Revert") { workspace.discardRigWires() }
                    }
                }
                EditorNodeCanvas(
                    items: items,
                    wires: wires,
                    selection: selection,
                    state: canvas,
                    interaction: interaction,
                    onKeyEvent: keyEvent,
                    viewportSizeChanged: setSize,
                    selectedWire: selectedWire
                ).onAppear { configureInteraction() }
            } else {
                TextField(L10n.tr("Rig resource path"), text: Binding(get: { workspace.rigPath }, set: { workspace.rigPath = $0 })).textFieldStyle(
                    EditorAnimationFieldStyle(colors: theme.editorColors)
                ).frame(height: 30)
                HStack(spacing: 6) {
                    action("Create Rig") { try workspace.createRig() }.disabled(workspace.sourceLibrary == nil || workspace.service == nil)
                    action("Open Rig") { try workspace.openRig() }.disabled(workspace.service == nil)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(anchor: .topLeading) {
                if let hoveredAction {
                    Text(L10n.tr(hoveredAction)).font(.system(size: 11)).foregroundColor(theme.editorColors.text)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.surface))
                        .overlay { RoundedRectangleShape(cornerRadius: 5).stroke(theme.editorColors.border, lineWidth: 1) }
                        .fixedSize()
                        .offset(x: 4, y: 38)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("AdaEditor.Rig.Graph.Tooltip")
                }
            }
            .onDisappear { hoveredAction = nil }
    }

    private func editorActions(_ document: EditorAnimationRigDocument) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    toolButton("Fit", icon: "\u{E5D0}", id: "Fit") { canvas.fit(items, in: size) }
                    toolButton("Zoom out", icon: "\u{E15B}", id: "ZoomOut") { zoom(by: 0.8) }
                    toolButton("Zoom in", icon: "\u{E145}", id: "ZoomIn") { zoom(by: 1.25) }
                }
                HStack(spacing: 5) {
                    toolButton("Undo", icon: "\u{E166}", id: "Undo", enabled: document.canUndo) {
                        try document.undo(expectedRevision: document.revision)
                        workspace.refreshRig()
                    }
                    toolButton("Redo", icon: "\u{E15A}", id: "Redo", enabled: document.canRedo) {
                        try document.redo(expectedRevision: document.revision)
                        workspace.refreshRig()
                    }
                    toolButton("Disconnect", icon: "\u{E14C}", id: "Disconnect", enabled: selectedWire != nil) { disconnect() }
                }
                toolButton("Save", icon: "\u{E161}", id: "Save", enabled: workspace.canSaveRig && document.isDirty) {
                    guard workspace.canSaveRig else { throw AnimationRigGraphError.invalidGraph }
                    try document.save(expectedRevision: document.revision)
                }
            }.fixedSize(horizontal: true, vertical: false)
        }.frame(height: 34)
    }

    private var invalidInputs: Set<AnimationRigGraph.Input> {
        workspace.rigWireDraft.map { AnimationRigGraph.invalidWireInputs(in: $0) } ?? []
    }

    private var wireErrorMessage: String {
        let errors = invalidInputs.sorted { $0.rawValue < $1.rawValue }.map { input in
            switch input {
            case .solverPose: L10n.tr("Connect Base Pose to the Full Body IK pose input.")
            case .solverControls: L10n.tr("Connect Rig Controls to the Full Body IK goals input.")
            case .outputPose: L10n.tr("Connect Character Pose to Full Body IK or Base Pose.")
            }
        }
        return errors.isEmpty ? workspace.rigGraphError : errors.joined(separator: " ")
    }

    private var items: [EditorNodeCanvasItem] {
        let graph = workspace.rigDocument?.value
        let invalid = invalidInputs
        return AnimationRigGraph.Node.allCases.map { node in
            let defaults: (String, Vector2, [EditorNodeCanvasPort], [EditorNodeCanvasPort])
            switch node {
            case .basePose: defaults = ("Base Pose", [28, 20], [], [port("pose", "Pose")])
            case .controls: defaults = ("Rig Controls", [28, 118], [], [port("goals", "IK Goals", type: "vector3")])
            case .fullBodyIK:
                defaults = (
                    "Full Body IK", [310, 50], [port("solverPose", "Base Pose"), port("solverControls", "IK Goals", type: "vector3")],
                    [port("pose", "Solved Pose")]
                )
            case .output: defaults = ("Character Pose", [600, 65], [port("outputPose", "Pose")], [])
            }
            let subtitle = node == .fullBodyIK ? graph?.binding.nodes.first { $0.id == graph?.solver.root }?.name : nil
            return .init(
                id: node.rawValue,
                title: L10n.tr(defaults.0),
                position: graph?.nodePositions[node] ?? defaults.1,
                inputs: defaults.2,
                outputs: defaults.3,
                subtitle: subtitle,
                hasError: (node == .fullBodyIK && (invalid.contains(.solverPose) || invalid.contains(.solverControls)))
                    || (node == .output && invalid.contains(.outputPose))
            )
        }
    }

    private func port(_ id: String, _ name: String, type: String = "Pose") -> EditorNodeCanvasPort { .init(id: id, title: L10n.tr(name), type: type) }

    private var graphWires: [AnimationRigGraph.Wire] { workspace.rigWireDraft ?? workspace.rigDocument?.value.wires ?? [] }

    private var wires: [EditorNodeCanvasWire] {
        graphWires.map { wire in
            let controls = wire.to == .solverControls
            let destination: AnimationRigGraph.Node = wire.to == .outputPose ? .output : .fullBodyIK
            return .init(
                source: .init(node: wire.from.rawValue, port: wire.from == .controls ? "goals" : "pose", isOutput: true),
                target: .init(node: destination.rawValue, port: wire.to.rawValue, isOutput: false),
                type: controls ? "vector3" : "Pose"
            )
        }
    }

    private func configureInteraction() {
        interaction.select = { ids in
            selection = ids
            selectedWire = nil
            if ids.contains(AnimationRigGraph.Node.fullBodyIK.rawValue) {
                workspace.timeline.inspectorMode = "rig"
                workspace.revealInspector?()
            }
        }
        interaction.selectWire = { selectedWire = $0 }
        interaction.move = { canvas.setPreviewPositions($0) }
        interaction.commit = {
            let positions = canvas.previewPositions.reduce(into: [AnimationRigGraph.Node: Vector2]()) { result, position in
                if let node = AnimationRigGraph.Node(rawValue: position.key) {
                    result[node] = position.value
                }
            }
            canvas.setPreviewPositions([:])
            workspace.timeline.perform { try workspace.updateRig { $0.nodePositions.merge(positions) { _, new in new } } }
        }
        interaction.cancel = { canvas.setPreviewPositions([:]) }
        interaction.connect = { source, target in
            guard let node = AnimationRigGraph.Node(rawValue: source.node), let input = AnimationRigGraph.Input(rawValue: target.port) else {
                return
            }
            let previous = interaction.replacedInput.flatMap { AnimationRigGraph.Input(rawValue: $0.port) }
            workspace.editRigWires(graphWires.filter { $0.to != input && $0.to != previous } + [.init(from: node, to: input)])
        }
        interaction.emptyDrop = { _, _ in
            if let endpoint = interaction.replacedInput, let input = AnimationRigGraph.Input(rawValue: endpoint.port) {
                workspace.editRigWires(graphWires.filter { $0.to != input })
            }
        }
    }

    private func disconnect() {
        if let selectedWire, let input = AnimationRigGraph.Input(rawValue: selectedWire.target.port) {
            workspace.editRigWires(graphWires.filter { $0.to != input })
        }
        selectedWire = nil
    }

    private func keyEvent(_ event: KeyEvent) {
        if event.keyCode == .delete || event.keyCode == .backspace { disconnect() } else if event.keyCode == .escape { interaction.abort() }
    }

    private func setSize(_ value: Size) {
        let initial = size.width == 0 && value.width > 0
        size = value
        if initial { canvas.fit(items, in: value) }
    }

    private func zoom(by factor: Float) {
        canvas.zoom(by: factor, around: Vector2(size.width, size.height) * 0.5)
    }

    private func toolButton(_ title: String, icon: String, id: String, enabled: Bool = true, _ action: @escaping () throws -> Void) -> some View {
        Button {
            workspace.timeline.perform(action)
        } label: {
            Text(verbatim: icon).font(AdaEditorMaterialSymbolFont.font(size: 16)).frame(width: 30, height: 28)
        }
        .buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors, horizontalPadding: 0))
        .opacity(enabled ? 1 : 0.38)
        .disabled(!enabled)
        .accessibilityIdentifier("AdaEditor.Rig.Graph.\(id)")
        .onHover { inside in
            if inside { hoveredAction = title } else if hoveredAction == title { hoveredAction = nil }
        }
    }

    private func action(_ title: String, _ action: @escaping () throws -> Void) -> some View {
        Button {
            workspace.timeline.perform(action)
        } label: {
            Text(L10n.tr(title)).font(.system(size: 11))
        }.buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors))
    }
}
