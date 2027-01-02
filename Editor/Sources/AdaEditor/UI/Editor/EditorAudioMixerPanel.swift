@_spi(AdaEngine) import AdaEngine
import Foundation
import Observation

struct EditorAudioMixerReading: Codable, Sendable {
    let levels: [String: AudioBusLevels]
    let snapshot: AudioMixerSnapshotStatus?
}

struct EditorAudioMixerRuntimeRequest: Codable, Sendable {
    var configuration: AudioMixerConfiguration?
    var snapshot: String?
    var transitionSeconds: Double = 0
    var setSolo = false
    var solo: String?

    func perform(on server: AudioServer) throws -> EditorAudioMixerReading {
        if let configuration { try server.configureMixer(configuration) }
        if let snapshot { try server.applyMixerSnapshot(snapshot, duration: transitionSeconds) }
        if setSolo { server.soloBus(solo) }
        var readings: [String: AudioBusLevels] = [:]
        for bus in server.mixerConfiguration.buses {
            readings[bus.id] = server.busLevels(bus.id)
        }
        return .init(levels: readings, snapshot: server.mixerSnapshotStatus)
    }
}

@MainActor
@Observable
final class EditorAudioMixerSession {
    private(set) var configuration = AudioMixerConfiguration()
    private(set) var revision = "missing"
    private(set) var levels: [String: AudioBusLevels] = [:]
    private(set) var snapshotStatus: AudioMixerSnapshotStatus?
    private(set) var isConfigured = false
    private(set) var solo: String?
    var diagnostic: String?
    @ObservationIgnored private var runtimeEdit: Task<Void, Never>?
    @ObservationIgnored private var undoStack: [AudioMixerConfiguration?] = []
    @ObservationIgnored private var redoStack: [AudioMixerConfiguration?] = []

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    func load(in viewModel: EditorViewModel) throws {
        let file = try Self.file(in: viewModel)
        guard FileManager.default.fileExists(atPath: file.path) else {
            configuration = .init()
            revision = "missing"
            isConfigured = false
            return
        }
        let reader = try FileHandle(forReadingFrom: file)
        defer { try? reader.close() }
        let bytes = try reader.read(upToCount: 1_048_577) ?? Data()
        guard bytes.count <= 1_048_576, let text = String(data: bytes, encoding: .utf8) else {
            throw Failure("The audio mixer asset is too large or is not UTF-8.")
        }
        let loaded = try JSONDecoder().decode(AudioMixerConfiguration.self, from: bytes)
        _ = try loaded.routingOrder()
        configuration = loaded
        revision = EditorAgentSceneToolService.revision(for: text)
        isConfigured = true
    }

    func commit(_ candidate: AudioMixerConfiguration, expectedRevision: String, in viewModel: EditorViewModel) throws {
        try load(in: viewModel)
        guard revision == expectedRevision else { throw Failure("The audio mixer changed. Read the current mixer and retry.") }
        _ = try candidate.routingOrder()
        let remaining = Set(candidate.buses.map(\.id)).union(candidate.replacements?.keys.map { $0 } ?? [])
        let previousRoutes = Set(configuration.buses.map(\.id)).union(configuration.replacements?.keys.map { $0 } ?? [])
        guard previousRoutes.isSubset(of: remaining) else { throw Failure("Choose a replacement for every removed bus.") }
        let previous = isConfigured ? configuration : nil
        guard previous != candidate else { return }
        try save(candidate, in: viewModel)
        undoStack.append(previous)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func history(redo: Bool, in viewModel: EditorViewModel) -> Bool {
        guard let next = redo ? redoStack.last : undoStack.last else { return false }
        do {
            let expected = revision
            try load(in: viewModel)
            guard expected == revision else { throw Failure("The audio mixer changed. Read the current mixer and retry.") }
            let previous = isConfigured ? configuration : nil
            try save(next, in: viewModel)
            if redo {
                redoStack.removeLast()
                undoStack.append(previous)
            } else {
                undoStack.removeLast()
                redoStack.append(previous)
            }
            return true
        } catch {
            diagnostic = error.localizedDescription
            return false
        }
    }

    func setSolo(_ id: String?, in viewModel: EditorViewModel) {
        solo = id
        queue(.init(setSolo: true, solo: id), in: viewModel)
    }

    func preview(_ candidate: AudioMixerConfiguration, in viewModel: EditorViewModel) {
        queue(.init(configuration: candidate), in: viewModel)
    }

    func applySnapshot(_ id: String, duration: Double, in viewModel: EditorViewModel) async throws {
        guard duration.isFinite, duration >= 0, configuration.snapshots.contains(where: { $0.id == id }) else {
            throw Failure("Choose an existing mixer snapshot and a positive transition duration.")
        }
        await runtimeEdit?.value
        guard let result = try await request(.init(snapshot: id, transitionSeconds: duration), in: viewModel) else {
            throw Failure("Start Play to audition the mixer.")
        }
        updateReading(result)
    }

    func refreshLevels(in viewModel: EditorViewModel) async {
        updateReading(try? await request(.init(), in: viewModel))
    }

    private func updateReading(_ result: EditorAudioMixerReading?) {
        let readings = result?.levels ?? [:]
        if levels != readings { levels = readings }
        if snapshotStatus != result?.snapshot { snapshotStatus = result?.snapshot }
    }

    private func save(_ value: AudioMixerConfiguration?, in viewModel: EditorViewModel) throws {
        let file = try Self.file(in: viewModel)
        if let value {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let bytes = try encoder.encode(value)
            guard bytes.count <= 1_048_576 else { throw Failure("The audio mixer asset is too large.") }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: file, options: .atomic)
            configuration = value
            revision = EditorAgentSceneToolService.revision(for: String(decoding: bytes, as: UTF8.self))
        } else {
            try FileManager.default.removeItem(at: file)
            configuration = .init()
            revision = "missing"
        }
        isConfigured = value != nil
        diagnostic = nil
        queue(.init(configuration: configuration), in: viewModel)
    }

    private func queue(_ command: EditorAudioMixerRuntimeRequest, in viewModel: EditorViewModel) {
        let previous = runtimeEdit
        runtimeEdit = Task { [weak self, weak viewModel] in
            await previous?.value
            guard let self, let viewModel else { return }
            do {
                if let result = try await self.request(command, in: viewModel) { self.updateReading(result) }
            } catch {
                self.diagnostic = error.localizedDescription
            }
        }
    }

    private func request(_ command: EditorAudioMixerRuntimeRequest, in viewModel: EditorViewModel) async throws -> EditorAudioMixerReading? {
        #if os(macOS) || os(Windows) || os(Linux)
            if let player = viewModel.windowPlayer, player.ready {
                let result = try await player.request(.audioMixer, body: JSONEncoder().encode(command))
                return try JSONDecoder().decode(EditorAudioMixerReading?.self, from: result)
            }
        #endif
        guard viewModel.playModeState.isPlaying, let frame = SceneViewFrameRegistry.latest(label: EditorGameFrameCapture.gameLabel) else { return nil }
        return try await frame.withWorldAccess { world in
            try world.getResource(AudioServer.self).map { try command.perform(on: $0) }
        }
    }

    private static func file(in viewModel: EditorViewModel) throws -> URL {
        guard let assets = viewModel.projectAssetsURL else { throw Failure("Open a project to configure its audio mixer.") }
        let root = assets.resolvingSymlinksInPath().standardizedFileURL
        let file = root.appendingPathComponent(AudioMixerConfiguration.relativeAssetPath).resolvingSymlinksInPath().standardizedFileURL
        guard file.path.hasPrefix(root.path + "/") else { throw Failure("The mixer asset is outside the project assets.") }
        return file
    }
}

struct EditorAudioMixerPanel: View {
    let viewModel: EditorViewModel
    @Environment(\.theme) private var theme
    @State private var selected: String = AudioMixerConfiguration.masterID
    @State private var snapshot = ""
    @State private var snapshotName = ""
    @State private var showsCapture = false
    @State private var showsBusSettings = false
    @State private var transition = 0.5
    @State private var replacement: String = AudioMixerConfiguration.masterID

    private var mixer: EditorAudioMixerSession { viewModel.audioMixer }
    private var bus: AudioMixerConfiguration.Bus? { mixer.configuration.buses.first { $0.id == selected } }

    var body: some View {
        GeometryReader { area in
            let inspectorWidth = min(248, max(188, area.size.width * 0.25))
            let consoleWidth = max(0, area.size.width - inspectorWidth - 1)
            let contentHeight = max(0, area.size.height - 35)
            VStack(alignment: .leading, spacing: 0) {
                snapshotControls
                divider
                if area.size.width >= 610 {
                    HStack(alignment: .top, spacing: 0) {
                        ScrollView(.vertical) { console(width: consoleWidth) }
                            .frame(width: consoleWidth, height: contentHeight)
                        RectangleShape().fill(theme.editorColors.border).frame(width: 1, height: contentHeight)
                        ScrollView(.vertical) { sourceInspector }
                            .frame(width: inspectorWidth, height: contentHeight)
                    }
                } else {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 0) {
                            console(width: area.size.width)
                            divider
                            sourceInspector
                        }
                    }
                    .frame(width: area.size.width, height: contentHeight)
                }
            }
            .frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
        }
        .background(theme.editorColors.background)
        .accessibilityIdentifier("AdaEditor.AudioMixer")
        .task { await monitor() }
    }

    private var divider: some View {
        RectangleShape().fill(theme.editorColors.border).frame(height: 1)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(L10n.tr(title)).font(.system(size: 12, weight: .semibold)).foregroundColor(theme.editorColors.text)
    }

    private func console(width: Float) -> some View {
        let cardWidth = min(178, max(99, (width - 36) / 4))
        return VStack(alignment: .leading, spacing: 0) {
            busHeader
            divider
            if let diagnostic = mixer.diagnostic {
                Text(L10n.tr(diagnostic)).font(.system(size: 12))
                    .foregroundColor(theme.editorColors.controlDestructive).padding(9)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(mixer.configuration.buses) { item in channel(item, width: cardWidth) }
                }
                .padding(9)
            }
            divider
            if let bus {
                HStack(spacing: 6) {
                    sectionTitle("Effects")
                    Text(verbatim: bus.name).font(.system(size: 11)).foregroundColor(theme.editorColors.controlInfo)
                    Spacer(minLength: 0)
                    if bus.id != AudioMixerConfiguration.masterID {
                        button("Bus settings", selected: showsBusSettings) { showsBusSettings.toggle() }
                    }
                }
                .padding(.horizontal, 9)
                .frame(height: 31)
                effectControls(bus).padding(.horizontal, 9).padding(.bottom, 9)
                if showsBusSettings, bus.id != AudioMixerConfiguration.masterID {
                    busDetails(bus).padding(9)
                }
            }
        }
    }

    private var busHeader: some View {
        HStack(spacing: 8) {
            sectionTitle("Buses")
            Spacer(minLength: 4)
            Text(L10n.tr(mixer.levels.isEmpty ? "Levels in Play" : "Live levels") + " · dB")
                .font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
            if !mixer.isConfigured {
                button("Create project mixer") { change { $0 = .standard } }
            } else {
                button("Add bus") {
                    let id = UUID().uuidString.lowercased()
                    change { $0.buses.append(.init(id: id, name: L10n.tr("New bus"))) }
                    if mixer.configuration.buses.contains(where: { $0.id == id }) { selected = id }
                }
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 29)
        .background(theme.editorColors.surface)
    }

    private func channel(_ item: AudioMixerConfiguration.Bus, width: Float) -> some View {
        let isSelected = selected == item.id
        return VStack(spacing: 4) {
            Button(action: { selected = item.id }) {
                HStack(spacing: 4) {
                    RoundedRectangleShape(cornerRadius: 2).fill(channelAccent(item.id)).frame(width: 3, height: 9)
                    Text(verbatim: item.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                }
                .foregroundColor(theme.editorColors.text)
                .frame(width: width, height: 24)
                .background(isSelected ? theme.editorColors.blue.opacity(0.20) : .clear)
            }
            .buttonStyle(EditorChromeHoverButtonStyle(theme: theme, cornerRadius: 4))
            .accessibilityIdentifier("AdaEditor.AudioMixer.Bus.\(item.id)")
            Text(verbatim: item.parent.flatMap { busNames[$0] } ?? L10n.tr("Output"))
                .font(.system(size: 9)).foregroundColor(theme.editorColors.muted)
            HStack(spacing: 4) {
                Slider(
                    value: gainBinding(item.id), in: -80...12, step: 0.5, orientation: .vertical,
                    tint: isSelected ? theme.editorColors.controlInfo : theme.editorColors.text.opacity(0.72)
                ) { value in
                    var preview = mixer.configuration
                    if let index = preview.buses.firstIndex(where: { $0.id == item.id }) {
                        preview.buses[index].settings.gainDecibels = Float(value)
                        mixer.preview(preview, in: viewModel)
                    }
                }
                .frame(height: 100)
                .accessibilityIdentifier("AdaEditor.AudioMixer.Gain.\(item.id)")
                .accessibilityLabel(L10n.tr("Bus gain") + " " + item.name)
                meter(mixer.levels[item.id]?.left ?? 0)
                meter(mixer.levels[item.id]?.right ?? 0)
                meterScale
            }
            .frame(width: width - 10, height: 108)
            .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated))
            HStack(spacing: 3) {
                EditorNumericField.bound("Bus gain", text: Binding(
                    get: { String(format: "%g", gainBinding(item.id).wrappedValue) },
                    set: { text in
                        if let value = Double(text), (-80...12).contains(value) { gainBinding(item.id).wrappedValue = value }
                    }
                )).frame(width: 49)
                Text(verbatim: "dB").font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
            }
            HStack(spacing: 4) {
                button("M", localize: false, selected: item.settings.isMuted) {
                    editBus(item.id) { $0.settings.isMuted.toggle() }
                }.accessibilityLabel(L10n.tr("Mute bus") + " " + item.name)
                if item.id != AudioMixerConfiguration.masterID {
                    button("S", localize: false, selected: mixer.solo == item.id) {
                        mixer.setSolo(mixer.solo == item.id ? nil : item.id, in: viewModel)
                    }.accessibilityLabel(L10n.tr("Solo bus") + " " + item.name)
                }
            }
        }
        .padding(.bottom, 6)
        .frame(width: width)
        .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surface))
        .overlay {
            RoundedRectangleShape(cornerRadius: 4).stroke(isSelected ? theme.editorColors.blue : theme.editorColors.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func channelAccent(_ id: String) -> Color {
        switch id {
        case "music": theme.editorColors.controlInspect
        case "sfx": theme.editorColors.controlWarning
        case "ui": theme.editorColors.controlPositive
        default: theme.editorColors.controlInfo
        }
    }

    private var meterScale: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(["0", "−12", "−24", "−36", "−48"], id: \.self) { tick in
                Text(verbatim: tick).font(.system(size: 8)).foregroundColor(theme.editorColors.muted)
                    .frame(height: 19)
            }
        }
        .offset(y: -9.5)
    }

    private func meter(_ peak: Float) -> some View {
        let level = peak > 0 ? min(1, max(0, (20 * Float(log10(Double(peak))) + 60) / 60)) : 0
        return VStack(spacing: 1) {
            ForEach(Array((1...24).reversed()), id: \.self) { segment in
                RoundedRectangleShape(cornerRadius: 0.5)
                    .fill(level >= Float(segment) / 24
                          ? (peak >= 1 && segment >= 23 ? theme.editorColors.controlDestructive : theme.editorColors.controlPositive)
                          : theme.editorColors.border.opacity(0.65))
                    .frame(width: 5, height: 3)
            }
        }
    }

    private func effectControls(_ item: AudioMixerConfiguration.Bus) -> some View {
        let cutoff = item.settings.lowPassCutoffHz ?? 1_200
        return HStack(spacing: 8) {
            Toggle(isOn: Binding(get: { bus?.settings.isLowPassEnabled == true }, set: { enabled in
                editBus(item.id) {
                    if enabled, $0.settings.lowPassCutoffHz == nil { $0.settings.lowPassCutoffHz = cutoff }
                    $0.settings.lowPassBypassed = !enabled
                }
            })) { Text(L10n.tr("Low-pass filter")).font(.system(size: 11)) }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 3) {
                    Text(L10n.tr("Cutoff")).font(.system(size: 9)).foregroundColor(theme.editorColors.muted)
                    Spacer(minLength: 0)
                    Text(verbatim: "\(Int(cutoff)) Hz").font(.system(size: 9)).foregroundColor(theme.editorColors.muted)
                }
                Slider(value: Binding(get: { Double(bus?.settings.lowPassCutoffHz ?? cutoff) }, set: { value in
                    editBus(item.id) { $0.settings.lowPassCutoffHz = Float(value) }
                }), in: 20...20_000, step: 20, tint: theme.editorColors.controlInfo, onPreview: { _ in })
                    .disabled(!item.settings.isLowPassEnabled)
            }
            .frame(width: 128)
        }
        .padding(.horizontal, 7)
        .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surface))
        .overlay {
            RoundedRectangleShape(cornerRadius: 4).stroke(theme.editorColors.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func busDetails(_ item: AudioMixerConfiguration.Bus) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if item.id != AudioMixerConfiguration.masterID {
                HStack(spacing: 8) {
                    Text(L10n.tr("Bus name")).font(.system(size: 11))
                    TextField("", text: Binding(get: { bus?.name ?? item.name }, set: { name in
                        if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { editBus(item.id) { $0.name = name } }
                    }))
                    .textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors))
                    .frame(width: 120)
                    EditorEnumField(
                        cases: mixer.configuration.buses.filter { $0.id != item.id }.map(\.id),
                        selection: Binding(get: { bus?.parent ?? AudioMixerConfiguration.masterID }, set: { parent in
                            editBus(item.id) { $0.parent = parent }
                        }), accessibilityID: "AdaEditor.AudioMixer.Parent", labels: busNames, localizesValues: false
                    ).frame(width: 120)
                }
                HStack(spacing: 8) {
                    Text(L10n.tr("Replacement bus")).font(.system(size: 11))
                    EditorEnumField(cases: mixer.configuration.buses.filter { $0.id != item.id }.map(\.id),
                                    selection: $replacement, accessibilityID: "AdaEditor.AudioMixer.Replacement",
                                    labels: busNames, localizesValues: false).frame(width: 120)
                    button("Remove bus") {
                        change { try $0.removeBus(item.id, replacingWith: replacement) }
                        if !mixer.configuration.buses.contains(where: { $0.id == item.id }) { selected = replacement }
                    }.disabled(replacement == item.id)
                }
            }
        }
    }

    private var snapshotControls: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 7) {
                Text(L10n.tr("Snapshot")).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                if !mixer.configuration.snapshots.isEmpty {
                    let labels = Dictionary(uniqueKeysWithValues: mixer.configuration.snapshots.map { ($0.id, $0.name) })
                    EditorEnumField(cases: mixer.configuration.snapshots.map(\.id), selection: $snapshot,
                                    accessibilityID: "AdaEditor.AudioMixer.Snapshot", labels: labels, localizesValues: false)
                        .frame(width: 114)
                    button("Apply snapshot") {
                        Task { @MainActor in
                            do { try await mixer.applySnapshot(snapshot, duration: transition, in: viewModel) }
                            catch { mixer.diagnostic = error.localizedDescription }
                        }
                    }.disabled(snapshot.isEmpty)
                    EditorNumericField.bound("Transition duration", text: Binding(
                        get: { String(format: "%.1f", transition) },
                        set: { if let value = Double($0), (0...60).contains(value) { transition = value } }
                    )).frame(width: 40)
                    Text(verbatim: "s").font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
                }
                if showsCapture {
                    TextField(L10n.tr("Snapshot name"), text: $snapshotName)
                        .textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors))
                        .frame(width: 115)
                    button("Capture snapshot", action: captureSnapshot)
                        .disabled(snapshotName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else {
                    button("New snapshot") { showsCapture = true }
                }
            }
            .padding(.horizontal, 9)
        }
        .frame(height: 34)
    }

    private func captureSnapshot() {
        let name = snapshotName.trimmingCharacters(in: .whitespacesAndNewlines)
        var capturedID: String?
        change { configuration in
            let id = configuration.snapshots.first(where: { $0.name == name })?.id ?? UUID().uuidString.lowercased()
            let captured = try configuration.captureSnapshot(id: id, name: name)
            configuration.snapshots.removeAll { $0.id == id }
            configuration.snapshots.append(captured)
            capturedID = id
        }
        if let capturedID, mixer.configuration.snapshots.contains(where: { $0.id == capturedID && $0.name == name }) {
            showsCapture = false
            snapshotName = ""
            snapshot = capturedID
        }
    }

    private var sourceInspector: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                sectionTitle("Inspector")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .frame(height: 29)
            .background(theme.editorColors.surface)
            divider
            sourceDetails.padding(9)
        }
        .accessibilityIdentifier("AdaEditor.AudioMixer.Inspector")
    }

    @ViewBuilder private var sourceDetails: some View {
        if let entity = viewModel.inspectorSidebar.selectedEntity,
           let source = entity.components.first(where: { $0.typeName == EditorBuiltInComponentType.audioSource }),
           let busField = source.fields.first(where: { $0.field.key == "bus" }),
           let pitchField = source.fields.first(where: { $0.field.key == "pitchScale" }),
           let variationField = source.fields.first(where: { $0.field.key == "pitchVariation" }) {
            let routing = viewModel.inspectorSidebar.componentFieldBinding(typeName: busField.typeName, field: busField.field)
            let pitch = viewModel.inspectorSidebar.componentFieldBinding(typeName: pitchField.typeName, field: pitchField.field)
            let variation = viewModel.inspectorSidebar.componentFieldBinding(typeName: variationField.typeName, field: variationField.field)
            let rate = Double(pitch.wrappedValue) ?? 1
            let spread = Double(variation.wrappedValue) ?? 0
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Text("\u{E405}").font(AdaEditorMaterialSymbolFont.font(size: 16))
                        .foregroundColor(theme.editorColors.controlInfo)
                        .frame(width: 27, height: 27)
                        .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.blue.opacity(0.16)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: entity.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(L10n.tr("Audio Source")).font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
                    }
                }
                if let clip = source.fields.first(where: { $0.field.key == "source" }) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.tr("Sound file")).font(.system(size: 10))
                        Text(verbatim: URL(fileURLWithPath: clip.value).lastPathComponent)
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                            .padding(5)
                            .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated))
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("Output bus")).font(.system(size: 10))
                    EditorAudioBusPicker(binding: routing, configuration: mixer.configuration)
                }
                sourceSlider("Pitch", binding: pitch, value: rate, bounds: 0.01...max(3, rate), step: 0.01,
                             display: String(format: "%.2f×", rate))
                sourceSlider("Random variation", binding: variation, value: spread, bounds: 0...95, step: 1,
                             display: String(format: "±%g%%", spread))
                Text(verbatim: String(format: "%.2f× – %.2f×", rate * (1 - spread / 100), rate * (1 + spread / 100)))
                    .font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("Signal path")).font(.system(size: 10)).foregroundColor(theme.editorColors.muted)
                    Text(verbatim: ([entity.name] + busPath(routing.wrappedValue)).joined(separator: " › "))
                        .font(.system(size: 10))
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .padding(6)
                .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated))
            }
        } else {
            Text(L10n.tr("Select an Audio Source in the scene."))
                .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
        }
    }

    private func sourceSlider(_ title: String, binding: Binding<String>, value: Double,
                              bounds: ClosedRange<Double>, step: Double, display: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(L10n.tr(title)).font(.system(size: 10))
                Spacer(minLength: 0)
                Text(verbatim: display).font(.system(size: 10)).foregroundColor(theme.editorColors.controlInfo)
            }
            Slider(value: Binding(get: { Double(binding.wrappedValue) ?? value }, set: { binding.wrappedValue = String($0) }),
                   in: bounds, step: step, tint: theme.editorColors.controlInfo, onPreview: { _ in })
                .accessibilityLabel(L10n.tr(title))
        }
    }

    private func busPath(_ selection: String) -> [String] {
        let index = Dictionary(uniqueKeysWithValues: mixer.configuration.buses.map { ($0.id, $0) })
        let resolved = mixer.configuration.resolvedBus(selection.isEmpty ? nil : selection)
        var current = index[resolved] ?? index[AudioMixerConfiguration.masterID]
        var result: [String] = []
        while let bus = current, result.count < index.count {
            result.append(bus.name)
            current = bus.parent.flatMap { index[$0] }
        }
        return result
    }

    private var busNames: [String: String] {
        Dictionary(uniqueKeysWithValues: mixer.configuration.buses.map { ($0.id, $0.name) })
    }

    private func gainBinding(_ id: String) -> Binding<Double> {
        Binding(get: { Double(mixer.configuration.buses.first { $0.id == id }?.settings.gainDecibels ?? 0) },
                set: { gain in editBus(id) { $0.settings.gainDecibels = Float(gain) } })
    }

    private func editBus(_ id: String, _ apply: (inout AudioMixerConfiguration.Bus) -> Void) {
        change { configuration in
            if let index = configuration.buses.firstIndex(where: { $0.id == id }) { apply(&configuration.buses[index]) }
        }
    }

    private func change(_ apply: (inout AudioMixerConfiguration) throws -> Void) {
        do {
            var candidate = mixer.configuration
            try apply(&candidate)
            try mixer.commit(candidate, expectedRevision: mixer.revision, in: viewModel)
        } catch {
            mixer.diagnostic = error.localizedDescription
        }
    }

    private func button(_ title: String, localize: Bool = true, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: localize ? L10n.tr(title) : title)
                .font(.system(size: 11)).foregroundColor(selected ? theme.editorColors.controlInfo : theme.editorColors.text)
                .padding(.horizontal, 7).frame(height: 24)
        }.buttonStyle(EditorFieldButtonStyle(theme: theme))
    }

    @MainActor private func monitor() async {
        do {
            try mixer.load(in: viewModel)
            if snapshot.isEmpty { snapshot = mixer.configuration.snapshots.first?.id ?? "" }
        } catch { mixer.diagnostic = error.localizedDescription }
        while !Task.isCancelled {
            await mixer.refreshLevels(in: viewModel)
            do { try await Task.sleep(for: .milliseconds(150)) } catch { break }
        }
    }
}

struct EditorAudioBusPicker: View {
    let binding: Binding<String>
    let configuration: AudioMixerConfiguration
    @Environment(\.theme) private var theme

    var body: some View {
        let names = Dictionary(uniqueKeysWithValues: configuration.buses.map { ($0.id, $0.name) })
        let current = configuration.resolvedBus(binding.wrappedValue.isEmpty ? nil : binding.wrappedValue)
        return VStack(alignment: .leading, spacing: 4) {
            EditorEnumField(cases: configuration.buses.map(\.id), selection: Binding(
                get: { names[current] == nil ? AudioMixerConfiguration.masterID : current },
                set: { binding.wrappedValue = $0 }
            ), accessibilityID: "AdaEditor.AudioSource.Bus", labels: names, localizesValues: false)
            if names[current] == nil {
                Text(L10n.tr("Missing audio bus. Using Master.")).font(.system(size: 11))
                    .foregroundColor(theme.editorColors.controlWarning)
            }
        }
    }
}
