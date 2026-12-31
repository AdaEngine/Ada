import Foundation

struct EditorAgentWorkflowTurn: Sendable {
    let recordID: String
    let prompt: String
    let mode: EditorAgentChatMode
    let record: EditorAgentWorkflowRecord

    var modelPrompt: String {
        guard mode == .plan else {
            return prompt
        }
        return "Review the current project and propose a revised plan for \(record.proposal.title). Wait for approval. " + prompt
    }

    @MainActor var summary: String {
        let action = mode == .plan ? L10n.tr("Edit plan") : L10n.tr("Run plan")
        let note = mode == .plan && !prompt.isEmpty ? "\n" + prompt : ""
        return action + " · " + record.proposal.title + note
    }
}
enum EditorAgentManualPlay {
    @MainActor
    final class Receipt {
        let id = UUID().uuidString
        var hasStarted = false
    }

    @TaskLocal static var launch: Receipt?

    @MainActor
    static func started() -> String {
        if let launch {
            launch.hasStarted = true
            return launch.id
        }
        return UUID().uuidString
    }
}

enum EditorAgentWorkflowAction {
    case runPlan
    case editPlan(String)
    case dismiss
    case deferPlaytest
    case manualPlay
    case manualResult(Int, EditorAgentWorkflowRecord.ManualResult)
    case saveFeedback
    case runScenario
    case search(Int, String)
    case select(Int, UUID, Bool)
    case primary(Int, UUID)
    case note(Int, UUID, String)
    case skipRole(Int)
    case importSelection
    case undoImport
    case cancel
}
@MainActor
struct EditorAgentWorkflowHost {
    let project: URL
    let sessionID: String
    let agentIdentity: String?
    let current: (String) -> EditorAgentWorkflowRecord?
    let replace: (EditorAgentWorkflowRecord) -> Void
    let isAvailable: () -> Bool
    let send: (EditorAgentWorkflowRecord, String, EditorAgentChatMode) -> Void
    var play: () throws -> Void = { throw EditorAgentWorkflowActions.Failure.stale }
    var preparePlay: (@MainActor (String) async throws -> Void)?
    var currentPlayIdentity: () -> String? = { nil }
    var runScenario: ((EditorAgentWorkflowProposal.Scenario) async throws -> [EditorAgentWorkflowRecord.AssertionResult])?
    var onImport: ([String]) -> Void = { _ in }

    func owned(_ id: String) -> EditorAgentWorkflowRecord? {
        guard let record = current(id), record.belongs(to: project, session: sessionID, agent: agentIdentity) else {
            return nil
        }
        return record
    }
}
@MainActor
final class EditorAgentWorkflowActions {
    private struct Operation {
        let id: UUID
        let task: Task<Void, Never>
    }

    private var operations: [String: Operation] = [:]
    private var launchedPlay: [String: EditorAgentManualPlay.Receipt] = [:]
    private let store = EditorAgentWorkflowAssets()

    func ownsPlay(_ recordID: String, identity: String) -> Bool {
        guard let receipt = launchedPlay[recordID] else {
            return false
        }
        return receipt.hasStarted && receipt.id == identity
    }

    private func cancel(_ id: String, host: EditorAgentWorkflowHost) {
        if host.owned(id) != nil { operations[id]?.task.cancel() }
    }

    func perform(_ action: EditorAgentWorkflowAction, id: String, host: EditorAgentWorkflowHost) {
        if case .cancel = action {
            cancel(id, host: host)
            return
        }
        guard host.isAvailable(), operations[id] == nil, var record = host.owned(id) else {
            return
        }
        guard record.status != .dismissed else {
            return
        }
        record.error = nil

        switch action {
        case .runPlan:
            guard record.proposal.kind == .goal, [.pending, .blocked, .interrupted].contains(record.status) else {
                return
            }
            guard record.matchesSavedProject(host.project) else {
                return reportStale(record, host: host)
            }
            let prompt = record.planPrompt(retry: record.status != .pending)
            record.status = .running
            host.replace(record)
            host.send(record, prompt, .build)
        case .editPlan(let note):
            guard record.proposal.kind == .goal, record.status != .running, note.utf8.count <= 800 else {
                return
            }
            host.send(record, note, .plan)
        case .dismiss:
            guard record.status != .running else {
                return
            }
            record.status = .dismissed
            host.replace(record)
        case .deferPlaytest:
            guard record.proposal.kind == .playtest,
                [.pending, .interrupted].contains(record.status) || record.manualPlayActive == true
            else {
                return
            }
            record.status = .deferred
            record.manualPlayActive = false
            host.replace(record)
        case .manualPlay:
            guard record.proposal.kind == .playtest, [.pending, .deferred, .interrupted].contains(record.status) else {
                return
            }
            guard record.matchesSavedProject(host.project) else {
                return reportStale(record, host: host)
            }
            if let prepare = host.preparePlay, host.currentPlayIdentity() == nil {
                let pending = record
                performAsync(pending, host: host) { [weak self] _ in
                    guard host.isAvailable(), host.owned(id)?.revision == pending.revision, pending.matchesSavedProject(host.project) else {
                        throw Failure.stale
                    }
                    let receipt = EditorAgentManualPlay.Receipt()
                    try await EditorAgentManualPlay.$launch.withValue(receipt) { try await prepare(id) }
                    guard host.isAvailable(), var active = host.owned(id), active.status == .running,
                        active.revision == pending.revision, pending.matchesSavedProject(host.project)
                    else { throw Failure.stale }
                    guard receipt.hasStarted, host.currentPlayIdentity() == receipt.id else { throw Failure.restartPlay }
                    self?.launchedPlay[id] = receipt
                    active.status = .running
                    active.manualPlayActive = true
                    return active
                }
                return
            }
            do {
                if let active = host.currentPlayIdentity() {
                    guard launchedPlay[id]?.id == active else {
                        throw Failure.restartPlay
                    }
                } else {
                    let receipt = EditorAgentManualPlay.Receipt()
                    try EditorAgentManualPlay.$launch.withValue(receipt) { try host.play() }
                    launchedPlay[id] = receipt
                }
                record.status = .running
                record.manualPlayActive = true
                host.replace(record)
            } catch {
                record.error = error.localizedDescription
                host.replace(record)
            }
        case let .manualResult(index, result):
            guard record.proposal.kind == .playtest, record.status == .running,
                record.manualPlayActive == true, record.proposal.steps?.indices.contains(index) == true
            else {
                return
            }
            if let current = host.currentPlayIdentity(), !ownsPlay(id, identity: current) {
                return
            }
            record.manualResults[index] = result
            host.replace(record)
        case .saveFeedback:
            guard record.proposal.kind == .playtest, record.status == .running, record.manualPlayActive == true else {
                return
            }
            guard record.matchesSavedProject(host.project) else {
                return reportStale(record, host: host)
            }
            guard let receipt = launchedPlay[id], receipt.hasStarted else {
                record.error = Failure.playNotStarted.localizedDescription
                host.replace(record)
                return
            }
            if let current = host.currentPlayIdentity(), current != receipt.id {
                record.error = Failure.restartPlay.localizedDescription
                host.replace(record)
                return
            }
            record.status = .completed
            record.manualPlayActive = false
            launchedPlay[id] = nil
            host.replace(record)
        case .runScenario:
            guard record.proposal.kind == .playtest, [.pending, .deferred, .interrupted].contains(record.status),
                let scenario = record.proposal.scenario,
                let run = host.runScenario, record.matchesSavedProject(host.project)
            else {
                return reportStale(record, host: host)
            }
            performAsync(record, host: host) { [record] _ in
                let results = try await run(scenario)
                try Task.checkCancellation()
                guard record.matchesSavedProject(host.project) else { throw Failure.stale }
                var finished = record
                finished.assertionResults = results
                finished.status = .completed
                return finished
            }
        case let .search(index, query):
            let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard record.assetGroups.indices.contains(index), !search.isEmpty, search.utf8.count <= 180,
                record.status != .completed
            else {
                return
            }
            record.assetGroups[index].query = search
            record.assetGroups[index].error = nil
            record.assetGroups[index].skipped = false
            let previous = record.assetGroups[index].assets ?? []
            performAsync(record, host: host) { [store, record] _ in
                var finished = record
                finished.assetGroups[index].assets = try await store.search(search, previous: previous)
                try Task.checkCancellation()
                finished.status = .pending
                return finished
            }
        case let .select(group, id, selected):
            editAsset(&record, group: group, id: id, host: host) { asset in asset.selected = selected }
        case let .note(group, id, note):
            guard note.utf8.count <= 360 else {
                return
            }
            editAsset(&record, group: group, id: id, host: host) { asset in asset.note = note }
        case let .primary(group, id):
            guard record.status != .completed, record.assetGroups.indices.contains(group),
                record.assetGroups[group].assets?.contains(where: { $0.id == id && $0.selected }) == true
            else {
                return
            }
            record.assetGroups[group].primary = id
            host.replace(record)
        case .skipRole(let group):
            guard record.status != .completed, record.assetGroups.indices.contains(group) else {
                return
            }
            record.assetGroups[group].skipped.toggle()
            host.replace(record)
        case .importSelection:
            guard record.proposal.kind == .assets, record.status != .completed, record.canImportSelection,
                record.matchesSavedProject(host.project)
            else {
                return reportStale(record, host: host)
            }
            let ready = record
            performAsync(ready, host: host) { [store, weak self] operationID in
                let staging = try await store.stage(ready) { [weak self] title, bytes, total in
                    Task { @MainActor in
                        guard self?.operations[id]?.id == operationID, var current = host.owned(id) else {
                            return
                        }
                        current.activeAsset = title
                        current.receivedBytes = bytes
                        current.totalBytes = total
                        host.replace(current)
                    }
                }
                defer { staging.discard() }
                try Task.checkCancellation()
                guard host.owned(id) != nil, host.isAvailable(), ready.matchesSavedProject(host.project) else { throw Failure.stale }
                var finished = ready
                let receipt = try staging.commit()
                finished.importedFolder = receipt.folder
                finished.importedPaths = receipt.paths
                finished.importReceipt = ready.receipt(for: receipt.paths, in: receipt.folder)
                finished.revision = EditorAgentWorkflowRecord.savedRevision(host.project)
                finished.status = .completed
                host.onImport(finished.importedPaths)
                return finished
            }
        case .undoImport:
            guard record.proposal.kind == .assets, record.status == .completed, record.importedFolder != nil else {
                return
            }
            do {
                try EditorAgentWorkflowAssets.undo(record, in: host.project)
                let removed = record.importedPaths
                record.importedPaths = []
                record.importedFolder = nil
                record.importReceipt = nil
                record.revision = EditorAgentWorkflowRecord.savedRevision(host.project)
                record.status = .pending
                host.replace(record)
                host.onImport(removed)
            } catch {
                record.error = error.localizedDescription
                host.replace(record)
            }
        case .cancel:
            break
        }
    }

    private func editAsset(
        _ record: inout EditorAgentWorkflowRecord,
        group: Int,
        id: UUID,
        host: EditorAgentWorkflowHost,
        change: (inout EditorAgentWorkflowRecord.Asset) -> Void
    ) {
        guard record.status != .completed, record.assetGroups.indices.contains(group),
            var assets = record.assetGroups[group].assets, let index = assets.firstIndex(where: { $0.id == id })
        else {
            return
        }
        change(&assets[index])
        record.assetGroups[group].assets = assets
        if !assets[index].selected && record.assetGroups[group].primary == id { record.assetGroups[group].primary = nil }
        host.replace(record)
    }

    private func performAsync(
        _ record: EditorAgentWorkflowRecord,
        host: EditorAgentWorkflowHost,
        work: @escaping @MainActor (UUID) async throws -> EditorAgentWorkflowRecord
    ) {
        var running = record
        running.status = .running
        host.replace(running)
        let id = record.id
        let token = UUID()
        let task = Task { @MainActor [weak self] in
            defer { self?.operations[id] = nil }
            do {
                let updated = try await work(token)
                if host.owned(id) != nil { host.replace(updated) }
            } catch {
                guard var current = host.owned(id) else {
                    return
                }
                current.status = .interrupted
                current.activeAsset = nil
                current.receivedBytes = nil
                current.totalBytes = nil
                current.error = error is CancellationError ? nil : error.localizedDescription
                host.replace(current)
            }
        }
        operations[id] = Operation(id: token, task: task)
    }

    private func reportStale(_ record: EditorAgentWorkflowRecord, host: EditorAgentWorkflowHost) {
        var updated = record
        updated.error = Failure.stale.localizedDescription
        host.replace(updated)
    }

    enum Failure: LocalizedError {
        case stale
        case restartPlay
        case playNotStarted

        var errorDescription: String? {
            switch self {
            case .stale: "The saved project changed. Ask Ada for an updated card."
            case .restartPlay: "Stop the current Play session before starting this checklist."
            case .playNotStarted: "This playtest has yet to start. Open Play before recording feedback."
            }
        }
    }
}
@MainActor
struct EditorAgentWorkflowPresentation {
    let compact: Bool
    let isEnabled: Bool
    let canRunScenario: Bool
    var latestGoalID: String?
    let perform: (String, EditorAgentWorkflowAction) -> Void

    func forTranscript(_ transcript: EditorAgentTranscriptState) -> Self {
        var result = self
        result.latestGoalID = transcript.latestGoalID
        return result
    }

    func supersedes(_ record: EditorAgentWorkflowRecord) -> Bool {
        guard let latestGoalID, record.proposal.kind == .goal, record.id != latestGoalID else {
            return false
        }
        return [.pending, .blocked, .interrupted].contains(record.status)
    }
}
