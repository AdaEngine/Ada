#if os(macOS)
import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class EditorAssetStoreRouter {
    static let shared = EditorAssetStoreRouter()
    private var presenting = false

    func receive(_ url: URL) -> Bool {
        guard url.scheme == "adaeditor", url.host == "store" else {
            return false
        }
        guard let rawID = EditorAssetStoreClient.assetID(from: url), let id = UUID(uuidString: rawID), !presenting else {
            return true
        }
        presenting = true
        Task {
            defer { presenting = false }
            do {
                let client = EditorAssetStoreClient()
                let asset = try await client.asset(id: id)
                try await present(asset, client: client)
            } catch is CancellationError {
                return
            } catch {
                let alert = NSAlert(error: error)
                alert.messageText = L10n.tr("Could not open Store asset")
                alert.runModal()
            }
        }
        return true
    }

    private func present(_ asset: EditorAssetStoreClient.Asset, client: EditorAssetStoreClient) async throws {
        let details = L10n.text("By \(asset.authorName) · \(asset.license)")
        let alert = NSAlert()
        alert.messageText = L10n.text("Install \(asset.title)")
        if asset.packageKind == .downloadOnly {
            alert.messageText = asset.title
            alert.informativeText = details
            alert.addButton(withTitle: L10n.tr("Save ZIP"))
            alert.addButton(withTitle: L10n.tr("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else {
                return
            }
            try await saveZIP(asset, client: client)
            return
        }

        let isTemplate = asset.packageKind == .projectTemplate
        let instructions = isTemplate ? L10n.tr("Choose where to create a new Ada Studio project.") : L10n.tr("Choose an Ada Studio project for this asset.")
        alert.informativeText = details + "\n\n" + instructions
        alert.addButton(withTitle: L10n.tr(isTemplate ? "Choose Location…" : "Choose Project…"))
        alert.addButton(withTitle: L10n.tr("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else {
            return
        }
        let destination = if isTemplate {
            await newProjectLocation(asset)
        } else {
            await ProjectOpenPicker.pickProjectURL()
        }
        guard let destination else {
            return
        }

        let scoped = destination.startAccessingSecurityScopedResource()
        defer { if scoped { destination.stopAccessingSecurityScopedResource() } }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = directory.appendingPathComponent("asset.zip")
        let id = asset.id.uuidString.lowercased()
        do {
            if !isTemplate {
                _ = try ProjectSystem.validateProjectLayout(at: destination)
            }
            let maximumBytes = asset.packageKind == .addon
                ? Int64(EditorStudioPluginInstaller.archiveLimit)
                : Int64(EditorCLIAssetBundle.archiveLimit)
            try await client.download(id: id, to: archive, maximumBytes: maximumBytes)
            try Task.checkCancellation()
            try Self.install(archive, asset: asset, into: destination)
        } catch is CancellationError {
            return
        } catch {
            let fallback = NSAlert()
            fallback.alertStyle = .warning
            fallback.messageText = L10n.tr("Could not install Store asset")
            fallback.informativeText = error.localizedDescription
            fallback.addButton(withTitle: L10n.tr("Save ZIP"))
            fallback.addButton(withTitle: L10n.tr("Cancel"))
            guard fallback.runModal() == .alertFirstButtonReturn else {
                return
            }
            try await saveZIP(asset, client: client, downloaded: archive)
            return
        }
        let complete = NSAlert()
        if isTemplate {
            complete.messageText = L10n.text("Created project \(destination.lastPathComponent)")
            complete.addButton(withTitle: L10n.tr("Show in Finder"))
            complete.addButton(withTitle: L10n.tr("OK"))
            if complete.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([destination])
            }
            return
        }
        complete.messageText = L10n.text("Installed \(asset.title)")
        complete.informativeText = L10n.text("Project: \(destination.lastPathComponent)")
        if asset.packageKind == .addon {
            complete.informativeText += "\n\n" + L10n.tr("Review permissions in Project Settings → Studio Tools.")
        }
        complete.addButton(withTitle: L10n.tr("OK"))
        complete.runModal()
    }

    static func install(_ archive: URL, asset: EditorAssetStoreClient.Asset, into destination: URL) throws {
        switch asset.packageKind {
        case .assetPack:
            try EditorCLIAssetBundle.importAssets(archive, into: destination)
        case .addon:
            _ = try ProjectSystem.validateProjectLayout(at: destination)
            let version = try EditorCLICloudCommands.pluginVersion(for: asset, requested: nil)
            _ = try EditorStudioPluginInstaller.install(archive, in: destination, expectedVersion: version, storeAsset: asset.id)
        case .projectTemplate:
            try EditorCLIAssetBundle.importProject(archive, to: destination)
        case .downloadOnly:
            throw EditorAssetStoreClient.StoreError(L10n.tr("This Store asset is available as a ZIP download."))
        }
    }

    private func newProjectLocation(_ asset: EditorAssetStoreClient.Asset) async -> URL? {
        let parent: URL? = await withCheckedContinuation { continuation in
            // The project importer stages next to the destination and needs access to its parent.
            ProjectOpenPicker.presentProjectLocationPicker(title: "Choose a location for the new project") { result in
                if case .selected(let folder) = result {
                    continuation.resume(returning: folder)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
        guard let parent else {
            return nil
        }
        let safeName = asset.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let name = safeName.hasPrefix(".") ? asset.id.uuidString : String(safeName.prefix(80))
        return parent.appendingPathComponent(name, isDirectory: true)
    }

    private func saveZIP(_ asset: EditorAssetStoreClient.Asset, client: EditorAssetStoreClient, downloaded: URL? = nil) async throws {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        let id = asset.id.uuidString.lowercased()
        panel.nameFieldStringValue = "ada-asset-" + id + ".zip"
        guard await panel.begin() == .OK, let destination = panel.url else {
            return
        }
        let scoped = destination.startAccessingSecurityScopedResource()
        defer { if scoped { destination.stopAccessingSecurityScopedResource() } }
        if let downloaded, FileManager.default.fileExists(atPath: downloaded.path) {
            try FileManager.default.copyItem(at: downloaded, to: destination)
        } else {
            try await client.download(id: id, to: destination)
        }
        NSWorkspace.shared.activateFileViewerSelecting([destination])
    }
}
#endif
