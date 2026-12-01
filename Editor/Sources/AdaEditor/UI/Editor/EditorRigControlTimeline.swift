@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

struct EditorRigControlTimeline: View {
    let workspace: EditorAnimationAssetWorkspace
    @Environment(\.theme) private var theme
    @State private var keyTime: String?
    @State private var selectedTrack: TrackSelection?
    @State private var selectedKey: KeySelection?
    private var timeline: EditorAnimationTimelineModel { workspace.timeline }

    private struct TrackSelection: Equatable {
        let control: String
        let channel: AnimationRigControlTrack.Channel
    }

    private struct KeySelection: Equatable {
        let track: TrackSelection
        let time: Double
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let document = workspace.library, let rig = workspace.rigDocument?.value, let clip = timeline.clip {
                ScrollView(.horizontal, showsIndicators: true) { transport(document, clip: clip).fixedSize(horizontal: true, vertical: false) }.frame(
                    height: 34
                )
                GeometryReader { viewport in
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(spacing: 1) {
                            trackHeader(clip)
                            ForEach(rig.controls) { control in
                                ForEach(AnimationRigControlTrack.Channel.allCases, id: \.self) { channel in
                                    trackRow(control, channel: channel, rig: rig, clip: clip)
                                }
                            }
                        }
                        .frame(width: viewport.size.width)
                        .overlay(anchor: .topLeading) {
                            TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
                                let width = max(1, viewport.size.width - 173)
                                let duration = max(0.001, clip.duration)
                                RectangleShape().fill(theme.editorColors.blue)
                                    .frame(width: 1, height: 26 + Float(rig.controls.count * AnimationRigControlTrack.Channel.allCases.count) * 27)
                                    .offset(x: 167 + Float(timeline.time / duration) * width)
                            }.allowsHitTesting(false)
                        }
                    }.frame(width: viewport.size.width, height: viewport.size.height)
                }.frame(minHeight: 84, maxHeight: .infinity).accessibilityIdentifier("AdaEditor.Rig.Timeline")
                if selectedKey != nil {
                    HStack(spacing: 5) {
                        button("Move Key Here") { try editSelectedKey(clip, rig: rig, to: timeline.time) }.disabled(workspace.rigUnkeyed != nil)
                        button("Delete Key") { try editSelectedKey(clip, rig: rig, to: nil) }.disabled(workspace.rigUnkeyed != nil)
                    }
                }
            } else {
                Text(L10n.tr("Open an editable clip to key a rig control.")).font(.system(size: 11))
                TextField(L10n.tr("Animation library path"), text: Binding(get: { workspace.libraryPath }, set: { workspace.libraryPath = $0 }))
                    .textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors)).frame(height: 30)
                HStack(spacing: 6) {
                    button("Open Library") {
                        try workspace.openLibrary()
                        workspace.mode = .rigKeys
                    }
                    button("New Animation") {
                        workspace.run {
                            try await workspace.extract(fromRest: true)
                            workspace.mode = .rigKeys
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: timeline.clip?.id) { _, _ in
            keyTime = nil
            selectedTrack = nil
            selectedKey = nil
        }
    }

    private func transport(_ document: EditorAnimationLibraryDocument, clip: AnimationLibraryClip) -> some View {
        HStack(spacing: 5) {
            EditorEnumField(
                cases: document.library.clips.map(\.id),
                selection: Binding(
                    get: { document.selectedClipID ?? clip.id },
                    set: { value in
                        timeline.perform {
                            try workspace.requireNoUnkeyedPose()
                            document.selectedClipID = value
                            workspace.applyModePreview()
                        }
                    }
                ),
                accessibilityID: "AdaEditor.Rig.Clip",
                labels: Dictionary(uniqueKeysWithValues: document.library.clips.map { ($0.id, $0.name) }),
                localizesValues: false
            ).frame(width: 140)
            button(workspace.preview.playsAnimation ? "Pause" : "Play") { togglePlayback() }.disabled(workspace.rigUnkeyed != nil)
            button("Key") {
                let channel = selectedTrack?.control == workspace.selectedRigControl ? selectedTrack?.channel : nil
                try workspace.insertSelectedRigKey(channel: channel)
            }.disabled(workspace.selectedRigControl == nil)
            button("Auto Key", selected: timeline.autoKey) { timeline.autoKey.toggle() }
            if workspace.rigUnkeyed != nil { button("Revert") { workspace.revertRigKeyDraft() } }
            button("Save") { try document.save(expectedRevision: document.revision) }.disabled(!document.isDirty || workspace.rigUnkeyed != nil)
            TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
                TextField(
                    L10n.tr("Time"),
                    text: Binding(
                        get: { keyTime ?? String(format: "%.3f", timeline.time) },
                        set: { value in
                            workspace.preview.playsAnimation = false
                            keyTime = value
                        }
                    ),
                    onSubmit: { if let keyTime, let value = Double(keyTime), value.isFinite { seek(value) } }
                )
                .textFieldStyle(EditorAnimationFieldStyle(colors: theme.editorColors))
                .accessibilityIdentifier("AdaEditor.Rig.Time")
            }.frame(width: 74, height: 30)
        }
    }

    private func trackHeader(_ clip: AnimationLibraryClip) -> some View {
        HStack(spacing: 1) {
            Text(L10n.tr("Rig Controls")).font(.system(size: 11)).frame(width: 154, height: 26, alignment: .leading).padding(.leading, 6)
            GeometryReader { view in
                HStack(spacing: 0) {
                    Text("0").font(.system(size: 10)).padding(.leading, 4)
                    Spacer(minLength: 0)
                    Text(String(format: "%.2f s", clip.duration)).font(.system(size: 10)).padding(.trailing, 4)
                }.frame(height: 26).background(theme.editorColors.surface).gesture(
                    DragGesture(minimumDistance: 0).onChanged { value in
                        if view.size.width > 0 { seek(Double(value.location.x / view.size.width) * clip.duration) }
                    }
                )
            }.frame(height: 26)
        }
    }

    private func trackRow(
        _ control: AnimationRigGraph.Control,
        channel: AnimationRigControlTrack.Channel,
        rig: AnimationRigGraph,
        clip: AnimationLibraryClip
    ) -> some View {
        let track = TrackSelection(control: control.id, channel: channel)
        let selected = workspace.selectedRigControl == control.id && (selectedTrack?.control != control.id || selectedTrack == track)
        let times = clip.rigTracks?.first { $0.rigID == rig.id && $0.controlID == control.id && $0.channel == channel }?.keys.map(\.time) ?? []
        let label = control.name + " · " + L10n.tr(channel == .position ? "Position" : "Rotation")
        return HStack(spacing: 1) {
            button(label, selected: selected, localized: false) {
                workspace.selectedRigControl = control.id
                selectedTrack = track
                selectedKey = nil
            }.frame(width: 160)
            GeometryReader { view in
                let duration = max(0.001, clip.duration)
                let width = max(1, view.size.width - 12)
                ZStack(anchor: .topLeading) {
                    RectangleShape().fill(selected ? theme.editorColors.blue.opacity(0.14) : theme.editorColors.surfaceElevated)
                    ForEach(times, id: \.self) { time in
                        let key = KeySelection(track: track, time: time)
                        Button {
                            workspace.selectedRigControl = control.id
                            selectedTrack = track
                            selectedKey = key
                            seek(time)
                        } label: {
                            RectangleShape().fill(selectedKey == key ? theme.editorColors.text : theme.editorColors.blue).frame(width: 7, height: 7)
                                .rotationEffect(.degrees(45)).frame(width: 14, height: 24)
                        }
                        .accessibilityIdentifier("AdaEditor.Rig.Key.\(control.id).\(channel.rawValue).\(time)")
                        .offset(x: Float(time / duration) * width, y: 1)
                    }
                }
            }.frame(height: 26)
        }
    }

    private func editSelectedKey(_ clip: AnimationLibraryClip, rig: AnimationRigGraph, to time: Double?) throws {
        try workspace.requireNoUnkeyedPose()
        guard let selection = selectedKey else {
            return
        }
        var tracks = clip.rigTracks ?? []
        for index in tracks.indices where tracks[index].rigID == rig.id && tracks[index].controlID == selection.track.control
            && tracks[index].channel == selection.track.channel {
            guard let key = tracks[index].keys.firstIndex(where: { $0.time == selection.time }) else { continue }
            if let time {
                guard time == selection.time || !tracks[index].keys.contains(where: { $0.time == time }) else {
                    throw AnimationAuthoringError(.conflict, itemID: tracks[index].id, message: L10n.tr("Another key occupies this time."))
                }
                tracks[index].keys[key].time = time
                tracks[index].keys.sort { $0.time < $1.time }
            } else {
                tracks[index].keys.remove(at: key)
            }
        }
        try timeline.apply([.init(kind: .setRigTracks, clipID: clip.id, rigTracks: tracks.filter { !$0.keys.isEmpty })])
        selectedKey = time.map { .init(track: selection.track, time: $0) }
    }

    private func togglePlayback() {
        if workspace.preview.playsAnimation {
            seek(timeline.time)
        } else {
            keyTime = nil
            workspace.preview.playsAnimation = true
            workspace.applyModePreview()
        }
    }

    private func seek(_ time: Double) {
        guard workspace.rigUnkeyed == nil, let clip = timeline.clip else {
            return
        }
        workspace.preview.playsAnimation = false
        timeline.seek(min(clip.duration, max(0, time)))
        keyTime = nil
    }

    private func button(_ title: String, selected: Bool = false, localized: Bool = true, _ action: @escaping () throws -> Void) -> some View {
        Button {
            timeline.perform(action)
        } label: {
            Text(localized ? L10n.tr(title) : title).font(.system(size: 11)).lineLimit(1)
        }.buttonStyle(EditorAnimationButtonStyle(colors: theme.editorColors, selected: selected))
    }
}
