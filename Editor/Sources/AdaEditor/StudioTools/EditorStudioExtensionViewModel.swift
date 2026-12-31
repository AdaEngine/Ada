#if os(Windows) || os(Linux)
import AdaEngine
import Foundation
import Observation

@MainActor
@Observable
private final class EditorStudioExtensionCatalog {
    var items: [EditorStudioExtensionStore.InventoryItem] = []
    var grantsRevision = 0
    @ObservationIgnored var reloadToken = UUID()
}

@MainActor
@Observable
final class EditorStudioExtensionViewModel {
    typealias Item = EditorStudioExtensionStore.InventoryItem

    private static let catalog = EditorStudioExtensionCatalog()
    // The single active microphone must stop before a revoked grant can be re-enabled.
    static var onSpeechRevoked: (@MainActor (URL?) -> Void)?
    private let store = EditorStudioExtensionStore.shared
    private let defaults = UserDefaults.standard
    var inventory: [Item] { Self.catalog.items }
    private(set) var isBusy = false
    private(set) var candidate: EditorStudioExtensionStore.Candidate?
    private(set) var error: String?
    var selectedID: String?
    var showsInstaller = false

    var selectedItem: Item? { inventory.first { $0.id == selectedID } }

    func reload() async {
        let token = UUID()
        Self.catalog.reloadToken = token
        let inventory = await store.inventory()
        guard Self.catalog.reloadToken == token else {
            return
        }
        Self.catalog.items = inventory
        if selectedItem == nil { selectedID = nil }
    }

    func choosePackage() {
        guard !isBusy else {
            return
        }
        candidate = nil
        error = nil
        isBusy = true
        Task {
            defer { isBusy = false }
            let title = L10n.tr("Install Extension from File…")
            #if os(Windows)
            let result = await WindowsProjectFilePicker.files(title: title, extensions: ["zip"], allowsMultipleSelection: false)
            #elseif os(Linux)
            let result = await LinuxProjectFilePicker.files(title: title, extensions: ["zip"], allowsMultipleSelection: false)
            #endif
            if case let .unavailable(message) = result {
                error = message
                showsInstaller = true
                return
            }
            guard case .selected(let urls) = result, urls.count == 1, let archive = urls.first else {
                return
            }
            showsInstaller = true
            do { candidate = try await store.inspect(archive) } catch { self.error = error.localizedDescription }
        }
    }

    func closeInstaller() {
        guard !isBusy else {
            return
        }
        showsInstaller = false
        candidate = nil
        error = nil
    }

    func install(catalog: UICatalog) {
        guard !isBusy, let candidate else {
            return
        }
        isBusy = true
        error = nil
        Task {
            defer { isBusy = false }
            do {
                if !candidate.manifest.isSpeech {
                    let validationRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    let package = EditorStudioExtensionStore.ToolPackage(root: validationRoot, verified: candidate.verified, contents: candidate.contents)
                    let panel = try EditorStudioExtensionSession.makePanel(package, catalog: catalog, project: validationRoot)
                    panel.runtime.deactivate()
                }
                let item = try await store.install(candidate)
                if item.manifest.isSpeech { Self.onSpeechRevoked?(nil) }
                await reload()
                selectedID = item.id
                self.candidate = nil
                showsInstaller = false
            } catch { self.error = error.localizedDescription }
        }
    }

    func uninstall(_ item: Item, project: URL) {
        guard !isBusy else {
            return
        }
        revoke(item, project: project)
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await store.uninstall(item)
                await reload()
            } catch { self.error = error.localizedDescription }
        }
    }

    func isEnabled(_ item: Item, project: URL) -> Bool {
        _ = Self.catalog.grantsRevision
        return defaults.string(forKey: grantKey(item, project: project)) == item.grant
    }

    func speechRelease(in project: URL) -> Item? {
        guard let item = inventory.first(where: { $0.manifest.isSpeech }),
              isEnabled(item, project: project) else { return nil }
        return item
    }

    func isInstalled(_ item: Item) async -> Bool {
        (try? await store.isActive(item)) == true
    }

    func enable(_ item: Item, project: URL) {
        defaults.set(item.grant, forKey: grantKey(item, project: project))
        Self.catalog.grantsRevision += 1
    }

    func revoke(_ item: Item, project: URL) {
        defaults.removeObject(forKey: grantKey(item, project: project))
        if item.manifest.isSpeech { Self.onSpeechRevoked?(project) }
        Self.catalog.grantsRevision += 1
    }

    private func grantKey(_ item: Item, project: URL) -> String {
        let projectID = EditorStudioExtensionManifest.digest(Data(EditorAnimationAuthoringService.canonicalDestination(project).path.utf8))
        return "AdaEditor.ExtensionGrant." + projectID + "." + item.id
    }
}
#endif
