import Foundation

/// A live session owns the operation. Neither process output nor executable actions
/// belong in a persisted notification or an OS notification payload.
@MainActor
final class EditorProjectRecovery {
    enum Operation: Equatable {
        case prepare
        case build(SwiftPMCommandKind)
    }

    weak var owner: EditorViewModel?
    let projectURL: URL
    let operation: Operation
    let id: String
    let failure: EditorProjectFailure
    let option: EditorRecoveryOption?
    let log: String
    private(set) var options: EditorRecoveryOption.CommandOptions?

    init(owner: EditorViewModel, projectURL: URL, operation: Operation, id: String, step: EditorProjectFailure.Step, result: EditorProcessResult) {
        self.owner = owner
        self.projectURL = projectURL.standardizedFileURL
        self.operation = operation
        self.id = id
        failure = EditorProjectFailure(step: step, result: result)
        option = failure.remedy
        log = result.combinedOutput
    }

    func belongs(to model: EditorViewModel) -> Bool {
        owner === model && model.projectURL?.standardizedFileURL == projectURL
            && EditorNotificationCenter.shared.recoveries[id] === self
    }

    func retry(in model: EditorViewModel) {
        guard belongs(to: model), let option, model.workspaceTask == nil, model.retryingFailure == nil else {
            return
        }
        guard FileManager.default.fileExists(atPath: projectURL.path), failure.remedy == option,
              let settings = try? ProjectSystem.loadProject(at: projectURL), settings.build.system != .adaScript else {
            model.appendOutput(L10n.tr("Project or tools changed. Reopen the project and check the build settings."))
            model.selectOutputTab("Build")
            model.showBottomPanel = true
            EditorNotificationCenter.shared.resolveRecovery(id)
            return
        }
        switch option {
        case .bypassCache:
            options = .bypassCache
            launch(in: model)
        case .visualCpp:
            model.retryingFailure = self
            model.workspaceTask = Task { [weak model] in
                let environment = await EditorRecoveryOption.visualCppOptions()
                guard !Task.isCancelled, let model, model.retryingFailure === self else {
                    return
                }
                model.workspaceTask = nil
                model.retryingFailure = nil
                guard belongs(to: model), let environment else {
                    model.appendOutput(L10n.tr("Could not activate MSVC 14.44. Check the Windows SDK installation."))
                    model.selectOutputTab("Build")
                    model.showBottomPanel = true
                    return
                }
                options = environment
                launch(in: model)
            }
        }
    }

    private func launch(in model: EditorViewModel) {
        switch operation {
        case .prepare:
            model.bootstrapWorkspaceIfNeeded(force: true, retry: self)
        case .build(let kind):
            guard case .build(let target, _) = kind else {
                return
            }
            model.executeWorkspaceCommand(kind, statusTitle: target.map { "Build \($0)" } ?? "Build", retry: self)
        }
    }

    func draft(in model: EditorViewModel) {
        guard belongs(to: model), model.retryingFailure == nil else {
            return
        }
        let typed = model.agent.prompt
        if !typed.contains(failure.request) {
            model.agent.prompt = typed.isEmpty ? failure.request : typed + "\n\n" + failure.request
        }
        model.showsNotifications = false
        model.presentAgentForAnnotation()
        EditorNotificationCenter.shared.dismiss(id)
        Task { @MainActor [weak model] in
            await Task.yield()
            model?.agent.focusCompletionPrompt()
        }
    }

    func showLog(in model: EditorViewModel) {
        guard belongs(to: model) else {
            return
        }
        model.showsNotifications = false
        model.selectOutputTab("Build")
        model.showBottomPanel = true
        let text = log.isEmpty ? failure.advice(hasToolset: option == .visualCpp) : log
        model.recoveryLog = text.components(separatedBy: .newlines).flatMap { line -> [EditorWorkspaceLogLine] in
            var tail = line[...]
            var lines: [EditorWorkspaceLogLine] = []
            repeat {
                let chunk = tail.prefix(EditorWorkspaceLogLine.maximumTextLength)
                lines.append(.init(text: String(chunk)))
                tail = tail.dropFirst(chunk.count)
            } while !tail.isEmpty
            return lines
        }
        EditorNotificationCenter.shared.dismiss(id)
    }
}

extension EditorViewModel {
    func beginRecoveryAttempt(_ operation: EditorProjectRecovery.Operation, retry: EditorProjectRecovery?) {
        recoveryLog = nil
        let center = EditorNotificationCenter.shared
        for (id, previous) in center.recoveries where previous.owner === self && previous.operation == operation && previous !== retry {
            center.resolveRecovery(id)
        }
        retryingFailure = retry
    }

    func endRecoveryAttempt() {
        if let retryingFailure {
            EditorNotificationCenter.shared.resolveRecovery(retryingFailure.id)
            self.retryingFailure = nil
        }
    }

    func publishRecovery(
        operation: EditorProjectRecovery.Operation,
        projectURL: URL,
        step: EditorProjectFailure.Step,
        result: EditorProcessResult,
        activityID: String? = nil
    ) {
        let center = EditorNotificationCenter.shared
        let id = retryingFailure?.id ?? activityID.map { "\($0):result" } ?? UUID().uuidString
        retryingFailure = nil
        let recovery = EditorProjectRecovery(owner: self, projectURL: projectURL, operation: operation, id: id, step: step, result: result)
        center.recoveries[id] = recovery
        let message = recovery.failure.advice(hasToolset: recovery.option == .visualCpp)
        let event = EditorNotification(
            id: id,
            source: activityID == nil ? .project : .build,
            importance: .error,
            title: recovery.failure.title,
            detail: message,
            projectName: project?.name,
            operationID: activityID,
            actions: [.init(title: "Open build", destination: .build, projectID: project?.id)],
            requestsSystemDelivery: activityID != nil
        )
        if let activityID {
            center.activities.finish(activityID, state: .failed, detail: message, resultEvent: event)
            notificationWorkspaceRunID = nil
        } else {
            center.post(event)
        }
    }
}
