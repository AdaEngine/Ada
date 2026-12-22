@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

@Suite("AdaScript project runtime", .serialized)
struct AdaScriptProjectRuntimeTests {
    @Test("Medieval Arena opens its portable Play window")
    @MainActor
    func medievalArenaOpensPlayWindow() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "Medieval Arena Play setup")))
        }
        EditorComponentRegistry.registerBuiltIns()
        let projectURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Editor/Tests/AdaEditorTests/Fixtures/MedievalArena", isDirectory: true)
        let previousManager = UIWindowManager.shared
        let windowManager = AdaScriptRuntimeTestWindowManager()
        UIWindowManager.setShared(windowManager)
        defer {
            if let previousManager { UIWindowManager.setShared(previousManager) }
        }

        let viewModel = EditorViewModel(
            project: EditorProjectReference(name: "MedievalArena", path: projectURL.path),
            selectedRunDestination: .linux
        )
        viewModel.runSelectedTarget()
        for _ in 0..<300 where windowManager.shownWindowCount == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(windowManager.shownWindowCount == 1, Comment(rawValue: viewModel.outputLines.map(\.text).joined(separator: " | ")))
        #expect(viewModel.workspaceStatus == .running("Run Medieval Arena"))
        viewModel.cancelWorkspaceCommand()
    }

    @Test("Regular windows stay in the current native scene by default")
    @MainActor
    func regularWindowsUseCurrentScene() {
        #expect(UIWindow.Configuration().scenePresentation == .current)
    }

    @Test("In-process Run opens an AdaScript project in a separate window scene")
    @MainActor
    func runOpensSeparateWindowScene() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            let app = AppWorlds(main: World(name: "AdaScriptRuntimeTests"))
            RenderWorldPlugin().setup(in: app)
        }

        let fileManager = FileManager.default
        let rootURL = fileManager.temporaryDirectory
            .appendingPathComponent("AdaScriptRuntime-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: rootURL) }
        let project = try EditorProjectStore(
            storageURL: rootURL.appendingPathComponent("projects.json")
        )
        .createProject(named: "RuntimeGame", at: rootURL, template: .adaScript)
        let projectURL = URL(fileURLWithPath: project.path, isDirectory: true)
        var settings = try ProjectSystem.loadProject(at: projectURL)
        settings.runtime.entry.view = nil
        try ProjectSystem.saveProject(settings, at: projectURL)

        let previousManager = UIWindowManager.shared
        let windowManager = AdaScriptRuntimeTestWindowManager()
        UIWindowManager.setShared(windowManager)
        defer {
            if let previousManager {
                UIWindowManager.setShared(previousManager)
            }
        }

        // Use the portable in-process path. The macOS and Windows destinations launch separate players.
        let viewModel = EditorViewModel(project: project, selectedRunDestination: .linux)
        viewModel.runSelectedTarget()
        #expect(viewModel.workspaceStatus == .running("Build AdaScript Project"))

        for _ in 0..<100 where windowManager.shownWindowCount == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }

        #expect(windowManager.shownWindowCount == 1)
        #expect(windowManager.windows.count == 1)
        #expect(windowManager.shownWindowScenePresentation == .new)
        #expect(viewModel.workspaceStatus == .running("Run RuntimeGame"))
        #expect(viewModel.outputLines.contains { $0.text == "Running AdaScript project RuntimeGame in a separate window scene." })

        viewModel.cancelWorkspaceCommand()

        #expect(windowManager.closedWindowCount == 1)
        #expect(viewModel.workspaceStatus == .ready)
        #expect(viewModel.outputLines.contains { $0.text == "AdaScript project RuntimeGame stopped." })
    }

    @Test("Unavailable AdaScript UI preview stays hidden without SwiftPM")
    @MainActor
    func previewLoadsWithoutSwiftPM() async throws {
        let fileManager = FileManager.default
        let projectURL = fileManager.temporaryDirectory
            .appendingPathComponent("AdaScriptPreview-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: projectURL) }
        let sourceRoot = projectURL.appendingPathComponent("Sources/Game/Views", isDirectory: true)
        try fileManager.createDirectory(at: sourceRoot, withIntermediateDirectories: true)
        let source = "@previewable(title: \"HUD Preview\") @view class HUDView { func body() { Text(\"Preview\"); } }"
        let sourceURL = sourceRoot.appendingPathComponent("HUD.ada")
        try source.write(to: sourceURL, atomically: true, encoding: .utf8)

        var project = ProjectSystem.defaultProject(projectName: "Game", buildSystem: .adaScript)
        project.paths.sources = "Sources/Game"
        try ProjectSystem.saveProject(project, at: projectURL)
        let document = EditorTextDocument(
            id: "hud",
            title: "HUD.ada",
            relativePath: "Sources/Game/Views/HUD.ada",
            absolutePath: sourceURL.path,
            language: .ada,
            content: source,
            lastSavedContent: source
        )
        let workbench = EditorWorkbenchViewModel()
        workbench.open(.text(document))
        let viewModel = EditorViewModel(
            project: EditorProjectReference(name: "Game", path: projectURL.path),
            workbench: workbench
        )

        viewModel.refreshPreviewForActiveDocument()
        #expect(EditorPreviewScanner.declarations(in: source, language: .ada).isEmpty)
        if case .loaded = workbench.previewStatus { Issue.record("Unavailable AdaScript UI preview loaded") }
    }
}

@MainActor
private final class AdaScriptRuntimeTestWindowManager: UIWindowManager {
    private var cursorShape: Input.CursorShape = .arrow
    override func setCursorShape(_ shape: Input.CursorShape) { cursorShape = shape }
    override func getCursorShape() -> Input.CursorShape { cursorShape }
    private var mouseMode: Input.MouseMode = .visible
    override func setMouseMode(_ mode: Input.MouseMode) { mouseMode = mode }
    override func getMouseMode() -> Input.MouseMode { mouseMode }
    override func setCursorImage(for _: Input.CursorShape, texture _: Texture2D?, hotspot _: Vector2) {}
    override func updateCursor() {}


    private(set) var closedWindowCount = 0
    private(set) var shownWindowCount = 0
    private(set) var shownWindowScenePresentation: UIWindow.ScenePresentation?

    override func showWindow(_ window: UIWindow, isFocused: Bool) {
        shownWindowCount += 1
        shownWindowScenePresentation = window.configuration.scenePresentation
        if isFocused {
            setActiveWindow(window)
        }
    }

    override func closeWindow(_ window: UIWindow) {
        closedWindowCount += 1
        window.windowDidDisappear()
    }

    override func setWindowMode(_: UIWindow, mode _: UIWindow.Mode) {}
    override func setMinimumSize(_: Size, for _: UIWindow) {}
    override func resizeWindow(_: UIWindow, size _: Size) {}
    override func getScreen(for _: UIWindow) -> Screen? { nil }
}
