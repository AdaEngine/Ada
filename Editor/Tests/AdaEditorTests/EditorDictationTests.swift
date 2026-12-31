#if os(Windows) || os(Linux)
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaUI
import Foundation
import Testing

@testable import AdaEditor

@Suite("Desktop voice input")
struct EditorDictationTests {
    @Test @MainActor
    func focusLossAndSessionChangesCancelBeforeMicrophoneAccess() throws {
        let manager = UIWindowManager()
        let window = UIWindow(frame: .zero, configuration: .init(frame: .zero), windowManager: manager)
        manager.setActiveWindow(window)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func conversation() -> EditorAgentViewModel {
            let project = EditorProjectReference(name: "Speech", path: root.path)
            let model = EditorAgentViewModel(project: project, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
            model.activeSession = EditorAgentSession(title: "Dictation")
            model.prompt = "An existing draft"
            return model
        }
        let first = conversation()
        let other = conversation()
        defer { first.dictation.cancel(); other.dictation.cancel() }
        // Stay on the main actor with no suspension. No worker or device can start.
        first.dictation.start(first, window: window)
        #expect(first.isDictating && !first.canSend)
        other.dictation.start(other, window: window)
        #expect(!other.isDictating)
        manager.resignActiveWindow(window)
        manager.setActiveWindow(window)
        #expect(!first.isDictating)
        #expect(first.prompt == "An existing draft")
        other.dictation.start(other, window: window)
        #expect(other.isDictating)
        other.activeSession = EditorAgentSession(title: "Changed")
        #expect(!other.isDictating)
        first.dictation.start(first, window: window)
        first.prompt = "Newer text"
        #expect(!first.isDictating)
        #expect(first.prompt == "Newer text")
    }

    @Test @MainActor
    func bothComposersExposeDictationBesideSend() throws {
        guard EditorStudioExtensionPlatform.current != nil else {
            return
        }
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "AgentVoiceUI")))
        }
        let model = EditorAgentViewModel(project: nil, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        for surface in [EditorAgentChatPresentation.sidebar, .workspace] {
            let container = UIContainerView(rootView: EditorAgentSidebar(viewModel: model, presentation: surface))
            for width: Float in [360, 800] {
                container.frame = Rect(x: 0, y: 0, width: width, height: 640)
                container.bounds.size = container.frame.size
                container.layoutIfNeeded()
                let mic = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Dictation")).absoluteFrame
                let send = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Send")).absoluteFrame
                let label = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Agent.Dictation.Language")).absoluteFrame
                #expect(mic.width > 0 && mic.minX >= label.maxX && mic.maxX <= send.minX)
                #expect(container.bounds.intersects(mic))
            }
        }
    }

    @Test @MainActor
    func appliesOneUndoableEditAndRejectsLateText() throws {
        let attachment = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).md")
        let project = EditorProjectReference(name: "Speech", path: attachment.deletingLastPathComponent().path)
        let model = EditorAgentViewModel(project: project, settings: EditorAgentSettingsStore(), service: FakeEditorAgentService())
        try Data("bridge".utf8).write(to: attachment)
        defer { try? FileManager.default.removeItem(at: attachment) }
        model.prompt = "Add old lights"
        model.attachFile(at: attachment)
        let original = model.prompt
        let revision = model.inlineEditRevision
        let selection = 4..<7
        let edit = try #require(EditorSpeechInsertion(draft: original, range: selection))
        model.applyDictation("new", to: edit)
        #expect(model.prompt == original.replacingOccurrences(of: "old", with: "new"))
        #expect(model.inlineEditRevision == revision + 1)
        #expect(model.inlineUndoOnMount?.text == original)
        #expect(model.inlineUndoOnMount?.selection == selection)
        #expect(model.promptInsertionRange == 7..<7)
        #expect(model.pendingAttachments.count + model.inlineDraft.orderedItems(in: model.prompt).count == 1)
        model.applyDictation("late", to: edit)
        #expect(model.inlineEditRevision == revision + 1)
        #expect(!model.prompt.contains("late"))
        #expect(!model.isSending)
    }

    @Test("The host can transcribe a licensed 48 kHz mono bridge prompt using the signed worker",
          .enabled(if: ProcessInfo.processInfo.environment["ADA_VOICE_FIXTURE"] != nil))
    func transcribeWithSignedWorker() async throws {
        let env = ProcessInfo.processInfo.environment
        let root = URL(fileURLWithPath: try #require(env["ADA_VOICE_PACKAGES"]))
        let fixture = URL(fileURLWithPath: try #require(env["ADA_VOICE_FIXTURE"]))
        let pcm = try Data(contentsOf: fixture)
        let host = try #require(EditorStudioExtensionPlatform.current)
        let archive = root.appendingPathComponent("TinyASR-\(host.rawValue).zip")
        let candidate = try EditorStudioExtensionManifest.open(archive)
        let release = try EditorStudioExtensionManifest.inspect(candidate, studioVersion: "1.0.0", host: host)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Голос Ada \(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in release.manifest.files.keys {
            let contents = try #require(candidate[name])
            try contents.write(to: folder.appendingPathComponent(name))
        }
        let worker = folder.appendingPathComponent(release.manifest.worker)
        #if os(Linux)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: worker.path)
        #endif
        let provider = EditorSpeechProvider(executable: worker)
        let session = try await provider.start(language: "en")
        for offset in stride(from: 0, to: pcm.count, by: 19_200) {
            let data = pcm.subdata(in: offset..<min(pcm.count, offset + 19_200))
            try await session.append(.init(format: .init(), frameCount: data.count / 4, data: data))
        }
        let final = try await session.finish()
        var previews = session.previews.makeAsyncIterator()
        #expect(await previews.next()?.isEmpty == false)
        #expect(final.lowercased().contains("bridge"))
        let second = try await provider.start(language: "ru")
        await second.cancel()
        await #expect(throws: SpeechRecognitionError.closed) { try await second.finish() }
    }

    @Test func downsamplingIsContinuousAndRejectsAliasing() throws {
        func chunk(_ data: ArraySlice<Float>) -> AudioCaptureChunk {
            .init(format: .init(), frameCount: data.count, data: data.withUnsafeBytes { Data($0) })
        }
        let samples = (0..<4800).map { Float(Foundation.sin(Double($0) * .pi / 2)) }
        var whole = EditorSpeechFilter()
        var split = EditorSpeechFilter()
        let single = try whole.process(chunk(samples[...])) + whole.drain()
        let parts = try split.process(chunk(samples[..<511])) + split.process(chunk(samples[511...])) + split.drain()
        #expect(single == parts)
        #expect(single.count == 1600)
        #expect(single.dropFirst(20).dropLast(20).allSatisfy { abs($0) < 0.01 })
    }

    @Test func transcriptChangesOnlyTheOpenPhrase() throws {
        var transcript = EditorSpeechTranscript()
        let partial = Data(#"[{"type":"partial","open":[{"text":"Add"}],"tail":[{"text":"one"}]}]"#.utf8)
        #expect(try transcript.receive(partial) == "Add one")
        let correction = Data(#"[{"type":"commit","words":[{"text":"Add"},{"text":"two"}]},{"type":"eou"}]"#.utf8)
        #expect(try transcript.receive(correction) == "Add two")
        #expect(try transcript.receive(partial) == "Add two Add one")
        #expect(transcript.final == "Add two")
        #expect(throws: (any Error).self) { try transcript.receive(Data(#"[{"type":"unknown"}]"#.utf8)) }
    }

    @Test func insertsPlainTextOnceAndRejectsReferenceReplacement() throws {
        let draft = "Сделай 🌿 мост."
        let edit = try #require(EditorSpeechInsertion(draft: draft, range: 7..<8))
        #expect(edit.replacing(with: "зелёный").text == "Сделай зелёный мост.")
        let middle = try #require(EditorSpeechInsertion(draft: "one two", range: 4..<4))
        #expect(middle.replacing(with: "and").text == "one and two")
        #expect(EditorSpeechInsertion(draft: "\u{F0000}", range: 0..<1) == nil)
    }
}
#endif
