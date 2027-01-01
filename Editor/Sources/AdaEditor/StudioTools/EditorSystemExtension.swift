#if os(Windows) || os(Linux)
@_spi(AdaEngine) import AdaEngine
import Foundation
import Observation

/// Owns the restricted VM for a visible signed system panel or command.
/// Speech is opened by a user-started take in the composer instead.
@MainActor
@Observable
final class EditorSystemExtension {
    typealias Item = EditorStudioExtensionStore.InventoryItem
    private let session: EditorSystemSession
    private(set) var panel: EditorStudioToolPanel?
    private(set) var error: String?
    @ObservationIgnored private var monitor: Task<Void, Never>?

    init(
        item: Item,
        package: EditorStudioExtensionStore.ToolPackage,
        model: EditorStudioExtensionViewModel,
        workbench: EditorWorkbenchViewModel,
        project: URL
    ) throws {
        guard let system = item.manifest.system, system.kind != .speech, package.verified.manifest == item.manifest,
              let grant = model.systemGrant(item, project: project), model.inventory.contains(item) else {
            throw EditorStudioExtensionError.unavailable
        }
        let access = EditorSystemAccess(
            manifest: system,
            grant: grant,
            project: project,
            package: package.root,
            pluginID: item.id,
            signed: .init(store: model.store, item: item),
            isCurrent: { [weak model] in
                guard let model else {
                    return false
                }
                return model.inventory.contains(item) && model.systemGrant(item, project: project)?.generation == grant.generation
            },
            inUse: { [weak workbench] url in
                guard let workbench else {
                    return true
                }
                return EditorSystemAccess.isOpen(url, owner: workbench, project: project)
            }
        )
        let runtime = try AdaScriptToolRuntime(
            sources: package.verified.sources,
            schema: item.schema,
            grantedPermissions: item.schema.permissions,
            studioVersion: package.verified.studioVersion
        )
        session = EditorSystemSession(runtime: runtime, access: access)
        do {
            try runtime.activate(requirePanel: system.kind == .panel)
            guard runtime.panels.count == (system.kind == .panel ? 1 : 0), runtime.takeSystemRequests().isEmpty else {
                throw EditorStudioExtensionError.invalidPackage
            }
            if let contribution = runtime.panels.first {
                let definition = EditorStudioToolDefinition(
                    schema: item.schema,
                    sources: package.verified.sources,
                    directory: package.root,
                    manifest: nil,
                    manifestRevision: item.release,
                    studioVersion: package.verified.studioVersion
                )
                let panel = try EditorStudioToolPanel(
                    definition: definition,
                    contribution: contribution,
                    runtime: runtime,
                    catalog: workbench.uiCatalog,
                    overrides: [:],
                    projectURL: project,
                    verifiedFiles: package.contents
                )
                self.panel = panel
                session.inputs = { [weak panel] in try panel?.inputs() ?? [:] }
                panel.bindActions { [weak self] _, action in self?.perform(action) }
            } else {
                try runtime.validateAction("run")
            }
            session.invalidated = { [weak self] in self?.close() }
            session.refresh = { [weak self] in self?.refresh() }
            session.failed = { [weak self] message in
                self?.error = message
                self?.close()
            }
            monitor = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                    guard let self else {
                        return
                    }
                    guard access.isCurrent(), (try? await model.store.isActive(item)) == true else {
                        self.close()
                        return
                    }
                }
            }
        } catch {
            session.retire()
            runtime.deactivate()
            throw error
        }
    }

    private func refresh() {
        for (key, value) in session.runtime.values {
            panel?.session.context.set(key, to: EditorStudioToolPanel.uiValue(value))
        }
    }

    func run() {
        if session.access.manifest.kind == .service { perform("run") }
    }

    private func perform(_ action: String) {
        guard !session.retired, session.access.isCurrent() else {
            return
        }
        do {
            _ = try session.runtime.perform(action, inputs: session.inputs(), scene: nil)
            refresh()
            session.drain()
        } catch {
            self.error = error.localizedDescription
            close()
        }
    }

    func close() {
        monitor?.cancel()
        monitor = nil
        panel?.isRetired = true
        session.retire()
        session.runtime.deactivate()
    }
}
#endif
