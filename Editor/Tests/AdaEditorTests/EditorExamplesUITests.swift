@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Testing

@testable import AdaEditor

@Suite("Studio HUB examples", .serialized)
@MainActor
struct EditorExamplesUITests {
    private static let catalog = """
    {"schemaVersion":1,"items":[{
      "id":"arena","kind":"sample","title":"Arena","description":"A game","path":"Samples/Arena",
      "preview":"Assets/Previews/arena.png","archive":"Arena.zip","tags":["AdaScript","2D","Desktop"]
    }]}
    """

    @Test("The HUB renders the download action and only shows immersive requirements for visionOS", arguments: [false, true])
    func catalogInHub(immersive: Bool) throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "ExamplesUITests")))
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ExamplesUI-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let model = ProjectOpeningViewModel(store: EditorProjectStore(storageURL: root.appendingPathComponent("recents.json")))
        let item = EditorExampleCatalog.Item(
            id: "arena",
            kind: "sample",
            title: "Arena",
            description: "A complete game.",
            path: "Samples/Arena",
            preview: "Assets/Previews/arena.png",
            archive: "Arena.zip",
            tags: immersive ? ["Swift", "3D", "visionOS"] : ["AdaScript", "2D", "Desktop"]
        )
        model.examples.items = [item]
        model.examples.selected = item
        model.selectSection(.samples)
        let container = UIContainerView(rootView: ProjectOpeningView(autoOpenLastProject: false, viewModel: model).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 1_024, height: 700)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let entry = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Launcher.Example.arena"))
        let button = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Launcher.DownloadExample"))
        #expect(entry.absoluteFrame.height > 0)
        #expect(button.absoluteFrame.height > 0)
        #expect(button.absoluteFrame.maxX <= 1_024)
        #expect(button.absoluteFrame.maxY <= 700)
        let notices = container.uiFindNodes(matching: .accessibilityIdentifier("AdaEditor.Launcher.VisionOSRequirements"))
        #expect(notices.count == (immersive ? 1 : 0))
        if let notice = notices.first {
            #expect(notice.absoluteFrame.height > 0)
            #expect(notice.absoluteFrame.maxY <= button.absoluteFrame.minY)
        }
    }

    @Test("Leaving Samples during a request does not block the next visit", .timeLimit(.minutes(1)))
    func resumeCancelledLoad() async {
        let started = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        let data = Data(Self.catalog.utf8)
        let service = EditorExampleService { url, _ in
            if url.lastPathComponent == "catalog.json" {
                return data
            }
            started.continuation.yield()
            var gate = release.stream.makeAsyncIterator()
            _ = await gate.next()
            try Task.checkCancellation()
            return Data(#"{"sha":"0123456789012345678901234567890123456789"}"#.utf8)
        }
        let examples = EditorExamplesViewModel(service: service)
        let first = Task { await examples.loadIfNeeded() }
        var requests = started.stream.makeAsyncIterator()
        _ = await requests.next()
        first.cancel()
        release.continuation.finish()
        await examples.loadIfNeeded()
        await first.value
        #expect(examples.message == nil)
        #expect(!examples.loading)
        #expect(examples.selected?.id == "arena")
    }

    @Test("Cancelling a network request is distinct from losing the connection")
    func cancelledNetworkRequest() async {
        let cancelled = EditorExamplesViewModel(service: EditorExampleService { _, _ in throw URLError(.cancelled) })
        await cancelled.refresh()
        #expect(cancelled.message == nil)
        let offline = EditorExamplesViewModel(service: EditorExampleService { _, _ in throw URLError(.notConnectedToInternet) })
        await offline.refresh()
        #expect(offline.message == L10n.text("Could not load examples. Check your connection and refresh the catalog."))
    }

    @Test("A downloaded project opens through the production project store")
    func downloadedProjectOpens() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ExamplesOpen-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("catalog/Samples/Arena")
        try FileManager.default.createDirectory(at: source.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try ProjectSystem.saveProject(ProjectSystem.defaultProject(projectName: "Arena", buildSystem: .adaScript), at: source)
        try "// Game systems\n".write(to: source.appendingPathComponent("Sources/Game.ada"), atomically: true, encoding: .utf8)
        try Self.catalog.write(to: root.appendingPathComponent("catalog/catalog.json"), atomically: true, encoding: .utf8)
        let examples = EditorExamplesViewModel(service: EditorExampleService(localRoot: root.appendingPathComponent("catalog")))
        let launcher = ProjectOpeningViewModel(store: EditorProjectStore(storageURL: root.appendingPathComponent("recents.json")))
        await examples.refresh()
        await examples.download(to: root) { launcher.openProject(at: $0) }
        #expect(launcher.operationErrorMessage == nil)
        #expect(launcher.projectToOpenInEditor?.name == "Arena")
        #expect(launcher.recentProjects.count == 1)
        let title = "Arena"
        #expect(examples.message == L10n.text("Downloaded \(title)."))
    }
}
