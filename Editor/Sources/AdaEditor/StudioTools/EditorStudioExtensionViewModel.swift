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

    private static let sharedCatalog = EditorStudioExtensionCatalog()
    private let catalog: EditorStudioExtensionCatalog
    // The single active microphone must stop before a revoked grant can be re-enabled.
    static var onSpeechRevoked: (@MainActor (URL?) -> Void)?
    let store: EditorStudioExtensionStore
    private let defaults: UserDefaults

    init() {
        catalog = Self.sharedCatalog
        store = .shared
        defaults = .standard
    }

    init(store: EditorStudioExtensionStore, defaults: UserDefaults) {
        catalog = EditorStudioExtensionCatalog()
        self.store = store
        self.defaults = defaults
    }
    var inventory: [Item] { catalog.items }
    private(set) var isBusy = false
    private(set) var candidate: EditorStudioExtensionStore.Candidate?
    private(set) var error: String?
    var selectedID: String?
    var showsInstaller = false

    var selectedItem: Item? { inventory.first { $0.id == selectedID } }

    func reload() async {
        let token = UUID()
        catalog.reloadToken = token
        let inventory = await store.inventory()
        guard catalog.reloadToken == token else {
            return
        }
        for old in catalog.items where old.manifest.system != nil && !inventory.contains(old) {
            EditorSystemSession.invalidate(old.id, store: store)
        }
        catalog.items = inventory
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
                if !candidate.manifest.isSpeech, candidate.manifest.system == nil {
                    let validationRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                    let package = EditorStudioExtensionStore.ToolPackage(root: validationRoot, verified: candidate.verified, contents: candidate.contents)
                    let panel = try EditorStudioExtensionSession.makePanel(package, catalog: catalog, project: validationRoot)
                    panel.runtime.deactivate()
                }
                let item = try await store.install(candidate)
                // Reinstalling an identical release keeps its grant and mounted panel.
                if !inventory.contains(item) {
                    EditorSystemSession.invalidate(item.id, store: store)
                    if item.manifest.isSpeech { Self.onSpeechRevoked?(nil) }
                }
                EditorSystemSession.invalidate(item.id)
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
                EditorSystemSession.invalidate(item.id, store: store)
                await reload()
            } catch { self.error = error.localizedDescription }
        }
    }

    func systemGrant(_ item: Item, project: URL) -> EditorSystemGrant? {
        _ = catalog.grantsRevision
        let key = grantKey(item, project: project)
        guard let manifest = item.manifest.system,
              !EditorSystemGrant.hasProjectPackage(item.id, in: project),
              let data = defaults.data(forKey: key), let grant = try? JSONDecoder().decode(EditorSystemGrant.self, from: data),
              grant.valid(for: manifest, project: project, revision: item.grant, programs: false) else {
            return nil
        }
        return grant
    }

    func isEnabled(_ item: Item, project: URL) -> Bool {
        _ = catalog.grantsRevision
        if item.manifest.system != nil {
            return systemGrant(item, project: project) != nil
        }
        return defaults.string(forKey: grantKey(item, project: project)) == item.grant
    }

    func speechRelease(in project: URL) -> Item? {
        _ = catalog.grantsRevision
        // Previous installations only had the single reviewed protocol 4 ID.
        // Never infer a provider from installation order or a different release.
        let saved = defaults.string(forKey: speechKey(project))
        guard let item = inventory.first(where: { $0.id == (saved ?? EditorSpeechExtension.id) }),
              item.manifest.isSpeech, saved != nil || item.manifest.system == nil,
              isEnabled(item, project: project) else {
            return nil
        }
        return item
    }

    func isInstalled(_ item: Item) async -> Bool {
        (try? await store.isActive(item)) == true
    }

    func enable(_ item: Item, project: URL, selecting selections: [String: EditorSystemGrant.Selection] = [:]) {
        let key = grantKey(item, project: project)
        if let system = item.manifest.system {
            guard !EditorSystemGrant.hasProjectPackage(item.id, in: project),
                  (try? EditorStudioToolDiscovery.discover(at: project).contains(where: { $0.schema.id == item.id })) != true else {
                error = L10n.tr(EditorSystemGrant.duplicate)
                return
            }
            guard inventory.contains(item),
                  let grant = try? EditorSystemGrant.make(project: project, revision: item.grant, selections: selections),
                  grant.valid(for: system, project: project, revision: item.grant, programs: true),
                  let data = try? JSONEncoder().encode(grant) else {
                error = "Plugin access changed. Review access again."
                return
            }
            EditorSystemSession.invalidate(item.id, project: project, store: store)
            defaults.set(data, forKey: key)
        } else {
            defaults.set(item.grant, forKey: key)
        }
        if item.manifest.isSpeech {
            Self.onSpeechRevoked?(project)
            defaults.set(item.id, forKey: speechKey(project))
        }
        error = nil
        catalog.grantsRevision += 1
    }

    func revoke(_ item: Item, project: URL) {
        if item.manifest.isSpeech, speechRelease(in: project) == item {
            defaults.set("", forKey: speechKey(project))
            Self.onSpeechRevoked?(project)
        }
        EditorSystemSession.invalidate(item.id, project: project, store: store)
        defaults.removeObject(forKey: grantKey(item, project: project))
        catalog.grantsRevision += 1
    }

    private func speechKey(_ project: URL) -> String {
        let path = EditorAnimationAuthoringService.canonicalDestination(project).path
        return "AdaEditor.SpeechProvider." + EditorStudioExtensionManifest.digest(Data(path.utf8))
    }

    private func grantKey(_ item: Item, project: URL) -> String {
        let projectID = EditorStudioExtensionManifest.digest(Data(EditorAnimationAuthoringService.canonicalDestination(project).path.utf8))
        return "AdaEditor.ExtensionGrant." + projectID + "." + item.id
    }
}
#endif
