#if os(macOS) || os(Windows) || os(Linux)
@_spi(Internal) import AdaApp
@_spi(AdaEngine) import AdaEngine
import AdaScriptCompilerCore
@_spi(Internal) import AdaUI
import Foundation
import Testing

@testable import AdaEditor

@MainActor
@Suite("Project Dependencies in Files", .serialized)
struct EditorProjectDependenciesTreeTests {
    @Test("The Files view browses the locked graph and opens managed sources read-only")
    func lockedSourcesInFiles() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let model = EditorViewModel(project: fixture.project)
        let tree = model.projectSidebar
        tree.selectDisplayMode(.files)

        let branches = tree.visibleItems.filter { $0.title == "Dependencies" }
        #expect(branches.count == 2)
        let root = try #require(branches.last)
        #expect(tree.isCollapsed(root))
        #expect(!tree.visibleItems.contains { $0.title == "example.gameplay" })
        tree.expandAll()
        let rows = tree.visibleItems
        #expect(rows.filter { $0.level == 1 && $0.title.hasPrefix("example.") }.map(\.title) == ["example.gameplay", "example.math"])
        #expect(!rows.contains { $0.title == "Cached.ada" })
        let sources = rows.filter { $0.title == "Health.ada" }
        #expect(sources.count == 2)
        let owned = try #require(sources.first)
        let managed = try #require(sources.last)
        #expect(owned.id != managed.id)
        #expect(!tree.items.contains { $0.id == managed.id })

        model.openProjectItem(owned)
        let ownedDocument = try #require(model.workbench.textDocument(id: model.workbench.activeDocumentID))
        #expect(!ownedDocument.isReadOnly)
        model.openProjectItem(managed)
        let libraryDocument = try #require(model.workbench.textDocument(id: model.workbench.activeDocumentID))
        #expect(libraryDocument.isReadOnly)
        #expect(libraryDocument.content == fixture.source)
        #expect(libraryDocument.id != ownedDocument.id)
        #expect(model.activePreviewTextDocument() == nil)
        #expect(!model.workbench.saveTextDocument(id: libraryDocument.id))
        #expect(model.workbench.textDocument(id: libraryDocument.id)?.errorMessage == nil)
        #expect(!model.deleteProjectItem(managed))
        #expect(model.fileDropDestinationURL == nil)
        tree.collapseAll()
        model.revealActiveDocumentInProjectTree()
        #expect(tree.revealedItemID == managed.id)
        #expect(tree.visibleItems.contains { $0.id == managed.id })
    }

    @Test("Restoring and removing through the library manager refreshes the open tree")
    func restoreAndRemove() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let lock = try AdaScriptLibraryLock.load(at: fixture.root)
        let packages = try lock.libraries.map { entry in
            let files = try entry.manifest.sources.map { path in
                (path, try Data(contentsOf: fixture.root.appendingPathComponent(".ada/libraries/\(entry.directory)/\(path)")))
            }
            return AdaScriptLibraryDownload(manifest: entry.manifest, source: entry.source, files: Dictionary(uniqueKeysWithValues: files))
        }
        let model = EditorViewModel(project: fixture.project)
        let tree = model.projectSidebar
        tree.selectDisplayMode(.files)
        tree.expandAll()
        let managed = try #require(tree.dependencyItems.first { $0.title == "Health.ada" })
        model.openProjectItem(managed)
        let provider = DependencyFixtureProvider(packages: packages)
        let manager = EditorLibrariesViewModel(manager: EditorAdaScriptLibraryManager(provider: provider))
        manager.load(for: model)

        let installedSource = fixture.root.appendingPathComponent(".ada/libraries/\(fixture.gameplay.directory)/Sources/Health.ada")
        try Data([0xFF]).write(to: installedSource, options: .atomic)
        model.refreshProjectFiles()
        #expect(tree.visibleItems.contains { $0.title == "Restore needed" })
        #expect(!model.canRevealActiveDocumentInProjectTree)
        #expect(model.workbench.textDocument(id: managed.id)?.errorMessage != nil)
        try FileManager.default.removeItem(at: installedSource)
        model.refreshProjectFiles()
        #expect(tree.visibleItems.contains { $0.title == "Restore needed" })

        await manager.restore()
        let restored = try #require(tree.dependencyItems.first { $0.id == managed.id })
        #expect(restored.dependency != managed.dependency)
        #expect(tree.visibleItems.contains { $0.title == "example.gameplay" })
        #expect(model.canRevealActiveDocumentInProjectTree)
        #expect(model.workbench.textDocument(id: managed.id)?.content == fixture.source)
        #expect(model.workbench.textDocument(id: managed.id)?.errorMessage == nil)
        model.revealActiveDocumentInProjectTree()
        #expect(tree.visibleItems.contains { $0.id == managed.id })

        manager.repository = fixture.gameplay.source.location
        manager.revision = "missing-release"
        let beforeFailure = tree.dependencyItems
        await manager.install()
        #expect(tree.dependencyItems == beforeFailure)

        await manager.remove(fixture.gameplay.manifest.id)
        #expect(tree.dependencyItems.isEmpty)
        #expect(!model.canRevealActiveDocumentInProjectTree)
        #expect(model.workbench.textDocument(id: managed.id)?.content.isEmpty == true)
        #expect(model.workbench.textDocument(id: managed.id)?.errorMessage != nil)
    }

    @Test("A malformed library lock leaves the staged desktop project openable")
    func malformedLockAtStartup() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        try fixture.write("{", at: AdaScriptLibraryLock.relativePath)
        let startup = try await EditorProjectStartupLoader.prepare(project: fixture.project)
        #expect(startup.items.contains { $0.relativePath == "Dependencies/Health.ada" })
        #expect(startup.dependencyItems.map(\.title) == ["Dependencies", "Unable to read dependencies"])
    }

    @Test("The mounted navigator localizes recovery and opens dependency management from the keyboard")
    func mountedNavigator() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let previousLanguage = EditorLocalization.shared.preference
        defer { EditorLocalization.shared.preference = previousLanguage }
        EditorLocalization.shared.preference = .english

        #if (os(macOS) && canImport(SAGAMetal)) || os(Windows)
            let snapshots = ProcessInfo.processInfo.environment["ADA_DEPENDENCY_TREE_SNAPSHOTS"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            let renderer = try snapshots.map { _ in try EditorUISnapshotRenderer() }
        #endif
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "DependenciesTree")))
        }

        let model = EditorViewModel(project: fixture.project)
        model.projectSidebar.selectDisplayMode(.files)
        let container = UIContainerView(rootView: EditorLeftSidebarContent(viewModel: model, tool: "fileTree").theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 282, height: 360)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()

        func settle() async throws {
            for _ in 0..<4 {
                try await Task.sleep(for: .milliseconds(55))
                container.update(1 / 60)
                container.layoutIfNeeded()
            }
        }

        func capture(_ state: String) async throws {
            #if (os(macOS) && canImport(SAGAMetal)) || os(Windows)
                if let snapshots, let renderer {
                    try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)
                    let image = try await renderer.render(container)
                    try image.writePNG(to: snapshots.appendingPathComponent(state + ".png"))
                }
            #endif
        }

        let root = UINodeSelector.accessibilityIdentifier("AdaEditor.ProjectTree.dependency:")
        let rootItem = try #require(model.projectSidebar.dependencyItems.first)
        #expect(try container.uiNode(matching: root).accessibilityLabel == "Dependencies")
        try await capture("collapsed-en")
        _ = try container.uiTapNode(matching: root)
        #expect(!model.projectSidebar.isCollapsed(rootItem))
        model.projectSidebar.expandAll()
        try await settle()
        let source = UINodeSelector.accessibilityIdentifier("AdaEditor.ProjectTree.dependency:/example.gameplay/Sources/Health.ada")
        _ = try container.uiTapNode(matching: source)
        #expect(model.workbench.activeDocumentID == "dependency:/example.gameplay/Sources/Health.ada")
        try await settle()
        try await capture("selected-en")

        container.frame.size.width = 224
        container.bounds.size = container.frame.size
        EditorLocalization.shared.preference = .russian
        try await settle()
        #expect(try container.uiNode(matching: root).accessibilityLabel == "Зависимости")
        try await capture("selected-ru")

        let installedSource = fixture.root.appendingPathComponent(".ada/libraries/\(fixture.gameplay.directory)/Sources/Health.ada")
        try FileManager.default.removeItem(at: installedSource)
        model.refreshProjectFiles()
        try await settle()
        let status = UINodeSelector.accessibilityIdentifier("AdaEditor.ProjectTree.dependency:/example.gameplay/:status")
        let recovery = try container.uiNode(matching: status)
        #expect(recovery.accessibilityLabel == "Нужно восстановить")
        #expect(recovery.absoluteFrame.maxX <= container.bounds.width)
        _ = try container.uiFocusNode(matching: status)
        try await settle()
        try await capture("recovery-focused-ru")
        container.onKeyEvent(KeyEvent(window: .empty, keyCode: .enter, modifiers: [], status: .down, time: 0, isRepeated: false))
        #expect(model.showRightPanel)
        #expect(model.toolStrip.activeRightTool == "projectDependencies")
    }

    private struct Fixture {
        let project: EditorProjectReference
        let root: URL
        let gameplay: AdaScriptLockedLibrary
        let source = "func remainingHealth(current, damage) { return current - damage; }"

        init() throws {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            self.root = root
            self.project = EditorProjectReference(name: "Dependencies Test", path: root.path)
            let math = Self.library(id: "example.math", path: "Math.ada")
            gameplay = Self.library(id: "example.gameplay", path: "Sources/Health.ada", dependencies: [
                .init(id: math.manifest.id, source: math.source)
            ])
            try ProjectSystem.createDefaultProject(at: root, buildSystem: .adaScript)
            try write("func authored() {}", at: "Dependencies/Health.ada")
            try write(source, at: ".ada/libraries/\(gameplay.directory)/Sources/Health.ada")
            try write("func helper() {}", at: ".ada/libraries/\(math.directory)/Math.ada")
            try write("func unused() {}", at: ".ada/libraries/\(UUID().uuidString)/Cached.ada")
            try write(lock: .init(roots: [gameplay.manifest.id], libraries: [math, gameplay]))
        }

        static func library(id: String, path: String, dependencies: [AdaScriptLibraryDependency] = []) -> AdaScriptLockedLibrary {
            .init(
                manifest: .init(id: id, version: "1.0.0", sources: [path], dependencies: dependencies),
                source: .init(provider: "github", location: "example/\(id)", revision: String(repeating: "a", count: 40)),
                directory: UUID().uuidString
            )
        }

        func write(_ value: String, at path: String) throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try value.write(to: url, atomically: true, encoding: .utf8)
        }

        func write(lock: AdaScriptLibraryLock) throws {
            let url = root.appendingPathComponent(AdaScriptLibraryLock.relativePath)
            try JSONEncoder().encode(lock).write(to: url, options: .atomic)
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: root)
        }
    }
}

private struct DependencyFixtureProvider: AdaScriptLibraryProvider {
    let packages: [AdaScriptLibraryDownload]

    func download(_ source: AdaScriptLibrarySource) async throws -> AdaScriptLibraryDownload {
        guard let package = packages.first(where: { $0.source == source }) else {
            throw AdaScriptLibraryError.invalid("Missing test library \(source.location)")
        }
        return package
    }
}
#endif
