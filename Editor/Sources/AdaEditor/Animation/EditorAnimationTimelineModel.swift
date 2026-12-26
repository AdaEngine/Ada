@_spi(AdaEngine) import AdaEngine
import Foundation
import Observation

/// Selection and gesture drafts belong to the open asset; every committed edit uses its shared service.
@Observable @MainActor
final class EditorAnimationTimelineModel {
    struct Key: Hashable { var track: String; var key: String }
    struct Row: Identifiable {
        var id: String
        var nodeID: String
        var label: String
        var depth: Int
        var channel: AnimationLibraryTrack.Channel?
        var track: AnimationLibraryTrack?
        var summaryTracks: [AnimationLibraryTrack] = []
    }
    @ObservationIgnored weak var workspace: EditorAnimationAssetWorkspace?
    var selectedNodes: Set<String> = [] { didSet { synchronizeBoneSelection() } }
    var selectedKeys: Set<Key> = []
    var selectedTrackID: String?
    var selectedChannel: AnimationLibraryTrack.Channel?
    var expandedChannels: Set<String> = []
    var collapsedNodes: Set<String> = []
    var search = ""
    var selectedOnly = false
    var animatedOnly = false
    var channelFilter = "all"
    var showsModelPanel = true
    var modelPanelWidth: Float = 220
    var rigControlsPanelFraction: Float = 0.34
    var inspectorMode = "selection"
    private var requestedVerticalOffset: Float = 0
    var verticalOffset: Float {
        get { verticalOffset(rowCount: rows.count) }
        set { requestedVerticalOffset = newValue.isFinite ? max(0, newValue) : 0 }
    }
    func verticalOffset(rowCount: Int, viewportHeight: Float? = nil) -> Float {
        let height = viewportHeight ?? viewportSize.height
        return min(requestedVerticalOffset, max(0, Float(rowCount) * EditorAnimationTimeline.rowHeight - height + EditorAnimationTimeline.rulerHeight))
    }

    var timeOffset: Double = 0
    var pixelsPerSecond: Float = 160
    var viewportSize = Size.zero {
        didSet {
            let wide = viewportSize.width >= EditorAnimationTimeline.wideTransportWidth
            if wide != hasWideTransport { hasWideTransport = wide }
        }
    }
    private(set) var hasWideTransport = false
    var snap: Double = 1 / 30
    var autoKey = false
    var speed: Double = 1
    var timeText = "0"
    var durationText = "1"
    var error = ""
    var dragDelta: Double = 0
    var marquee: Rect?
    var pointerEpoch: UInt64 = 0
    @ObservationIgnored var onCancelPointer: (() -> Void)?
    var poseValues: [String: [Float]] = [:]
    var poseRevision: String?
    struct PoseIdentity { let library: String; let clip: String; let time: Double; let revision: String }
    var poseIdentity: PoseIdentity?
    var queuedTime: Double?
    var queuedClip: String?
    var queuedMode: EditorAnimationAssetWorkspace.Mode?
    @ObservationIgnored private var selectionAnchor: String?
    @ObservationIgnored private var keyAnchor: Key?
    @ObservationIgnored private var dragRevision: String?
    @ObservationIgnored private var dragClipID: String?
    @ObservationIgnored private var dragLibraryID: String?
    @ObservationIgnored private var dragMode: EditorAnimationAssetWorkspace.Mode?
    @ObservationIgnored private var dragKeys: Set<Key> = []
    @ObservationIgnored private var cachedRows: (inputs: TimelineRowInputs, rows: [Row])?

    var isEditable: Bool { workspace?.library?.isDiscarded == false && workspace?.mode != .clips }
    var library: AnimationLibrary? { isEditable ? workspace?.library?.library : workspace?.sourceLibrary }
    var clip: AnimationLibraryClip? {
        if isEditable {
            return library?.clips.first {
                $0.id == workspace?.library?.selectedClipID
            } ?? library?.clips.first
        }
        return library?.clips.first { $0.name == workspace?.sourceClip } ?? library?.clips.first
    }
    var duration: Double { clip?.duration ?? 0 }
    var time: Double {
        let clock = workspace?.preview.playbackTime ?? 0
        guard duration > 0, clock > duration else {
            return max(0, clock)
        }
        return clip?.repeats == true ? clock.truncatingRemainder(dividingBy: duration) : duration
    }
    var nodes: [AnimationRigBinding.Node] {
        library?.binding.nodes ?? workspace?.sourceLibrary?.binding.nodes ?? workspace?.preview.staticModelHierarchy?.nodes ?? []
    }
    var selectedNode: AnimationRigBinding.Node? { nodes.first { selectedNodes.contains($0.id) } }
    var selectedTrack: AnimationLibraryTrack? {
        let tracks = clip?.tracks ?? []
        if let track = tracks.first(where: { $0.id == selectedTrackID }), selectedNodes.isEmpty || selectedNodes.contains(track.nodeID) {
            return track
        }
        if !selectedNodes.isEmpty {
            return tracks.first { selectedNodes.contains($0.nodeID) && $0.channel == (selectedChannel ?? .rotation) }
                ?? (selectedChannel == nil ? tracks.first { selectedNodes.contains($0.nodeID) } : nil)
        }
        return tracks.first
    }
    var hasUnkeyedPose: Bool { !poseValues.isEmpty }

    var hierarchyRows: [Row] {
        hierarchyRows(matching: nil)
    }

    func hierarchyRows(matching matchesType: ((String) -> Bool)?) -> [Row] {
        let values = nodes
        let children = Dictionary(grouping: values, by: { $0.parentID ?? "" })
        let isFiltering = !search.isEmpty || matchesType != nil
        var allowed: Set<String> = []
        if isFiltering {
            let parents = values.reduce(into: [String: String]()) { $0[$1.id] = $1.parentID }
            for node in values where (matchesType?(node.id) ?? true) && (search.isEmpty || (node.name ?? node.id).localizedCaseInsensitiveContains(search)) {
                var current: String? = node.id
                while let id = current, allowed.insert(id).inserted { current = parents[id] }
            }
        }
        var stack = (children[""] ?? []).reversed().map { ($0, 0) }
        var result: [Row] = []
        var visited: Set<String> = []
        while let (node, depth) = stack.popLast() {
            guard visited.insert(node.id).inserted else { continue }
            if !isFiltering || allowed.contains(node.id) {
                result.append(.init(id: node.id, nodeID: node.id, label: node.name ?? node.id, depth: depth))
                if !collapsedNodes.contains(node.id) || isFiltering {
                    for child in (children[node.id] ?? []).reversed() { stack.append((child, depth + 1)) }
                }
            }
        }
        return result
    }

    var rows: [Row] {
        // Read every input even on a hit so observation follows changes to the
        // source, filters and language. Unchanged arrays share their storage.
        let inputs = TimelineRowInputs(
            nodes: nodes,
            tracks: clip?.tracks ?? [],
            expanded: expandedChannels,
            collapsed: collapsedNodes,
            search: search,
            selection: selectedOnly ? selectedNodes : nil,
            animatedOnly: animatedOnly,
            channel: channelFilter,
            language: EditorLocalization.shared.language
        )
        if let cachedRows, cachedRows.inputs == inputs {
            return cachedRows.rows
        }

        let tracks = Dictionary(grouping: inputs.tracks, by: \.nodeID)
        let result = hierarchyRows.flatMap { row -> [Row] in
            if selectedOnly && !selectedNodes.contains(row.nodeID) {
                return []
            }
            if animatedOnly && tracks[row.nodeID, default: []].isEmpty {
                return []
            }
            var row = row
            row.summaryTracks = tracks[row.nodeID] ?? []
            guard expandedChannels.contains(row.nodeID) || channelFilter != "all" else {
                return [row]
            }
            let channels: [AnimationLibraryTrack.Channel] =
                [.translation, .rotation, .scale]
                + (tracks[row.nodeID, default: []].contains { $0.channel == .weights } ? [.weights] : [])
            return [row]
                + channels.filter { channelFilter == "all" || $0.rawValue == channelFilter }.map { channel in
                    .init(
                        id: row.nodeID + ":" + channel.rawValue,
                        nodeID: row.nodeID,
                        label: L10n.tr(channel.rawValue),
                        depth: row.depth + 1,
                        channel: channel,
                        track: tracks[row.nodeID]?.first { $0.channel == channel }
                    )
                }
        }
        cachedRows = (inputs, result)
        return result
    }

    func selectNode(_ id: String, additive: Bool = false, range: Bool = false, visibleOrder: [String]? = nil) {
        let order = range ? visibleOrder ?? hierarchyRows.map(\.nodeID) : []
        if let anchor = selectionAnchor, let first = order.firstIndex(of: anchor), let last = order.firstIndex(of: id) {
            selectedNodes.formUnion(order[min(first, last)...max(first, last)])
        } else if additive {
            if !selectedNodes.insert(id).inserted { selectedNodes.remove(id) }
        } else {
            selectedNodes = [id]
        }
        finishNodeSelection(anchor: id)
    }

    private func finishNodeSelection(anchor id: String) {
        selectionAnchor = id
        selectedTrackID = nil
        selectedChannel = nil
        keyAnchor = nil
        selectedKeys = []
        inspectorMode = "selection"
        workspace?.preview.showsBones = true
    }

    func selectSubtree(_ id: String) {
        let children = Dictionary(grouping: nodes, by: { $0.parentID })
        var selection: Set<String> = [id]
        var pending = [id]
        while let parent = pending.popLast() {
            for node in children[parent] ?? [] where selection.insert(node.id).inserted {
                pending.append(node.id)
            }
        }
        // Publish only the final selection to the bone overlay.
        selectedNodes = selection
        finishNodeSelection(anchor: id)
    }

    func seek(_ value: Double, discardPose: Bool = false) {
        guard value.isFinite else {
            return
        }
        if hasUnkeyedPose && !discardPose {
            queuedTime = value
            return
        }
        if !poseValues.isEmpty { poseValues.removeAll() }
        poseRevision = nil
        poseIdentity = nil
        let clamped = max(0, min(duration, value))
        workspace?.preview.playsAnimation = false
        workspace?.applyModePreview(at: clamped)
        timeText = String(format: "%.4f", clamped)
    }

    func step(_ direction: Double, byKey: Bool) {
        let current = time
        guard byKey else {
            seek(current + direction * (snap > 0 ? snap : 1 / 30))
            return
        }
        let forward = direction > 0
        var next = forward ? duration : 0
        for track in clip?.tracks ?? [] {
            if forward {
                let index = track.keyBoundary(at: current + 0.000001, after: true)
                if index < track.keys.count { next = min(next, track.keys[index].time) }
            } else {
                let index = track.keyBoundary(at: current - 0.000001)
                if index > 0 { next = max(next, track.keys[index - 1].time) }
            }
        }
        seek(next)
    }

    func selectClip(_ id: String) {
        if hasUnkeyedPose {
            queuedClip = id
            return
        }
        let clock = time
        if let clip = workspace?.library?.library.clips.first(where: { $0.id == id }) {
            workspace?.mode = .keys
            workspace?.library?.selectedClipID = clip.id
        } else if let clip = workspace?.sourceLibrary?.clips.first(where: { $0.id == id }) {
            workspace?.mode = .clips
            workspace?.sourceClip = clip.name
        }
        selectedKeys = []
        selectedTrackID = nil
        selectedChannel = nil
        keyAnchor = nil
        seek(min(clock, duration))
        durationText = String(format: "%.5g", duration)
    }

    func resolveUnkeyedPose(key: Bool, cancel: Bool = false) {
        if cancel {
            queuedTime = nil
            queuedClip = nil
            queuedMode = nil
            return
        }
        if key { perform { try insertKeys(channels: [.translation, .rotation, .scale]) }; if !error.isEmpty {
            return
        } }
        poseValues = [:]
        poseRevision = nil
        poseIdentity = nil
        workspace?.refreshLibrary()
        let nextTime = queuedTime
        let nextClip = queuedClip
        let nextMode = queuedMode
        queuedTime = nil; queuedClip = nil; queuedMode = nil
        if let nextClip { selectClip(nextClip) }
        if let nextTime { seek(nextTime) }
        if let nextMode { workspace?.mode = nextMode; inspectorMode = nextMode == .graph ? "graph" : "selection" }
    }

    func keys(in row: Row, timeRange: ClosedRange<Double>? = nil) -> [(Key, AnimationLibraryKey)] {
        (row.track.map { [$0] } ?? row.summaryTracks).flatMap { track in
            guard let timeRange else {
                return track.keys.map {
                    (Key(track: track.id, key: $0.id), $0)
                }
            }
            func visible(_ range: ClosedRange<Double>) -> [(Key, AnimationLibraryKey)] {
                track.keys[track.indices(in: range)].map { (Key(track: track.id, key: $0.id), $0) }
            }
            var result = visible(timeRange)
            if dragDelta != 0 {
                let present = Set(result.map(\.0))
                result += visible((timeRange.lowerBound - dragDelta)...(timeRange.upperBound - dragDelta)).filter {
                    selectedKeys.contains($0.0) && !present.contains($0.0)
                }
            }
            return result
        }
    }

    func selectKey(_ reference: Key, additive: Bool = false, range: Bool = false) {
        if range, let anchor = keyAnchor,
            let first = clip?.tracks.first(where: { $0.id == anchor.track })?.keys.first(where: { $0.id == anchor.key }),
            let last = clip?.tracks.first(where: { $0.id == reference.track })?.keys.first(where: { $0.id == reference.key }) {
            let span = min(first.time, last.time)...max(first.time, last.time)
            let tracks = Set([anchor.track, reference.track])
            selectedKeys.formUnion(
                (clip?.tracks ?? []).filter { tracks.contains($0.id) }.flatMap { track in
                    track.keys[track.indices(in: span)].map { Key(track: track.id, key: $0.id) }
                }
            )
        } else if !additive {
            selectedKeys = [reference]
        } else if !selectedKeys.insert(reference).inserted {
            selectedKeys.remove(reference)
        }
        keyAnchor = reference
        selectedTrackID = selectedKeys.contains(reference) ? reference.track : selectedKeys.min { $0.track < $1.track }?.track
        let tracks = Set(selectedKeys.map(\.track))
        selectedNodes = Set((clip?.tracks ?? []).filter { tracks.contains($0.id) }.map(\.nodeID))
        if let track = selectedTrack {
            selectedChannel = track.channel
            reveal(track.nodeID)
        }
        inspectorMode = "key"
    }

    func reveal(_ id: String) {
        let parents = nodes.reduce(into: [String: String]()) { $0[$1.id] = $1.parentID }
        var current = parents[id]
        var visited: Set<String> = []
        while let value = current, visited.insert(value).inserted { collapsedNodes.remove(value); current = parents[value] }
    }

    func beginKeyDrag() {
        dragRevision = workspace?.library?.revision
        dragClipID = clip?.id
        dragLibraryID = library?.id
        dragMode = workspace?.mode
        // Snapshot the set by value. Most drags touch a handful of keys.
        dragKeys = selectedKeys
        dragDelta = 0
    }

    func endKeyDrag(cancel: Bool = false) {
        defer { dragKeys = []; dragDelta = 0; dragRevision = nil; dragClipID = nil; dragLibraryID = nil; dragMode = nil }
        guard !cancel, dragDelta != 0, !dragKeys.isEmpty, let dragClipID else {
            return
        }
        guard clip?.id == dragClipID, library?.id == dragLibraryID, workspace?.mode == dragMode, let dragRevision else {
            error = L10n.tr("Animation selection changed during the drag.")
            return
        }
        perform {
            guard isEditable, let workspace, let document = workspace.library, let service = workspace.service else {
                throw AnimationAuthoringError(.conflict, itemID: "timeline", message: L10n.tr("Extract an editable copy before changing keys."))
            }
            let move = try service.moveKeys(
                in: document, clipID: dragClipID, expectedRevision: dragRevision, selection: selectionByTrack(dragKeys), by: dragDelta
            )
            workspace.refreshLibrary(retiming: move)
        }
    }

    func cancelPointer() {
        pointerEpoch &+= 1
        onCancelPointer?()
        endKeyDrag(cancel: true)
        marquee = nil
    }

    func apply(_ edits: [AnimationEdit], revision: String? = nil) throws {
        guard isEditable, let workspace, let document = workspace.library, let service = workspace.service else {
            throw AnimationAuthoringError(.conflict, itemID: "timeline", message: L10n.tr("Extract an editable copy before changing keys."))
        }
        _ = try service.apply(path: document.relativePath, expectedRevision: revision ?? document.revision, operations: edits)
        workspace.refreshLibrary()
    }

    func configureDuration(_ value: Double) throws {
        guard let clip else {
            return
        }
        try apply([.init(kind: .configureClip, clipID: clip.id, duration: value)])
    }

    func deleteKeys() throws {
        guard !selectedKeys.isEmpty else {
            return
        }
        let selection = selectionByTrack(selectedKeys)
        try editTracks(revision: nil) { tracks in
            var remaining = selectedKeys.count
            for index in tracks.indices {
                guard let ids = selection[tracks[index].id] else { continue }
                let before = tracks[index].keys.count
                tracks[index].keys.removeAll { ids.contains($0.id) }
                remaining -= before - tracks[index].keys.count
            }
            guard remaining == 0 else {
                throw AnimationAuthoringError(.missingKey, itemID: "timeline", message: "Key does not exist.")
            }
        }
        selectedKeys = []
    }

    private func editTracks(revision: String?, _ change: (inout [AnimationLibraryTrack]) throws -> Void) throws {
        guard isEditable, let clip, let workspace, let document = workspace.library, let service = workspace.service else {
            throw AnimationAuthoringError(.conflict, itemID: "timeline", message: L10n.tr("Extract an editable copy before changing keys."))
        }
        try service.editTracks(in: document, clipID: clip.id, expectedRevision: revision ?? document.revision, change: change)
        workspace.refreshLibrary()
    }

    private func selectionByTrack(_ references: Set<Key>) -> [String: Set<String>] {
        var selection: [String: Set<String>] = [:]
        for reference in references { selection[reference.track, default: []].insert(reference.key) }
        return selection
    }

    func perform(_ action: () throws -> Void) {
        do { try action(); error = "" } catch { self.error = error.localizedDescription }
    }

    func insertKeys(channels requestedChannels: [AnimationLibraryTrack.Channel]? = nil) throws {
        guard let library, let clip, let workspace else {
            return
        }
        let channels = requestedChannels ?? selectedChannel.map { [$0] } ?? [.translation, .rotation, .scale]
        try requirePoseTarget()
        let clock = time
        let sampled = try workspace.preview.sampleClip(clip, in: library, at: clock)
        var hasChanges = false
        try editTracks(revision: poseRevision) { tracks in
            var indices: [String: [AnimationLibraryTrack.Channel: Int]] = [:]
            for (index, track) in tracks.enumerated() {
                indices[track.nodeID, default: [:]][track.channel] = index
            }
            for (index, node) in library.binding.nodes.enumerated() {
                let selected = selectedNodes.contains(node.id)
                for channel in channels {
                    guard channel == .weights || node.restTranslation != nil else { continue }
                    let draft = poseValues[node.id + ":" + channel.rawValue]
                    guard selected || draft != nil else { continue }
                    let values = draft ?? (channel == .weights ? sampled.morphWeights[index] : components(of: sampled, index: index, channel: channel))
                    guard !values.isEmpty else { continue }
                    let target = indices[node.id]?[channel] ?? tracks.count
                    if target == tracks.count {
                        indices[node.id, default: [:]][channel] = target
                        tracks.append(.init(nodeID: node.id, channel: channel))
                    }
                    tracks[target].insertOrUpdateKey(at: clock, values: values)
                    hasChanges = true
                }
            }
        }
        guard hasChanges else {
            return
        }
        let hadPose = hasUnkeyedPose
        poseValues = poseValues.filter { entry in !channels.contains { entry.key.hasSuffix(":" + $0.rawValue) } }
        if poseValues.isEmpty {
            poseRevision = nil
            poseIdentity = nil
            if hadPose { workspace.refreshLibrary() }
        } else if let identity = poseIdentity, let revision = workspace.library?.revision {
            poseRevision = revision
            poseIdentity = .init(library: identity.library, clip: identity.clip, time: identity.time, revision: revision)
        }
    }

    func requestMode(_ mode: EditorAnimationAssetWorkspace.Mode) {
        if hasUnkeyedPose {
            queuedMode = mode
            return
        }
        workspace?.mode = mode
        inspectorMode = mode == .graph ? "graph" : "selection"
    }

    func synchronizeBoneSelection() {
        let selection = selectedNodes
        var indices = Set<Int>()
        for (index, node) in nodes.enumerated() where selection.contains(node.id) {
            indices.insert(index)
        }
        workspace?.preview.selectedNodeIndices = indices
    }
}

private struct TimelineRowInputs: Equatable {
    let nodes: [AnimationRigBinding.Node]
    let tracks: [AnimationLibraryTrack]
    let expanded: Set<String>
    let collapsed: Set<String>
    let search: String
    let selection: Set<String>?
    let animatedOnly: Bool
    let channel: String
    let language: EditorLanguage
}

private extension AnimationLibraryTrack {
    mutating func insertOrUpdateKey(at time: Double, values: [Float]) {
        let tolerance = 0.0000001
        let first = keyBoundary(at: time - tolerance)
        let insertion = keyBoundary(at: time)
        for index in first..<keys.count {
            if abs(keys[index].time - time) < tolerance {
                keys[index].value = values
                return
            }
            if keys[index].time >= time { break }
        }
        let tangent = interpolation == .cubicSpline ? Array(repeating: Float(0), count: values.count) : nil
        keys.insert(.init(time: time, value: values, incoming: tangent, outgoing: tangent), at: insertion)
    }

    /// Tracks are sorted by the authoring service. Find the first key at or
    /// after a bound, or strictly after it for inclusive upper endpoints.
    func keyBoundary(at time: Double, after: Bool = false) -> Int {
        var low = 0
        var high = keys.count
        while low < high {
            let middle = (low + high) / 2
            let candidate = keys[middle].time
            if candidate < time || (after && candidate == time) {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }

    func indices(in range: ClosedRange<Double>) -> Range<Int> {
        keyBoundary(at: range.lowerBound)..<keyBoundary(at: range.upperBound, after: true)
    }
}
