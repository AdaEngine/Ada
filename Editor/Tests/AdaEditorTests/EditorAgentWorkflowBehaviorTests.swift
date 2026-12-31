import AdaStudioCore

import Foundation

import Testing

@testable import AdaEditor

#if (os(macOS) && canImport(SAGAMetal)) || os(Windows)
    @_spi(AdaEngine) import AdaEngine
    import AdaUI
    import Math
#endif

@Suite("Native Ada AI workflow actions")
@MainActor
struct EditorAgentWorkflowBehaviorTests {
    private let goal = #"{"kind":"goal","title":"Add a checkpoint","summary":"Restart at the checkpoint","steps":["Find the trigger","Save the position"]}"#

    @Test func goalShortcutOnlyAppearsWhenItAddsContext() throws {
        let proposal = try #require(EditorAgentWorkflowProposal.decode(Data(goal.utf8)))
        var record = EditorAgentWorkflowRecord(
            id: "goal",
            projectURL: FileManager.default.temporaryDirectory,
            sessionID: "chat",
            agentIdentity: nil,
            revision: nil,
            proposal: proposal
        )
        func event() -> EditorAgentEvent { .init(id: record.id, kind: .workflow, workflow: record) }
        #expect(EditorAgentWorkflowRecord.pinnedGoal(in: [event(), .init(kind: .runStatus)]) == nil)
        #expect(EditorAgentWorkflowRecord.pinnedGoal(in: [event(), .init(kind: .message)])?.id == record.id)
        let revision = EditorAgentWorkflowRecord(
            id: "revision",
            projectURL: FileManager.default.temporaryDirectory,
            sessionID: "chat",
            agentIdentity: nil,
            revision: nil,
            proposal: proposal
        )
        let transcript = EditorAgentTranscriptState()
        transcript.update(events: [event()], sessionID: "chat")
        #expect(transcript.latestGoalID == record.id)
        transcript.update(events: [event(), .init(id: revision.id, kind: .workflow, workflow: revision)], sessionID: "chat")
        let presentation = EditorAgentWorkflowPresentation(compact: true, isEnabled: true, canRunScenario: false) { _, _ in }
            .forTranscript(transcript)
        transcript.update(events: [], sessionID: "another-chat")
        #expect(transcript.latestGoalID == nil)
        #expect(presentation.supersedes(record))
        #expect(!presentation.supersedes(revision))
        record.status = .completed
        #expect(!presentation.supersedes(record))
        record.status = .running
        #expect(EditorAgentWorkflowRecord.pinnedGoal(in: [event()])?.id == record.id)
        record.status = .dismissed
        #expect(EditorAgentWorkflowRecord.pinnedGoal(in: [event(), .init(kind: .message)]) == nil)
    }

    @Test func validatesBoundedProposalAndReportedSteps() throws {
        let proposal = try #require(EditorAgentWorkflowProposal.decode(Data(goal.utf8)))
        #expect(EditorAgentWorkflowProposal.decode(Data(repeating: 65, count: 16_385)) == nil)
        #expect(EditorAgentWorkflowProposal.decode(Data(#"{"kind":"goal","title":"Untestable","steps":[]}"#.utf8)) == nil)
        let objectExpectation =
            #"{"kind":"playtest","title":"Check","steps":["Start"],"#
                + #""scenario":{"arguments":{"steps":[]},"assertions":[{"title":"Test","checkpoint":"start","path":["x"],"expected":{"x":1}}]}}"#
        #expect(EditorAgentWorkflowProposal.decode(Data(objectExpectation.utf8)) == nil)
        var record = EditorAgentWorkflowRecord(
            id: "goal",
            projectURL: FileManager.default.temporaryDirectory,
            sessionID: "chat",
            agentIdentity: "owner",
            revision: nil,
            proposal: proposal
        )
        let pending = record.recordProgress(1)
        #expect(!pending)
        record.status = .running
        let firstInvalid = record.recordProgress(0)
        #expect(!firstInvalid)
        let lastInvalid = record.recordProgress(3)
        #expect(!lastInvalid)
        let advanced = record.recordProgress(2)
        #expect(advanced)
        let regressed = record.recordProgress(1)
        #expect(!regressed)
        #expect(record.reportedStep == 2)
    }

    @Test func approvalRequiresOwnerAndUnchangedRevisionAndStartsOnce() throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let proposal = try #require(EditorAgentWorkflowProposal.decode(Data(goal.utf8)))
        var record = EditorAgentWorkflowRecord(
            id: "goal",
            projectURL: root,
            sessionID: "chat",
            agentIdentity: "owner",
            revision: try #require(EditorAgentWorkflowRecord.savedRevision(root)),
            proposal: proposal
        )
        let actions = EditorAgentWorkflowActions()
        var admissions: [EditorAgentChatMode] = []
        func host(for session: String, owner: String, project: URL) -> EditorAgentWorkflowHost {
            .init(
                project: project,
                sessionID: session,
                agentIdentity: owner,
                current: { _ in record },
                replace: { record = $0 },
                isAvailable: { true },
                send: { _, _, mode in admissions.append(mode) },
                play: { Issue.record("Unexpected Play") }
            )
        }
        let own = host(for: "chat", owner: "owner", project: root)
        actions.perform(.runPlan, id: record.id, host: host(for: "foreign", owner: "owner", project: root))
        actions.perform(.runPlan, id: record.id, host: host(for: "chat", owner: "foreign", project: root))
        actions.perform(.runPlan, id: record.id, host: host(for: "chat", owner: "owner", project: root.deletingLastPathComponent()))
        #expect(admissions.isEmpty)
        actions.perform(.editPlan("Keep score"), id: record.id, host: own)
        #expect(admissions == [.plan])
        #expect(record.status == .pending)
        let source = root.appendingPathComponent("saved.gr")
        try Data("changed".utf8).write(to: source)
        actions.perform(.runPlan, id: record.id, host: own)
        #expect(admissions == [.plan])
        #expect(record.error != nil)
        record.revision = EditorAgentWorkflowRecord.savedRevision(root)
        actions.perform(.runPlan, id: record.id, host: own)
        actions.perform(.runPlan, id: record.id, host: own)
        #expect(admissions == [.plan, .build])
        #expect(record.status == .running)
    }

    @Test func sessionStoreRejectsLateWorkflowSnapshots() async throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let proposal = try #require(EditorAgentWorkflowProposal.decode(Data(goal.utf8)))
        let store = EditorAgentSessionStore(projectURL: root)
        var session = EditorAgentSession(id: "chat")
        session.agentTargetIdentity = "owner"
        try await store.saveSession(session, makeActive: true)
        var record = EditorAgentWorkflowRecord(
            id: "goal",
            projectURL: root,
            sessionID: session.id,
            agentIdentity: "owner",
            revision: nil,
            proposal: proposal
        )
        let timestamp = Date(timeIntervalSinceReferenceDate: 1.5)
        record.status = .running
        record.updateSequence = 1
        let running = EditorAgentEvent(id: record.id, kind: .workflow, createdAt: timestamp, workflow: record)
        record.status = .completed
        record.updateSequence = 2
        let completed = EditorAgentEvent(id: record.id, kind: .workflow, createdAt: timestamp, workflow: record)
        try await store.upsertWorkflow(completed, in: session.id, owner: "owner")
        try await store.upsertWorkflow(running, in: session.id, owner: "owner")
        let reopened = try await store.loadSession(id: session.id)
        #expect(reopened.events.count == 1)
        #expect(reopened.events.first?.workflow?.status == .completed)
    }

    @Test func manualPlaytestCanBeDeferredAndResumed() throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let proposal = try #require(
            EditorAgentWorkflowProposal.decode(
                Data(
                    #"{"kind":"playtest","title":"Test the laboratory","steps":["Restart beside the checkpoint"]}"#.utf8
                )
            )
        )
        var record = EditorAgentWorkflowRecord(
            id: "test",
            projectURL: root,
            sessionID: "chat",
            agentIdentity: "owner",
            revision: try #require(EditorAgentWorkflowRecord.savedRevision(root)),
            proposal: proposal
        )
        var launches = 0
        var activePlay: String? = "prior-revision"
        var pending: EditorAgentManualPlay.Receipt?
        let host = EditorAgentWorkflowHost(
            project: root,
            sessionID: "chat",
            agentIdentity: "owner",
            current: { _ in record },
            replace: { record = $0 },
            isAvailable: { true },
            send: { _, _, _ in Issue.record("Unexpected agent turn") },
            play: {
                launches += 1
                pending = EditorAgentManualPlay.launch
            },
            currentPlayIdentity: { activePlay }
        )
        let actions = EditorAgentWorkflowActions()
        actions.perform(.deferPlaytest, id: record.id, host: host)
        #expect(record.status == .deferred)
        actions.perform(.manualPlay, id: record.id, host: host)
        #expect(launches == 0 && record.status == .deferred)
        #expect(record.error != nil)
        activePlay = nil
        actions.perform(.manualPlay, id: record.id, host: host)
        actions.perform(.saveFeedback, id: record.id, host: host)
        #expect(record.status == .running && record.error != nil)
        let receipt = try #require(pending)
        activePlay = EditorAgentManualPlay.$launch.withValue(receipt) { EditorAgentManualPlay.started() }
        #expect(actions.ownsPlay(record.id, identity: receipt.id))
        activePlay = "unrelated-play"
        #expect(!actions.ownsPlay(record.id, identity: "unrelated-play"))
        actions.perform(.manualResult(0, .issue), id: record.id, host: host)
        #expect(record.manualResults.isEmpty)
        activePlay = nil
        actions.perform(.manualResult(0, .issue), id: record.id, host: host)
        #expect(record.manualResults[0] == .issue)
        activePlay = receipt.id
        actions.perform(.deferPlaytest, id: record.id, host: host)
        actions.perform(.manualPlay, id: record.id, host: host)
        actions.perform(.saveFeedback, id: record.id, host: host)
        #expect(launches == 1)
        #expect(record.status == .completed && record.manualResults[0] == .issue)
    }

    @Test(arguments: ["ready", "cancelled", "changed"])
    func guidedPlayWaitsForTheRequestedMobileBuild(outcome: String) async throws {
        let success = outcome == "ready"
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let proposal = try #require(EditorAgentWorkflowProposal.decode(Data(
            #"{"kind":"playtest","title":"Walk to the gate","steps":["Reach the gate"]}"#.utf8
        )))
        var record = EditorAgentWorkflowRecord(
            id: "phone",
            projectURL: root,
            sessionID: "chat",
            agentIdentity: "owner",
            revision: try #require(EditorAgentWorkflowRecord.savedRevision(root)),
            proposal: proposal
        )
        var launches = 0
        var active: String?
        let host = EditorAgentWorkflowHost(
            project: root,
            sessionID: "chat",
            agentIdentity: "owner",
            current: { _ in record },
            replace: { record = $0 },
            isAvailable: { true },
            send: { _, _, _ in Issue.record("Unexpected agent turn") },
            preparePlay: { id in
                #expect(id == "phone")
                #expect(record.manualPlayActive != true)
                launches += 1
                await Task.yield()
                if outcome == "cancelled" { throw CancellationError() }
                if outcome == "changed" {
                    try Data("changed".utf8).write(to: root.appendingPathComponent("level.txt"))
                }
                active = EditorAgentManualPlay.started()
            },
            currentPlayIdentity: { active }
        )
        let actions = EditorAgentWorkflowActions()
        actions.perform(.manualPlay, id: record.id, host: host)
        actions.perform(.manualPlay, id: record.id, host: host)
        #expect(record.manualPlayActive != true)
        for _ in 0..<100 where record.status == .running && record.manualPlayActive != true {
            await Task.yield()
        }
        #expect(launches == 1)
        #expect((record.manualPlayActive == true) == success)
        #expect(record.status == (success ? .running : .interrupted))
    }

    @Test func assertionReceiptsRequireAnObservedValue() {
        let check = EditorAgentWorkflowProposal.Assertion(
            title: "Check score",
            checkpoint: "after-hit",
            path: ["world", "scores", "0"],
            expected: 10
        )
        let passed = EditorAgentWorkflowRecord.AssertionResult.evaluate(check, snapshot: ["world": ["scores": [10]]])
        let failed = EditorAgentWorkflowRecord.AssertionResult.evaluate(check, snapshot: ["world": ["scores": [9]]])
        let absent = EditorAgentWorkflowRecord.AssertionResult.evaluate(check, snapshot: ["world": ["scores": []]])
        #expect(passed.outcome == .passed && passed.actual == 10)
        #expect(failed.outcome == .failed && failed.actual == 9)
        #expect(absent.outcome == .unverified && absent.actual == nil)
        #expect(EditorAgentWorkflowRecord.AssertionResult.evaluate(check, snapshot: nil).outcome == .unverified)
        let metadata = EditorAgentWorkflowProposal.Assertion(
            title: "Not game state", checkpoint: "after-hit", path: ["label"], expected: "after-hit"
        )
        #expect(EditorAgentWorkflowRecord.AssertionResult.evaluate(metadata, snapshot: ["label": "after-hit"]).outcome == .unverified)
    }

    @Test func assetSelectionRequiresTheSameStoreListing() throws {
        let id = UUID()
        let json = """
            {"id":"\(id)","title":"Tree","authorName":"Ada","category":"3d","license":"CC0","version":"2","bytes":123}
            """
        let listing = try JSONDecoder().decode(EditorAssetStoreClient.Asset.self, from: Data(json.utf8))
        var choice = EditorAgentWorkflowRecord.Asset(
            id: id, title: "Tree", author: "Ada", license: "CC0", listing: nil, artworkID: nil, bytes: 123, version: "1"
        )
        #expect(!choice.matches(listing))
        choice.version = "2"
        #expect(choice.matches(listing))
    }

    @Test func storeZIPWithoutStudioManifestRetainsSupportedMedia() throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = root.appendingPathComponent("legacy.zip")
        let files: [StudioFile] = [
            .init(path: "Assets/checkpoint.png", data: Data([1, 2, 3])),
            .init(path: "Sources/Unused.ada", data: Data([7])),
        ]
        try StudioArchive.encode(files).write(to: archive)
        let retained = try EditorAgentWorkflowAssets.readPack(at: archive, bytes: 4_096, files: 8)
        #expect(retained.map(\.path) == ["Assets/checkpoint.png"])
    }

    @Test func assetPackChecksModelReferencesAndCommitsOnce() throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = root.appendingPathComponent("pack.zip")
        let manifest = #"{"format":1,"assets":["models/checkpoint.gltf"],"dependencies":["models/mesh.bin"]}"#
        func writePack(uri: String) throws {
            let model = #"{"buffers":[{"uri":"\#(uri)"}]}"#
            let entries: [StudioFile] = [
                .init(path: "ada-manifest.json", data: Data(manifest.utf8)),
                .init(path: "Assets/models/checkpoint.gltf", data: Data(model.utf8)),
                .init(path: "Assets/models/mesh.bin", data: Data([1, 2, 3])),
            ]
            try StudioArchive.encode(entries).write(to: archive)
        }
        try writePack(uri: "missing.bin")
        #expect(throws: EditorAgentWorkflowAssets.Failure.self) {
            _ = try EditorAgentWorkflowAssets.readPack(at: archive, bytes: 4_096, files: 8)
        }
        try writePack(uri: "mesh.bin")
        let files = try EditorAgentWorkflowAssets.readPack(at: archive, bytes: 4_096, files: 8)
        #expect(Set(files.map(\.path)) == Set(["models/checkpoint.gltf", "models/mesh.bin"]))
        let store = root.appendingPathComponent(".staging")
        let staged = store.appendingPathComponent("payload")
        let assets = root.appendingPathComponent("Assets")
        try FileManager.default.createDirectory(at: staged.appendingPathComponent("models"), withIntermediateDirectories: true)
        for file in files { try file.data.write(to: staged.appendingPathComponent(file.path)) }
        let staging = EditorAgentWorkflowAssets.Staging(root: store, payload: staged, assetRoot: assets, paths: files.map(\.path))
        #expect(!FileManager.default.fileExists(atPath: assets.path))
        let receipt = try staging.commit()
        #expect(receipt.paths.count == 2)
        for path in receipt.paths { #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)) }
        #expect(throws: (any Error).self) { _ = try staging.commit() }

        let proposal = try #require(
            EditorAgentWorkflowProposal.decode(Data(#"{"kind":"assets","title":"Marker","roles":[{"title":"Beacon","query":"checkpoint"}]}"#.utf8))
        )
        var record = EditorAgentWorkflowRecord(
            id: "asset",
            projectURL: root,
            sessionID: "chat",
            agentIdentity: "owner",
            revision: try #require(EditorAgentWorkflowRecord.savedRevision(root)),
            proposal: proposal
        )
        record.importedFolder = receipt.folder
        let changed = root.appendingPathComponent("change.txt")
        try Data([1]).write(to: changed)
        #expect(throws: EditorAgentWorkflowAssets.Failure.self) { try EditorAgentWorkflowAssets.undo(record, in: root) }
        try FileManager.default.removeItem(at: changed)
        try EditorAgentWorkflowAssets.undo(record, in: root)
        for path in receipt.paths { #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)) }
        staging.discard()
    }

    @Test func chatScenarioLeavesUnsavedEditsAlone() async throws {
        let root = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Sources/Main.ada")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "// saved".write(to: file, atomically: true, encoding: .utf8)
        let editor = EditorViewModel(project: EditorProjectReference(name: "Test", path: root.path))
        EditorAgentMCPTools.shared.activate(editor)
        defer {
            editor.stopProjectFileWatching()
            EditorAgentMCPTools.shared.deactivate(editor)
        }
        editor.openAgentChangedFile("Sources/Main.ada")
        let id = try #require(editor.workbench.activeDocument?.id)
        editor.workbench.updateTextDocument(id: id) { $0.content = "// pending"; $0.isDirty = true }
        let scenario = EditorAgentWorkflowProposal.Scenario(
            arguments: ["steps": [["t": .number(0.5), "snapshot": "start"]]], assertions: []
        )
        do {
            _ = try await EditorAgentWorkspaceMCPTools.shared.runChatScenario(scenario, project: root)
            Issue.record("Started a scenario with unsaved edits")
        } catch EditorAgentServiceError.providerFailure(let message) {
            #expect(message.contains("Save project documents"))
        }
        #expect(editor.workbench.activeDocument?.isDirty == true)
        #expect(try String(contentsOf: file, encoding: .utf8) == "// saved")
    }

    private func makeProject() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .standardizedFileURL.resolvingSymlinksInPath()
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(), at: root)
        return root
    }
}
#if (os(macOS) && canImport(SAGAMetal)) || os(Windows)
    @MainActor
    @Suite(
        "Native Ada AI workflow screenshots",
        .serialized,
        .enabled(if: ProcessInfo.processInfo.environment["ADA_WORKFLOW_SNAPSHOT_DIR"] != nil)
    )
    struct EditorAgentWorkflowSnapshots {
        @Test(arguments: [320, 460])
        func transcriptCards(width: Int) async throws {
            let path = try #require(ProcessInfo.processInfo.environment["ADA_WORKFLOW_SNAPSHOT_DIR"])
            let output = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let renderer = try EditorUISnapshotRenderer()
            let root = FileManager.default.temporaryDirectory
            let examples = [
                #"{"kind":"goal","title":"Add a lab checkpoint","summary":"Restart at the last checkpoint after leaving the laboratory.","#
                    + #""steps":["Place a checkpoint marker","Verify restart and movement"],"assumptions":["Keep the current camera"],"outOfScope":["A second level"]}"#,
                #"{"kind":"playtest","title":"Playtest the laboratory","steps":["Reach the checkpoint on foot","Restart the level and confirm the player appears beside the marker"]}"#,
                #"{"kind":"assets","title":"Choose a laboratory prop","roles":[{"title":"Checkpoint marker","query":"SCI-FI terminal","needsPrimary":true}]}"#,
            ]
            for (index, json) in examples.enumerated() {
                let proposal = try #require(EditorAgentWorkflowProposal.decode(Data(json.utf8)))
                let id = String(index)
                var record = EditorAgentWorkflowRecord(
                    id: id,
                    projectURL: root,
                    sessionID: "preview",
                    agentIdentity: nil,
                    revision: nil,
                    proposal: proposal
                )
                if proposal.kind == .assets {
                    let terminal = EditorAgentWorkflowRecord.Asset(
                        id: UUID(),
                        title: "Terminal",
                        author: "Sample pack",
                        license: "CC0",
                        listing: nil,
                        artworkID: nil,
                        bytes: 1_200_000,
                        selected: true
                    )
                    let gate = EditorAgentWorkflowRecord.Asset(
                        id: UUID(),
                        title: "Laboratory gate",
                        author: "Sample pack",
                        license: "CC0",
                        listing: nil,
                        artworkID: nil,
                        bytes: 840_000
                    )
                    record.assetGroups[0].assets = [terminal, gate]
                    record.assetGroups[0].primary = terminal.id
                }
                let event = EditorAgentEvent(id: id, kind: .workflow, workflow: record)
                var transcript = EditorAgentTranscript(events: [event], sessionID: "preview")
                let compact = width == 320
                transcript.workflowPresentation = .init(compact: compact, isEnabled: true, canRunScenario: !compact, perform: { _, _ in })
                let container = UIContainerView(rootView: AnyView(transcript.theme(.adaEditor)))
                container.frame = Rect(x: 0, y: 0, width: Float(width), height: 490)
                container.bounds.size = container.frame.size
                for _ in 0..<8 {
                    await Task.yield()
                    container.layoutIfNeeded()
                    container.update(1 / 60)
                }
                let card = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Workflow.\(proposal.kind.rawValue).\(id)"))
                #expect(card.absoluteFrame.width <= Float(width) && card.absoluteFrame.height > 100)
                if proposal.kind == .playtest {
                    let step = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Workflow.Step.1")).absoluteFrame
                    #expect(step.height > 22)
                    #expect(step.maxX <= card.absoluteFrame.maxX)
                    #expect(step.maxY <= card.absoluteFrame.maxY)
                    let hint = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Workflow.ManualHint")).absoluteFrame
                    #expect(hint.minY >= step.maxY + 6)
                }
                if proposal.kind == .goal {
                    let run = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Workflow.Button.Run plan")).absoluteFrame
                    let edit = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Workflow.Button.Edit plan")).absoluteFrame
                    let menu = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Workflow.PlanActions")).absoluteFrame
                    #expect(abs(run.midY - edit.midY) <= 1)
                    #expect(menu.maxX + 7 <= edit.minX)
                    #expect(edit.maxX + 7 <= run.minX)
                    #expect(run.maxX <= card.absoluteFrame.maxX)
                    if compact { #expect(run.height >= EditorAgentControlSize.height(compact: true)) }
                }
                let capture = try await renderer.render(container)
                let language = ProcessInfo.processInfo.environment["ADA_SHADER_SNAPSHOT_LANGUAGE"] ?? "en"
                try capture.writePNG(to: output.appendingPathComponent("\(proposal.kind.rawValue)-\(width)-\(language).png"))
            }
        }

        @Test func interviewShowsTwoActionsAndAnEditableControl() async throws {
            let path = try #require(ProcessInfo.processInfo.environment["ADA_WORKFLOW_SNAPSHOT_DIR"])
            let output = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let ui = EditorAgentA2UISession(session: .init(id: "interview"))
            ui.beginRun(agentIdentity: "ada")
            let form = """
                ```a2ui
                {"version":"v0.9.1","createSurface":{"surfaceId":"camera","catalogId":"https://adaengine.org/a2ui/catalogs/forms/v1"}}
                {"version":"v0.9.1","updateComponents":{"surfaceId":"camera","components":[\
                {"id":"root","component":"Column","spacing":8,"children":["question","answer","actions"]},\
                {"id":"question","component":"Text","text":"Which camera should the laboratory use?"},\
                {"id":"answer","component":"TextField","text":{"path":"/camera"},"placeholder":"Camera perspective"},\
                {"id":"actions","component":"Row","spacing":8,"children":["skip","continue"]},\
                {"id":"skip","component":"Button","text":"Skip","action":{"event":{"name":"skip"}}},\
                {"id":"continue","component":"Button","text":"Continue","action":{"event":{"name":"continue"}}}]}}
                {"version":"v0.9.1","updateDataModel":{"surfaceId":"camera","value":{"camera":"Third person"}}}
                ```
                """
            ui.receive(.init(
                id: "interview-reply",
                kind: .message,
                message: .init(role: .assistant, segments: [.init(kind: .text, text: form)])
            ))
            ui.finishRun(cancelled: false)
            try #require(ui.records["camera"]?.state == .ready)
            let surface = EditorAgentA2UISurfaceCard(
                session: ui,
                surfaceID: "camera",
                presentation: .init(session: ui, isEnabled: true, agentIdentity: "ada")
            )
            let container = UIContainerView(rootView: AnyView(surface.theme(.adaEditor)))
            container.frame = Rect(x: 0, y: 0, width: 360, height: 330)
            container.bounds.size = container.frame.size
            for _ in 0..<8 {
                await Task.yield()
                container.layoutIfNeeded()
                container.update(1 / 60)
            }
            let renderer = try EditorUISnapshotRenderer()
            let capture = try await renderer.render(container)
            let language = ProcessInfo.processInfo.environment["ADA_SHADER_SNAPSHOT_LANGUAGE"] ?? "en"
            try capture.writePNG(to: output.appendingPathComponent("interview-360-\(language).png"))
        }
    }
#endif
