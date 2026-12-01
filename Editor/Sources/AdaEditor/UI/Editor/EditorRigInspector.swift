@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

struct EditorRigInspector: View {
    let workspace: EditorAnimationAssetWorkspace
    @Environment(\.theme) private var theme
    @State private var joint = ""
    @State private var showsBones = false
    @State private var showsExcluded = false
    @State private var sceneModel = ""
    @State private var sceneRevision = ""
    @State private var markerBindings: [String: AnimationRigSceneBinding] = [:]
    @State private var rotationPreview: RotationPreview?

    private struct RotationPreview {
        let group: String
        let rotation: Quat
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let document = workspace.rigDocument {
                heading("Full Body IK")
                picker("Root Bone", values: boneIDs, selected: document.value.solver.root, labels: boneLabels) { value in
                    try workspace.updateRig { $0.solver.root = value }
                }
                picker(
                    "Root Mode",
                    values: AnimationRigGraph.RootMode.allCases.map(\.rawValue),
                    selected: document.value.solver.rootMode.rawValue,
                    labels: ["movable": L10n.tr("Movable"), "fixed": L10n.tr("Fixed to Input")]
                ) { value in if let mode = AnimationRigGraph.RootMode(rawValue: value) { try workspace.updateRig { $0.solver.rootMode = mode } } }
                forSelectedControl(document)
                goalList(document)
                button("Bone Settings", selected: showsBones) { showsBones.toggle() }
                if showsBones { boneSettings(document) }
                button("Excluded Bones", selected: showsExcluded) { showsExcluded.toggle() }
                if showsExcluded { excluded(document) }
                solverSettings(document)
                sceneBindings(document)
            } else {
                Text(L10n.tr("Create or open a rig in the Rig Graph.")).font(.system(size: 11))
            }
        }
        .onDisappear { workspace.rigSceneMarkers = [:] }
        .accessibilityIdentifier("AdaEditor.Rig.Inspector")
    }

    @ViewBuilder private func forSelectedControl(_ document: EditorAnimationRigDocument) -> some View {
        if let id = workspace.selectedRigControl, let control = document.value.controls.first(where: { $0.id == id }) {
            heading("Rig Control")
            EditorRigField(title: "Name", value: control.name) { name in try updateControl(id) { $0.name = name } }
            picker(
                "Handle Shape",
                values: AnimationRigGraph.Shape.allCases.map(\.rawValue),
                selected: control.shape.rawValue,
                labels: ["ring": L10n.tr("Ring"), "box": L10n.tr("Box"), "diamond": L10n.tr("Diamond")]
            ) { value in if let shape = AnimationRigGraph.Shape(rawValue: value) { try updateControl(id) { $0.shape = shape } } }
            if let marker = workspace.rigSceneMarkers[id] {
                Text(L10n.tr("Scene Marker") + " " + marker.entity).font(.system(size: 11))
                Text(L10n.tr("Clear the scene marker or edit it in the scene."))
                    .font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
            } else if let value = workspace.selectedRigTarget {
                heading("Target Position")
                vector(value.position, title: "Target Position", preview: { axis, component in
                    var target = value
                    if let component { target.position[axis] = component }
                    try workspace.previewRigTarget(component == nil ? nil : target, id: id)
                }) { axis, component in
                    var next = workspace.selectedRigTarget ?? value
                    next.position[axis] = component
                    try workspace.commitRigTarget(next, id: id, channel: .position)
                }
                heading("Target Rotation (XYZW)")
                rotation(value.rotation, control: id, title: "Target Rotation (XYZW)", preview: { rotation in
                    let target = rotation.map { AnimationRigGraph.Target(position: value.position, rotation: $0) }
                    try workspace.previewRigTarget(target, id: id)
                }) { rotation in
                    try workspace.commitRigTarget(.init(position: value.position, rotation: rotation), id: id, channel: .rotation)
                }
            }
            let effector = document.value.solver.effectors.first { $0.control == id }
            picker("Driven Bone", values: [""] + boneIDs, selected: effector?.bone ?? "", labels: boneLabels) { bone in
                try workspace.updateRig { graph in
                    graph.solver.effectors.removeAll { $0.control == id }
                    if !bone.isEmpty {
                        var next = effector ?? .init(control: id, bone: bone)
                        next.bone = bone
                        graph.solver.effectors.append(next)
                    }
                }
            }
            if let effector {
                Toggle(
                    L10n.tr("Pin Target"),
                    isOn: Binding(get: { effector.pinned }, set: { value in workspace.timeline.perform { try updateEffector(id) { $0.pinned = value } } })
                )
                number("Position Weight", effector.positionWeight, rule: .init(minimum: 0, maximum: 1), preview: { value in
                    try previewEffector(id, value.map { weight in { $0.positionWeight = weight } })
                    return value
                }) { value in try updateEffector(id) { $0.positionWeight = value } }
                number("Rotation Weight", effector.rotationWeight, rule: .init(minimum: 0, maximum: 1), preview: { value in
                    try previewEffector(id, value.map { weight in { $0.rotationWeight = weight } })
                    return value
                }) { value in try updateEffector(id) { $0.rotationWeight = value } }
                heading("Bone-local Contact Offset")
                vector(effector.offset.position, title: "Bone-local Contact Offset", preview: { axis, value in
                    try previewEffector(id, value.map { offset in { $0.offset.position[axis] = offset } })
                }) { axis, value in try updateEffector(id) { $0.offset.position[axis] = value } }
                heading("Contact Rotation (XYZW)")
                rotation(effector.offset.rotation, control: id, title: "Contact Rotation (XYZW)", preview: { value in
                    try previewEffector(id, value.map { rotation in { $0.offset.rotation = rotation } })
                }) { value in try updateEffector(id) { $0.offset.rotation = value } }
            }
            button("Remove Control") { try workspace.removeRigControl(id) }
        }
    }

    private func goalList(_ document: EditorAnimationRigDocument) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            heading("IK Goals")
            if !workspace.preview.ignoredAdditiveRigClips.isEmpty {
                Text(L10n.tr("Additive layers skip rig control keys. Use a blend to animate these controls."))
                    .font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
            }
            ForEach(document.value.solver.effectors, id: \.control) { effector in
                let name = document.value.controls.first { $0.id == effector.control }?.name ?? effector.control
                let status = workspace.preview.rigDiagnostics.first { $0.id == effector.control }
                Button {
                    workspace.selectedRigControl = effector.control
                } label: {
                    HStack(spacing: 5) {
                        if effector.pinned { Text("\u{E897}").font(AdaEditorMaterialSymbolFont.font(size: 13)) }
                        Text(verbatim: name).font(.system(size: 11)).lineLimit(1)
                        Spacer(minLength: 0)
                        if let status { Text(L10n.tr(status.status.rawValue)).font(.system(size: 10)).foregroundColor(theme.editorColors.muted) }
                    }
                }.buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors, selected: workspace.selectedRigControl == effector.control))
                if let status, let error = status.positionError, status.status != .solved {
                    Text(L10n.text("Reach error: \(String(format: "%.4f", error))")).font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
                }
                if let status, let error = status.rotationError, status.status != .solved {
                    let degrees = String(format: "%.2f", error * (180 / .pi))
                    Text(L10n.tr("Angle Error") + " " + degrees + "°").font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
                }
                if let detail = status?.detail { Text(verbatim: detail).font(.system(size: 10)).foregroundColor(theme.editorColors.muted) }
            }
        }
    }

    @ViewBuilder private func boneSettings(_ document: EditorAnimationRigDocument) -> some View {
        bonePicker()
        if !joint.isEmpty {
            let setting = document.value.solver.bones.first { $0.bone == joint } ?? .init(bone: joint)
                number("Rotation Stiffness", setting.stiffness, rule: .init(minimum: 0, maximum: 1)) { value in
                    try updateBone { $0.stiffness = value }
                }
            Toggle(
                L10n.tr("Use Preferred Bend"),
                isOn: Binding(
                    get: { setting.preferredBend != nil },
                    set: { flag in workspace.timeline.perform { try updateBone { $0.preferredBend = flag ? .zero : nil } } }
                )
            )
            if let bend = setting.preferredBend {
                heading("Preferred Bend (degrees)")
                    vector(bend * (180 / .pi), title: "Preferred Bend (degrees)") { axis, value in
                    try updateBone {
                        var bend = $0.preferredBend ?? .zero
                        bend[axis] = value * .pi / 180
                        $0.preferredBend = bend
                    }
                    }
            }
            axisLimit("X", value: setting.x, axis: \.x)
            axisLimit("Y", value: setting.y, axis: \.y)
            axisLimit("Z", value: setting.z, axis: \.z)
        }
    }

    @ViewBuilder private func excluded(_ document: EditorAnimationRigDocument) -> some View {
        bonePicker()
        if !joint.isEmpty {
            let contains = document.value.solver.excluded.contains(joint)
            Toggle(
                L10n.tr("Exclude this Bone"),
                isOn: Binding(
                    get: { contains },
                    set: { excluded in
                        workspace.timeline.perform {
                            try workspace.updateRig { graph in
                                if excluded { graph.solver.excluded.append(joint) } else { graph.solver.excluded.removeAll { $0 == joint } }
                            }
                        }
                    }
                )
            )
        }
    }

    private func solverSettings(_ document: EditorAnimationRigDocument) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            heading("Solver Settings")
            numericField("Iterations", value: String(document.value.solver.iterations), rule: .init(kind: .integer, minimum: 1, maximum: 64)) { value in
                guard let integer = Int(value) else { throw AnimationRigGraphError.invalidSolver }
                try workspace.updateRig { $0.solver.iterations = integer }
            }
            number("Position Tolerance", document.value.solver.positionTolerance ?? 0, rule: .init(minimum: 0, step: 0.001)) { value in
                try workspace.updateRig { $0.solver.positionTolerance = value == 0 ? nil : value }
            }
            number("Angle Tolerance (degrees)", document.value.solver.rotationTolerance * (180 / .pi), rule: .init(maximum: 180, step: 0.1)) { value in
                try workspace.updateRig { $0.solver.rotationTolerance = value * .pi / 180 }
            }
        }
    }

    @ViewBuilder private func sceneBindings(_ document: EditorAnimationRigDocument) -> some View {
        let choices = sceneModels
        if !choices.isEmpty {
            heading("Scene Target Bindings")
            picker(
                "Scene Model",
                values: [""] + choices.map(\.id),
                selected: sceneModel,
                labels: Dictionary(uniqueKeysWithValues: choices.map { ($0.id, $0.label) })
            ) { id in
                sceneModel = id
                loadSceneBindings(choices.first { $0.id == id })
            }
            if let choice = choices.first(where: { $0.id == sceneModel }) {
                let stale = sceneRevision != choice.revision
                if stale {
                    Text(L10n.tr("Scene changed. Reload bindings before applying."))
                        .font(.system(size: 11)).foregroundColor(theme.editorColors.blue)
                    button("Reload Scene Bindings") { loadSceneBindings(choice) }
                }
                if let id = workspace.selectedRigControl {
                    let sceneEntities = choice.scene.sceneModel?.entities ?? []
                    let byID = Dictionary(uniqueKeysWithValues: sceneEntities.map { ($0.id, $0) })
                    let entities = sceneEntities.filter {
                        EditorAnimationAuthoringService.rigMarkerAncestry($0.id, owner: choice.entity, entities: byID) != nil
                    }
                    picker(
                        "Scene Marker",
                        values: [""] + entities.map(\.id),
                        selected: markerBindings[id]?.entity ?? "",
                        labels: Dictionary(uniqueKeysWithValues: entities.map { ($0.id, $0.name) })
                    ) { marker in markerBindings[id] = marker.isEmpty ? nil : .init(entity: marker, offset: markerBindings[id]?.offset ?? .init()) }
                    if let binding = markerBindings[id] {
                        Text(L10n.tr("Marker offsets use local space. Asset preview uses model-space points."))
                            .font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
                        vector(binding.offset.position, title: "Marker Offset") { axis, value in markerBindings[id]?.offset.position[axis] = value }
                        heading("Marker Rotation (XYZW)")
                        rotation(binding.offset.rotation, control: id, title: "Marker Rotation (XYZW)") { value in markerBindings[id]?.offset.rotation = value }
                    }
                }
                button("Bind Rig to Scene") {
                    guard let service = workspace.service, let workbench = workspace.workbench else {
                        return
                    }
                    let library = workspace.library
                    let request = AnimationAuthoringRequest(
                        action: .rigBind,
                        path: document.relativePath,
                        expectedRevision: document.revision,
                        clipID: library.flatMap { $0.selectedClipID ?? $0.library.clips.first?.id },
                        scenePath: choice.scene.relativePath,
                        entityID: choice.entity,
                        sceneRevision: sceneRevision,
                        rigBindings: markerBindings,
                        rigLibraryPath: library?.relativePath,
                        rigLibraryRevision: library?.revision
                    )
                    workspace.run {
                        _ = try await service.execute(request, workbench: workbench)
                        if sceneModel == choice.id {
                            loadSceneBindings(sceneModels.first { $0.id == choice.id })
                        }
                    }
                }.disabled(stale || document.isDirty || workspace.rigWireDraft != nil || workspace.library?.isDirty == true)
            }
        }
    }

    private func loadSceneBindings(_ choice: SceneChoice?) {
        markerBindings = choice?.bindings ?? [:]
        workspace.rigSceneMarkers = markerBindings
        sceneRevision = choice?.revision ?? ""
    }

    private struct SceneChoice {
        let id: String
        let label: String
        let scene: EditorSceneDocument
        let entity: String
        let bindings: [String: AnimationRigSceneBinding]
        var revision: String { EditorAgentSceneToolService.revision(for: scene.content) }
    }

    private var sceneModels: [SceneChoice] {
        (workspace.workbench?.openDocuments ?? []).flatMap { value -> [SceneChoice] in
            guard case .scene(let scene) = value else {
                return []
            }
            return (scene.sceneModel?.entities ?? []).compactMap { entity in
                guard let component = entity.components[EditorBuiltInComponentType.model3DSource] else {
                    return nil
                }
                let bindings =
                    component["rigBindings"].flatMap { try? JSONDecoder().decode([String: AnimationRigSceneBinding].self, from: JSONEncoder().encode($0)) }
                    ?? [:]
                return .init(id: "\(scene.id):\(entity.id)", label: "\(scene.title) / \(entity.name)", scene: scene, entity: entity.id, bindings: bindings)
            }
        }
    }

    private var boneIDs: [String] { workspace.rigDocument?.value.binding.nodes.filter { $0.restTranslation != nil }.map(\.id) ?? [] }
    private var boneLabels: [String: String] {
        Dictionary(uniqueKeysWithValues: (workspace.rigDocument?.value.binding.nodes ?? []).map { ($0.id, $0.name ?? $0.id) })
    }

    private func bonePicker() -> some View { picker("Bone", values: [""] + boneIDs, selected: joint, labels: boneLabels) { joint = $0 } }

    private func axisLimit(
        _ name: String,
        value: AnimationRigGraph.BoneSetting.Limit,
        axis: WritableKeyPath<AnimationRigGraph.BoneSetting, AnimationRigGraph.BoneSetting.Limit>
    ) -> some View {
        let mode: String
        switch value {
        case .free: mode = "Free"
        case .locked: mode = "Locked"
        case .limited: mode = "Limited"
        }
        return VStack(alignment: .leading, spacing: 3) {
            picker(name, values: ["Free", "Locked", "Limited"], selected: mode) { choice in
                try updateBone { setting in
                    switch choice {
                    case "Locked": setting[keyPath: axis] = .locked(0)
                    case "Limited": setting[keyPath: axis] = .limited(minimum: -.pi / 2, maximum: .pi / 2)
                    default: setting[keyPath: axis] = .free
                    }
                }
            }
            switch value {
            case .free: EmptyView()
            case .locked(let angle):
                number("Fixed Angle (degrees)", angle * 180 / .pi) { value in try updateBone { $0[keyPath: axis] = .locked(value * .pi / 180) } }
            case let .limited(minimum, maximum):
                HStack(spacing: 3) {
                    number("Minimum", minimum * 180 / .pi) { value in
                        try updateBone { $0[keyPath: axis] = .limited(minimum: value * .pi / 180, maximum: maximum) }
                    }
                    number("Maximum", maximum * 180 / .pi) { value in
                        try updateBone { $0[keyPath: axis] = .limited(minimum: minimum, maximum: value * .pi / 180) }
                    }
                }
            }
        }
    }

    private func updateControl(_ id: String, _ update: (inout AnimationRigGraph.Control) -> Void) throws {
        try workspace.updateRig { graph in if let index = graph.controls.firstIndex(where: { $0.id == id }) { update(&graph.controls[index]) } }
    }

    private func updateEffector(_ id: String, _ update: (inout AnimationRigGraph.Effector) -> Void) throws {
        try workspace.updateRig { graph in
            if let index = graph.solver.effectors.firstIndex(where: { $0.control == id }) { update(&graph.solver.effectors[index]) }
        }
    }

    private func previewEffector(_ id: String, _ update: ((inout AnimationRigGraph.Effector) -> Void)?) throws {
        try workspace.previewRigFields(update.map { apply in
            { graph in
                if let index = graph.solver.effectors.firstIndex(where: { $0.control == id }) {
                    apply(&graph.solver.effectors[index])
                }
            }
        })
    }

    private func updateBone(_ update: (inout AnimationRigGraph.BoneSetting) -> Void) throws {
        try workspace.updateRig { graph in
            let index = graph.solver.bones.firstIndex { $0.bone == joint } ?? graph.solver.bones.endIndex
            if index == graph.solver.bones.endIndex { graph.solver.bones.append(.init(bone: joint)) }
            update(&graph.solver.bones[index])
        }
    }

    private func rotation(
        _ value: Quat,
        control id: String,
        title: String,
        preview: ((Quat?) throws -> Void)? = nil,
        set: @escaping (Quat) throws -> Void
    ) -> some View {
        let components = [value.x, value.y, value.z, value.w]
        let names = ["X", "Y", "Z", "W"]
        let shown = rotationPreview.flatMap { $0.group == title ? $0.rotation : nil }
        func candidate(_ component: Float, axis: Int) throws -> Quat {
            var parts = components
            parts[axis] = component
            let rotation = Quat(x: parts[0], y: parts[1], z: parts[2], w: parts[3])
            guard rotation.squaredLength.isFinite, rotation.squaredLength > 1e-8 else { throw AnimationRigGraphError.invalidControl(id) }
            return rotation.normalized
        }
        return HStack(spacing: 3) {
            ForEach(Array(names.indices), id: \.self) { axis in
                number(title, components[axis], axis: names[axis], displayOverride: shown.map { [$0.x, $0.y, $0.z, $0.w][axis] }, preview: { component in
                    let rotation = try component.map { try candidate($0, axis: axis) }
                    try preview?(rotation)
                    rotationPreview = rotation.map { RotationPreview(group: title, rotation: $0) }
                    return rotation.map { [$0.x, $0.y, $0.z, $0.w][axis] }
                }) { component in
                    try set(candidate(component, axis: axis))
                }
            }
        }
    }

    private func vector(
        _ value: Vector3,
        title: String,
        preview: ((Int, Float?) throws -> Void)? = nil,
        set: @escaping (Int, Float) throws -> Void
    ) -> some View {
        let names = ["X", "Y", "Z"]
        return HStack(spacing: 3) {
            ForEach(Array(names.indices), id: \.self) { axis in
                number(title, value[axis], axis: names[axis], preview: { component in
                    try preview?(axis, component)
                    return component
                }) { try set(axis, $0) }
            }
        }
    }

    private func number(
        _ name: String,
        _ value: Float,
        axis: String? = nil,
        displayOverride: Float? = nil,
        rule: EditorNumericField.Rule = .init(),
        preview: ((Float?) throws -> Float?)? = nil,
        save: @escaping (Float) throws -> Void
    ) -> some View {
        numericField(name, value: String(value), axis: axis, displayOverride: displayOverride.map { String($0) }, rule: rule, preview: preview.map { apply in
            { candidate in
                let parsed = candidate.flatMap { Float($0) }
                guard candidate == nil || parsed?.isFinite == true else { throw AnimationRigGraphError.invalidSolver }
                return try apply(parsed).map { String($0) }
            }
        }) { text in
            guard let value = Float(text), value.isFinite else { throw AnimationRigGraphError.invalidSolver }
            try save(value)
        }
    }

    private func numericField(
        _ name: String,
        value: String,
        axis: String? = nil,
        displayOverride: String? = nil,
        rule: EditorNumericField.Rule,
        preview: ((String?) throws -> String?)? = nil,
        save: @escaping (String) throws -> Void
    ) -> some View {
        let revision = numericRevision
        return EditorNumericField(
            title: name,
            value: value,
            axis: axis,
            displayOverride: displayOverride,
            rule: rule,
            revision: revision,
            identity: numericIdentity,
            isCurrent: { numericRevision == revision },
            preview: preview,
            commit: save
        )
        .accessibilityIdentifier("AdaEditor.Rig.Number.\(name)\(axis.map { "." + $0 } ?? "")")
        .disabled(workspace.rigDocument?.isReadOnly == true)
    }

    private var numericRevision: String {
        let document = workspace.rigDocument?.revision ?? ""
        let library = workspace.library?.revision ?? ""
        let clip = workspace.timeline.clip?.id ?? ""
        let time = workspace.mode == .rigKeys ? String(workspace.timeline.time) : ""
        return "\(numericIdentity)|\(document)|\(library)|\(clip)|\(time)"
    }

    private var numericIdentity: String {
        let document = workspace.rigDocument.map { String(describing: ObjectIdentifier($0)) } ?? ""
        return "\(document)|\(workspace.selectedRigControl ?? "")|\(joint)|\(sceneModel)"
    }

    private func picker(_ title: String, values: [String], selected: String, labels: [String: String] = [:], set: @escaping (String) throws -> Void)
        -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.tr(title)).font(.system(size: 11))
            EditorEnumField(
                cases: values,
                selection: Binding(get: { selected }, set: { value in workspace.timeline.perform { try set(value) } }),
                accessibilityID: "AdaEditor.Rig.\(title)",
                labels: labels.merging(["": L10n.tr("None")]) { existing, _ in existing },
                localizesValues: labels.isEmpty
            ).frame(height: 29)
        }
    }

    private func heading(_ title: String) -> some View { Text(L10n.tr(title)).font(.system(size: 12, weight: .semibold)) }

    private func button(_ title: String, selected: Bool = false, _ action: @escaping () throws -> Void) -> some View {
        Button {
            workspace.timeline.perform(action)
        } label: {
            Text(L10n.tr(title)).font(.system(size: 11))
        }.buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors, selected: selected))
    }
}

private struct EditorRigField: View {
    let title: String
    let value: String
    let save: (String) throws -> Void
    @State private var draft = ""
    @State private var error: String?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.tr(title)).font(.system(size: 10))
            TextField(L10n.tr(title), text: $draft, onSubmit: {
                do {
                    try save(draft)
                    error = nil
                } catch { self.error = error.localizedDescription }
            }).textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors)).frame(height: 28)
            if let error { Text(error).font(.system(size: 10)).foregroundColor(.red) }
        }.onAppear { draft = value }.onChange(of: value) { _, value in
            draft = value
            error = nil
        }
    }
}
