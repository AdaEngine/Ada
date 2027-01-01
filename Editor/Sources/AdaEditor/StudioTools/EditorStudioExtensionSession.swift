#if os(Windows) || os(Linux)
@_spi(AdaEngine) import AdaEngine
import AdaUIDescription
import Foundation

@MainActor
final class EditorStudioExtensionSession {
    typealias Item = EditorStudioExtensionStore.InventoryItem

    private struct Result {
        let id = UUID().uuidString
        let clip: AnimationLibraryClip
        let target: EditorAnimationAssetWorkspace.ExtensionTarget
    }

    private struct Playback {
        let animation: String
        let graph: AnimationGraph?
        let repeats: Bool
        let playing: Bool
        let time: Double
    }

    let panel: EditorStudioToolPanel
    private let item: Item
    private let model: EditorStudioExtensionViewModel
    private let workbench: EditorWorkbenchViewModel
    private let project: URL
    private let workspace: EditorAnimationAssetWorkspace
    private var result: Result?
    private var playback: Playback?
    private var job: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?

    init(
        package: EditorStudioExtensionStore.ToolPackage,
        item: Item,
        model: EditorStudioExtensionViewModel,
        workbench: EditorWorkbenchViewModel,
        project: URL,
        workspace: EditorAnimationAssetWorkspace
    ) throws {
        panel = try Self.makePanel(package, catalog: workbench.uiCatalog, project: project)
        self.item = item
        self.model = model
        self.workbench = workbench
        self.project = project
        self.workspace = workspace
        panel.bindActions { [weak self] _, action in self?.perform(action) }
        updateContext()
    }

    static func makePanel(
        _ package: EditorStudioExtensionStore.ToolPackage,
        catalog: UICatalog,
        project: URL
    ) throws -> EditorStudioToolPanel {
        try validateResources(in: package, catalog: catalog)
        let schema = package.verified.schema
        let definition = EditorStudioToolDefinition(
            schema: schema,
            sources: package.verified.sources,
            directory: package.root,
            manifest: nil,
            manifestRevision: "",
            studioVersion: package.verified.studioVersion
        )
        let runtime = try AdaScriptToolRuntime(
            sources: definition.sources,
            schema: schema,
            grantedPermissions: schema.permissions,
            studioVersion: definition.studioVersion
        )
        runtime.enableExtensionRequests()
        do {
            try runtime.activate()
            try runtime.validateAction("onExtensionEvent")
            guard let registration = runtime.panels.first(where: { schema.panelID == nil || $0.id == schema.panelID }) else {
                throw EditorStudioExtensionError.invalidPackage
            }
            return try EditorStudioToolPanel(
                definition: definition,
                contribution: registration,
                runtime: runtime,
                catalog: catalog,
                overrides: [:],
                projectURL: project,
                verifiedFiles: package.contents
            )
        } catch {
            runtime.deactivate()
            throw error
        }
    }

    private static func validateResources(in package: EditorStudioExtensionStore.ToolPackage, catalog: UICatalog) throws {
        for (name, data) in package.contents where name.hasSuffix(".ui") {
            guard let source = String(data: data, encoding: .utf8) else { throw EditorStudioExtensionError.invalidPackage }
            let document = try UISceneDocument.decode(source)
            try document.root.visit { node in
                guard catalog.views[node.type]?.signature.version == node.version else {
                    throw UIDiagnostic("Missing or incompatible View '\(node.type)' v\(node.version).", nodeID: node.id)
                }
                for modifier in node.modifiers where catalog.modifiers[modifier.type]?.signature.version != modifier.version {
                    throw UIDiagnostic("Missing or incompatible modifier '\(modifier.type)'.", nodeID: node.id)
                }
            }
        }
    }

    func updateContext() {
        let file = workspace.sourceLibrary.map { URL(fileURLWithPath: $0.binding.sourceAsset).lastPathComponent }
        deliver("context", [
            "language": .string(EditorLocalization.shared.language.rawValue),
            "model": .string(file ?? workspace.document.title),
        ])
    }

    func close() {
        panel.isRetired = true
        panel.runtime.deactivate()
        job?.cancel()
        previewTask?.cancel()
        discardResult()
    }

    private var isCurrent: Bool {
        !panel.isRetired && model.inventory.contains(item) && model.isEnabled(item, project: project)
            && workbench.animationAssetDocument?.id == workspace.document.id
    }

    private func perform(_ action: String) {
        guard isCurrent else {
            return
        }
        do {
            _ = try panel.runtime.perform(action, inputs: panel.inputs(), scene: nil)
            publishFields()
            for request in panel.runtime.takeExtensionRequests() { handle(request) }
        } catch {
            panel.error = error.localizedDescription
        }
    }

    private func deliver(_ kind: String, _ details: [String: UIValue] = [:]) {
        guard isCurrent else {
            return
        }
        do {
            var event = details
            event["kind"] = .string(kind)
            try panel.runtime.deliverExtensionEvent(.object(event), inputs: panel.inputs())
            publishFields()
            let requests = panel.runtime.takeExtensionRequests()
            if kind == "result" {
                for request in requests { handle(request) }
            }
        } catch {
            panel.error = error.localizedDescription
        }
    }

    private func publishFields() {
        panel.error = nil
        for (key, value) in panel.runtime.values {
            panel.session.context.set(key, to: EditorStudioToolPanel.uiValue(value))
        }
    }

    private func handle(_ request: UIValue) {
        guard isCurrent, case let .object(fields) = request else {
            return
        }
        do {
            switch fields["action"]?.string {
            case "run":
                guard let parameters = fields["parameters"], case .object = parameters else { throw EditorStudioExtensionError.invalidRequest }
                try run(parameters)
            case "cancel":
                job?.cancel()
                previewTask?.cancel()
            case "preview":
                try preview(fields["result"]?.string)
            case "discard":
                _ = try checkedResult(fields["result"]?.string)
                discardResult()
                deliver("discarded")
            case "save":
                guard item.schema.permissions.contains(.animationWrite) else { throw EditorStudioExtensionError.unavailable }
                try save(checkedResult(fields["result"]?.string), name: fields["name"]?.string ?? "")
            default:
                throw EditorStudioExtensionError.invalidRequest
            }
        } catch {
            report(error)
        }
    }

    private func run(_ parameters: UIValue) throws {
        guard job == nil, result == nil else { throw EditorStudioExtensionError.workerFailed("busy") }
        let target = try workspace.extensionTarget()
        job = Task { [weak self] in
            guard let self else {
                return
            }
            defer { self.job = nil }
            do {
                let clip = try await EditorStudioExtensionWorker.shared.generate(item: self.item, parameters: parameters, binding: target.binding) { [weak self] code in
                    await self?.receiveProgress(code)
                }
                try Task.checkCancellation()
                guard self.isCurrent, try self.workspace.extensionTarget() == target else { throw EditorStudioExtensionError.unavailable }
                let result = Result(clip: clip, target: target)
                self.result = result
                self.deliver("result", ["result": .string(result.id)])
            } catch is CancellationError {
                self.deliver("cancelled")
            } catch {
                self.report(error)
            }
        }
    }

    private func receiveProgress(_ code: String) {
        guard !Task.isCancelled else {
            return
        }
        deliver("progress", ["code": .string(code)])
    }

    private func checkedResult(_ id: String?) throws -> Result {
        guard let result, result.id == id else { throw EditorStudioExtensionError.unavailable }
        guard (try? workspace.extensionTarget()) == result.target else {
            discardResult()
            throw EditorStudioExtensionError.unavailable
        }
        return result
    }

    private func preview(_ id: String?) throws {
        guard item.schema.permissions.contains(.animationPreview) else { throw EditorStudioExtensionError.unavailable }
        let result = try checkedResult(id)
        guard previewTask == nil else {
            return
        }
        previewTask = Task { [weak self] in
            guard let self else {
                return
            }
            defer { self.previewTask = nil }
            do {
                guard try await EditorStudioExtensionStore.shared.isActive(self.item), self.isCurrent else {
                    throw EditorStudioExtensionError.unavailable
                }
                try Task.checkCancellation()
                try self.installPreview(self.checkedResult(result.id))
                self.deliver("previewed")
            } catch is CancellationError {
                self.discardResult()
                self.deliver("cancelled")
            } catch {
                self.discardResult()
                self.report(error)
            }
        }
    }

    private func installPreview(_ result: Result) throws {
        guard playback == nil else {
            return
        }
        let preview = workspace.preview
        let previous = Playback(
            animation: preview.selectedAnimation,
            graph: preview.animationGraph,
            repeats: preview.animationRepeats,
            playing: preview.playsAnimation,
            time: preview.playbackTime
        )
        let library = AnimationLibrary(binding: result.target.binding, clips: [result.clip])
        do {
            try preview.installAnimationLibraries((workspace.library.map { [$0.library] } ?? []) + [library])
        } catch {
            self.result = nil
            throw error
        }
        playback = previous
        preview.animationGraph = nil
        preview.selectedAnimation = library.runtimeName(for: result.clip.id)
        preview.animationRepeats = true
        preview.playsAnimation = true
        preview.seekGraph(to: 0)
    }

    private func discardResult() {
        defer { result = nil; playback = nil }
        guard let result, let playback, workspace.preview.asset.map(ObjectIdentifier.init) == result.target.asset else {
            return
        }
        let preview = workspace.preview
        workspace.refreshLibrary()
        preview.animationGraph = playback.graph
        preview.selectedAnimation = playback.animation
        preview.animationRepeats = playback.repeats
        preview.playsAnimation = playback.playing
        preview.seekGraph(to: playback.time)
    }

    private func save(_ result: Result, name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard job == nil, previewTask == nil else { throw EditorStudioExtensionError.workerFailed("busy") }
        guard !name.isEmpty, name.utf8.count <= 256 else { throw EditorStudioExtensionError.workerFailed("invalidName") }
        job = Task { [weak self] in
            guard let self else {
                return
            }
            defer { self.job = nil }
            do {
                guard try await EditorStudioExtensionStore.shared.isActive(self.item), self.isCurrent else { throw EditorStudioExtensionError.unavailable }
                try Task.checkCancellation()
                _ = try self.checkedResult(result.id)
                var clip = result.clip
                clip.name = name
                try self.workspace.saveExtensionClip(clip, target: result.target)
                self.result = nil
                self.playback = nil
                self.deliver("saved")
            } catch is CancellationError {
                return
            } catch {
                self.report(error, fallback: "saveFailed")
            }
        }
    }

    private func report(_ error: any Error, fallback: String = "failed") {
        let code: String
        switch error as? EditorStudioExtensionError {
        case .workerFailed(let status): code = status
        case .unavailable: code = "unavailable"
        case .workerUnavailable: code = "workerUnavailable"
        case .invalidRequest: code = "invalidRequest"
        default: code = fallback
        }
        deliver("failed", ["code": .string(code), "hasResult": .bool(result != nil)])
    }
}
#endif
