@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Math

struct EditorInspectorSidebar: View {
    let viewModel: EditorInspectorSidebarViewModel
    var showsTitle = true
    @Environment(\.sceneAuthor) private var sceneAuthor

    @State var activeAssetFieldID: String?
    @State var assetSearchText = ""
    @State var colorFieldModes: [String: ColorFieldMode] = [:]
    @State var colorTextDrafts: [String: String] = [:]
    @State var activeSceneFieldID: String?
    @State var sceneSearchText = ""
    @State var spineCatalog = EditorSpinePreviewModel()
    @State private var collapsedComponentTypeNames: Set<String> = []
    @State var collapsedFieldGroups: [String: Set<String>] = [:]

    @Environment(\.metrics) private var metrics
    @Environment(\.theme) var theme
    private var vectorFieldHeight: Float { AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 26 : 32 }

    var body: some View {
        GeometryReader(projecting: { $0.width < 286 }) { narrow in
            inspector(narrowUIComponent: narrow)
        }
    }

    private func inspector(narrowUIComponent: Bool) -> some View {
        ZStack(anchor: .topTrailing) {
            VStack(alignment: .leading, spacing: 0) {
                if showsTitle { adaEditorInspectorTitle(theme: theme) }
                ScrollView(showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        if let runtimeSelection = viewModel.runtimeSelection {
                            inspectorSection(L10n.text("PLAY MODE · \(runtimeSelection.name.uppercased())")) {
                                Text(L10n.text("Entity #\(runtimeSelection.id)"))
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.editorColors.muted)
                                Text(L10n.text("Live values · read only"))
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.editorColors.muted)
                            }
                            inspectorSection("COMPONENTS") {
                                ForEach(runtimeSelection.components, id: \.name) { component in
                                    runtimeComponentFields(component)
                                }
                            }
                        } else if viewModel.isInspectingPlayMode {
                            inspectorSection("PLAY MODE") {
                                Text(L10n.text("Select a live entity from the Play toolbar to inspect its components."))
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.editorColors.muted)
                                    .lineLimit(3)
                            }
                        } else if let selectedEntity = viewModel.selectedEntity {
                            inspectorSection(selectedEntity.name.uppercased()) {
                                Text(selectedEntity.editorID)
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.editorColors.muted)
                            }
                            if let author = sceneAuthor, let viewport = viewModel.numericViewport {
                                authoringTools(author, viewport: viewport, id: selectedEntity.editorID)
                            }
                            if let viewport = viewModel.decalViewport, viewport.decalEditing.enabled || !viewport.decalEditing.entries.isEmpty {
                                inspectorSection("Decals") { decalInspector(viewport) }
                            }
                            inspectorSection("COMPONENTS") {
                                ForEach(selectedEntity.components, id: \.typeName) { component in
                                    if component.typeName == String(reflecting: MeshTerrain3DBinding.self) {
                                        if let state = viewModel.terrainEditing {
                                            let detach = EditorMeshTerrainDetachButton(
                                                state: state,
                                                accessibilityID: "AdaEditor.Inspector.DetachTerrain",
                                                action: viewModel.detachTerrainRequested
                                            )
                                            if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
                                                terrainBindingCard(component) { detach }
                                            } else {
                                                detach
                                            }
                                        }
                                    } else if component.typeName != String(reflecting: MeshTerrain3DIdentity.self) {
                                        componentEditor(component, narrow: narrowUIComponent)
                                    }
                                }
                                if selectedEntity.csg?.selectedBoxID == nil {
                                    addComponentPicker
                                }
                            }
                            if let csg = selectedEntity.csg {
                                inspectorSection("CSG Group") {
                                    EditorCSGInspector(
                                        selection: csg,
                                        status: viewModel.csgPreview?.status[csg.groupID],
                                        edit: { viewModel.editCSG?($0) },
                                        isReadOnly: viewModel.csgReadOnly || viewModel.csgPreview == nil,
                                        textureReferences: viewModel.csgTextureReferences
                                    )
                                }
                            }
                            if selectedEntity.csg?.selectedBoxID == nil,
                               !selectedEntity.scriptableObjects.isEmpty || !selectedEntity.addableScriptableObjects.isEmpty {
                                inspectorSection("SCRIPTABLE OBJECTS") {
                                    ForEach(selectedEntity.scriptableObjects, id: \.identifier) { object in
                                        scriptableObjectEditor(object)
                                    }
                                    ForEach(selectedEntity.addableScriptableObjects, id: \.identifier) { descriptor in
                                        addScriptableObjectButton(descriptor)
                                    }
                                }
                            }
                            inspectorSection("GIZMO") {
                                gizmoEditor(selectedEntity)
                            }
                        } else {
                            if let viewport = viewModel.decalViewport, viewport.decalEditing.enabled {
                                inspectorSection("Decals") { decalInspector(viewport) }
                            }
                            inspectorSection("SELECTION") {
                                Text(L10n.text("Click an entity in the scene or hierarchy to inspect it."))
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.editorColors.muted)
                                    .lineLimit(2)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }

            if activeSceneFieldID != nil {
                scenePickerPanel
                    .padding(.horizontal, 12)
                    .offset(y: 42)
                    .zIndex(20)
            }
        }
        .background(
            RoundedRectangleShape(cornerRadius: metrics.panelsRoundedCorner)
                .fill(theme.editorColors.surfaceElevated)
        )
        .mask(RoundedRectangleShape(cornerRadius: metrics.panelsRoundedCorner))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func runtimeComponentFields(_ component: EditorPlayInspectionModel.ComponentValue) -> some View {
        let transform = AdaEngineStyleLayoutSpec.usesCompactWorkspace ? component.transform : nil
        return VStack(alignment: .leading, spacing: 4) {
            Text(transform == nil ? component.name : L10n.tr("Transform"))
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(theme.editorColors.text)
            if let transform {
                runtimeTransformRow("Position", key: "position", values: transform.position)
                runtimeTransformRow("Rotation", key: "rotation", values: transform.rotation)
                runtimeTransformRow("Scale", key: "scale", values: transform.scale)
            } else {
                Text(component.value)
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 4)
    }

    private func runtimeTransformRow(_ title: String, key: String, values: [String]) -> some View {
        let axes = ["X", "Y", "Z", "W"]
        return VStack(alignment: .leading, spacing: 6) {
            fieldLabel(title, isTransformAxisGroup: true)
            EditorTransformAxesLayout {
                ForEach(Array(values.indices.prefix(axes.count)), id: \.self) { index in
                    readOnlyTransformAxis(title: title, axis: axes[index], value: values[index])
                        .accessibilityIdentifier("AdaEditor.Inspector.LiveTransform.\(key).\(axes[index])")
                }
            }
        }
    }

    private func inspectorSection<Content: View>(
        _ title: String,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.tr(title)).font(.system(size: 12)).foregroundColor(theme.editorColors.blue)
            content()
        }
        .padding(12)
    }

    @ViewBuilder
    private func componentEditor(_ component: EditorInspectorSidebarViewModel.ComponentSection, narrow: Bool) -> some View {
        if AdaEngineStyleLayoutSpec.usesCompactWorkspace, component.typeName == EditorBuiltInComponentType.uiComponent {
            EditorUIComponentInspector(
                model: viewModel,
                component: component,
                narrow: narrow,
                isCollapsed: collapsedComponentTypeNames.contains(component.typeName),
                toggle: { toggleComponentCollapsed(component.typeName) }
            ) {
                let physicalFields = component.fields.filter { field in
                    EditorComponentRegistry.worldUIFields.contains { $0.key == field.field.key }
                }
                ForEach(physicalFields, id: \.field.key) { field in
                    componentFieldRow(field)
                }
            }
            .id(viewModel.selectedEntity?.editorID)
        } else if AdaEngineStyleLayoutSpec.usesCompactWorkspace {
            componentCard(component) { standardComponentContents(component) }
        } else {
            touchComponentEditor(component)
        }
    }

    private func terrainBindingCard<Content: View>(
        _ component: EditorInspectorSidebarViewModel.ComponentSection,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        var binding = component
        binding.canRemove = false
        return componentCard(binding, content: content)
    }

    private func componentCard<Content: View>(
        _ component: EditorInspectorSidebarViewModel.ComponentSection,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        EditorInspectorComponentCard(
            component: component,
            isCollapsed: collapsedComponentTypeNames.contains(component.typeName),
            toggle: { toggleComponentCollapsed(component.typeName) },
            remove: { viewModel.removeComponentRequested(component.typeName) },
            content: content
        )
    }

    @ViewBuilder
    private func standardComponentContents(_ component: EditorInspectorSidebarViewModel.ComponentSection) -> some View {
        if component.typeName == EditorBuiltInComponentType.locomotion3D {
            locomotionFields(component)
        } else {
            let allFields = colorCorrectionVisibleFields(component)
            let usesOverlayUI = component.typeName == EditorBuiltInComponentType.uiComponent
                && allFields.first(where: { $0.field.key == "behaviour" })?.value != "worldSpace"
            let fields = usesOverlayUI ? allFields.filter { item in
                !EditorComponentRegistry.worldUIFields.contains { $0.key == item.field.key }
            } : allFields
            let height = component.typeName == EditorBuiltInComponentType.uiComponent
                ? fields.first(where: { $0.field.key == "height" }) : nil
            let visibleFields = height == nil ? fields : fields.filter { $0.field.key != "height" }
            if component.typeName == EditorBuiltInComponentType.environment3D {
                environmentLookPresetRow(component)
            }
            if viewModel.requiresTerrainTransformSubmission(component.typeName) {
                Text(L10n.tr(viewModel.terrainEditing?.sourceFailure ?? "Press Enter to apply the transform."))
                    .font(.system(size: 11))
                    .foregroundColor(viewModel.terrainEditing?.sourceFailure == nil ? theme.editorColors.muted : .red)
            }
            ForEach(EditorInspectorFieldLayout.rows(fields: visibleFields.map(\.field), collapsed: collapsedFieldGroups[component.typeName] ?? [])) { row in
                if let index = row.fieldIndex {
                    if let height, visibleFields[index].field.key == "width" {
                        HStack(spacing: 8) {
                            componentFieldRow(visibleFields[index])
                            componentFieldRow(height)
                        }
                    } else {
                        componentFieldRow(visibleFields[index])
                            .padding(.leading, Float(row.level) * 10)
                            .drawingGroup(cullingOutsideScrollViewWithOutset: 12)
                    }
                } else {
                    fieldGroupHeader(row, namespace: component.typeName)
                        .drawingGroup(cullingOutsideScrollViewWithOutset: 12)
                }
            }
        }
    }

    private func touchComponentEditor(_ component: EditorInspectorSidebarViewModel.ComponentSection) -> some View {
        let isCollapsed = collapsedComponentTypeNames.contains(component.typeName)
        return VStack(alignment: .leading, spacing: 8) {
            // Stacked rather than in an HStack, which measures its children at their one-line width:
            // a long (often Russian) name then wraps onto more lines and the row grows to fit it.
            ZStack(anchor: .topLeading) {
                if component.canRemove {
                    HStack(spacing: 0) {
                        Spacer()
                        Button(action: { viewModel.removeComponentRequested(component.typeName) }) {
                            Text("\u{E872}")
                                .font(AdaEditorMaterialSymbolFont.font(size: 16))
                                .foregroundColor(.red)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(DefaultButtonStyle())
                        .accessibilityIdentifier("AdaEditor.Inspector.RemoveComponent.\(component.typeName)")
                    }
                }
                Button(action: { toggleComponentCollapsed(component.typeName) }) {
                    ZStack(anchor: .topLeading) {
                        Text(L10n.tr(component.displayName))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(theme.editorColors.text)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 20)
                            .padding(.vertical, 4.5)
                        Text(isCollapsed ? "\u{E5CC}" : "\u{E5CF}")
                            .font(AdaEditorMaterialSymbolFont.font(size: 15))
                            .foregroundColor(theme.editorColors.muted)
                            .fixedSize()
                            .padding(.top, 3)
                    }
                }
                .buttonStyle(DefaultButtonStyle())
                .accessibilityIdentifier("AdaEditor.Inspector.ToggleComponent.\(component.typeName)")
                .padding(.trailing, component.canRemove ? 30 : 0)
            }

            if !isCollapsed { standardComponentContents(component) }

            RectangleShape()
                .fill(theme.editorColors.border.opacity(0.7))
                .frame(height: 1)
                .padding(.top, 4)
        }
        .padding(.vertical, 6)
    }

    private func toggleComponentCollapsed(_ typeName: String) {
        if collapsedComponentTypeNames.contains(typeName) {
            collapsedComponentTypeNames.remove(typeName)
        } else {
            collapsedComponentTypeNames.insert(typeName)
        }
    }

    private func componentFieldRow(_ field: EditorInspectorSidebarViewModel.ComponentField) -> some View {
        let usesDesktopTransformStyle = AdaEngineStyleLayoutSpec.usesCompactWorkspace
            && field.typeName == EditorBuiltInComponentType.transform
            && ["position", "rotation", "scale"].contains(field.field.key)
        return VStack(alignment: .leading, spacing: 6) {
            fieldLabel(
                field.field.label,
                verbatim: field.field.key.hasPrefix("shaderValue:") || field.field.key.hasPrefix("graphValue:") || field.field.key.hasPrefix("graphTexture:"),
                isTransformAxisGroup: usesDesktopTransformStyle
            )
            if field.typeName == EditorBuiltInComponentType.environment3D, field.field.key == "postProcess.colorGrading.lut" {
                Text(L10n.text("Use a horizontal strip LUT (256 × 16 or 1024 × 32). Import as Data / Linear."))
                    .font(.system(size: 10)).foregroundColor(theme.editorColors.muted).lineLimit(3)
            }
            if [EditorBuiltInComponentType.uiComponent, EditorBuiltInComponentType.companionPanel].contains(field.typeName), field.field.key == "path" {
                Button(L10n.text("Choose UI source…")) { activeSceneFieldID = activeSceneFieldID == "ui-source" ? nil : "ui-source" }
                    .foregroundColor(theme.editorColors.blue)
                if activeSceneFieldID == "ui-source" {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(viewModel.uiSourcePaths, id: \.self) { path in
                                Button(path) {
                                    viewModel.componentFieldBinding(typeName: field.typeName, field: field.field).wrappedValue = path
                                    activeSceneFieldID = nil
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 180)
                }
            }
            if [EditorBuiltInComponentType.uiComponent, EditorBuiltInComponentType.companionPanel].contains(field.typeName), field.field.key == "scriptBindings" {
                scriptUIBindingsEditor(field)
            } else if [EditorBuiltInComponentType.uiComponent, EditorBuiltInComponentType.companionPanel].contains(field.typeName),
                field.field.key == "scriptActions" {
                EditorScriptActionsView(model: viewModel, field: field)
                    .id(viewModel.selectedEntity?.editorID)
            } else if [EditorBuiltInComponentType.physicsBody2D, EditorBuiltInComponentType.physicsBody3D].contains(field.typeName), field.field.key == "shapes" {
                EditorPhysicsShapesField(
                    text: viewModel.componentFieldBinding(typeName: field.typeName, field: field.field),
                    is3D: field.typeName == EditorBuiltInComponentType.physicsBody3D
                )
                .id(viewModel.selectedEntity?.editorID)
            } else if field.typeName == EditorBuiltInComponentType.environment3D, field.field.key == "postProcess.colorGrading.curves" {
                EditorColorCurvesField(text: viewModel.componentFieldBinding(typeName: field.typeName, field: field.field))
                    .id(viewModel.selectedEntity?.editorID)
            } else if field.typeName == EditorBuiltInComponentType.audioSource, field.field.key == "bus", let sceneAuthor {
                EditorAudioBusPicker(binding: viewModel.componentFieldBinding(typeName: field.typeName, field: field.field),
                                     configuration: sceneAuthor.audioMixer.configuration)
                    .onAppear { try? sceneAuthor.audioMixer.load(in: sceneAuthor) }
            } else if case let .path(camera)? = field.field.shaderRole {
                shaderReference(field, camera: camera)
            } else if field.field.shaderRole == .reset {
                Button(L10n.text("Reset")) { viewModel.componentFieldBinding(typeName: field.typeName, field: field.field).wrappedValue = "reset" }
            } else if case let .parameter(_, bounds, _)? = field.field.shaderRole, bounds.count == 2, field.field.kind == .int || field.field.kind == .float {
                shaderRange(field, bounds: bounds)
            } else if field.field.coding == .shaderGraphPath {
                if shaderFieldValue("shaderPath", type: field.typeName).isEmpty {
                    shaderGraphReferenceField(field)
                } else {
                    Text(L10n.text("Clear Material before assigning a Shader Graph.")).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                }
            } else if field.typeName == EditorBuiltInComponentType.spineSource, ["animation", "skin"].contains(field.field.key) {
                spineChoiceField(field)
            } else {
                let submitsTerrainTransform = viewModel.requiresTerrainTransformSubmission(field.typeName)
                fieldControl(
                    fieldID: "\(field.typeName).\(field.field.key)",
                    value: field.value,
                    field: field.field,
                    scalarBinding: viewModel.componentFieldBinding(typeName: field.typeName, field: field.field),
                    axisBinding: { viewModel.componentVectorAxisBinding(typeName: field.typeName, field: field.field, axisIndex: $0) },
                    axisAppearance: usesDesktopTransformStyle ? .desktopTransform : .standard,
                    previewAxis: field.typeName == EditorBuiltInComponentType.transform && !submitsTerrainTransform
                        ? transformPreview(field.field) : nil,
                    activateVector: { submitsTerrainTransform && viewModel.submitTerrainTransformIfStaged(field.field) },
                    onVectorSubmit: submitsTerrainTransform ? { viewModel.submitTerrainTransform(field.field) } : nil
                )
                .disabled(submitsTerrainTransform && viewModel.terrainEditing?.isSourceBusy == true)
            }
        }
    }

    func fieldLabel(_ label: String, verbatim: Bool = false, isTransformAxisGroup: Bool = false) -> some View {
        Text(verbatim: verbatim ? label : L10n.tr(label))
            .font(isTransformAxisGroup ? .system(size: 12, weight: .semibold) : .system(size: 11))
            .foregroundColor(isTransformAxisGroup ? theme.editorColors.text : theme.editorColors.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func transformPreview(_ field: EditorComponentField) -> ((Int, String?) -> String?)? {
        // `numericViewport` is weak and unobserved; its observed identity rebuilds the fields when it changes.
        guard let id = viewModel.selectedEntity?.editorID, viewModel.numericViewportID != nil,
              let viewport = viewModel.numericViewport else {
            return nil
        }
        return { [weak viewport] axis, value in
            viewport?.previewInspectorTransform(field, axis: axis, value: value, editorID: id)
            return value
        }
    }

    private var numericSelection: String {
        "\(String(describing: viewModel.sceneViewportActionOwner))|\(viewModel.selectedEntity?.editorID ?? "")"
    }

    @ViewBuilder
    func fieldControl(
        fieldID: String,
        value: String,
        field: EditorComponentField,
        scalarBinding: Binding<String>,
        axisBinding: @escaping (Int) -> Binding<String>,
        axisAppearance: EditorNumericField.Appearance = .standard,
        previewAxis: ((Int, String?) -> String?)? = nil,
        activateVector: @escaping () -> Bool = { false },
        onVectorSubmit: (() -> Void)? = nil
    ) -> some View {
        let kind = field.kind
        let isEditable = field.isEditable
        if let axes = axisLabels(for: kind) {
            vectorField(
                fieldID: fieldID,
                title: field.label,
                axes: axes,
                value: value,
                isEditable: isEditable,
                axisBinding: axisBinding,
                appearance: axisAppearance,
                previewAxis: previewAxis,
                activate: activateVector,
                onSubmit: onVectorSubmit
            )
        } else if case .bool = kind, isEditable {
            boolField(text: scalarBinding)
                .accessibilityIdentifier("AdaEditor.Inspector.Bool.\(fieldID)")
        } else if case let .enumeration(cases) = kind, isEditable {
            EditorEnumField(cases: cases, selection: scalarBinding, accessibilityID: "AdaEditor.Inspector.Enum.\(fieldID)", labels: field.enumerationLabels)
        } else if case .color = kind, isEditable {
            colorField(fieldID: fieldID, value: value, text: scalarBinding)
        } else if case .assetReference = kind, isEditable {
            assetReferenceField(fieldID: fieldID, value: value, text: scalarBinding)
        } else if case .sceneReference = kind, isEditable {
            sceneReferenceField(fieldID: fieldID, value: value)
        } else if isEditable, kind == .int || kind == .float {
            let numericKind: EditorNumericField.Kind = field.coding == .unsignedInteger ? .unsigned : kind == .int ? .integer : .decimal
            EditorNumericField.bound(
                field.label,
                text: scalarBinding,
                rule: .init(kind: numericKind, minimum: field.minimumValue, adjustmentSeed: field.defaultValue?.stringValue),
                context: { numericSelection }
            )
            .accessibilityIdentifier("AdaEditor.Inspector.Value.\(fieldID)")
        } else if isEditable {
            editorTextField(text: scalarBinding)
                .accessibilityIdentifier("AdaEditor.Inspector.Value.\(fieldID)")
        } else {
            readonlyField(value)
        }
    }

    @ViewBuilder
    private func vectorField(
        fieldID: String,
        title: String,
        axes: [String],
        value: String,
        isEditable: Bool,
        axisBinding: @escaping (Int) -> Binding<String>,
        appearance: EditorNumericField.Appearance,
        previewAxis: ((Int, String?) -> String?)?,
        activate: @escaping () -> Bool,
        onSubmit: (() -> Void)?
    ) -> some View {
        let fields = ForEach(Array(axes.indices), id: \.self) { index in
            let axis = axes[index]
            let identifier = "AdaEditor.Inspector.Axis.\(fieldID).\(axis)"
            if isEditable {
                EditorNumericField.bound(
                    title,
                    text: axisBinding(index),
                    axis: axis,
                    context: { numericSelection },
                    appearance: appearance,
                    preview: previewAxis.map { preview in { preview(index, $0) } },
                    activate: activate,
                    onSubmit: onSubmit
                )
                .accessibilityIdentifier(identifier)
            } else if appearance == .desktopTransform {
                readOnlyTransformAxis(title: title, axis: axis, value: vectorDisplayValue(from: value, index: index))
                    .accessibilityIdentifier(identifier)
            } else {
                readOnlyVectorAxis(label: axis, value: vectorDisplayValue(from: value, index: index))
                    .accessibilityIdentifier(identifier)
            }
        }
        if appearance == .desktopTransform {
            EditorTransformAxesLayout { fields }
        } else {
            HStack(spacing: 4) { fields }
                .frame(maxWidth: .infinity)
        }
    }

    private func readOnlyTransformAxis(title: String, axis: String, value: String) -> some View {
        EditorNumericField.bound(title, text: .constant(value), axis: axis, appearance: .desktopTransform)
            .disabled(true)
    }

    private func readOnlyVectorAxis(label: String, value: String) -> some View {
        let compact = AdaEngineStyleLayoutSpec.usesCompactWorkspace
        let radius = AdaEngineStyleLayoutSpec.workspaceControlRadius
        return HStack(spacing: 0) {
            Text(L10n.tr(label))
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.white)
                .frame(width: compact ? 18 : 24, height: vectorFieldHeight)
                .background(RoundedRectangleShape(cornerRadius: radius).fill(axisColor(for: label)))
            Text(value)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(theme.editorColors.muted)
                .lineLimit(1)
                .padding(.horizontal, compact ? 4 : 7)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: compact ? 0 : 72, maxWidth: .infinity, minHeight: vectorFieldHeight, maxHeight: vectorFieldHeight, alignment: .leading)
        .background(RoundedRectangleShape(cornerRadius: radius).fill(theme.editorColors.surfaceElevated))
        .overlay { RoundedRectangleShape(cornerRadius: radius).stroke(theme.editorColors.border.opacity(0.92), lineWidth: 1).allowsHitTesting(false) }
    }

    func editorTextField(text: Binding<String>, onSubmit: (() -> Void)? = nil, hasError: Bool = false) -> some View {
        TextField("", text: text, onSubmit: onSubmit)
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(theme.editorColors.text)
            .textFieldStyle(PlainTextFieldStyle())
            .padding(.horizontal, 8)
            .frame(height: 26)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangleShape(cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius).fill(theme.editorColors.surface))
            .overlay {
                RoundedRectangleShape(cornerRadius: AdaEngineStyleLayoutSpec.workspaceControlRadius)
                    .stroke(hasError ? .red : theme.editorColors.border.opacity(0.92), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    func axisColor(for label: String) -> Color {
        EditorNumericField.axisColor(label, fallback: theme.editorColors.muted)
    }

    func boolField(text: Binding<String>) -> some View {
        let isOn = text.wrappedValue == "true"
        return Button(action: {
            text.wrappedValue = text.wrappedValue == "true" ? "false" : "true"
        }) {
            HStack(spacing: 8) {
                Text(isOn ? L10n.text("On") : L10n.text("Off"))
                    .font(.system(size: 11))
                    .foregroundColor(isOn ? theme.editorColors.text : theme.editorColors.muted)
                Spacer()
                ZStack(anchor: isOn ? .trailing : .leading) {
                    RoundedRectangleShape(cornerRadius: 8)
                        .fill(isOn ? theme.editorColors.blue : theme.editorColors.border)
                        .frame(width: 30, height: 16)
                    CircleShape()
                        .fill(Color.white)
                        .frame(width: 12, height: 12)
                        .padding(.horizontal, 2)
                        .accessibilityIdentifier("AdaEditor.Inspector.ToggleThumb")
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.surface))
            .overlay { RoundedRectangleShape(cornerRadius: 5).stroke(theme.editorColors.border.opacity(0.92), lineWidth: 1) }
        }
        .buttonStyle(DefaultButtonStyle())
    }

    private func readonlyField(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 11))
            .foregroundColor(theme.editorColors.muted)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangleShape(cornerRadius: 5).fill(theme.editorColors.surfaceElevated))
            .overlay { RoundedRectangleShape(cornerRadius: 5).stroke(theme.editorColors.border.opacity(0.60), lineWidth: 1) }
    }

    private func axisLabels(for kind: EditorComponentFieldKind) -> [String]? {
        switch kind {
        case .vector2:
            return ["X", "Y"]
        case .vector3:
            return ["X", "Y", "Z"]
        case .vector4:
            return ["X", "Y", "Z", "W"]
        default:
            return nil
        }
    }

    private func vectorDisplayValue(from value: String, index: Int) -> String {
        let components =
            value
            .split { $0 == "," || $0 == " " || $0 == "\t" }
            .map { String($0) }
        guard components.indices.contains(index) else {
            return "0"
        }
        return components[index]
    }

    private func gizmoEditor(_ selectedEntity: EditorInspectorSidebarViewModel.SelectedEntity) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if selectedEntity.hasExplicitGizmo {
                HStack {
                    Button(action: { viewModel.toggleGizmoEnabled() }) {
                        Text((selectedEntity.gizmo?.isEnabled ?? false) ? L10n.text("Enabled") : L10n.text("Disabled"))
                            .font(.system(size: 11))
                            .foregroundColor(theme.editorColors.text)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.blue.opacity(0.16)))
                    }
                    Spacer()
                    Button(action: { viewModel.removeComponentRequested(EditorSceneYAMLDocument.editorGizmoComponentName) }) {
                        Text("\u{E872}")
                            .font(AdaEditorMaterialSymbolFont.font(size: 16))
                            .foregroundColor(.red)
                            .frame(width: 24, height: 24)
                    }
                    .accessibilityIdentifier("AdaEditor.Inspector.RemoveGizmo")
                }
                .buttonStyle(DefaultButtonStyle())

                TextField(L10n.text("Name"), text: viewModel.gizmoNameBinding)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(theme.editorColors.text)
                    .textFieldStyle(PlainTextFieldStyle())
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surface))
                    .overlay { RoundedRectangleShape(cornerRadius: 4).stroke(theme.editorColors.border, lineWidth: 1) }

                HStack(spacing: 4) {
                    ForEach(EditorGizmoKind.allCases, id: \.rawValue) { kind in
                        gizmoKindButton(kind, active: selectedEntity.gizmo?.kind == kind)
                    }
                }
            } else {
                Button(action: { viewModel.addGizmo() }) {
                    Text(L10n.text("Add Gizmo"))
                        .font(.system(size: 11))
                        .foregroundColor(theme.editorColors.blue)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.blue.opacity(0.12)))
                }
                .buttonStyle(DefaultButtonStyle())
                .accessibilityIdentifier("AdaEditor.Inspector.AddGizmo")
            }
        }
    }

    private func gizmoKindButton(_ kind: EditorGizmoKind, active: Bool) -> some View {
        Button(action: { viewModel.setGizmoKind(kind) }) {
            Text(kind.rawValue)
                .font(.system(size: 10))
                .foregroundColor(active ? theme.editorColors.text : theme.editorColors.muted)
                .padding(.horizontal, 6)
                .frame(height: 22)
                .background(RoundedRectangleShape(cornerRadius: 4).fill(active ? theme.editorColors.purple.opacity(0.18) : theme.editorColors.surface))
        }
        .buttonStyle(DefaultButtonStyle())
    }

    private func shortComponentName(_ componentName: String) -> String {
        componentName.components(separatedBy: ".").last ?? componentName
    }
}

/// Reflows the existing axis nodes so an edit keeps its field when the panel resizes.
private struct EditorTransformAxesLayout: Layout {
    private let spacing: Float = 5
    // Reserve room for the badge, the text inset, and a signed decimal value.
    private let minimumCellWidth: Float = 80

    func sizeThatFits(_ proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> Size {
        grid(width: proposal.width, count: subviews.count)
            .sizeThatFits(proposal, subviews: subviews, cache: &cache)
    }

    func placeSubviews(in bounds: Rect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        grid(width: bounds.width, count: subviews.count)
            .placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &cache)
    }

    private func grid(width: Float?, count: Int) -> GridLayout {
        var columns = count
        if let width, width.isFinite {
            let fitting = ((width + spacing) / (minimumCellWidth + spacing)).rounded(.down)
            columns = Int(max(1, min(Float(count), fitting)))
        }
        if count == 4, columns == 3 { columns = 2 }
        return GridLayout(columns: columns, horizontalSpacing: spacing, verticalSpacing: spacing)
    }
}

extension EditorInspectorSidebar {
    private func authorButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.tr(title)).font(.system(size: 12)).fixedSize(horizontal: true, vertical: false).padding(.horizontal, 8).frame(minHeight: 29)
        }.buttonStyle(EditorFieldButtonStyle(theme: theme))
            .accessibilityIdentifier("AdaEditor.Author.\(title)")
    }

    @ViewBuilder
    private func authoringTools(_ author: EditorViewModel, viewport: EditorSceneViewportModel, id: String) -> some View {
        if let model = author.workbench.activeSceneDocument?.sceneModel, let entity = model.entities.first(where: { $0.id == id }) {
            if entity.components[EditorBuiltInComponentType.terrain3DSource] != nil || entity.components[EditorTerrainPayload.typeName] != nil {
                inspectorSection("Terrain") {
                    authorButton(viewport.terrainEditing.isEnabled ? "Finish editing" : "Edit Terrain") {
                        if viewport.terrainEditing.isEnabled {
                            viewport.setTerrainEditing(false)
                            if author.usesAuthoringDock { author.showBottomPanel = false }
                        } else {
                            viewport.setMeshEditing(false)
                            viewport.terrainEditing.dockTab = "Sculpt"
                            viewport.terrainEditing.sourceTool = .sculpt
                            author.showTerrainDock(viewport)
                        }
                    }
                    if entity.components[EditorBuiltInComponentType.terrain3DSource] != nil {
                        authorButton("Meshes") {
                            author.showTerrainDock(viewport, vegetation: true)
                        }
                    }
                }
                let brush = viewport.terrainEditing
                if brush.isEnabled, brush.lastTarget == id, brush.dockTab == "Mesh Instancing",
                   let model = brush.sourceManifest?.meshPrototypes.first(where: { $0.id == brush.sourcePrototypeID }) {
                    inspectorSection("Meshes") {
                        HStack(spacing: 10) {
                            EditorTerrainModelCard(path: model.assetPath, folder: brush.sourceAssetFolder, selected: true)
                                .id(brush.sourceAssetFolder?.appendingPathComponent(model.assetPath))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(verbatim: model.assetPath).font(.system(size: 12)).lineLimit(3)
                                EditorEnumField(
                                    cases: ["Paint", "Erase"],
                                    selection: Binding(get: { brush.sourceTool == .eraseMeshes ? "Erase" : "Paint" }, set: { value in
                                        if brush.sourceStroke != nil || brush.meshSculptPointerActive { brush.sourceActions?.cancel?() }
                                        brush.sourceTool = value == "Erase" ? .eraseMeshes : .scatter
                                        viewport.invalidatePreviewFrame()
                                    }),
                                    accessibilityID: "AdaEditor.Author.Brush",
                                    compact: true
                                )
                            }
                        }
                    }
                }
            }
            if let payload = entity.components[String(reflecting: ParticleEmitter3D.self)] {
                inspectorSection("3D Particles") {
                    HStack(spacing: 4) {
                        authorButton("Rain") { author.emitterAction("Rain", id: id) }
                        authorButton("Spray") { author.emitterAction("Spray", id: id) }
                        authorButton("Dust") { author.emitterAction("Dust", id: id) }
                    }
                    HStack(spacing: 4) {
                        authorButton(payload["isPaused"]?.boolValue == true ? "Resume" : "Pause") { author.emitterAction("Pause", id: id) }
                        authorButton("Restart") { author.emitterAction("Restart", id: id) }
                    }
                    authorButton("Key emission") { author.keyEmitter(id) }
                }
            }
            if entity.components[EditorBuiltInComponentType.camera]?["projection"]?.stringValue == "perspective" {
                inspectorSection("Camera clip") {
                    cameraTrack(author, viewport: viewport, model: model, entity: entity)
                }
                if let sequence = author.activeCinematic, sequence.poses.contains(where: { $0.camera == id }) {
                    inspectorSection("Follow") {
                        followPicker(author, viewport: viewport, model: model, entity: entity, orientation: false)
                        if sequence.follows?[id] != nil {
                            followPicker(author, viewport: viewport, model: model, entity: entity, orientation: true)
                        }
                    }
                    if let pose = sequence.poses.first(where: { $0.camera == id && $0.id == author.cinematic.selectedKey }) {
                        inspectorSection("Selected key") {
                            EditorCameraKeyFields(author: author, pose: pose, duration: sequence.duration).id(pose.id)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cameraTrack(_ author: EditorViewModel, viewport: EditorSceneViewportModel, model: EditorSceneModel, entity: EditorSceneEntity) -> some View {
        if let sequence = author.activeCinematic, sequence.poses.contains(where: { $0.camera == entity.id }) {
            EditorEnumField(
                cases: author.cinematics.map(\.id),
                selection: Binding(get: { sequence.id }, set: { value in
                    author.cinematic.stop()
                    author.cinematic.sequenceID = value
                    author.cinematic.selectedKey = nil
                    author.cinematic.time = 0
                    author.cinematic.visibleDuration = nil
                    author.cinematic.origin = 0
                }),
                accessibilityID: "AdaEditor.Author.Clip",
                labels: Dictionary(author.cinematics.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }),
                localizesValues: false
            )
            if let start = sequence.poses.filter({ $0.camera == entity.id }).map(\.time).min(),
               let end = sequence.poses.filter({ $0.camera == entity.id }).map(\.time).max(), end > start {
                clipField("Clip start (s)", value: start, maximum: sequence.duration) { value in
                    author.editCinematic { draft, _ in try draft.retime(camera: entity.id, start: value, length: end - start) }
                }
                clipField("Retime keys (s)", value: end - start, maximum: sequence.duration) { value in
                    author.editCinematic { draft, _ in try draft.retime(camera: entity.id, start: start, length: value) }
                }
            }
            authorButton("Open timeline") { author.openCameraTrack(entity.id) }
            authorButton("Key from view") { author.captureCamera(fromView: true) }.disabled(author.cinematic.preview != nil)
        } else {
            authorButton("Create clip") {
                author.openCameraTrack(entity.id)
                author.insertCinematicPose()
            }
        }
        if let message = author.cinematic.message {
            Text(message).font(.system(size: 12)).foregroundColor(theme.editorColors.danger)
        }
    }

    private func clipField(_ title: String, value: Double, maximum: Double, commit: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(L10n.tr(title)).font(.system(size: 12))
            Spacer()
            EditorNumericField.bound(
                title,
                text: Binding(get: { String(value) }, set: { if let number = Double($0) { commit(number) } }),
                rule: .init(minimum: 0, maximum: maximum),
                height: 26
            )
            .frame(width: 92)
        }
    }

    private func followPicker(
        _ author: EditorViewModel,
        viewport: EditorSceneViewportModel,
        model: EditorSceneModel,
        entity: EditorSceneEntity,
        orientation: Bool
    ) -> some View {
        let choices = model.entities.filter { $0.id != entity.id && $0.enabled }
        let follow = author.activeCinematic?.follows?[entity.id]
        let current = orientation ? follow?.orientation : follow?.target
        let title = orientation ? "Orientation" : "Follow position"
        var labels = Dictionary(choices.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        if let current, labels[current] == nil { labels[current] = L10n.tr("Missing target") }
        labels[""] = L10n.tr(orientation ? "World" : "No constraint")
        return VStack(alignment: .leading, spacing: 4) {
            Text(L10n.tr(title)).font(.system(size: 12))
            EditorEnumField(
                cases: [""] + choices.map(\.id),
                selection: Binding(get: { current ?? "" }, set: { value in
                    author.editCinematic { draft, _ in
                        var next = follow
                        if orientation {
                            next?.orientation = value.isEmpty ? nil : value
                        } else {
                            next = value.isEmpty ? nil : .init(target: value, orientation: follow == nil ? value : follow?.orientation)
                        }
                        try draft.rebind(entity.id, parent: entity.parent, to: next, sample: viewport.authoredMatrix)
                    }
                }),
                accessibilityID: "AdaEditor.Author.\(title)",
                labels: labels,
                localizesValues: false
            )
            .disabled(orientation && follow == nil)
        }
    }
}

private struct EditorCameraKeyFields: View {
    typealias Pose = EditorCinematicSequence.Pose
    let author: EditorViewModel
    let pose: Pose
    let duration: Double
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.tr("Key Time"))
                Spacer()
                number("Key Time", String(pose.time), rule: .init(minimum: 0, maximum: duration)) { key, text in
                    if let value = Double(text) { key.time = value }
                }.frame(width: 108)
            }
            HStack {
                Text(L10n.tr("Interpolation"))
                Spacer()
                EditorEnumField(
                    cases: EditorCinematicSequence.Interpolation.allCases.map(\.rawValue),
                    selection: Binding(get: { pose.interpolation?.rawValue ?? "linear" }, set: { value in
                        update { $0.interpolation = .init(rawValue: value) }
                    }),
                    accessibilityID: "AdaEditor.Cinematic.Interpolation",
                    labels: ["linear": "Linear", "smooth": "Smooth", "hold": "Hold"]
                )
                .frame(width: 128)
            }
            axes(rotation: false)
            axes(rotation: true)
            HStack {
                Text(L10n.tr("Field of view"))
                Spacer()
                number("Field of view", pose.fieldOfView.map { String($0) } ?? "", rule: .init(minimum: 1, maximum: 179, acceptsEmpty: true)) { key, text in
                    key.fieldOfView = Float(text)
                }.frame(width: 108)
            }
            Button(action: {
                author.editCinematic { draft, _ in draft.poses.removeAll { $0.id == pose.id } }
                if author.cinematic.message == nil { author.cinematic.selectedKey = nil }
            }) {
                Text(L10n.tr("Delete Key")).frame(height: 27).frame(maxWidth: .infinity)
            }.buttonStyle(EditorFieldButtonStyle(theme: theme))
        }.font(.system(size: 12))
    }

    private func axes(rotation: Bool) -> some View {
        let title = rotation ? "Rotation (°)" : "Position"
        let values = components(pose, rotation)
        return VStack(alignment: .leading, spacing: 4) {
            Text(L10n.tr(title)).foregroundColor(theme.editorColors.muted)
            HStack(spacing: 4) {
                ForEach(Array(values.indices), id: \.self) { i in
                    number(title, String(values[i]), axis: ["X", "Y", "Z"][i]) { key, text in
                        guard let value = Float(text), value.isFinite else {
                            return
                        }
                        var current = components(key, rotation)
                        guard current.indices.contains(i) else {
                            return
                        }
                        current[i] = value
                        let vector = Vector3(current[0], current[1], current[2])
                        if rotation {
                            key.rotation = Quat.euler(vector * (Float.pi / 180))
                        } else {
                            key.position = vector
                        }
                    }
                }
            }
        }
    }

    private func components(_ key: Pose, _ rotation: Bool) -> [Float] {
        let q = key.rotation
        return rotation ? EditorAnimationTimelineModel.eulerDegrees([q.x, q.y, q.z, q.w]) : [key.position.x, key.position.y, key.position.z]
    }

    private func number(
        _ title: String,
        _ text: String,
        axis: String? = nil,
        rule: EditorNumericField.Rule = .init(),
        change: @escaping (inout Pose, String) -> Void
    ) -> some View {
        EditorNumericField.bound(
            title,
            text: Binding(get: { text }, set: { value in update { change(&$0, value) } }),
            axis: axis,
            rule: rule,
            context: { pose.id },
            height: 26
        )
    }

    private func update(_ change: (inout Pose) -> Void) {
        author.editCinematic { sequence, _ in
            guard let index = sequence.poses.firstIndex(where: { $0.id == pose.id }) else { throw EditorCinematicSequence.Failure.staleRevision }
            change(&sequence.poses[index])
        }
    }
}
