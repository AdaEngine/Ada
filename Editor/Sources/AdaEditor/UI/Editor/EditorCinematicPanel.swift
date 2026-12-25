@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

struct EditorCinematicPanel: View {
    let viewModel: EditorViewModel
    @Environment(\.theme) private var theme
    @State private var cueKind = "sound"
    @State private var expanded = false
    @State private var clipName = ""

    private var state: EditorCinematicViewModel { viewModel.cinematic }
    private var job: EditorMovieMakerModel { viewModel.movieMaker }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let document = viewModel.workbench.activeSceneDocument, let sequence = viewModel.activeCinematic,
               sequence.duration.isFinite, sequence.duration > 0 {
                transport(document, sequence)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 1) {
                        if expanded {
                            tools(document: document, sequence: sequence)
                            authoringTools(sequence).frame(height: 34)
                        }
                        if let key = state.selectedKey, keyTime(key, in: sequence) != nil,
                           showInlineEditor(key, sequence, document) {
                            keyInspector(sequence, id: key).id(key).frame(height: 35)
                        }
                        timeline(sequence, document: document)
                    }.padding(.horizontal, 6)
                }
                .frame(minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            } else if viewModel.activeCinematic != nil {
                Text(L10n.tr("Check the sequence duration, key times and camera values.")).foregroundColor(theme.editorColors.danger).padding(10)
            } else {
                header
                Text(L10n.tr("Open a scene and create a sequence to add camera keys."))
                    .font(.system(size: 13)).foregroundColor(theme.editorColors.muted).padding(10)
                Spacer()
            }
            if job.isBusy || job.jobID != nil { status }
            if let message = state.message {
                Text(message).font(.system(size: 12)).foregroundColor(theme.editorColors.danger).padding(6)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .foregroundColor(theme.editorColors.text)
        .accessibilityIdentifier("AdaEditor.Cinematic.Panel")
        .onDisappear { state.stop() }
    }

    private func showInlineEditor(_ key: String, _ sequence: EditorCinematicSequence, _ document: EditorSceneDocument) -> Bool {
        guard let pose = sequence.poses.first(where: { $0.id == key }) else { return true }
        let scene = document.sceneModel
        let selected = scene?.entities.first { $0.id == scene?.editor?.selectedEntity }
        guard selected?.components[EditorBuiltInComponentType.camera] != nil else { return true }
        return selected?.id == pose.camera && !viewModel.showRightPanel
    }

    private var header: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 465
            HStack(spacing: 8) {
                if !compact { Text(L10n.tr("Animation")).font(.system(size: 14, weight: .semibold)).fixedSize(horizontal: true, vertical: false) }
                if let sequence = viewModel.activeCinematic {
                    EditorEnumField(
                        cases: viewModel.cinematics.map(\.id),
                        selection: Binding(get: { sequence.id }, set: select),
                        accessibilityID: "AdaEditor.Cinematic.Sequence",
                        labels: Dictionary(viewModel.cinematics.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }),
                        localizesValues: false
                    ).frame(minWidth: 55, maxWidth: compact ? 155 : 180)
                }
                icon("New Sequence", "\u{E145}", action: create)
                icon("Scene Keyframes", "\u{E71C}") { state.isOpen = false }
                Spacer()
                Button(L10n.tr("Render"), action: render).buttonStyle(EditorCinematicRenderButtonStyle(theme: theme))
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(!viewModel.canStartMovie || viewModel.activeCinematic == nil)
                    .accessibilityIdentifier("AdaEditor.Cinematic.Render")
            }
            .padding(.horizontal, 8).frame(width: geometry.size.width, height: 40)
        }
        .frame(height: 40).background(theme.editorColors.surface)
    }

    private func tools(document: EditorSceneDocument, sequence: EditorCinematicSequence) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                icon("Go to Start", "\u{E045}") { state.scrub(documentID: document.id, sequence: sequence, time: 0) }
                action("Key from view") { viewModel.captureCamera(fromView: true) }.disabled(state.preview != nil)
                icon("Add Camera Pose", "\u{E145}", action: viewModel.insertCinematicPose)
                icon("Add Camera Cut", "\u{E02C}", action: viewModel.insertCinematicCut)
            }.padding(2).background { RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.background) }
                .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
            Spacer()
            EditorEnumField(
                cases: ["draft", "final"],
                selection: Binding(get: { state.preset.rawValue }, set: { if let preset = EditorMovieProfiles.Preset(rawValue: $0) { state.preset = preset } }),
                accessibilityID: "AdaEditor.Cinematic.Profile",
                labels: ["draft": "Draft", "final": "Final"]
            )
                .frame(width: 92)
            icon("Movie Settings", "\u{E8B8}") { viewModel.presentSettings(.project, page: EditorSettingsPage.movieMaker) }
        }
    }

    private func timeLabel(_ time: Double, precise: Bool = false) -> String {
        let value = String(format: precise ? "%.3f" : "%.2f", time)
        return EditorLocalization.shared.language == .russian ? value.replacingOccurrences(of: ".", with: ",") : value
    }

    private func secondsLabel(_ time: Double, precise: Bool = false) -> String {
        timeLabel(time, precise: precise) + (EditorLocalization.shared.language == .russian ? " с" : " s")
    }

    private func transport(_ document: EditorSceneDocument, _ sequence: EditorCinematicSequence) -> some View {
        GeometryReader { area in
            let compact = area.size.width < 815
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    EditorEnumField(cases: viewModel.cinematics.map(\.id), selection: Binding(get: { sequence.id }, set: select),
                        accessibilityID: "AdaEditor.Cinematic.Sequence",
                        labels: Dictionary(viewModel.cinematics.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }),
                        localizesValues: false, compact: true).frame(width: compact ? 95 : 128)
                    if !compact {
                        icon("Go to Start", "\u{E045}") { state.scrub(documentID: document.id, sequence: sequence, time: 0) }
                    }
                    icon("Previous frame", "\u{E5CB}") { viewModel.stepFrame(-1) }
                    icon(state.isPlaying ? "Pause" : "Preview", state.isPlaying ? "\u{E034}" : "\u{E037}", selected: state.isPlaying) {
                        if state.isPlaying { state.scrub(documentID: document.id, sequence: sequence, time: state.time) }
                        else { state.play(documentID: document.id, sequence: sequence) }
                    }
                    icon("Next frame", "\u{E5CC}") { viewModel.stepFrame(1) }
                    icon("Stop", "\u{E047}", action: state.stop)
                    EditorNumericField.bound("Playhead", text: Binding(get: { String(state.time) }, set: { text in
                        if let time = Double(text) { state.scrub(documentID: document.id, sequence: sequence, time: time) }
                    }), rule: .init(minimum: 0, maximum: sequence.duration, step: 1 / 30), height: 26)
                        .frame(width: 74).accessibilityIdentifier("AdaEditor.Cinematic.Playhead")
                    if !compact {
                        Text(verbatim: "/ " + secondsLabel(sequence.duration)).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                        action("Key from view") { viewModel.captureCamera(fromView: true) }.disabled(state.preview != nil)
                    }
                    icon("Zoom out", "\u{E900}") { state.zoom(2, duration: sequence.duration) }
                    icon("Zoom in", "\u{E8FF}") { state.zoom(0.5, duration: sequence.duration) }
                    icon("More", "\u{E5D3}", selected: expanded) { expanded.toggle() }
                    Button(L10n.tr("Render"), action: render).buttonStyle(EditorCinematicRenderButtonStyle(theme: theme))
                        .fixedSize(horizontal: true, vertical: false).disabled(!viewModel.canStartMovie)
                        .accessibilityIdentifier("AdaEditor.Cinematic.Render")
                }.padding(.horizontal, 8)
            }
        }.frame(height: 40).background(theme.editorColors.surface)
    }

}

extension EditorCinematicPanel {
    private func timeline(_ sequence: EditorCinematicSequence, document: EditorSceneDocument) -> some View {
        let range = state.window(sequence.duration)
        let poses = viewModel.cameraKeys(in: sequence).map { (id: $0.id, time: $0.time) }
        let name = document.sceneModel?.entities.first { $0.id == document.sceneModel?.editor?.selectedEntity && $0.components[EditorBuiltInComponentType.camera] != nil }?.name
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 0) {
                Text(L10n.tr("Time")).frame(width: 144, alignment: .leading)
                GeometryReader { geo in
                    let width = max(1, geo.size.width - 20)
                    ZStack(anchor: .topLeading) {
                        RectangleShape().fill(theme.editorColors.surfaceElevated)
                        ForEach(ticks(range, width), id: \.self) { time in
                            Text(verbatim: timeLabel(time, precise: range.upperBound - range.lowerBound < 1))
                                .font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
                                .offset(x: 13 + position(time, range, width), y: 3)
                        }
                        grid(range, width)
                    }
                    .mask(RectangleShape())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        let fraction = Double(min(1, max(0, (value.location.x - 10) / width)))
                        state.scrub(documentID: document.id, sequence: sequence, time: range.lowerBound + fraction * (range.upperBound - range.lowerBound))
                    })
                }
            }.frame(height: 21)
            shots(sequence, document, range)
            lane(name ?? L10n.tr("Camera Poses"), keys: poses, range: range, camera: true)
            lane(L10n.tr("Position"), keys: poses, range: range, indent: true)
            lane(L10n.tr("Rotation"), keys: poses, range: range, indent: true)
            lane(L10n.tr("3D Particles"), keys: (sequence.emissions ?? []).map { ($0.id, $0.time) }, range: range)
            lane(L10n.tr("Actions"), keys: sequence.cues.filter { $0.kind != .sound }.map { ($0.id, $0.time) }, range: range)
            lane(L10n.tr("Audio"), keys: sequence.cues.filter { $0.kind == .sound }.map { ($0.id, $0.time) }, range: range)
        }.font(.system(size: 12))
    }

    private func position(_ time: Double, _ range: ClosedRange<Double>, _ width: Float) -> Float {
        width * Float((time - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    private func ticks(_ range: ClosedRange<Double>, _ width: Float) -> [Double] {
        let spacing = (range.upperBound - range.lowerBound) / max(1, Double(width / 72))
        let power = pow(10.0, floor(log10(spacing)))
        let step = ([1.0, 2, 5, 10].first { $0 * power >= spacing } ?? 10) * power
        guard step.isFinite, step > 0 else { return [] }
        let first = ceil(range.lowerBound / step) * step
        return (0..<64).map { first + Double($0) * step }.filter { $0 < range.upperBound }
    }

    private func grid(_ range: ClosedRange<Double>, _ width: Float) -> some View {
        ZStack(anchor: .topLeading) {
            ForEach(ticks(range, width), id: \.self) { time in
                RectangleShape().fill(theme.editorColors.border.opacity(0.5)).frame(width: 1, height: 28)
                    .offset(x: 10 + position(time, range, width))
            }
            if range.contains(state.time) {
                RectangleShape().fill(theme.editorColors.controlInfo).frame(width: 2, height: 28)
                    .offset(x: 9 + position(state.time, range, width))
            }
        }.allowsHitTesting(false)
    }

    private func shots(_ sequence: EditorCinematicSequence, _ document: EditorSceneDocument, _ range: ClosedRange<Double>) -> some View {
        let cuts = sequence.cuts.sorted { $0.time < $1.time }
        return HStack(spacing: 0) {
            Text(L10n.tr("Camera Cuts")).frame(width: 144, alignment: .leading)
            GeometryReader { geo in
                let width = max(1, geo.size.width - 20)
                ZStack(anchor: .topLeading) {
                    RectangleShape().fill(theme.editorColors.background)
                    ForEach(Array(cuts.indices), id: \.self) { i in
                        let cut = cuts[i]
                        let end = i + 1 < cuts.count ? cuts[i + 1].time : sequence.duration
                        let start = max(cut.time, range.lowerBound)
                        let limit = min(end, range.upperBound)
                        if limit > start {
                            let name = document.sceneModel?.entities.first { $0.id == cut.camera }?.name ?? L10n.tr("Missing camera")
                            let length = max(1, position(limit, range, width) - position(start, range, width) - 1)
                            Button(action: {
                                state.selectedKey = cut.id
                                state.scrub(documentID: document.id, sequence: sequence, time: cut.time)
                            }) {
                                Text(verbatim: name).lineLimit(1).frame(width: length, height: 20)
                                    .background(theme.editorColors.blue.opacity(cut.time <= state.time && state.time < end ? 0.48 : 0.18))
                                    .mask(RectangleShape())
                            }.buttonStyle(EditorFieldButtonStyle(theme: theme)).accessibilityLabel(name)
                                .offset(x: 10 + position(start, range, width), y: 1)
                        }
                    }
                    grid(range, width)
                }.mask(RectangleShape())
            }
        }.frame(height: 22)
    }

    private func lane(_ title: String, keys: [(id: String, time: Double)], range: ClosedRange<Double>, camera: Bool = false, indent: Bool = false) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: title).lineLimit(1).padding(.leading, indent ? 26 : 4).frame(width: 144, alignment: .leading)
            GeometryReader { geo in
                let width = max(1, geo.size.width - 20)
                ZStack(anchor: .topLeading) {
                    RectangleShape().fill(theme.editorColors.background)
                    grid(range, width)
                    ForEach(keys.filter { range.contains($0.time) }, id: \.id) { key in
                        let active = key.id == state.selectedKey
                        Button(action: {
                            state.selectedKey = key.id
                            if let document = viewModel.workbench.activeSceneDocument, let sequence = viewModel.activeCinematic {
                                state.scrub(documentID: document.id, sequence: sequence, time: key.time)
                            }
                        }) {
                            RectangleShape().fill(active ? theme.editorColors.text : camera ? theme.editorColors.controlInfo : theme.editorColors.controlInspect)
                                .frame(width: active ? 10 : 7, height: active ? 10 : 7).rotationEffect(.degrees(45))
                                .frame(width: 20, height: 22)
                        }
                        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                        .accessibilityLabel(title + " " + secondsLabel(key.time, precise: true))
                        .offset(x: position(key.time, range, width))
                    }
                }.mask(RectangleShape())
            }.frame(height: 22)
        }
    }

    private func authoringTools(_ sequence: EditorCinematicSequence) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 8) {
                icon("New Sequence", "\u{E145}", action: create)
                icon("Scene Keyframes", "\u{E71C}") { state.isOpen = false }
                action("Previous key") { viewModel.selectAdjacentPose(-1) }
                action("Next key") { viewModel.selectAdjacentPose(1) }
                Text(L10n.tr("Sequence name")).font(.system(size: 12))
                EditorCinematicTextField(label: "Sequence name", value: sequence.name) { value in viewModel.editCinematic { draft, _ in draft.name = value } }
                    .frame(width: 135)
                Text(L10n.tr("Duration")).font(.system(size: 12))
                field("Duration", value: String(sequence.duration)) { value in
                    if let seconds = Double(value) { viewModel.editCinematic { draft, _ in draft.duration = seconds } }
                }.frame(width: 64)
                EditorEnumField(
                    cases: ["sound", "clip", "show", "hide"],
                    selection: $cueKind,
                    accessibilityID: "AdaEditor.Cinematic.CueKind",
                    labels: ["sound": "Sound", "clip": "Animation Clip", "show": "Show Entity", "hide": "Hide Entity"]
                )
                    .frame(width: 120)
                if cueKind == "clip" {
                    TextField(L10n.tr("Clip name"), text: $clipName)
                        .textFieldStyle(PlainTextFieldStyle()).padding(.horizontal, 6).frame(width: 110, height: 28)
                        .background { RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated) }
                        .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
                }
                action("Add Cue") {
                    if let kind = EditorCinematicSequence.Cue.Kind(rawValue: cueKind) { viewModel.insertCinematicCue(kind, clip: kind == .clip ? clipName : nil) }
                }
            }
        }
    }

    private func keyInspector(_ sequence: EditorCinematicSequence, id: String) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 6) {
                Text(L10n.tr("Key Time")).font(.system(size: 12))
                field("Key Time", value: String(keyTime(id, in: sequence) ?? 0)) { value in
                    guard let time = Double(value) else {
                        return
                    }
                    viewModel.editCinematic { draft, _ in
                        if let index = draft.poses.firstIndex(where: { $0.id == id }) { draft.poses[index].time = time }
                        if let index = draft.cuts.firstIndex(where: { $0.id == id }) { draft.cuts[index].time = time }
                        if let index = draft.emissions?.firstIndex(where: { $0.id == id }) { draft.emissions?[index].time = time }
                        if let index = draft.cues.firstIndex(where: { $0.id == id }) { draft.cues[index].time = time }
                    }
                }.frame(width: 65)
                if let pose = sequence.poses.first(where: { $0.id == id }) {
                    EditorEnumField(
                        cases: EditorCinematicSequence.Interpolation.allCases.map(\.rawValue),
                        selection: Binding(get: { pose.interpolation?.rawValue ?? "linear" }, set: { value in
                            viewModel.editCinematic { draft, _ in
                                if let index = draft.poses.firstIndex(where: { $0.id == id }) {
                                    draft.poses[index].interpolation = .init(rawValue: value)
                                }
                            }
                        }),
                        accessibilityID: "AdaEditor.Cinematic.Interpolation",
                        labels: ["linear": "Linear", "smooth": "Smooth", "hold": "Hold"]
                    ).frame(width: 120)
                    poseField("X", pose, key: \.position.x)
                    poseField("Y", pose, key: \.position.y)
                    poseField("Z", pose, key: \.position.z)
                    poseField("QX", pose, key: \.rotation.x)
                    poseField("QY", pose, key: \.rotation.y)
                    poseField("QZ", pose, key: \.rotation.z)
                    poseField("QW", pose, key: \.rotation.w)
                    Text(L10n.tr("Field of view")).font(.system(size: 12))
                    field("Field of view", value: pose.fieldOfView.map { String($0) } ?? "") { value in
                        viewModel.editCinematic { draft, _ in
                            if let index = draft.poses.firstIndex(where: { $0.id == id }) { draft.poses[index].fieldOfView = Float(value) }
                        }
                    }.frame(width: 62)
                }
                if let key = sequence.emissions?.first(where: { $0.id == id }) {
                    Text(L10n.tr("Emission rate"))
                    field("Emission rate", value: String(key.rate)) { editEmission(id, value: $0, path: \.rate) }.frame(width: 70)
                    Text(L10n.tr("Size"))
                    field("Size", value: String(key.size)) { editEmission(id, value: $0, path: \.size) }.frame(width: 65)
                    Text(L10n.tr("Burst"))
                    field("Burst", value: String(key.burst)) { value in
                        viewModel.editCinematic { draft, _ in
                            if let index = draft.emissions?.firstIndex(where: { $0.id == id }), let count = Int(value) {
                                draft.emissions?[index].burst = count
                            }
                        }
                    }.frame(width: 65)
                }
                icon("Delete Key", "\u{E872}") {
                    viewModel.editCinematic { draft, _ in
                        draft.poses.removeAll { $0.id == id }
                        draft.cuts.removeAll { $0.id == id }
                        draft.emissions?.removeAll { $0.id == id }
                        draft.cues.removeAll { $0.id == id }
                    }
                    state.selectedKey = nil
                }
            }
        }
    }

    private func poseField(_ label: String, _ pose: EditorCinematicSequence.Pose, key: WritableKeyPath<EditorCinematicSequence.Pose, Float>) -> some View {
        HStack(spacing: 2) {
            Text(label).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            field(label, value: String(pose[keyPath: key])) { value in
                guard let number = Float(value) else {
                    return
                }
                viewModel.editCinematic { draft, _ in
                    if let index = draft.poses.firstIndex(where: { $0.id == pose.id }) { draft.poses[index][keyPath: key] = number }
                }
            }.frame(width: 54)
        }
    }

    private func editEmission(_ id: String, value: String, path: WritableKeyPath<SceneEmissionKey, Float>) {
        viewModel.editCinematic { draft, _ in
            if let index = draft.emissions?.firstIndex(where: { $0.id == id }), let number = Float(value) {
                draft.emissions?[index][keyPath: path] = number
            }
        }
    }

    private func keyTime(_ id: String, in sequence: EditorCinematicSequence) -> Double? {
        if let time = sequence.emissions?.first(where: { $0.id == id })?.time {
            return time
        }
        return sequence.poses.first { $0.id == id }?.time ?? sequence.cuts.first { $0.id == id }?.time ?? sequence.cues.first { $0.id == id }?.time
    }

    private func field(_ label: String, value: String, commit: @escaping (String) -> Void) -> some View {
        let rule: EditorNumericField.Rule
        switch label {
        case "Field of view": rule = .init(minimum: 1, maximum: 179, acceptsEmpty: true)
        case "Burst": rule = .init(kind: .unsigned, step: 1)
        case "Key Time", "Size", "Emission rate", "Duration": rule = .init(minimum: 0)
        default: rule = .init()
        }
        return EditorNumericField.bound(label, text: Binding(get: { value }, set: commit), rule: rule, height: 26)
    }

    private func icon(_ title: String, _ symbol: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        EditorSceneToolbarButton(title: title, symbol: symbol, identifier: "AdaEditor.Cinematic.\(title)", isSelected: selected, size: 30, emphasized: true, action: action)
    }

    private func action(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.tr(title)).font(.system(size: 12)).padding(.horizontal, 8).frame(height: 29)
        }.buttonStyle(EditorFieldButtonStyle(theme: theme))
    }

    private var status: some View {
        HStack(spacing: 8) {
            Text(job.errorMessage ?? job.statusText).font(.system(size: 12))
                .foregroundColor(job.errorMessage == nil ? theme.editorColors.text : theme.editorColors.danger)
            Spacer()
            if job.isBusy {
                action("Cancel", job.cancel)
            } else if let output = job.outputURL, job.encodedOutput {
                action("Open Movie") { _ = viewModel.externalURLOpener(output) }
            } else if let folder = job.framesDirectory {
                action("Show Movie Files") { _ = viewModel.externalURLOpener(folder) }
            }
        }.padding(6).background(theme.editorColors.surface)
    }

    private func select(_ id: String) {
        state.stop()
        state.time = 0
        state.selectedKey = nil
        state.visibleDuration = nil
        state.origin = 0
        state.sequenceID = id
    }

    private func create() {
        guard let document = viewModel.workbench.activeSceneDocument else {
            return
        }
        do {
            let sequence = EditorCinematicSequence(name: L10n.tr("New Sequence"))
            _ = try viewModel.saveCinematic(sequence, into: document, revision: EditorAgentSceneToolService.revision(for: document.content))
            select(sequence.id)
            state.message = nil
        } catch { state.message = L10n.tr(error.localizedDescription) }
    }

    private func render() {
        guard let sequence = viewModel.activeCinematic, let document = viewModel.workbench.activeSceneDocument else {
            return
        }
        do { try viewModel.renderCinematic(sequence, document: document, preset: state.preset); state.message = nil } catch { state.message = L10n.tr(error.localizedDescription) }
    }
}

struct EditorCinematicTextField: View {
    let label: String
    let value: String
    let commit: (String) -> Void
    @State private var text = ""
    @Environment(\.theme) private var theme

    var body: some View {
        TextField(L10n.tr(label), text: $text, onSubmit: { if text != value { commit(text) } })
            .textFieldStyle(PlainTextFieldStyle())
            .foregroundColor(theme.editorColors.text)
            .padding(.horizontal, 6).frame(height: 28)
            .background { RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated) }
            .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
            .onAppear { text = value }
            .onChange(of: value) { _, value in text = value }
    }
}

private struct EditorCinematicRenderButtonStyle: ButtonStyle {
    let theme: Theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let enabled = isEnabled && configuration.state.isEnabled
        let focused = enabled && configuration.state.contains(.focused)
        let opacity: Float = configuration.isPressed ? 0.65 : configuration.isHighlighted ? 1 : 0.85
        return configuration.label.font(.system(size: 13, weight: .semibold))
            .foregroundColor(enabled ? .white : theme.editorColors.muted)
            .padding(.horizontal, 16).frame(height: 30)
            .background { RoundedRectangleShape(cornerRadius: 4).fill(enabled ? theme.editorColors.blue.opacity(opacity) : theme.editorColors.background) }
            .overlay {
                RoundedRectangleShape(cornerRadius: 4)
                    .stroke(focused ? theme.editorColors.text : theme.editorColors.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}
