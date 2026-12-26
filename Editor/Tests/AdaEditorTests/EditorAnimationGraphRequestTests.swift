@_spi(AdaEngine) import AdaEngine
import AdaScriptCompilerCore
@_spi(Internal) @testable import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

extension EditorAnimationAuthoringTests {
    @Test("Retiming a key samples the new time and preserves unchanged compiled values")
    func retimingPreservesValues() throws {
        let fixture = try graphRequestFixture()
        let workspace = fixture.workspace
        defer { workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        let asset = try #require(workspace.preview.asset)
        let world = World(name: "Timeline retiming")
        defer { withExtendedLifetime(world) {} }
        _ = asset.instantiate(in: world)
        workspace.preview.bind(to: world)
        var library = try #require(workspace.sourceLibrary)
        let node = try #require(library.binding.nodes.firstIndex { $0.name == "UpperArm.L" })
        let nodeID = library.binding.nodes[node].id
        let track = AnimationLibraryTrack(id: "hand", nodeID: nodeID, channel: .translation, keys: [
            .init(id: "start", time: 0, value: [0, 0, 0]),
            .init(id: "middle", time: 1, value: [3, 0, 0]),
            .init(id: "last", time: 2, value: [6, 0, 0]),
        ])
        library.clips = [
            .init(id: "wave", name: "Wave", duration: 3, tracks: [
                .init(id: "empty", nodeID: nodeID, channel: .rotation), track,
            ]),
        ]
        let document = try fixture.service.create("Assets/Timing.animlib", library: library)
        workspace.library = document
        workspace.mode = .keys
        workspace.refreshLibrary()
        let timeline = workspace.timeline
        timeline.seek(0.75)
        let name = library.runtimeName(for: "wave")
        func compiled() throws -> SkeletalAnimationTrack {
            let player = try #require(workspace.preview.capturedAnimationPlayer())
            return try #require(player.clips.first { $0.name == name }?.tracks.first)
        }
        let before = try compiled()
        timeline.selectedKeys = [.init(track: "hand", key: "middle")]
        func move(_ difference: Double) {
            timeline.beginKeyDrag()
            timeline.dragDelta = difference
            timeline.endKeyDrag()
        }
        move(0.5)
        try #require(timeline.error.isEmpty)
        let after = try compiled()
        #expect(after.times == [0, 1.5, 2])
        #expect(before.times == [0, 1, 2])
        #expect(workspace.preview.capturedAnimationPlayer()?.poses[node].translation.x == 1.5)
        let sameStorage = before.values.withUnsafeBufferPointer { previous in
            after.values.withUnsafeBufferPointer { current in previous.baseAddress == current.baseAddress }
        }
        #expect(sameStorage)
        let revision = document.revision
        for invalid in [Double.nan, .infinity, -2, 1.75, 0.5] {
            move(invalid)
            #expect(!timeline.error.isEmpty)
            #expect(document.revision == revision)
            #expect(try compiled().times == after.times)
        }
        move(1)
        try #require(timeline.error.isEmpty)
        let crossed = try compiled()
        #expect(crossed.times == [0, 2, 2.5])
        #expect(crossed.values.map(\.x) == [0, 6, 3])
        try document.undo(expectedRevision: document.revision)
        workspace.refreshLibrary()
        #expect(try compiled().times == after.times)
        #expect(try Data(contentsOf: fixture.modelURL) == fixture.original)
    }

    @Test("A timeline seek samples the requested bone pose once")
    func seekSamplesOnePose() throws {
        let fixture = try graphRequestFixture()
        defer { fixture.workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        let workspace = fixture.workspace
        let asset = try #require(workspace.preview.asset)
        let world = World(name: "Timeline pose")
        _ = asset.instantiate(in: world)
        workspace.preview.bind(to: world)
        workspace.mode = .clips
        workspace.sourceClip = "Walk"
        workspace.applyModePreview()
        workspace.timeline.seek(0)
        var expected = try #require(workspace.preview.capturedAnimationPlayer())
        expected.seek(to: 0.25)
        workspace.timeline.seek(0.25)
        let actual = try #require(workspace.preview.capturedAnimationPlayer())
        #expect(actual.time == expected.time)
        #expect(actual.basePoseGeneration == expected.basePoseGeneration)
        #expect(actual.globalTransforms == expected.globalTransforms)
        #expect(!actual.isPlaying)
        #expect(!workspace.timeline.isEditable)
        #expect(try Data(contentsOf: fixture.modelURL) == fixture.original)
        withExtendedLifetime(world) {}
    }

    @Test("Bone hierarchy rows follow selection, filters, source replacement and key edits")
    func boneRowInputsRemainCurrent() throws {
        let fixture = try graphRequestFixture()
        defer { fixture.workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        var library = try #require(fixture.workspace.sourceLibrary)
        let model = fixture.workspace.timeline
        fixture.workspace.mode = .clips
        library.binding.nodes = [.init(id: "b", name: "Arm", parentID: "a"), .init(id: "a", name: "Root"), .init(id: "c", name: "Hand", parentID: "b")]
        let keys = [AnimationLibraryKey(id: "k", time: 1, value: [1, 0, 0])]
        let track = AnimationLibraryTrack(id: "t", nodeID: "b", channel: .translation, keys: keys)
        library.clips = [.init(id: "many", name: "Many", duration: 2, tracks: [track])]
        fixture.workspace.sourceLibrary = library
        #expect(model.rows.map(\.nodeID) == ["a", "b", "c"])
        model.selectSubtree("b")
        #expect(model.selectedNodes == ["b", "c"])
        #expect(fixture.workspace.preview.selectedNodeIndices == [0, 2])
        model.selectedOnly = true
        #expect(model.rows.map(\.nodeID) == ["b", "c"])
        model.selectNode("a")
        #expect(model.rows.map(\.nodeID) == ["a"])
        model.selectedOnly = false
        model.collapsedNodes = ["b"]
        #expect(model.rows.map(\.nodeID) == ["a", "b"])
        model.search = "hand"
        #expect(model.rows.map(\.nodeID) == ["a", "b", "c"])
        model.search = ""
        model.animatedOnly = true
        model.expandedChannels = ["b"]
        #expect(model.rows.count == 4)
        model.channelFilter = AnimationLibraryTrack.Channel.translation.rawValue
        let oldRow = try #require(model.rows.last)
        #expect(model.keys(in: oldRow).first?.1.time == 1)
        library.clips[0].tracks[0].keys[0].time = 1.5
        library.binding.nodes[0].name = "Forearm"
        fixture.workspace.sourceLibrary = library
        let newRows = model.rows
        #expect(newRows.count == 2)
        #expect(newRows.first?.label == "Forearm")
        let updated = try #require(newRows.last)
        #expect(model.keys(in: updated).first?.1.time == 1.5)
        model.step(1, byKey: true)
        #expect(model.timeText == "1.5000")
        fixture.workspace.sourceLibrary = nil
        #expect(model.rows.isEmpty)
    }

    @Test func anOpenLibraryCanCreateAnotherClipOnItsSourceRig() async throws {
        let fixture = try graphRequestFixture()
        defer { fixture.workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        let document = try await fixture.service.extract(
            path: "Assets/Robot.animlib",
            modelPath: fixture.workspace.document.relativePath,
            clipName: "Walk",
            name: "First"
        )
        try document.save(expectedRevision: document.revision)
        let asset = EditorAssetDocument(
            id: "asset:" + document.relativePath,
            title: "Robot.animlib",
            relativePath: document.relativePath,
            absolutePath: document.url.path,
            assetReference: "@res://Robot.animlib",
            kind: .animationLibrary,
            fileExtension: "animlib",
            byteCount: nil,
            modifiedAt: nil,
            errorMessage: nil
        )
        fixture.workbench.open(.asset(asset))
        let workspace = fixture.workbench.animationWorkspace(for: asset)
        defer { workspace.cancel() }
        workspace.library = document
        workspace.libraryPath = document.relativePath
        workspace.preview.asset = fixture.workspace.preview.asset
        workspace.configureLoadedAsset()
        workspace.clipName = "New pose"
        try await workspace.extract(fromRest: true)
        #expect(document.library.clips.count == 2)
        #expect(document.library.clips.last?.name == "New pose")
        #expect(document.selectedClipID == document.library.clips.last?.id)
        #expect(document.isDirty)
        #expect(try Data(contentsOf: fixture.modelURL) == fixture.original)
    }

    @Test("Scrubbing an imported bone preserves the mounted inspector and follows the sampled pose")
    func mountedTimelineScrub() async throws {
        let fixture = try graphRequestFixture()
        defer { fixture.workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        let workspace = fixture.workspace
        let asset = try #require(workspace.preview.asset)
        let world = World(name: "Mounted timeline")
        _ = asset.instantiate(in: world)
        workspace.preview.bind(to: world)
        workspace.mode = .clips
        workspace.sourceClip = "Walk"
        let model = workspace.timeline
        let bone = try #require(model.nodes.first { $0.restTranslation != nil })
        model.selectNode(bone.id, additive: false)
        workspace.applyModePreview()
        model.seek(0)
        let root = HStack(spacing: 0) {
            EditorAnimationTimeline(workspace: workspace)
            EditorAnimationInspector(workspace: workspace).frame(width: 350)
        }
        let container = UIContainerView(rootView: root)
        container.frame = Rect(x: 0, y: 0, width: 1_242, height: 720)
        container.bounds.size = container.frame.size
        func tick() async {
            await Task.yield()
            container.update(1.0 / 120.0)
            container.layoutIfNeeded()
        }
        for _ in 0..<8 { await tick() }
        let marker = UINodeSelector.accessibilityIdentifier("AdaEditor.AnimationTimeline.Input")
        let inspector = UINodeSelector.accessibilityIdentifier("AdaEditor.Animation.Inspector")
        let input = try container.uiNode(matching: marker)
        let sidebar = try container.uiNode(matching: inspector)
        let origin = Point(input.absoluteFrame.minX + EditorAnimationTimeline.labelsWidth, input.absoluteFrame.minY + 10)
        func send(_ phase: MouseEvent.Phase, _ offset: Float) {
            container.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: origin + Point(offset, 0), phase: phase, modifierKeys: [], time: 0))
        }
        send(.began, 15)
        for _ in 0..<4 { await tick() }
        let enabled = UILayoutDebugCounters.isEnabled
        UILayoutDebugCounters.isEnabled = true
        defer { UILayoutDebugCounters.isEnabled = enabled }
        UILayoutDebugCounters.reset()
        let count = ProcessInfo.processInfo.environment["ADAEDITOR_RESPONSIVENESS"] == "1" ? 60 : 4
        var samples: [Duration] = []
        for step in 1...count {
            let offset = 15 + 280 * Float(step) / Float(count)
            let start = ContinuousClock.now
            send(.changed, offset)
            await tick()
            samples.append(start.duration(to: .now))
            #expect(abs(model.time - Double(offset / model.pixelsPerSecond)) < 0.0001)
        }
        let work = UILayoutDebugCounters.snapshot
        print("Scrub counters n=\(count) rebuilds=\(work.rebuilds) measurements=\(work.sizeThatFitsCalls) layouts=\(work.layoutPasses)")
        reportStudioLatency("mounted timeline", samples)
        // The original inspector rebuilt the library, pose fields and selectors
        // three times (283 builders) on every move, even with no draft.
        #expect(work.rebuilds < count * 16)
        send(.ended, 295)
        for _ in 0..<4 { await tick() }
        let player = try #require(workspace.preview.capturedAnimationPlayer())
        #expect(model.time > 0)
        #expect(player.time == model.time)
        // The identifier belongs to the outer hit-testing modifier. Its
        // origin stays fixed while the inner one-pixel shape moves.
        var line = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.AnimationTimeline.Playhead"))
        while let child = line.children.first { line = child }
        #expect(line.absoluteFrame.width == 1)
        #expect(abs(line.absoluteFrame.minX - (origin.x + 295)) <= 1)
        #expect(model.selectedNodes == [bone.id])
        #expect(try container.uiNode(matching: marker).runtimeId == input.runtimeId)
        #expect(try container.uiNode(matching: inspector).runtimeId == sidebar.runtimeId)
        #expect(try Data(contentsOf: fixture.modelURL) == fixture.original)
        withExtendedLifetime(world) {}
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAEDITOR_RESPONSIVENESS"] == "1"))
    func denseBoneMarqueeLatency() throws {
        let fixture = try graphRequestFixture()
        defer { fixture.workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        let count = 256
        var library = try #require(fixture.workspace.sourceLibrary)
        library.binding.nodes = (0..<count).map { index in
            .init(id: "bone\(index)", name: "Bone \(index)", restTranslation: .zero, restRotation: [0, 0, 0, 1], restScale: [1, 1, 1])
        }
        let tracks: [AnimationLibraryTrack] = (0..<count).map { index in
            .init(id: "t\(index)", nodeID: "bone\(index)", channel: .translation, keys: [.init(id: "k\(index)", time: 1, value: [1, 0, 0])])
        }
        library.clips = [.init(id: "many", name: "Many", duration: 2, tracks: tracks)]
        fixture.workspace.sourceLibrary = library
        fixture.workspace.mode = .clips
        let model = fixture.workspace.timeline
        model.viewportSize = Size(width: 700, height: 200)
        model.pixelsPerSecond = 100
        model.verticalOffset = 160 * EditorAnimationTimeline.rowHeight + 4
        let input = EditorAnimationTimelineInputView(frame: Rect(origin: .zero, size: model.viewportSize))
        input.model = model
        let origin = Point(EditorAnimationTimeline.labelsWidth + 25, EditorAnimationTimeline.rulerHeight + 0.5 * EditorAnimationTimeline.rowHeight - 4)
        func mouse(_ phase: MouseEvent.Phase, at point: Point) {
            input.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
        }
        mouse(.began, at: origin)
        var samples: [Duration] = []
        for sample in 0..<61 {
            let point = origin + Point(Float(100 + sample), 2 * EditorAnimationTimeline.rowHeight)
            let start = ContinuousClock.now
            mouse(.changed, at: point)
            let elapsed = start.duration(to: .now)
            if sample > 0 { samples.append(elapsed) }
        }
        #expect(Set(model.selectedKeys.map(\.track)) == ["t160", "t161", "t162"])
        mouse(.cancelled, at: origin)
        #expect(model.selectedKeys.isEmpty)
        reportStudioLatency("marquee 256 tracks", samples)
    }

    @Test func denseTimelineUsesBoundedTimeQueriesAndRecordsRealPlayerScrubLatency() async throws {
        let fixture = try graphRequestFixture()
        defer { fixture.workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        let document = try await fixture.service.extract(
            path: "Assets/Dense.animlib",
            modelPath: fixture.workspace.document.relativePath,
            clipName: "Walk",
            name: "Dense"
        )
        let node = try #require(document.library.binding.nodes.first { $0.name == "UpperArm.L" })
        let keys = (0..<80_000).map { AnimationLibraryKey(id: "key-\($0)", time: Double($0) / 1000, value: [Float($0 % 100) / 100, 0, 0]) }
        let dense = AnimationLibraryClip(
            id: "dense",
            name: "Dense",
            duration: 80,
            tracks: [.init(id: "dense-track", nodeID: node.id, channel: .translation, keys: keys)]
        )
        try document.apply(
            [
                .init(kind: .removeClip, clipID: try #require(document.library.clips.first).id),
                .init(kind: .createClip, clip: dense)
            ],
            expectedRevision: document.revision
        )
        document.selectedClipID = dense.id
        fixture.workspace.library = document
        fixture.workspace.mode = .keys
        fixture.workspace.refreshLibrary()
        let world = World(name: "Dense timeline input")
        _ = try #require(fixture.workspace.preview.asset).instantiate(in: world)
        fixture.workspace.preview.bind(to: world)
        let model = fixture.workspace.timeline
        model.pixelsPerSecond = 100
        model.snap = 0
        let row = try #require(model.rows.first { $0.nodeID == node.id })
        #expect(model.keys(in: row, timeRange: 10...10.01).count == 11)
        let input = EditorAnimationTimelineInputView(frame: Rect(x: 0, y: 0, width: 800, height: 350))
        input.model = model
        var samples: [Duration] = []
        let started = ContinuousClock.now
        for index in 0..<100 {
            let began = ContinuousClock.now
            let point = Point(EditorAnimationTimeline.labelsWidth + Float(index % 50 + 1), 10)
            for phase in [MouseEvent.Phase.began, .changed, .ended] {
                input.onMouseEvent(MouseEvent(window: RID(), button: .left, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
            }
            samples.append(began.duration(to: .now))
        }
        let duration = started.duration(to: .now).components
        let milliseconds = (Double(duration.seconds) + Double(duration.attoseconds) / 1e18) * 1000 / 100
        reportStudioLatency("scrub 80000 keys", samples)
        print("Dense timeline: 80000 keys, 100 real-player ruler gestures, mean milliseconds per gesture: \(milliseconds)")
        #expect(abs(try #require(fixture.workspace.preview.capturedAnimationPlayer()).time - 0.5) < 0.000001)
        #expect(model.error.isEmpty)
        withExtendedLifetime(world) {}
    }

    @Test func documentedGraphToolEditsTheSameOpenWorkspaceAndKeepsLibraryRevisionSeparate() async throws {
        let fixture = try graphRequestFixture()
        defer { fixture.workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Documentation/Examples/StudioTools/AnimationHelper/AnimationHelper.ada")
        let source = AdaScriptSource(path: "AnimationHelper.ada", source: try String(contentsOf: url, encoding: .utf8))
        let schema = try #require(AdaScriptSchemaParser.parseTools(sources: [source]).first)
        let runtime = try AdaScriptToolRuntime(sources: [source], schema: schema, grantedPermissions: schema.permissions)
        defer { runtime.deactivate() }
        try runtime.activate()
        for action in ["inspectGraph", "halfWeightGraph", "previewGraph"] {
            _ = try runtime.perform(action, inputs: [:], scene: nil)
            let job = try #require(runtime.takeAnimationJobs().first)
            let payload = try await fixture.service.execute(job.request, workbench: fixture.workbench)
            let data = try EditorAnimationAuthoringService.responseData(["status": "completed", "result": payload])
            let response = try #require(String(data: data, encoding: .utf8))
            try runtime.completeAnimationJob(job.id, responseJSON: response)
            _ = try runtime.perform("poll", inputs: [:], scene: nil)
            #expect(runtime.values["graphRevision"] == .string(fixture.workspace.graph.revision))
            #expect(runtime.values["revision"] == .string(""))
        }
        #expect(fixture.workspace.graph.graph.nodes.last?.inputs.first?.weight == 0.5)
        #expect(fixture.workspace.mode == .graph)
    }

    @Test func graphRequestsRejectUnsafeIDsAndMaskWorkBeforePublishing() throws {
        let model = EditorAnimationGraphModel()
        model.graph = EditorAnimationGraphModel.defaultGraph(clip: "Walk")
        let original = model.graph, history = model.undoStack.count, revision = model.revision
        var duplicate = original
        duplicate.nodes.append(duplicate.nodes[0])
        #expect(throws: AnimationAuthoringError.self) { try model.applyGraph(duplicate, expectedRevision: revision) }
        #expect(model.graph == original && model.undoStack.count == history && model.revision == revision)
        let pose = SkeletalJointPose()
        model.rig = try .init(nodes: (0..<512).map { .init(parentIndex: $0 == 0 ? nil : $0 - 1, restPose: pose, restMatrix: pose.matrix) })
        let mask = AnimationGraph.Mask(joints: (0..<256).map { .init(nodeIndex: $0) })
        // Missing root keeps the baseline safe: it fails validation before actually expanding this mask.
        let expensive = AnimationGraph(
            root: "Missing",
            nodes: [
                .init(id: "Walk", clip: "Walk"),
                .init(id: "Output", kind: .blend, inputs: [.init(node: "Walk", mask: mask)])
            ]
        )
        #expect(throws: AnimationAuthoringError.self) { try model.applyGraph(expensive, expectedRevision: model.revision) }
    }

    @Test func graphRequestsShareCanvasHistoryWithRealToolJobsAndRejectStaleEdits() async throws {
        let fixture = try graphRequestFixture()
        defer { fixture.workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        let workspace = fixture.workspace, service = fixture.service, workbench = fixture.workbench
        let path = workspace.document.relativePath
        let response = try await service.execute(.init(action: .graphInspect, path: path), workbench: workbench)
        let revision = try #require(response["revision"] as? String)
        #expect(response["ready"] as? Bool == true)
        let original = workspace.graph.graph
        let source = AdaScriptSource(path: "Graph.ada", source: """
            @tool(id: "test.sharedGraph", api: 2, platforms: ["windows", "macos"], permissions: ["editor.animations.read", "editor.animations.write"])
            class GraphTool {
                @export var revision = "";
                func activate(editor) { editor.addPanel(id: "main", title: "Graph", location: "right", ui: "Panel.ui"); }
                func apply(editor) {
                    editor.animations.submit(["action": "graphApply", "path": "Assets/Robot.glb", "expectedRevision": revision,
                        "graph": ["root": "Output", "nodes": [
                            ["id": "Walk", "kind": "clip", "clip": "Walk", "speed": 1, "repeats": true, "inputs": [], "events": []],
                            ["id": "Output", "kind": "blend", "clip": "", "speed": 1, "repeats": true,
                             "inputs": [["node": "Walk", "weight": 0.25]], "events": []]]]]);
                }
            }
            """)
        let schema = try #require(AdaScriptSchemaParser.parseTools(sources: [source]).first)
        let runtime = try AdaScriptToolRuntime(sources: [source], schema: schema, grantedPermissions: schema.permissions)
        defer { runtime.deactivate() }
        try runtime.activate()
        _ = try runtime.perform("apply", inputs: ["revision": .string(revision)], scene: nil)
        let job = try #require(runtime.takeAnimationJobs().first)
        _ = try await service.execute(job.request, workbench: workbench)
        #expect(workspace.graph.graph.nodes.last?.inputs.first?.weight == 0.25)
        #expect(workspace.graph.validGraph != nil)
        await #expect(throws: AnimationAuthoringError.self) { _ = try await service.execute(job.request, workbench: workbench) }
        _ = try await service.execute(.init(action: .graphUndo, path: path, expectedRevision: workspace.graph.revision), workbench: workbench)
        #expect(workspace.graph.graph == original)
        _ = try await service.execute(.init(action: .graphRedo, path: path, expectedRevision: workspace.graph.revision), workbench: workbench)
        #expect(workspace.graph.graph.nodes.last?.inputs.first?.weight == 0.25)
        workspace.graph.beginCanvasTransaction()
        await #expect(throws: AnimationAuthoringError.self) {
            _ = try await service.execute(.init(action: .graphUndo, path: path, expectedRevision: workspace.graph.revision), workbench: workbench)
        }
        workspace.graph.cancelCanvasTransaction()
        #expect(try Data(contentsOf: fixture.modelURL) == fixture.original)
    }

    @Test func graphRequestsRejectUnkeyedPreviewAndBindAsOneSceneTransaction() async throws {
        let fixture = try graphRequestFixture()
        defer { fixture.workspace.cancel(); try? FileManager.default.removeItem(at: fixture.root) }
        let sceneModel = EditorSceneModel.default(projectName: "Graph binding")
        let content = try sceneModel.encodedYAML(), sceneID = "scene:Assets/Main.ascn"
        fixture.workbench.open(.scene(.init(
            id: sceneID,
            title: "Main.ascn",
            relativePath: "Assets/Main.ascn",
            absolutePath: fixture.root.appendingPathComponent("Assets/Main.ascn").path,
            content: content,
            lastSavedContent: content,
            isReadOnly: false,
            sceneModel: sceneModel,
            errorMessage: nil,
            isDirty: false,
            loadSummary: EditorSceneFileLoader.summary(from: content)
        )))
        #expect(fixture.workbench.addModelAsset(fixture.workspace.document, to: sceneID, animation: "Walk", autoplay: true))
        let scene = try #require(fixture.workbench.sceneDocument(id: sceneID))
        let entity = try #require(scene.sceneModel?.entities.first { $0.components[EditorBuiltInComponentType.model3DSource] != nil })
        let request = AnimationAuthoringRequest(
            action: .graphBind,
            path: fixture.workspace.document.relativePath,
            expectedRevision: fixture.workspace.graph.revision,
            scenePath: scene.relativePath,
            entityID: entity.id,
            sceneRevision: EditorAgentSceneToolService.revision(for: scene.content)
        )
        _ = try await fixture.service.execute(request, workbench: fixture.workbench)
        let bound = try #require(fixture.workbench.sceneDocument(id: sceneID))
        #expect(try EditorAnimationGraphPayload.decode(bound.sceneModel?.entities.first { $0.id == entity.id }?
            .components[EditorBuiltInComponentType.model3DSource]?["animationGraph"]) == fixture.workspace.graph.graph)
        await #expect(throws: AnimationAuthoringError.self) { _ = try await fixture.service.execute(request, workbench: fixture.workbench) }
        #expect(fixture.workbench.performDocumentHistory(redo: false))
        #expect(fixture.workbench.sceneDocument(id: sceneID)?.content == scene.content)
        let rig = try #require(fixture.workspace.graph.rig)
        fixture.workspace.graph.rig = try SkeletalRig(nodes: rig.nodes.enumerated().map { index, node in
            .init(
                parentIndex: node.parentIndex,
                restPose: node.restPose,
                restMatrix: node.restMatrix,
                name: index == 0 ? "Different root" : node.name,
                morphRestWeights: node.morphRestWeights
            )
        })
        do {
            _ = try await fixture.service.execute(request, workbench: fixture.workbench)
            Issue.record("Matching clip names cannot authorize an index-based graph on a different rig.")
        } catch { #expect((error as? AnimationAuthoringError)?.code == .incompatibleRig) }
        fixture.workspace.timeline.poseValues["test:translation"] = [1, 2, 3]
        await #expect(throws: AnimationAuthoringError.self) {
            _ = try await fixture.service.execute(
                .init(
                    action: .graphPreview,
                    path: fixture.workspace.document.relativePath,
                    expectedRevision: fixture.workspace.graph.revision
                ),
                workbench: fixture.workbench
            )
        }
    }
}

@MainActor func graphRequestFixture() throws -> (root: URL, modelURL: URL, original: Data,
    workbench: EditorWorkbenchViewModel, service: EditorAnimationAuthoringService, workspace: EditorAnimationAssetWorkspace) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("GraphRequests-" + UUID().uuidString)
    let assets = root.appendingPathComponent("Assets")
    try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tests/AdaEngineTests/Fixtures/SkeletalGardenAssets/GardenRobot.glb")
    let bytes = try Data(contentsOf: source), url = assets.appendingPathComponent("Robot.glb")
    try bytes.write(to: url)
    let workbench = EditorWorkbenchViewModel()
    workbench.configureAnimationAuthoring(projectURL: root, assetsURL: assets)
    let document = EditorAssetDocument(
        id: "asset:Assets/Robot.glb",
        title: "Robot.glb",
        relativePath: "Assets/Robot.glb",
        absolutePath: url.path,
        assetReference: "@res://Robot.glb",
        kind: .model3D,
        fileExtension: "glb",
        byteCount: nil,
        modifiedAt: nil,
        errorMessage: nil
    )
    workbench.open(.asset(document))
    let workspace = workbench.animationWorkspace(for: document)
    workspace.preview.asset = try AssetsManager.loadSync(ModelAsset3D.self, at: url.path).asset
    workspace.configureLoadedAsset()
    return (root, url, bytes, workbench, try #require(workbench.animationService), workspace)
}
