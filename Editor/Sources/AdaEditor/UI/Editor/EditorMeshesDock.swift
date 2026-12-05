@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

struct EditorMeshesDock: View {
    let viewport: EditorSceneViewportModel
    let assets: [EditorInspectorSidebarViewModel.TextureAsset]
    let onChange: () -> Void
    @Environment(\.theme) private var theme

    private var state: EditorMeshEditing { viewport.meshEditing }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.text("Meshes")).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if state.tool != nil {
                            Button(action: {
                                _ = viewport.cancelMeshPlacement()
                                onChange()
                            }) {
                                Text(L10n.text("Cancel"))
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 10)
                                    .frame(height: controlHeight)
                            }
                            .buttonStyle(EditorFieldButtonStyle(theme: theme))
                            .accessibilityLabel(L10n.tr("Cancel Mesh Placement"))
                        }
                    }
                    toolbar.frame(maxWidth: 340, alignment: .leading)
                    if geometry.size.width < 460 {
                        VStack(alignment: .leading, spacing: 8) {
                            modelPicker
                            placementPicker
                        }
                    } else {
                        HStack(alignment: .top, spacing: 8) {
                            modelPicker.frame(maxWidth: .infinity)
                            placementPicker.frame(maxWidth: .infinity)
                        }
                    }
                    if state.placement == .instances {
                        instanceControls
                    }
                    status
                }
                .padding(10)
                .frame(maxWidth: 590, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(height: dockHeight)
        .foregroundColor(theme.editorColors.text)
        .background(theme.editorColors.surface)
        .accessibilityIdentifier("AdaEditor.Meshes.Dock")
    }

    private var toolbar: some View {
        HStack(spacing: 5) {
            action("Place", symbol: "\u{E145}", tool: .place, enabled: state.modelBounds != nil)
            action("Paint", symbol: "\u{E3AE}", tool: .paint, enabled: state.modelBounds != nil)
            action("Erase", symbol: "\u{E14A}", tool: .erase, enabled: state.modelBounds != nil && state.group != nil)
        }
    }

    private var modelPicker: some View {
        let options = assets.map(\.reference)
        var captions = Dictionary(assets.map { ($0.reference, $0.name) }, uniquingKeysWith: { first, _ in first })
        let duplicateNames = Dictionary(grouping: assets, by: \.name)
        for asset in assets where duplicateNames[asset.name, default: []].count > 1 {
            captions[asset.reference] = asset.reference
        }
        captions[""] = L10n.tr(assets.isEmpty ? "No GLB models in this project" : "Select a GLB model")
        return VStack(alignment: .leading, spacing: 4) {
            Text(L10n.text("Model")).font(.system(size: 12))
            EditorEnumField(
                cases: [""] + options,
                selection: Binding(get: { state.reference }, set: {
                    viewport.selectMeshAsset($0)
                    onChange()
                }),
                accessibilityID: "AdaEditor.Meshes.Model",
                labels: captions,
                localizesValues: false
            )
            .disabled(assets.isEmpty)
        }
    }

    private var placementPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.text("Placement")).font(.system(size: 12))
            EditorEnumField(
                cases: EditorMeshEditing.Placement.allCases.map(\.rawValue),
                selection: Binding(get: { state.placement.rawValue }, set: { value in
                    guard let placement = EditorMeshEditing.Placement(rawValue: value) else {
                        return
                    }
                    _ = viewport.cancelMeshPlacement()
                    state.placement = placement
                    onChange()
                }),
                accessibilityID: "AdaEditor.Meshes.Placement"
            )
        }
    }

    @ViewBuilder
    private var instanceControls: some View {
        Text(L10n.text("Instance Group")).font(.system(size: 12))
        HStack(spacing: 6) {
            groupPicker
            action("Select Instance", symbol: "\u{E1B3}", tool: .selectInstance, enabled: state.group != nil)
        }
        if let selected = state.selectedInstance {
            transformRow("Position", vector: \.position, id: selected.id)
            rotationRow(id: selected.id)
            transformRow("Scale", vector: \.scale, id: selected.id)
            Button(action: {
                viewport.removeSelectedMeshInstance()
                onChange()
            }) {
                Text(L10n.text("Remove Instance"))
                    .font(.system(size: 12))
                    .padding(.horizontal, 10)
                    .frame(height: controlHeight)
            }
            .buttonStyle(EditorFieldButtonStyle(theme: theme))
            .accessibilityIdentifier("AdaEditor.Meshes.RemoveInstance")
        }
    }

    private var groupPicker: some View {
        let groups = state.groupsForAsset
        var captions = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0.name) })
        captions[""] = L10n.tr("New Group")
        return EditorEnumField(
            cases: [""] + groups.map(\.id),
            selection: Binding(get: { state.groupID ?? "" }, set: { value in
                _ = viewport.cancelMeshPlacement()
                state.groupID = value.isEmpty ? nil : value
                onChange()
            }),
            accessibilityID: "AdaEditor.Meshes.Group",
            labels: captions,
            localizesValues: false
        )
    }

    private func transformRow(_ title: String, vector: WritableKeyPath<Transform, Vector3>, id: UInt64) -> some View {
        vectorRow(title, id: id) { axis in
            Binding(get: {
                state.selectedInstance.map { String(format: "%.7g", $0.transform[keyPath: vector][axis]) } ?? ""
            }, set: { value in
                guard state.selectedInstanceID == id, let number = Float(value), number.isFinite else {
                    return
                }
                viewport.changeSelectedMeshTransform { $0[keyPath: vector][axis] = number }
                onChange()
            })
        }
    }

    private func rotationRow(id: UInt64) -> some View {
        vectorRow("Rotation", id: id) { axis in
            Binding(get: {
                state.selectedInstance.map { String(format: "%.7g", rotationDegrees($0.transform.rotation)[axis]) } ?? ""
            }, set: { value in
                guard state.selectedInstanceID == id, let number = Float(value), number.isFinite else {
                    return
                }
                viewport.changeSelectedMeshTransform {
                    var rotation = rotationDegrees($0.rotation)
                    rotation[axis] = number
                    $0.rotation = Quat.euler(Vector3(rotation[0], rotation[1], rotation[2]) * (.pi / 180)).normalized
                }
                onChange()
            })
        }
    }

    private func rotationDegrees(_ rotation: Quat) -> [Float] {
        EditorAnimationTimelineModel.eulerDegrees([rotation.x, rotation.y, rotation.z, rotation.w])
    }

    private func vectorRow(_ title: String, id: UInt64, component: @escaping (Int) -> Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.tr(title)).font(.system(size: 12))
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { axis in
                    EditorNumericField.bound(
                        title,
                        text: component(axis),
                        axis: ["X", "Y", "Z"][axis],
                        context: { "\(state.groupID ?? "")|\(id)" },
                        height: controlHeight
                    )
                    .frame(minWidth: 0, maxWidth: .infinity)
                }
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if let message = state.error ?? state.status ?? hint {
            Text(L10n.tr(message))
                .font(.system(size: 12))
                .foregroundColor(state.error == nil ? theme.editorColors.muted : theme.editorColors.danger)
        }
    }

    private var hint: String? {
        switch state.tool {
        case .place:
            #if IOS || VISIONOS || ANDROID
                "Tap the grid or a surface to place"
            #else
                "Click the grid or a surface to place"
            #endif
        case .paint: "Drag over a surface to paint instances"
        case .erase: "Drag over a surface to erase instances"
        case .selectInstance: "Select an instance to edit it"
        case nil: nil
        }
    }

    private func action(_ title: String, symbol: String, tool: EditorMeshEditing.Tool, enabled: Bool) -> some View {
        let selected = state.tool == tool
        return Button(action: {
            state.chooseTool(tool)
            onChange()
        }) {
            HStack(spacing: 4) {
                Text(symbol).font(AdaEditorMaterialSymbolFont.font(size: 16))
                Text(L10n.tr(title)).font(.system(size: 12)).lineLimit(2)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: controlHeight)
            .foregroundColor(theme.editorColors.text)
        }
        .buttonStyle(EditorPickerRowButtonStyle(theme: theme, selectionColor: selected ? theme.editorColors.blue.opacity(0.16) : theme.editorColors.surfaceElevated))
        .overlay {
            RoundedRectangleShape(cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius)
                .stroke(selected ? theme.editorColors.blue : theme.editorColors.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .disabled(!enabled)
        .accessibilityLabel(L10n.tr(title))
        .accessibilityIdentifier("AdaEditor.Meshes.\(tool)")
    }

    private var controlHeight: Float {
        #if IOS || VISIONOS || ANDROID
            44
        #else
            30
        #endif
    }

    private var dockHeight: Float {
        if state.selectedInstance != nil {
            return 240
        }
        #if IOS || VISIONOS || ANDROID
            return state.placement == .instances ? 260 : 232
        #else
        return state.placement == .instances ? 221 : 180
        #endif
    }
}
