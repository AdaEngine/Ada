import AdaAnimation
import AdaScriptCompilerCore
import AdaScripting
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
import Observation
#if os(iOS)
import UIKit
#endif

@MainActor
enum EditorStudioToolsPlatform {
    static var current: AdaScriptToolPlatform? {
        #if os(Windows)
        .windows
        #elseif os(Linux)
        .linux
        #elseif os(macOS)
        .macOS
        #elseif os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? .iPadOS : nil
        #else
        nil
        #endif
    }

    static var usesTouchLayout: Bool { current == .iPadOS }
}

@MainActor
@Observable
final class EditorStudioToolHost {
    typealias AnimationExecutor = @MainActor (AnimationAuthoringRequest, EditorWorkbenchViewModel) async throws -> [String: Any]
    private(set) var pluginListRevision = 0
    private(set) var definitions: [EditorStudioToolDefinition] = []
    private(set) var panels: [EditorStudioToolPanel] = []
    var selectedPanelID: String?
    var error: String?
    private(set) var permissionRequest: EditorStudioToolPermissionRequest?
    private(set) var enabledIDs: Set<String> = []
    private(set) var pluginAIIDs: Set<String> = []
    private(set) var pluginLibraries: [String: EditorStudioPluginLibrary] = [:]
    private(set) var selectedPluginWorkbenchID: String?
    var activePluginLibrary: EditorStudioPluginLibrary? { selectedPluginWorkbenchID.flatMap { pluginLibraries[$0] } }
    var showsPluginWorkbench = false
    private(set) var projectGeneration = UUID()
    @ObservationIgnored private var signatures: [String: String] = [:]
    @ObservationIgnored private var uiSignatures: [String: String] = [:]
    @ObservationIgnored private var runtimes: [String: AdaScriptToolRuntime] = [:]
    @ObservationIgnored private var systems: [String: EditorSystemSession] = [:]
    @ObservationIgnored private var projectURL: URL?
    @ObservationIgnored private var projectPath: String?
    @ObservationIgnored private weak var editor: EditorViewModel?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var actionTask: Task<Void, Never>?
    @ObservationIgnored private var animationTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var animationQueues: [String: [AdaScriptAnimationToolJob]] = [:]
    @ObservationIgnored private var pluginGrants: [String: UUID] = [:]
    @ObservationIgnored private let animationExecutor: AnimationExecutor

    init(defaults: UserDefaults = .standard, animationExecutor: @escaping AnimationExecutor = { request, workbench in
        guard let service = workbench.animationService else { throw EditorStudioToolDiscovery.Failure("Open a project before running animation jobs.") }
        return try await service.execute(request, workbench: workbench)
    }) {
        self.defaults = defaults
        self.animationExecutor = animationExecutor
    }

    var selectedPanel: EditorStudioToolPanel? { panels.first { $0.id == selectedPanelID } ?? panels.first }

    func isOpen(for url: URL) -> Bool { projectPath == url.standardizedFileURL.path }

    func isCurrentLauncher(_ definition: EditorStudioToolDefinition) -> Bool {
        signatures[definition.schema.id] == definition.signature && isAuthorized(definition)
    }
    private var preferenceKey: String { "studio.tools." + (projectURL?.path ?? "") }

    func open(projectURL: URL, editor: EditorViewModel) {
        let path = projectURL.standardizedFileURL.path
        guard projectPath != path || self.editor !== editor else {
            return
        }
        close()
        self.projectURL = projectURL.resolvingSymlinksInPath().standardizedFileURL
        projectPath = path
        self.editor = editor
        reload()
    }

    func close() {
        projectGeneration = UUID()
        projectPath = nil
        reloadTask?.cancel()
        actionTask?.cancel()
        for id in enabledIDs { retire(id) }
        definitions = []
        editor = nil
        projectURL = nil
        permissionRequest = nil
    }

    func scheduleReload() {
        guard projectURL != nil else {
            return
        }
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !Task.isCancelled else {
                return
            }
            self?.reload()
        }
    }

    func reload() {
        defer { pluginListRevision &+= 1 }
        guard let projectURL else {
            return
        }
        do {
            let overrides = sourceOverrides()
            let candidates = try EditorStudioToolDiscovery.discover(at: projectURL, overrides: overrides)
            definitions = candidates
            for id in enabledIDs where !candidates.contains(where: { $0.schema.id == id }) { retire(id) }
            error = nil
            for candidate in candidates {
                let id = candidate.schema.id
                guard isAuthorized(candidate) else {
                    retire(id)
                    continue
                }
                do {
                    try install(candidate, projectURL: projectURL, overrides: overrides)
                    enabledIDs.insert(id)
                    if candidate.manifest?.actions.isEmpty == false, defaults.string(forKey: pluginAIKey(id)) == pluginRevision(candidate) {
                        pluginAIIDs.insert(id)
                        if pluginGrants[id] == nil { pluginGrants[id] = UUID() }
                    } else {
                        pluginAIIDs.remove(id)
                        pluginGrants[id] = nil
                    }
                } catch {
                    if placedToolIDs.contains(id) {
                        retire(id)
                        self.error = "\(candidate.schema.name): \(error.localizedDescription)"
                    } else {
                        self.error = "\(candidate.schema.name): \(error.localizedDescription) Previous working version retained."
                    }
                }
            }
        } catch is EditorStudioPluginInstaller.UpdateInProgress {
            scheduleReload()
        } catch {
            let placed = placedToolIDs
            for candidate in definitions where candidate.manifest != nil || placed.contains(candidate.schema.id) { retire(candidate.schema.id) }
            self.error = error.localizedDescription
        }
    }

    private func install(_ definition: EditorStudioToolDefinition, projectURL: URL, overrides: [String: String]) throws {
        if let reason = unavailabilityReason(definition) { throw EditorStudioToolDiscovery.Failure(reason) }
        let id = definition.schema.id
        if definition.manifest?.workbench != nil {
            guard definition.schema.panelID == nil else {
                throw EditorStudioToolDiscovery.Failure(L10n.tr("The tool's primary panel was not registered."))
            }
            if signatures[id] == definition.signature, pluginLibraries[id] != nil {
                return
            }
            let controller = try EditorStudioPluginWorkbenchController(definition: definition)
            pluginLibraries[id]?.access.retire()
            pluginLibraries[id] = EditorStudioPluginLibrary(project: projectURL, controller: controller, pluginID: id)
            if selectedPluginWorkbenchID == nil { selectedPluginWorkbenchID = id }
            signatures[id] = definition.signature
            return
        }
        let keepsRuntime = signatures[id] == definition.signature && runtimes[id]?.isFailed == false
        let uiSignature = try resourceSignature(definition, projectURL: projectURL, overrides: overrides) + "|" + String(describing: editor?.workbench.uiCatalog.generation)
        if keepsRuntime, uiSignatures[id] == uiSignature {
            return
        }
        let runtime: AdaScriptToolRuntime
        if keepsRuntime, let previous = runtimes[id] {
            runtime = previous
        } else {
            runtime = try AdaScriptToolRuntime(
                sources: definition.sources,
                schema: definition.schema,
                grantedPermissions: definition.schema.permissions,
                studioVersion: definition.studioVersion
            )
            try runtime.activate(requirePanel: definition.manifest == nil || definition.manifest?.system?.kind == .panel)
            if let system = definition.manifest?.system, system.kind != .panel, !runtime.panels.isEmpty {
                throw EditorStudioPluginManifest.Failure.manifest
            }
            for action in definition.manifest?.actions ?? [] { try runtime.validateAction(action.binding) }
        }
        do {
            let mounted = try runtime.panels.map { contribution in
                let panelID = id + ":" + contribution.id
                return try EditorStudioToolPanel(
                    definition: definition,
                    contribution: contribution,
                    runtime: runtime,
                    catalog: editor?.workbench.uiCatalog ?? .standard,
                    overrides: overrides,
                    projectURL: projectURL,
                    previous: panels.first { $0.id == panelID }
                )
            }
            if let primary = definition.schema.panelID, !mounted.contains(where: { $0.id == id + ":" + primary }) {
                throw EditorStudioToolDiscovery.Failure(L10n.tr("The tool's primary panel was not registered."))
            }
            let session = keepsRuntime ? systems[id] : try systemSession(definition, runtime: runtime, project: projectURL)
            for panel in mounted { panel.bindActions { [weak self] panel, action in self?.enqueue(panel: panel, action: action) } }
            for panel in panels where panel.toolID == id { panel.isRetired = true }
            panels.removeAll { $0.toolID == id }
            if !keepsRuntime {
                animationTasks.removeValue(forKey: id)?.cancel()
                animationQueues.removeValue(forKey: id)
                systems.removeValue(forKey: id)?.retire()
                runtimes[id]?.deactivate()
            }
            runtimes[id] = runtime
            systems[id] = session
            signatures[id] = definition.signature
            uiSignatures[id] = uiSignature
            panels.append(contentsOf: mounted)
            if selectedPanelID == nil { selectedPanelID = mounted.first?.id }
        } catch {
            if !keepsRuntime { runtime.deactivate() }
            throw error
        }
    }

    private func retire(_ id: String) {
        systems.removeValue(forKey: id)?.retire()
        animationTasks.removeValue(forKey: id)?.cancel()
        animationQueues.removeValue(forKey: id)
        for panel in panels where panel.toolID == id { panel.isRetired = true }
        runtimes.removeValue(forKey: id)?.deactivate()
        panels.removeAll { $0.toolID == id }
        signatures[id] = nil
        uiSignatures[id] = nil
        enabledIDs.remove(id)
        pluginAIIDs.remove(id)
        pluginGrants[id] = nil
        pluginLibraries.removeValue(forKey: id)?.access.retire()
        if id == selectedPluginWorkbenchID {
            showsPluginWorkbench = false
            selectedPluginWorkbenchID = pluginLibraries.keys.min()
        }
        if !panels.contains(where: { $0.id == selectedPanelID }) { selectedPanelID = panels.first?.id }
    }

    private func sourceOverrides() -> [String: String] {
        guard let editor else {
            return [:]
        }
        return Dictionary(
            uniqueKeysWithValues: editor.workbench.openDocuments.compactMap { document in
                guard case .text(let text) = document, text.isDirty, text.relativePath.hasPrefix("Tools/") else {
                    if case .ui(let ui) = document, ui.isDirty, ui.relativePath.hasPrefix("Tools/") {
                        return (ui.relativePath, ui.content)
                    }
                    return nil
                }
                return (text.relativePath, text.content)
            }
        )
    }

    private func resourceSignature(_ definition: EditorStudioToolDefinition, projectURL: URL, overrides: [String: String]) throws -> String {
        guard
            let enumerator = FileManager.default.enumerator(
                at: definition.directory,
                includingPropertiesForKeys: [.isSymbolicLinkKey, .contentModificationDateKey],
                options: .skipsHiddenFiles
            )
        else {
            return ""
        }
        var resources: [String] = []
        for case let url as URL in enumerator {
            let properties = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .contentModificationDateKey])
            if properties.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            let relative = String(url.path.dropFirst(projectURL.path.count + 1))
            if url.pathExtension.lowercased() == "ui" {
                resources.append(relative + "\n" + (try overrides[relative] ?? String(contentsOf: url, encoding: .utf8)))
            } else {
                resources.append(relative + "|" + String(properties.contentModificationDate?.timeIntervalSince1970 ?? 0))
            }
        }
        return resources.sorted().joined(separator: "\n")
    }

    private func enqueue(panel: EditorStudioToolPanel, action: String) {
        guard let editor, !panel.isRetired else {
            return
        }
        let document = editor.workbench.activeSceneDocument
        do {
            let inputs = try panel.inputs()
            let previous = actionTask
            actionTask = Task { [weak self, weak panel] in
                await previous?.value
                await Task.yield()
                guard let self, let panel, !panel.isRetired, !Task.isCancelled else {
                    return
                }
                self.perform(panel: panel, action: action, inputs: inputs, document: document)
            }
        } catch { panel.error = error.localizedDescription }
    }

    private func perform(panel: EditorStudioToolPanel, action: String, inputs: [String: AdaScriptSchemaField.Value], document: EditorSceneDocument?) {
        do {
            let scene = document.map {
                AdaScriptToolScene(path: $0.relativePath, revision: EditorAgentSceneToolService.revision(for: $0.content), entityCount: $0.sceneModel?.entities.count ?? 0)
            }
            let entities = try panel.runtime.perform(action, inputs: inputs, scene: scene)
            if !entities.isEmpty {
                guard let editor, let document, let projectURL,
                    let current = editor.workbench.activeSceneDocument, current.id == document.id,
                    current.content == document.content, !current.isReadOnly, let model = current.sceneModel
                else {
                    throw EditorStudioToolDiscovery.Failure("The active scene changed or is read-only. Run the action again.")
                }
                let operations = entities.map { entity in
                    var transform = EditorComponentRegistry.defaultPayload(for: EditorBuiltInComponentType.transform)
                    transform["position"] = .array([.double(entity.x), .double(entity.y), .double(0)])
                    return EditorAgentSceneOperation.createEntity(
                        id: nil,
                        name: entity.name,
                        parentID: nil,
                        components: [EditorBuiltInComponentType.transform: transform]
                    )
                }
                var updatedModel = try EditorAgentSceneToolService(projectURL: projectURL).applying(operations: operations, to: model)
                // Keep the current editing context instead of opening Inspector for
                // each generated entity and displacing the tool's panel.
                updatedModel.editor = model.editor
                var updated = current
                updated.sceneModel = updatedModel
                updated.content = try updatedModel.encodedYAML()
                updated.loadSummary = EditorSceneFileLoader.summary(from: updated.content)
                updated.isDirty = updated.content != updated.lastSavedContent
                updated.statusMessage = "Applied \(panel.title)"
                editor.workbench.replaceSceneDocument(updated)
            }
            systems[panel.toolID]?.drain()
            enqueueAnimationJobs(toolID: panel.toolID, runtime: panel.runtime)
            for item in panels where item.toolID == panel.toolID {
                for (key, value) in panel.runtime.values { item.session.context.set(key, to: EditorStudioToolPanel.uiValue(value)) }
            }
            panel.error = nil
        } catch {
            panel.error = error.localizedDescription
            editor?.appendOutput("Studio tool \(panel.toolID): \(error.localizedDescription)")
        }
    }

    private func enqueueAnimationJobs(toolID: String, runtime: AdaScriptToolRuntime) {
        let jobs = runtime.takeAnimationJobs()
        guard !jobs.isEmpty else {
            return
        }
        animationQueues[toolID, default: []].append(contentsOf: jobs)
        guard animationTasks[toolID] == nil else {
            return
        }
        animationTasks[toolID] = Task { [weak self, weak runtime] in
            guard let self, let runtime else {
                return
            }
            defer {
                if self.runtimes[toolID] === runtime {
                    self.animationTasks.removeValue(forKey: toolID)
                    self.animationQueues.removeValue(forKey: toolID)
                }
            }
            while let job = self.animationQueues[toolID]?.first {
                self.animationQueues[toolID]?.removeFirst()
                guard !Task.isCancelled, !runtime.isFailed,
                    self.runtimes[toolID] === runtime, let editor = self.editor,
                    editor.workbench.animationService != nil else { return }
                let envelope: [String: Any]
                do {
                    let payload = try await self.animationExecutor(job.request, editor.workbench)
                    try Task.checkCancellation()
                    guard self.runtimes[toolID] === runtime else {
                        return
                    }
                    envelope = ["status": "completed", "result": payload]
                } catch is CancellationError { return } catch { envelope = ["status": "failed", "error": String(error.localizedDescription.prefix(4_096))] }
                guard !Task.isCancelled, self.runtimes[toolID] === runtime else {
                    return
                }
                do {
                    let data = try EditorAnimationAuthoringService.responseData(envelope)
                    guard let json = String(bytes: data, encoding: .utf8) else {
                        throw CocoaError(.fileReadInapplicableStringEncoding)
                    }
                    try runtime.completeAnimationJob(job.id, responseJSON: json)
                } catch {
                    let data = try? JSONSerialization.data(withJSONObject: ["status": "failed", "error": error.localizedDescription])
                    if let data, let json = String(bytes: data, encoding: .utf8) {
                        try? runtime.completeAnimationJob(job.id, responseJSON: json)
                    }
                }
            }
        }
    }
}

// Consent and its persisted identity are separate from runtime generation ownership.
extension EditorStudioToolHost {
    func enable(_ id: String, presentation: EditorStudioToolPermissionRequest.Presentation = .workspace) {
        guard let definition = definitions.first(where: { $0.schema.id == id }), projectURL != nil else {
            return
        }
        if let reason = unavailabilityReason(definition) {
            error = reason
            return
        }
        if isAuthorized(definition) {
            activateApproved(definition)
            return
        }
        permissionRequest = .init(definition: definition, presentation: presentation)
    }

    func reviewAndApprove(_ requestID: UUID) async {
        guard let request = permissionRequest, request.id == requestID, !request.checking, request.picking == nil else {
            return
        }
        guard let manifest = request.definition.manifest?.system, let projectURL else {
            approve(requestID)
            return
        }
        permissionRequest?.checking = true
        let selections = request.selections
        let revision = pluginRevision(request.definition)
        let valid = await Task.detached {
            guard let grant = try? EditorSystemGrant.make(project: projectURL, revision: revision, selections: selections) else {
                return false
            }
            return grant.valid(for: manifest, project: projectURL, revision: grant.revision, programs: true)
        }.value
        guard permissionRequest?.id == requestID else {
            return
        }
        permissionRequest?.checking = false
        guard valid else {
            permissionRequest?.selectionError = L10n.tr("Plugin access changed. Review access again.")
            return
        }
        approve(requestID, programsChecked: true)
    }

    func approve(_ requestID: UUID) {
        approve(requestID, programsChecked: false)
    }

    private func approve(_ requestID: UUID, programsChecked: Bool) {
        guard let request = permissionRequest, request.id == requestID else {
            return
        }
        guard let definition = definitions.first(where: { $0.schema.id == request.definition.schema.id }) else {
            permissionRequest = nil
            error = "The tool is no longer available in this project."
            return
        }
        guard request.picking == nil, !request.checking else {
            return
        }
        if let system = definition.manifest?.system, Set(request.selections.keys) != system.selections {
            permissionRequest?.selectionError = L10n.tr("Choose each required file, folder or program.")
            return
        }
        guard definition.signature == request.definition.signature,
            definition.manifest?.system == nil || currentRevision(definition),
            approvalIdentity(definition) == approvalIdentity(request.definition)
        else {
            permissionRequest = nil
            error = "The tool changed while access was being reviewed. Review it again before enabling."
            return
        }
        if let manifest = definition.manifest?.system {
            guard let projectURL, !EditorSystemGrant.hasSignedPackage(definition.schema.id), let grant = try? EditorSystemGrant.make(
                project: projectURL, revision: pluginRevision(definition), selections: request.selections
            ), grant.valid(for: manifest, project: projectURL, revision: grant.revision, programs: !programsChecked),
                let data = try? JSONEncoder().encode(grant) else {
                permissionRequest = nil
                error = L10n.tr("Plugin access changed. Review access again.")
                return
            }
            EditorSystemSession.invalidate(definition.schema.id, project: projectURL)
            defaults.removeObject(forKey: systemKey(definition.schema.id) + ".suspended")
            defaults.set(data, forKey: systemKey(definition.schema.id))
        }
        permissionRequest = nil
        var approvals = defaults.dictionary(forKey: preferenceKey) as? [String: String] ?? [:]
        approvals[definition.schema.id] = approvalIdentity(definition)
        defaults.set(approvals, forKey: preferenceKey)
        if let network = definition.manifest?.network, let saved = try? JSONEncoder().encode(network) {
            defaults.set(saved, forKey: networkApprovalKey(definition.schema.id))
        }
        activateApproved(definition)
    }

    func cancelPermissionRequest(_ requestID: UUID) {
        guard let request = permissionRequest, request.id == requestID else {
            return
        }
        recordRevocation(request.definition)
        permissionRequest = nil
    }

    func reviewAvailableTools() {
        guard permissionRequest == nil, let id = reviewCandidateIDs.first else {
            return
        }
        enable(id)
    }

    var reviewCandidateIDs: [String] {
        let approvals = defaults.dictionary(forKey: preferenceKey) as? [String: String] ?? [:]
        return definitions.filter {
            unavailabilityReason($0) == nil && !isAuthorized($0) && approvals[$0.schema.id] != "denied:" + approvalIdentity($0)
        }.map(\.schema.id)
    }

    func isAuthorized(_ definition: EditorStudioToolDefinition) -> Bool {
        let id = definition.schema.id
        guard (defaults.dictionary(forKey: preferenceKey) as? [String: String])?[id] == approvalIdentity(definition) else {
            return false
        }
        if let manifest = definition.manifest?.system {
            guard let projectURL, !EditorSystemGrant.hasSignedPackage(id), let grant = systemGrant(id) else {
                return false
            }
            return grant.valid(for: manifest, project: projectURL, revision: pluginRevision(definition), programs: false)
        }
        guard let network = definition.manifest?.network else {
            return true
        }
        guard let data = defaults.data(forKey: networkApprovalKey(id)),
              let granted = try? JSONDecoder().decode(EditorStudioNetworkPolicy.self, from: data) else { return false }
        return granted.covers(network)
    }

    func unavailabilityReason(_ definition: EditorStudioToolDefinition) -> String? {
        if EditorSystemGrant.hasSignedPackage(definition.schema.id) {
            return L10n.tr(EditorSystemGrant.duplicate)
        }
        if definition.manifest?.view != nil {
            return L10n.tr("The Studio plugin manifest is invalid or unsupported.")
        }
        guard let platform = EditorStudioToolsPlatform.current, [1, 2, 3, 4, 5].contains(definition.schema.apiVersion),
              definition.schema.platforms.contains(platform), platform != .iPadOS || definition.manifest?.version == 2 else {
            return "This tool requires an unsupported Studio API or platform."
        }
        if let manifest = definition.manifest,
           !manifest.supports(apiVersion: definition.schema.apiVersion, permissions: Set(definition.schema.permissions.map(\.rawValue))) {
            return L10n.tr("The Studio plugin manifest is invalid or unsupported.")
        }
        if definition.manifest == nil && definition.schema.apiVersion >= 4 {
            return L10n.tr("The Studio plugin manifest is invalid or unsupported.")
        }
        let supported = AdaScriptToolRuntime.supportedPermissions(apiVersion: definition.schema.apiVersion)
        let unsupported = definition.schema.permissions.filter { !supported.contains($0) }
        return unsupported.isEmpty ? nil : "This version of Studio does not support the requested \(unsupported.map(\.rawValue).joined(separator: ", ")) access."
    }

    private func activateApproved(_ definition: EditorStudioToolDefinition) {
        guard isAuthorized(definition), let projectURL else {
            return
        }
        let id = definition.schema.id
        do {
            try install(definition, projectURL: projectURL, overrides: sourceOverrides())
            enabledIDs.insert(id)
            selectedPanelID = panels.first { $0.toolID == id }?.id
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func disable(_ id: String) {
        retire(id)
        if let definition = definitions.first(where: { $0.schema.id == id }) { recordRevocation(definition) }
        if permissionRequest?.definition.schema.id == id { permissionRequest = nil }
    }

    private func recordRevocation(_ definition: EditorStudioToolDefinition) {
        if let projectURL, definition.manifest?.system != nil {
            EditorSystemSession.invalidate(definition.schema.id, project: projectURL)
        }
        var approvals = defaults.dictionary(forKey: preferenceKey) as? [String: String] ?? [:]
        approvals[definition.schema.id] = "denied:" + approvalIdentity(definition)
        defaults.set(approvals, forKey: preferenceKey)
        defaults.removeObject(forKey: pluginAIKey(definition.schema.id))
        defaults.removeObject(forKey: networkApprovalKey(definition.schema.id))
        defaults.removeObject(forKey: systemKey(definition.schema.id))
        defaults.removeObject(forKey: systemKey(definition.schema.id) + ".suspended")
    }

    private func approvalIdentity(_ definition: EditorStudioToolDefinition) -> String {
        let schema = definition.schema
        let identity = "consent-v1|" + definition.directory.path + "/" + schema.sourcePath + "|" + String(schema.apiVersion) + "|"
            + schema.permissions.map(\.rawValue).sorted().joined(separator: ",") + "|"
            + schema.platforms.map(\.rawValue).sorted().joined(separator: ",")
        if definition.manifest == nil {
            return identity
        }
        return identity + "|" + pluginRevision(definition)
    }
}

extension EditorStudioToolHost {
    private func systemKey(_ id: String) -> String { preferenceKey + ".resources." + id }

    func accessSuspended(_ definition: EditorStudioToolDefinition) -> Bool {
        definition.manifest?.system != nil && (systemGrant(definition.schema.id) != nil || defaults.bool(forKey: systemKey(definition.schema.id) + ".suspended"))
            && !isAuthorized(definition)
    }

    func systemGrant(_ id: String) -> EditorSystemGrant? {
        guard let data = defaults.data(forKey: systemKey(id)) else {
            return nil
        }
        return try? JSONDecoder().decode(EditorSystemGrant.self, from: data)
    }

    private func systemSession(_ definition: EditorStudioToolDefinition, runtime: AdaScriptToolRuntime, project: URL) throws -> EditorSystemSession? {
        guard let manifest = definition.manifest?.system else {
            return nil
        }
        let id = definition.schema.id
        guard let grant = systemGrant(id), grant.valid(for: manifest, project: project, revision: pluginRevision(definition), programs: false) else {
            throw EditorStudioPluginManifest.Failure.unavailable
        }
        var access = EditorSystemAccess(
            manifest: manifest,
            grant: grant,
            project: project,
            package: definition.directory,
            pluginID: id,
            isCurrent: { [weak self, weak runtime] in
                guard let self, let runtime, self.runtimes[id] === runtime, self.enabledIDs.contains(id) else {
                    return false
                }
                return self.systemGrant(id)?.generation == grant.generation && !EditorSystemGrant.hasSignedPackage(id)
            },
            inUse: { [weak self] url in
                guard let editor = self?.editor else {
                    return true
                }
                return EditorSystemAccess.isOpen(url, owner: editor.workbench, project: project)
            }
        )
        let folder = definition.directory
        let revision = definition.manifestRevision
        access.verifySource = { [weak self] in
            guard let overrides = await self?.sourceOverrides() else {
                return false
            }
            return await EditorSystemGrant.matchesSource(project: project, folder: folder, revision: revision, overrides: overrides)
        }
        let session = EditorSystemSession(runtime: runtime, access: access)
        session.invalidated = { [weak self, weak runtime] in
            if let self, let runtime, self.runtimes[id] === runtime { self.retire(id) }
        }
        session.inputs = { [weak self] in try self?.panels.first { $0.toolID == id }?.inputs() ?? [:] }
        session.refresh = { [weak self] in
            for panel in self?.panels ?? [] where panel.toolID == id {
                for (key, value) in panel.runtime.values {
                    panel.session.context.set(key, to: EditorStudioToolPanel.uiValue(value))
                }
            }
        }
        session.failed = { [weak self] message in
            self?.disable(id)
            if let self { self.defaults.set(true, forKey: self.systemKey(id) + ".suspended") }
            self?.error = message
        }
        return session
    }

    func runService(_ definition: EditorStudioToolDefinition) {
        let id = definition.schema.id
        guard definition.manifest?.system?.kind == .service, let session = systems[id], !session.retired, session.access.isCurrent() else {
            return
        }
        do {
            _ = try session.runtime.perform("run", inputs: [:], scene: nil)
            session.drain()
        } catch { self.error = error.localizedDescription }
    }

    func chooseResource(_ slot: String, requestID: UUID) async {
        guard let request = permissionRequest, request.id == requestID, !request.checking, request.picking == nil,
              let manifest = request.definition.manifest?.system, manifest.selections.contains(slot) else {
            return
        }
        permissionRequest?.picking = slot
        let url: URL?
        if manifest.roots?.contains(where: { $0.id == slot && $0.kind == .folder }) == true {
            url = await EditorStudioPluginPicker.pickFolder(title: "Choose a folder for this plugin")
        } else if manifest.programs?.contains(where: { $0.id == slot }) == true {
            #if os(Windows)
            let types = ["exe"]
            #else
            let types: [String] = []
            #endif
            url = await EditorStudioPluginPicker.pick(title: "Choose a program for this plugin", extensions: types)
        } else {
            url = await EditorStudioPluginPicker.pick(title: "Choose a file for this plugin", extensions: [])
        }
        guard permissionRequest?.id == requestID else {
            return
        }
        permissionRequest?.picking = nil
        if let url { await bindResource(url, to: slot, requestID: requestID) }
    }

    func bindResource(_ url: URL, to slot: String, requestID: UUID) async {
        guard let request = permissionRequest, request.id == requestID, !request.checking, request.picking == nil,
              let manifest = request.definition.manifest?.system, manifest.selections.contains(slot) else {
            return
        }
        permissionRequest?.picking = slot
        let end = EditorStudioPluginPicker.openAccess(url)
        defer { end() }
        let selection = await Task.detached {
            try? EditorSystemGrant.selection(url, for: slot, in: manifest)
        }.value
        guard permissionRequest?.id == requestID else {
            return
        }
        permissionRequest?.picking = nil
        permissionRequest?.selections[slot] = selection
        permissionRequest?.selectionError = selection == nil ? L10n.tr("This selection is unavailable. Choose a different item.") : nil
    }
}

extension EditorStudioToolHost {
    func workbenchTitle(_ id: String) -> String {
        guard let title = pluginLibraries[id]?.controller.layout.title else {
            return definitions.first(where: { $0.schema.id == id })?.schema.name ?? id
        }
        return EditorLocalization.shared.language == .russian ? title.ru : title.en
    }

    func openPluginWorkbench(_ id: String) {
        guard pluginLibraries[id] != nil else {
            return
        }
        selectedPluginWorkbenchID = id
        showsPluginWorkbench = true
    }

    func installPlugin(_ archive: URL, generation: UUID) {
        guard let projectURL, projectGeneration == generation else {
            return
        }
        do {
            _ = try EditorStudioPluginInstaller.install(archive, in: projectURL) { id, publish in
                if let library = self.pluginLibraries[id] {
                    try library.access.commit(retiring: true, publish)
                } else {
                    try publish()
                }
            }
            reload()
        } catch { self.error = error.localizedDescription }
    }

    func uninstallPlugin(_ definition: EditorStudioToolDefinition) {
        guard let projectURL else {
            return
        }
        do {
            try EditorStudioPluginInstaller.uninstall(definition, in: projectURL)
            disable(definition.schema.id)
            reload()
        } catch {
            reload()
            self.error = error.localizedDescription
        }
    }

    func setPluginAI(_ id: String, allowed: Bool) {
        guard enabledIDs.contains(id), let definition = definitions.first(where: { $0.schema.id == id }),
              definition.manifest?.actions.isEmpty == false else { return }
        if allowed {
            guard pluginDefinitionIsCurrent(definition) else {
                return
            }
            defaults.set(pluginRevision(definition), forKey: pluginAIKey(id))
            pluginAIIDs.insert(id)
            if pluginGrants[id] == nil { pluginGrants[id] = UUID() }
        } else {
            pluginAIIDs.remove(id)
            pluginGrants[id] = nil
            defaults.removeObject(forKey: pluginAIKey(id))
        }
    }

    func pluginDefinitionIsCurrent(_ definition: EditorStudioToolDefinition) -> Bool {
        enabledIDs.contains(definition.schema.id) && currentRevision(definition)
    }

    private func currentRevision(_ definition: EditorStudioToolDefinition) -> Bool {
        guard let projectURL,
              let latest = try? EditorStudioToolDiscovery.discover(at: projectURL, overrides: sourceOverrides())
                .first(where: { $0.schema.id == definition.schema.id }) else { return false }
        return latest.signature == definition.signature
    }

    func pluginGrant(id: String) -> UUID? { pluginGrants[id] }

    var pluginAssetDestination: URL? { editor?.projectAssetsURL }

    func finishPluginAssetImport() throws {
        guard let editor, let projectURL else {
            return
        }
        try editor.ensureAssetResourcesInManifest(projectURL: projectURL)
        editor.refreshProjectFiles(logsRefresh: false)
        editor.refreshSourceControl()
    }

    private func networkApprovalKey(_ id: String) -> String { preferenceKey + ".network." + id }

    private func pluginAIKey(_ id: String) -> String { preferenceKey + ".ai." + id }

    /// Code, layout and manifest changes require consent again. Network rules are compared
    /// separately (`EditorStudioNetworkPolicy.covers`) so narrowing them keeps the grant.
    private func pluginRevision(_ definition: EditorStudioToolDefinition) -> String {
        var signature = definition.signature
        if definition.manifest?.network != nil {
            signature = Self.revisionWithoutNetworkRules(definition)
        }
        return SHA256.hash(data: Data(signature.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func revisionWithoutNetworkRules(_ definition: EditorStudioToolDefinition) -> String {
        let parts = definition.manifestRevision.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        var manifest = ""
        if let encoded = parts.first, let data = Data(base64Encoded: String(encoded)),
           var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if var network = object["network"] as? [String: Any] {
                // Rules are covered by the stored network grant; the provider stays part of the revision.
                network.removeValue(forKey: "rules")
                object["network"] = network
            }
            manifest = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])).map { $0.base64EncodedString() } ?? ""
        }
        let layout = parts.count > 1 ? String(parts[1]) : ""
        return manifest + "|" + layout + "\n" + definition.sources.map { $0.path + "\n" + $0.source }.joined(separator: "\n")
    }
}
