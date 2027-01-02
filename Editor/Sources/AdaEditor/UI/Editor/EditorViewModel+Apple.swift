#if os(macOS) && canImport(GravityAOT)
import Foundation

extension EditorViewModel {
    var supportsAppleDestinations: Bool {
        EditorDistribution.current == .standalone && projectBuildSystem?.isAdaScript == true
    }

    var usesAppleBuild: Bool {
        // An immersive workspace builds for its own in-process launcher.
        nativeAdaScriptLauncher == nil && supportsAppleDestinations
            && (selectedRunDestination == .visionOS || selectedRunDestination == .iPadOS)
    }

    func restoreAppleDestination(_ projectSettings: AdaProject) {
        guard supportsAppleDestinations, let project else {
            return
        }
        appleDestinations.restore(project: project.path, configuration: projectSettings.activeBuildTargetID)
        if let restored = appleDestinations.selected {
            selectedRunDestination = restored.platform.editor
        }
    }

    func selectAppleDestination(_ target: EditorAppleDestination) {
        guard canChangeBuildTarget, target.available else {
            return
        }
        appleDestinations.choose(target)
        selectedRunDestination = target.platform.editor
        if target.buildOnly { appendOutput(L10n.tr("Build only. Choose a device or simulator to play.")) }
    }

    func runAppleBuild(launch: Bool) {
        guard workspaceTask == nil, !isProjectRunning, let projectURL else {
            return
        }
        guard let target = appleDestinations.selected, target.platform.editor == selectedRunDestination,
              target.available, !launch || !target.buildOnly else {
            appendOutput(L10n.tr("Choose an available device or simulator to play."))
            return
        }
        guard workbench.saveAllDocuments() else {
            appendOutput(L10n.tr("Save project documents before building."))
            return
        }
        let title = L10n.tr("Building") + " · " + target.title
        let activity = beginWorkspaceActivity(title: title, source: .build)
        appleBuildActive = true
        workspaceStatus = .running(title)
        buildActivity = EditorBuildActivity(title: title)
        footer.setWorkspaceFooterTitle(title)
        workspaceTask = Task { [weak self] in
            guard let self else {
                return
            }
            defer {
                appleBuildActive = false
                workspaceTask = nil
                footer.setWorkspaceFooterTitle(workspaceStatus.title)
            }
            do {
                let settings = try ProjectSystem.loadProject(at: projectURL)
                guard let engine = EditorEngineSource.locate() else {
                    throw EditorPreviewBuildFailure(message: L10n.tr("Reinstall standalone Studio with its build SDK."))
                }
                let env = EditorBuildExportConfiguration.load().environment(for: target.platform.buildPlatform)
                let tools = EditorAppleTools(runner: EditorProcessRunner(), environment: env)
                let build = EditorAppleBuild(tools: tools, target: target, root: projectURL, project: settings, engine: engine)
                appendOutput(title)
                let url = try await build.build()
                appendOutput(url.path)
                buildActivity?.finish(succeeded: true)
                if launch {
                    let message = L10n.tr("Installing") + " · " + target.title
                    appendOutput(message)
                    workspaceStatus = .running(message)
                    footer.setWorkspaceFooterTitle(message)
                    try await tools.deploy(target, app: url, bundleID: build.bundleID, arguments: settings.run.arguments) { [weak self] in
                        await self?.appleGameStarted(target)
                    }
                } else {
                    _ = EditorPlatformFileActions.reveal(url)
                }
                workspaceStatus = .ready
                finishWorkspaceActivity(activity, succeeded: true)
            } catch is CancellationError {
                workspaceStatus = .cancelled
                buildActivity?.finish(succeeded: false)
                finishWorkspaceActivity(activity, succeeded: false, detail: L10n.tr("Cancelled"))
            } catch {
                let message = error.localizedDescription
                workspaceStatus = .failed(message)
                appendOutput(message)
                buildActivity?.finish(succeeded: false)
                finishWorkspaceActivity(activity, succeeded: false, detail: message)
            }
        }
    }

    private func appleGameStarted(_ target: EditorAppleDestination) {
        let title = L10n.tr("Running") + " · " + target.title
        workspaceStatus = .running(title)
        footer.setWorkspaceFooterTitle(title)
        appendOutput(title)
    }
}
#endif
