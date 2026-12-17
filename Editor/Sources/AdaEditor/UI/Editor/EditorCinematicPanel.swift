@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

struct EditorCinematicPanel: View {
    let viewModel: EditorViewModel
    @Environment(\.theme) private var theme
    @State private var cueKind = "sound"
    @State private var clipName = ""

    private var state: EditorCinematicViewModel { viewModel.cinematic }
    private var job: EditorMovieMakerModel { viewModel.movieMaker }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let document = viewModel.workbench.activeSceneDocument, let sequence = viewModel.activeCinematic,
               sequence.duration.isFinite, sequence.duration > 0 {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 6) {
                        tools(document: document, sequence: sequence)
                        timeline(sequence, document: document)
                        authoringTools(sequence)
                        if let key = state.selectedKey, keyTime(key, in: sequence) != nil {
                            keyInspector(sequence, id: key).id(key)
                        }
                    }.padding(8)
                }
                .frame(minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            } else if viewModel.activeCinematic != nil {
                Text(L10n.tr("Check the sequence duration, key times and camera values.")).foregroundColor(theme.editorColors.danger).padding(10)
            } else {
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
        .onChange(of: viewModel.workbench.activeSceneDocument?.id) { _, _ in
            state.stop()
            state.time = 0
            state.selectedKey = nil
        }
        .onDisappear { state.stop() }
    }

    private var header: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 465
            HStack(spacing: 8) {
                if !compact { Text(L10n.tr("Animation")).font(.system(size: 14, weight: .semibold)).fixedSize(horizontal: true, vertical: false) }
                if let sequence = viewModel.activeCinematic {
                    EditorEnumField(cases: viewModel.cinematics.map(\.id), selection: Binding(get: { sequence.id }, set: select),
                                    accessibilityID: "AdaEditor.Cinematic.Sequence",
                                    labels: Dictionary(viewModel.cinematics.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }),
                                    localizesValues: false).frame(minWidth: 55, maxWidth: compact ? 155 : 180)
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
                icon("Preview", "\u{E037}", selected: state.isPlaying) { state.play(documentID: document.id, sequence: sequence) }
                icon("Stop", "\u{E047}", action: state.stop)
            }.padding(2).background { RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.background) }
                .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
            HStack(spacing: 2) {
                icon("Add Camera Pose", "\u{E145}", action: viewModel.insertCinematicPose)
                icon("Add Camera Cut", "\u{E02C}", action: viewModel.insertCinematicCut)
            }.padding(2).background { RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.background) }
                .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
            Spacer()
            EditorEnumField(cases: ["draft", "final"], selection: Binding(get: { state.preset.rawValue }, set: {
                if let preset = EditorMovieProfiles.Preset(rawValue: $0) { state.preset = preset }
            }), accessibilityID: "AdaEditor.Cinematic.Profile", labels: ["draft": "Draft", "final": "Final"])
                .frame(width: 92)
            icon("Movie Settings", "\u{E8B8}") { viewModel.presentSettings(.project, page: EditorSettingsPage.movieMaker) }
        }
    }

    private func timeline(_ sequence: EditorCinematicSequence, document: EditorSceneDocument) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("Playhead"))
                    HStack(spacing: 4) {
                        field("Playhead", value: String(format: "%.3f", state.time)) { value in
                            guard let time = Double(value), time.isFinite, (0...sequence.duration).contains(time) else {
                                state.message = L10n.tr(EditorCinematicSequence.Failure.invalidTimeline.localizedDescription)
                                return
                            }
                            state.scrub(documentID: document.id, sequence: sequence, time: time)
                            state.message = nil
                        }.frame(width: 62)
                        Text("s").foregroundColor(theme.editorColors.muted)
                    }
                }.font(.system(size: 11)).frame(width: 98, alignment: .leading)
                GeometryReader { geometry in
                    Slider(value: Binding(get: { state.time }, set: { state.scrub(documentID: document.id, sequence: sequence, time: $0) }),
                           in: 0...sequence.duration)
                        .accessibilityLabel(L10n.tr("Playhead"))
                        .accessibilityIdentifier("AdaEditor.Cinematic.Playhead")
                        .frame(width: max(0, geometry.size.width - 10), height: geometry.size.height)
                        .padding(.horizontal, 5)
                }.frame(height: 42)
            }
            lane("Camera Cuts", keys: sequence.cuts.map { ($0.id, $0.time) }, duration: sequence.duration)
            lane("Camera Poses", keys: sequence.poses.map { ($0.id, $0.time) }, duration: sequence.duration)
            lane("Actions", keys: sequence.cues.filter { $0.kind != .sound }.map { ($0.id, $0.time) }, duration: sequence.duration)
            lane("Audio", keys: sequence.cues.filter { $0.kind == .sound }.map { ($0.id, $0.time) }, duration: sequence.duration)
        }
    }

    private func lane(_ title: String, keys: [(id: String, time: Double)], duration: Double) -> some View {
        HStack(spacing: 8) {
            Text(L10n.tr(title)).font(.system(size: 12)).frame(width: 98, alignment: .leading)
            GeometryReader { geometry in
                let width = max(0, geometry.size.width - 26)
                ZStack(anchor: .topLeading) {
                    RoundedRectangleShape(cornerRadius: 3).fill(theme.editorColors.surface)
                    RectangleShape().fill(theme.editorColors.blue.opacity(0.7)).frame(width: 1, height: 26)
                        .offset(x: 13 + width * Float(state.time / duration)).allowsHitTesting(false)
                    ForEach(keys, id: \.id) { key in
                        Button(action: { state.selectedKey = key.id }) {
                            RectangleShape().fill(key.id == state.selectedKey ? theme.editorColors.blue : theme.editorColors.purple)
                                .frame(width: 8, height: 8).rotationEffect(.degrees(45))
                                .frame(width: 26, height: 26)
                        }
                        .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                        .accessibilityLabel(L10n.tr(title) + " " + String(format: "%.2f s", key.time))
                        .offset(x: width * Float(min(1, max(0, key.time / duration))))
                    }
                }
            }.frame(height: 26)
        }
    }

    private func authoringTools(_ sequence: EditorCinematicSequence) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 8) {
                Text(L10n.tr("Sequence name")).font(.system(size: 12))
                field("Sequence name", value: sequence.name) { value in viewModel.editCinematic { draft, _ in draft.name = value } }
                    .frame(width: 135)
                Text(L10n.tr("Duration")).font(.system(size: 12))
                field("Duration", value: String(sequence.duration)) { value in
                    if let seconds = Double(value) { viewModel.editCinematic { draft, _ in draft.duration = seconds } }
                }.frame(width: 64)
                EditorEnumField(cases: ["sound", "clip", "show", "hide"], selection: $cueKind, accessibilityID: "AdaEditor.Cinematic.CueKind",
                                labels: ["sound": "Sound", "clip": "Animation Clip", "show": "Show Entity", "hide": "Hide Entity"])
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
                    guard let time = Double(value) else { return }
                    viewModel.editCinematic { draft, _ in
                        if let index = draft.poses.firstIndex(where: { $0.id == id }) { draft.poses[index].time = time }
                        if let index = draft.cuts.firstIndex(where: { $0.id == id }) { draft.cuts[index].time = time }
                        if let index = draft.cues.firstIndex(where: { $0.id == id }) { draft.cues[index].time = time }
                    }
                }.frame(width: 65)
                if let pose = sequence.poses.first(where: { $0.id == id }) {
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
                icon("Delete Key", "\u{E872}") {
                    viewModel.editCinematic { draft, _ in
                        draft.poses.removeAll { $0.id == id }
                        draft.cuts.removeAll { $0.id == id }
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
                guard let number = Float(value) else { return }
                viewModel.editCinematic { draft, _ in
                    if let index = draft.poses.firstIndex(where: { $0.id == pose.id }) { draft.poses[index][keyPath: key] = number }
                }
            }.frame(width: 54)
        }
    }

    private func keyTime(_ id: String, in sequence: EditorCinematicSequence) -> Double? {
        sequence.poses.first { $0.id == id }?.time ?? sequence.cuts.first { $0.id == id }?.time ?? sequence.cues.first { $0.id == id }?.time
    }

    private func field(_ label: String, value: String, commit: @escaping (String) -> Void) -> some View {
        EditorCinematicTextField(label: label, value: value, commit: commit)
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
        state.sequenceID = id
    }

    private func create() {
        guard let document = viewModel.workbench.activeSceneDocument else { return }
        do {
            let sequence = EditorCinematicSequence(name: L10n.tr("New Sequence"))
            _ = try viewModel.saveCinematic(sequence, into: document, revision: EditorAgentSceneToolService.revision(for: document.content))
            select(sequence.id)
            state.message = nil
        } catch { state.message = L10n.tr(error.localizedDescription) }
    }

    private func render() {
        guard let sequence = viewModel.activeCinematic, let document = viewModel.workbench.activeSceneDocument else { return }
        do { try viewModel.renderCinematic(sequence, document: document, preset: state.preset); state.message = nil }
        catch { state.message = L10n.tr(error.localizedDescription) }
    }
}

private struct EditorCinematicTextField: View {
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
