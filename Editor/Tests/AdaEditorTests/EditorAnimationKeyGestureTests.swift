@_spi(AdaEngine) import AdaEngine
import Foundation
import Math
import Testing

@testable import AdaEditor

extension EditorAnimationAuthoringTests {
    @Test("One wide key gesture moves, removes or inserts an entire selection in one undo step")
    func wideKeyGestures() throws {
        let fixture = try graphRequestFixture()
        let workspace = fixture.workspace
        defer { workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        let count = 257
        let nodes: [AnimationRigBinding.Node] = (0...count).map { index in
            .init(id: "bone\(index)", restTranslation: .zero, restRotation: [0, 0, 0, 1], restScale: [1, 1, 1])
        }
        let tracks: [AnimationLibraryTrack] = (0...count).map { index in
            .init(id: "t\(index)", nodeID: nodes[index].id, channel: .translation, keys: [
                .init(id: "a", time: 0.25, value: [1, 2, 3]), .init(id: "b", time: 1, value: [4, 5, 6]),
            ])
        }
        let original = AnimationLibrary(
            binding: .init(sourceAsset: workspace.document.relativePath, nodes: nodes),
            clips: [.init(id: "many", name: "Many", duration: 2, tracks: tracks)]
        )
        let document = try fixture.service.create("Assets/Many.animlib", library: original)
        // The synthetic binding is wider than the imported rig. Exercise document edits without a viewport.
        workspace.preview.asset = nil
        workspace.library = document
        workspace.mode = .keys
        let model = workspace.timeline
        model.selectedKeys = Set(tracks.prefix(count).map { .init(track: $0.id, key: "a") })
        model.beginKeyDrag()
        model.dragDelta = 1
        model.endKeyDrag()
        try #require(model.error.isEmpty)
        let moved = document.library
        let changed = moved.clips[0].tracks
        #expect(changed.map(\.id) == tracks.map(\.id))
        #expect(changed.last == tracks.last)
        #expect(changed.prefix(count).allSatisfy { $0.keys.last?.id == "a" && $0.keys.last?.time == 1.25 })
        try document.undo(expectedRevision: document.revision)
        #expect(!document.canUndo)
        #expect(document.library == original)
        try document.redo(expectedRevision: document.revision)
        #expect(document.library == moved)
        try model.deleteKeys()
        #expect(model.selectedKeys.isEmpty)
        #expect(document.library.clips[0].tracks.prefix(count).allSatisfy { $0.keys.count == 1 && $0.keys.first?.id == "b" })
        try document.undo(expectedRevision: document.revision)
        #expect(document.library == moved)
        model.selectedNodes = Set(nodes.prefix(count).map(\.id))
        model.seek(0.75)
        try model.insertKeys(channels: [.translation, .scale, .rotation])
        let inserted = document.library.clips[0].tracks
        #expect(inserted.count == 3 * count + 1)
        #expect(inserted.filter { $0.keys.first?.time == 0.75 }.count == 3 * count)
        try document.undo(expectedRevision: document.revision)
        #expect(document.library == moved)
    }

    @Test("Moving one track keeps track order and a bad reference rolls back the entire gesture")
    func keyGesturePreservesTrackOrder() async throws {
        let fixture = try graphRequestFixture()
        defer { fixture.workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        let document = try await fixture.service.extract(
            path: "Assets/Order.animlib", modelPath: fixture.workspace.document.relativePath, clipName: "Walk", name: "Order"
        )
        fixture.workspace.library = document
        fixture.workspace.mode = .keys
        let model = fixture.workspace.timeline
        let tracks = try #require(model.clip?.tracks)
        let track = try #require(tracks.first)
        let first = try #require(track.keys.first)
        let next = try #require(track.keys.dropFirst().first)
        let delta = (next.time - first.time) / 2
        let reference = EditorAnimationTimelineModel.Key(track: track.id, key: first.id)
        model.selectedKeys = [reference]
        model.beginKeyDrag()
        model.dragDelta = delta
        model.endKeyDrag()
        try #require(model.error.isEmpty)
        #expect(model.clip?.tracks.map(\.id) == tracks.map(\.id))
        let revision = document.revision
        model.selectedKeys.insert(.init(track: track.id, key: "missing"))
        model.beginKeyDrag()
        model.dragDelta = delta / 2
        model.endKeyDrag()
        #expect(!model.error.isEmpty)
        #expect(document.revision == revision)
        #expect(model.selectedKeys.count == 2)
        model.selectedKeys = [reference]
        model.beginKeyDrag()
        model.dragDelta = delta
        model.endKeyDrag()
        #expect(!model.error.isEmpty)
        #expect(document.revision == revision)
        #expect(try Data(contentsOf: fixture.modelURL) == fixture.original)
    }

    @Test("An unkeyed pose can be previewed even when the authored library is full")
    func denseLibraryPose() throws {
        try exerciseBonePose(keyCount: 100_000, iterations: 2)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAEDITOR_RESPONSIVENESS"] == "1"))
    func denseBonePoseLatency() throws {
        try exerciseBonePose(keyCount: 80_000, iterations: 60)
    }

    private func exerciseBonePose(keyCount: Int, iterations: Int) throws {
        let fixture = try graphRequestFixture()
        let workspace = fixture.workspace
        defer { workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        var library = try #require(workspace.sourceLibrary)
        let nodeIndex = try #require(library.binding.nodes.firstIndex { $0.name == "UpperArm.L" })
        let nodeID = library.binding.nodes[nodeIndex].id
        let measuring = keyCount == 80_000
        let keys = (0..<keyCount).map { AnimationLibraryKey(id: "key-\($0)", time: Double($0) / 1000, value: [Float($0 % 100) / 100, 2, 3]) }
        let track = AnimationLibraryTrack(id: "dense-track", nodeID: nodeID, channel: .translation, keys: keys)
        library.clips = [.init(id: "full", name: "Full", duration: 100, tracks: [track])]
        let document = try fixture.service.create("Assets/Full.animlib", library: library)
        workspace.library = document
        workspace.mode = .keys
        workspace.refreshLibrary()
        let world = World(name: "Dense bone posing")
        defer { withExtendedLifetime(world) {} }
        _ = try #require(workspace.preview.asset).instantiate(in: world)
        workspace.preview.bind(to: world)
        let model = workspace.timeline
        model.selectedNodes = [nodeID]
        model.seek(0.125)
        let revision = document.revision
        var samples: [Duration] = []
        for index in 0..<iterations {
            let start = ContinuousClock.now
            try model.setPose(.translation, values: [0, Float(index + 5), 0], components: [1])
            samples.append(start.duration(to: .now))
            let player = try #require(workspace.preview.capturedAnimationPlayer())
            #expect(player.poses[nodeIndex].translation == Vector3(0.25, Float(index + 5), 3))
            #expect(abs(player.time - 0.125) < 0.0000001)
        }
        if measuring { reportStudioLatency("unkeyed pose 80k", samples) }
        #expect(document.revision == revision)
        #expect(!document.canUndo)
        #expect(throws: (any Error).self) { try model.setPose(.rotation, values: [2, 2, 2, 2]) }
        #expect(workspace.preview.capturedAnimationPlayer()?.poses[nodeIndex].translation.y == Float(iterations + 4))
        model.resolveUnkeyedPose(key: false)
        #expect(workspace.preview.capturedAnimationPlayer()?.poses[nodeIndex].translation == Vector3(0.25, 2, 3))
        if measuring {
            var commits: [Duration] = []
            let key = EditorAnimationTimelineModel.Key(track: "dense-track", key: "key-500")
            model.selectedKeys = [key]
            for _ in 0..<12 {
                model.beginKeyDrag()
                model.dragDelta = 0.00025
                let start = ContinuousClock.now
                model.endKeyDrag()
                commits.append(start.duration(to: .now))
                try #require(model.error.isEmpty)
                #expect(document.library.clips.first?.tracks.first?.keys[500].time == 0.50025)
                try document.undo(expectedRevision: document.revision)
                workspace.refreshLibrary()
                #expect(document.library.clips.first?.tracks.first?.keys[500].time == 0.5)
            }
            reportStudioLatency("commit dense key 80k", commits)
        }
        #expect(try Data(contentsOf: fixture.modelURL) == fixture.original)
    }
}
