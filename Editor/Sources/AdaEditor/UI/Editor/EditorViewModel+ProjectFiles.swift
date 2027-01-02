@_spi(AdaEngine) import AdaEngine
import AdaPackageManifestTool
import Foundation
import Observation

extension EditorViewModel {
    func openProjectItem(_ item: EditorProjectSidebarViewModel.Item) {
        openProjectItem(item, preparedDocument: nil)
    }

    func openProjectItem(_ item: EditorProjectSidebarViewModel.Item, preparedDocument: EditorWorkbenchDocument?) {
        let stall = PerformanceStallProbe.begin()
        defer { PerformanceStallProbe.end("Studio.OpenFile", since: stall) }
        if item.dependency != nil {
            openProjectDependency(id: item.id)
            return
        }
        if item.isFolder {
            projectSidebar.select(item)
            projectSidebar.toggleFolder(item)
            return
        }

        #if os(macOS) || os(Windows) || os(Linux)
            if EditorShaderSession.accepts(item.title), let url = fileURL(for: item), let root = projectAssetsURL, item.assetRoot != nil {
                projectSidebar.select(item)
                showShader(url, root: root)
                return
            }
        #endif

        if interface.mode == .agent {
            interface.showsArtifact = true
        }

        projectSidebar.select(item)
        let absolutePath = Self.absoluteFilePath(from: item.id)
        var disk: (value: String, errorMessage: String?)?
        if let existing = workbench.openDocuments.first(where: { document in
            guard document.relativePath == item.relativePath, document.absolutePath == absolutePath else {
                return false
            }
            return Self.canReuseOpenDocument(document, for: item, disk: &disk)
        }) {
            // Selecting a file is navigation. Keep its edits, prepared scene and
            // tooling state; external reloads have their own conflict checks.
            selectWorkbenchDocument(id: existing.id)
            if case .scene = existing {
                toolbar.sceneName = URL(fileURLWithPath: item.title).deletingPathExtension().lastPathComponent
            }
            if case .ui = existing { refreshUIExports() }
            return
        }
        // A clean open tab already read this revision for comparison. Decode
        // exactly those bytes, including any read failure, without a second I/O.
        let document = disk.map { Self.document(for: item, content: $0) } ?? preparedDocument ?? Self.document(for: item)
        workbench.open(document)
        if case let .asset(asset) = document, asset.kind == .tileSource {
            presentSceneInspector()
        }
        if case .ui = document {
            refreshUIExports()
        }
        refreshSemanticTokens(for: document)
        refreshPreviewForActiveDocument()

        if case .scene = document {
            toolbar.sceneName = URL(fileURLWithPath: item.title).deletingPathExtension().lastPathComponent
        }
    }

    private static func canReuseOpenDocument(
        _ document: EditorWorkbenchDocument,
        for item: EditorProjectSidebarViewModel.Item,
        disk: inout (value: String, errorMessage: String?)?
    ) -> Bool {
        switch document {
        case let .scene(scene):
            if scene.isDirty {
                return true
            }
            guard scene.errorMessage == nil else {
                return false
            }
            let current = sceneFileContent(for: item)
            disk = current
            return current.errorMessage == nil && current.value == scene.content && scene.fileIsReadOnly == item.isSymbolicLink
        case let .text(text), let .ui(text):
            guard !text.id.hasPrefix("raw:") else {
                return false
            }
            if text.isDirty {
                return true
            }
            guard text.errorMessage == nil else {
                return false
            }
            let current = textFileContent(for: item)
            disk = current
            return current.errorMessage == nil && current.value == text.content && text.isReadOnly == item.isSymbolicLink
        case let .asset(asset):
            return asset.kind == .canvas
        case .git:
            return false
        }
    }

    func openSearchResult(_ item: EditorProjectSidebarViewModel.Item) {
        guard let currentItem = projectSidebar.items.first(where: { $0.id == item.id }) else {
            return
        }
        toolbar.clearSearch()
        openProjectItem(currentItem)
        if interface.mode == .agent {
            interface.showsArtifact = true
        }
    }

    func findInProjectFolder(_ item: EditorProjectSidebarViewModel.Item) {
        if item.isFolder {
            toolbar.search(in: item)
            return
        }

        let parentPath = URL(fileURLWithPath: item.relativePath, isDirectory: false)
            .deletingLastPathComponent()
            .relativePath
        toolbar.search(
            in: projectSidebar.items.first { candidate in
                candidate.isFolder && candidate.relativePath == parentPath
            }
        )
    }

    func findInProjectRoot() {
        toolbar.search(in: nil)
    }

    func revealProjectItem(_ item: EditorProjectSidebarViewModel.Item) {
        performPlatformFileAction(named: "Reveal in Finder", url: fileURL(for: item), action: EditorPlatformFileActions.reveal)
    }

    func openProjectItemInDefaultApplication(_ item: EditorProjectSidebarViewModel.Item) {
        performPlatformFileAction(named: "Open in Default App", url: fileURL(for: item), action: EditorPlatformFileActions.openInDefaultApplication)
    }

    func openProjectItemInTerminal(_ item: EditorProjectSidebarViewModel.Item) {
        performPlatformFileAction(named: "Open in Terminal", url: fileURL(for: item), action: EditorPlatformFileActions.openInTerminal)
    }

    func copyProjectItemPath(_ item: EditorProjectSidebarViewModel.Item, relative: Bool) {
        let value = relative ? item.relativePath : fileURL(for: item)?.path
        guard let value, EditorPlatformFileActions.copyToClipboard(value) else {
            appendOutput("Copy path is unavailable on this platform.")
            return
        }
        appendOutput("Copied \(relative ? "relative path" : "path"): \(value)")
    }

    func revealDocument(_ document: EditorWorkbenchDocument) {
        let url = document.absolutePath.map { URL(fileURLWithPath: $0, isDirectory: false) }
        performPlatformFileAction(named: "Reveal in Finder", url: url, action: EditorPlatformFileActions.reveal)
    }

    func copyDocumentPath(_ document: EditorWorkbenchDocument, relative: Bool) {
        let value = relative ? document.relativePath : document.absolutePath
        guard let value, EditorPlatformFileActions.copyToClipboard(value) else {
            appendOutput("Copy path is unavailable on this platform.")
            return
        }
        appendOutput("Copied \(relative ? "relative path" : "path"): \(value)")
    }

    func fileURL(for item: EditorProjectSidebarViewModel.Item) -> URL? {
        guard item.dependency == nil else {
            return nil
        }
        return Self.absoluteFilePath(from: item.id)
            .map {
                URL(fileURLWithPath: $0, isDirectory: item.isFolder)
            }
    }

    func performPlatformFileAction(
        named actionName: String,
        url: URL?,
        action: (URL) -> Bool
    ) {
        guard let url, action(url) else {
            appendOutput("\(actionName) is unavailable on this platform.")
            return
        }
        appendOutput("\(actionName): \(relativeProjectPath(for: url.path))")
    }

    @MainActor
    func importAssets() {
        Task { [weak self] in
            guard let urls = await ProjectOpenPicker.pickAssetImportURLs(), !urls.isEmpty else {
                return
            }
            self?.importAssets(from: urls)
        }
    }

    @discardableResult
    func importAssets(from sourceURLs: [URL]) -> [URL] {
        guard let projectURL else {
            appendOutput("Asset import failed: no project is open.")
            return []
        }

        let assetsURL = Self.assetsDirectoryURL(for: projectURL, fileManager: fileManager)
        guard !EditorProjectDependenciesTree.containsStorage(assetsURL, in: projectURL) else {
            appendOutput(L10n.tr("Read-only library source"))
            return []
        }
        var imported: [URL] = []
        do {
            try fileManager.createDirectory(at: assetsURL, withIntermediateDirectories: true)
            var shader: URL?
            for sourceURL in sourceURLs {
                let destinationURL: URL
                if EditorSpineAssetImporter.accepts(sourceURL) {
                    destinationURL = try EditorSpineAssetImporter.copy(sourceURL, to: assetsURL, fileManager: fileManager)
                } else if EditorModelResource.extensions.contains(sourceURL.pathExtension.lowercased()) {
                    destinationURL = try EditorModelAssetImporter.copy(sourceURL, to: assetsURL, fileManager: fileManager)
                } else {
                    destinationURL = uniqueAssetDestinationURL(for: sourceURL, in: assetsURL)
                    try fileManager.copyItem(at: sourceURL, to: destinationURL)
                }
                imported.append(destinationURL)
                #if os(macOS) || os(Windows) || os(Linux)
                    if EditorShaderSession.accepts(destinationURL.lastPathComponent) { shader = destinationURL }
                #endif
                appendOutput("Imported asset \(sourceURL.lastPathComponent) -> \(relativeProjectPath(for: destinationURL.path))")
            }
            try ensureAssetResourcesInManifest(projectURL: projectURL)
            if !sourceURLs.isEmpty {
                workbench.achievements?.record([.firstImport: 1])
            }
            refreshProjectFiles(logsRefresh: false)
            #if os(macOS) || os(Windows) || os(Linux)
                if let shader { showShader(shader, root: assetsURL) }
            #endif
            refreshSourceControl()
        } catch {
            appendOutput("Asset import failed: \(error.localizedDescription)")
            workspaceStatus = .failed(error.localizedDescription)
            if !imported.isEmpty {
                refreshProjectFiles(logsRefresh: false)
                refreshSourceControl()
            }
        }
        return imported
    }

    func uniqueAssetDestinationURL(for sourceURL: URL, in assetsURL: URL) -> URL {
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let pathExtension = sourceURL.pathExtension
        var candidate = assetsURL.appendingPathComponent(sourceURL.lastPathComponent, isDirectory: false)
        var counter = 2

        while fileManager.fileExists(atPath: candidate.path) {
            let name = pathExtension.isEmpty ? "\(baseName)-\(counter)" : "\(baseName)-\(counter).\(pathExtension)"
            candidate = assetsURL.appendingPathComponent(name, isDirectory: false)
            counter += 1
        }

        return candidate
    }

    func ensureAssetResourcesInManifest(projectURL: URL) throws {
        let manifestURL = projectURL.appendingPathComponent("Package.swift", isDirectory: false)
        guard fileManager.fileExists(atPath: manifestURL.path) else {
            return
        }

        let manifest = try String(contentsOf: manifestURL, encoding: .utf8)
        let result = try PackageManifestEditor.edit(
            manifest,
            command: .ensureAssetResources(targetName: selectedRunTargetName, assetsPath: "Assets")
        )
        guard result.changed else {
            return
        }

        try result.manifest.write(to: manifestURL, atomically: true, encoding: .utf8)
        appendOutput("Updated Package.swift to copy Assets into the executable bundle.")
    }

    func openProjectItemAsRaw(_ item: EditorProjectSidebarViewModel.Item) {
        guard !item.isFolder, item.dependency == nil else {
            return
        }

        projectSidebar.select(item)
        let content = Self.textFileContent(for: item)
        workbench.open(
            .text(
                EditorTextDocument(
                    id: "raw:\(item.relativePath)",
                    title: L10n.text("\(item.title) Raw"),
                    relativePath: item.relativePath,
                    absolutePath: Self.absoluteFilePath(from: item.id),
                    language: .yaml,
                    content: content.value,
                    lastSavedContent: content.errorMessage == nil ? content.value : nil,
                    isReadOnly: item.isSymbolicLink || content.errorMessage != nil,
                    errorMessage: content.errorMessage,
                    statusMessage: item.isSymbolicLink ? "Read-only: symbolic link" : content.errorMessage == nil ? nil : "Read-only: unable to read as UTF-8"
                )
            )
        )
        if let document = workbench.activeDocument {
            refreshSemanticTokens(for: document)
        }
    }

    func handleAgentProjectFileChanged(relativePath: String, fileManager _: FileManager = .default) {
        refreshProjectFiles(logsRefresh: false)
        refreshSourceControl()
        reloadOpenProjectFile(relativePath: relativePath)
        if relativePath.lowercased().hasSuffix(".ada") {
            scheduleAdaScriptHotReload()
        }
    }

    func reloadOpenProjectFile(relativePath: String) {
        guard let projectURL else {
            return
        }

        let changedURL = projectURL.appendingPathComponent(relativePath).standardizedFileURL
        EventManager.default.send(UISceneResourceChanged(url: changedURL))
        if relativePath == ".ada/ui-exports.json" {
            refreshUIExports()
        }
        for document in workbench.openDocuments {
            guard document.relativePath == relativePath else {
                continue
            }

            switch document {
            case let .text(textDocument),
                let .ui(textDocument):
                guard !textDocument.isDirty else {
                    continue
                }
                do {
                    let content = try String(contentsOf: changedURL, encoding: .utf8)
                    let shared = content.utf8.elementsEqual(textDocument.content.utf8)
                        ? nil : EditorSessionController.shared.replaceHostText(textDocument, in: workbench, with: content)
                    if shared == false {
                        workbench.updateTextDocument(id: textDocument.id) { updatedDocument in
                            updatedDocument.errorMessage = L10n.tr("The shared text changed. Review it again.")
                        }
                        continue
                    }
                    workbench.uiSceneModels[textDocument.id]?.reload(content: content)
                    workbench.updateTextDocument(id: textDocument.id) { updatedDocument in
                        if shared == nil {
                            updatedDocument.content = content
                        }
                        updatedDocument.lastSavedContent = content
                        updatedDocument.isDirty = !updatedDocument.content.utf8.elementsEqual(content.utf8)
                        updatedDocument.isReadOnly = Self.isSymbolicLink(at: changedURL)
                        updatedDocument.errorMessage = nil
                        if updatedDocument.isReadOnly {
                            updatedDocument.statusMessage = "Read-only: symbolic link"
                        } else {
                            updatedDocument.statusMessage = updatedDocument.isDirty ? "Edited" : "Reloaded"
                        }
                    }
                } catch {
                    workbench.updateTextDocument(id: textDocument.id) { updatedDocument in
                        updatedDocument.isReadOnly = true
                        updatedDocument.errorMessage = error.localizedDescription
                        updatedDocument.statusMessage = "Read-only: unable to read as UTF-8"
                    }
                }
            case var .scene(sceneDocument):
                guard !sceneDocument.isDirty else {
                    continue
                }
                do {
                    let content = try String(contentsOf: changedURL, encoding: .utf8)
                    // The watcher also reports Studio's own autosave.
                    guard content != sceneDocument.content || sceneDocument.errorMessage != nil else {
                        continue
                    }
                    sceneDocument.content = content
                    sceneDocument.lastSavedContent = sceneDocument.content
                    sceneDocument.isLoading = sceneDocument.content.utf8.count > 256 * 1024
                    sceneDocument.sceneModel = sceneDocument.isLoading ? nil : EditorSceneFileLoader.model(from: sceneDocument.content)
                    sceneDocument.loadSummary = sceneDocument.sceneModel.map {
                        EditorSceneLoadSummary(entityCount: $0.entities.count, warnings: [])
                    } ?? (sceneDocument.isLoading ? .empty : EditorSceneFileLoader.summary(from: sceneDocument.content))
                    sceneDocument.statusMessage = "Reloaded"
                    sceneDocument.errorMessage = nil
                    workbench.replaceSceneDocument(sceneDocument)
                } catch {
                    sceneDocument.isLoading = false
                    sceneDocument.errorMessage = error.localizedDescription
                    sceneDocument.statusMessage = "Reload failed"
                    workbench.replaceSceneDocument(sceneDocument)
                }
            case let .asset(asset):
                if asset.kind == .animationLibrary, !asset.isDirty, let service = workbench.animationService {
                    do {
                        let library = try service.open(asset.relativePath)
                        try service.reload(library, expectedRevision: library.revision)
                    } catch { appendOutput("Animation reload failed: \(error.localizedDescription)") }
                }
            case .git:
                continue
            }
        }
    }
}
