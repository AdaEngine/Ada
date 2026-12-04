#if os(macOS)
import AppKit
#endif
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

#if os(Windows) || os(macOS)
@MainActor
@Suite(.serialized)
struct EditorAssetStoreTabTests {
    @Test
    func menuAndTabControlsKeepOneStoreUntilClosed() async throws {
        #if os(macOS)
            _ = NSApplication.shared
        #endif
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "EditorAssetStoreTabTests")))
        }

        let projectURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: projectURL) }
        let document = EditorWorkbenchDocument.text(.init(id: "notes", title: "Notes.ada", relativePath: "Notes.ada", language: .ada, content: ""))
        let other = EditorWorkbenchDocument.text(.init(id: "other", title: "Other.ada", relativePath: "Other.ada", language: .ada, content: ""))
        let workbench = EditorWorkbenchViewModel(openDocuments: [document, other], activeDocumentID: document.id)
        let editor = EditorViewModel(project: .init(name: "Store Tabs", path: projectURL.path), workbench: workbench)

        let previousLanguage = EditorLocalization.shared.preference
        EditorLocalization.shared.preference = .english
        defer { EditorLocalization.shared.preference = previousLanguage }
        let menus = EditorMenuBar.makeMenus(workbenchCommand: editor.handleMenuCommand)
        let menu = try #require(menus.first { $0.title == "Project" })
        let openStore = try #require(menu.items.first { $0.title == "Ada Asset Store" }?.action)
        let fileMenu = try #require(menus.first { $0.title == "File" })
        let closeTab = try #require(fileMenu.items.first { $0.title == "Close Editor Tab" }?.action)
        let container = UIContainerView(rootView: EditorDocumentWorkbench(viewModel: editor))
        container.frame = Rect(x: 0, y: 0, width: 900, height: 600)
        container.bounds.size = container.frame.size

        let tab = UINodeSelector.accessibilityIdentifier("studio.asset-store.tab")
        let gallery = UINodeSelector.accessibilityIdentifier("studio.asset-store.gallery")
        let close = UINodeSelector.accessibilityIdentifier("studio.asset-store.tab.close")
        await settle(container)
        #expect((try? container.uiNode(matching: tab)) == nil)

        openStore()
        openStore()
        await settle(container)
        #expect(container.uiFindNodes(matching: tab).count == 1)
        _ = try container.uiNode(matching: gallery)
        let browseState = try #require(workbench.assetStoreBrowseState)
        browseState.query = "Stone wall"

        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Tab.Select.\(document.id)"))
        await settle(container)
        _ = try container.uiNode(matching: tab)
        #expect((try? container.uiNode(matching: gallery)) == nil)
        #expect(workbench.activeDocumentID == document.id)

        _ = try container.uiTapNode(matching: tab)
        await settle(container)
        _ = try container.uiNode(matching: gallery)
        #expect(workbench.assetStoreBrowseState === browseState)
        #expect(workbench.assetStoreBrowseState?.query == "Stone wall")
        closeTab()
        await settle(container)
        #expect((try? container.uiNode(matching: tab)) == nil)
        #expect(workbench.activeDocumentID == document.id)

        openStore()
        await settle(container)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Tab.Select.\(document.id)"))
        workbench.splitDocument(id: other.id)
        openStore()
        workbench.selectDocument(id: other.id)
        await settle(container)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("studio.asset-store.search"))
        #expect(workbench.focusedPane == .primary)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.CodeFile.\(other.title)"))
        #expect(workbench.focusedPane == .secondary)

        await settle(container)
        let closeButton = try container.uiNode(matching: close)
        #expect(closeButton.accessibilityLabel == "Close Ada Asset Store tab")
        _ = try container.uiTapNode(matching: close)
        await settle(container)
        #expect((try? container.uiNode(matching: tab)) == nil)
        #expect(workbench.activeDocumentID == other.id)
        #expect(workbench.focusedPane == .secondary)

        workbench.closeAllDocuments()
        editor.interface.mode = .agent
        openStore()
        #expect(editor.interface.showsArtifact)
        await settle(container)
        _ = try container.uiNode(matching: gallery)
        closeTab()
        await settle(container)
        #expect((try? container.uiNode(matching: tab)) == nil)
        #expect(workbench.activeDocumentID.isEmpty)
    }

    private func settle(_ container: UIContainerView<EditorDocumentWorkbench>) async {
        for _ in 0..<3 {
            await Task.yield()
            container.update(1.0 / 60.0)
            container.layoutIfNeeded()
        }
    }
}
#endif
