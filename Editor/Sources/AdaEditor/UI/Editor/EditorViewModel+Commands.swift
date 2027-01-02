#if canImport(StudioProjectPreview)
import StudioProjectPreview
#endif
@_spi(AdaEngine) import AdaEngine
import AdaPackageManifestTool
import Foundation
import Observation

extension EditorViewModel {
    func startEditorSessionIfNeeded() {
        guard !didStartEditorSession else {
            return
        }

        RuntimeLogStore.shared.setEnabled(true)
        didStartEditorSession = true
        startStudioTools()
        #if os(macOS) && canImport(GravityAOT)
        if usesAppleBuild { appleDestinations.refresh() }
        #endif
        if selectedRunDestination == .android { refreshAndroidTargets() }
        bootstrapWorkspaceIfNeeded()
        refreshSourceControl()
    }

    func bootstrapWorkspaceIfNeeded(force: Bool = false, retry: EditorProjectRecovery? = nil) {
        guard workspaceTask == nil, let projectURL else {
            return
        }
        guard force || workspaceStatus == .idle || packageModel == nil else {
            return
        }

        if let settings = try? ProjectSystem.loadProject(at: projectURL, fileManager: fileManager) {
            buildTargets.refresh(settings)
            if settings.build.system == .adaScript {
                buildAdaScriptProject(settings, at: projectURL, statusTitle: "Prepare AdaScript Workspace")
                return
            }
            #if os(iOS)
                do {
                    try ProjectSystem.validateRunCompatibility(
                        of: settings,
                        at: projectURL,
                        destination: .iPadOS,
                        fileManager: fileManager
                    )
                } catch {
                    workspaceStatus = .failed(error.message)
                    footer.setWorkspaceFooterTitle(workspaceStatus.title)
                    appendOutput(error.message)
                    return
                }
            #endif
        }

        guard EditorDistribution.current.supportsSwiftProjects else {
            projectSidebar.swiftTargetsFailed = true
            workspaceStatus = .failed(EditorDistributionError.swiftProjectsMessage)
            footer.setWorkspaceFooterTitle(workspaceStatus.title)
            appendOutput(EditorDistributionError.swiftProjectsMessage)
            return
        }

        beginRecoveryAttempt(.prepare, retry: retry)
        preparingWorkspace = true
        workspaceStatus = .resolving
        projectSidebar.swiftTargetsFailed = false
        buildActivity = EditorBuildActivity(title: "Prepare Workspace")
        footer.setWorkspaceFooterTitle("Workspace: Preparing")
        lastLoggedWorkspaceProgressPhase = nil
        appendOutput("Loading \(ProjectSystem.metadataFileName) and resolving SwiftPM dependencies...")

        workspaceTask = Task { [weak self] in
            guard let self else {
                return
            }
            await self.workspaceService.setDiagnosticsHandler { [weak self] uri, diagnostics in
                await MainActor.run {
                    self?.receiveSourceDiagnostics(diagnostics, uri: uri)
                }
            }
            let result = await EditorRecoveryOption.$current.withValue(retry?.options) {
                await self.workspaceService.bootstrap(projectURL: projectURL) { progress in
                    await MainActor.run {
                        guard !Task.isCancelled, self.preparingWorkspace else {
                            return
                        }
                        self.handleWorkspaceProgress(progress)
                    }
                }
            }
            await MainActor.run {
                guard !Task.isCancelled, self.preparingWorkspace, self.projectURL == projectURL else {
                    return
                }
                defer { self.preparingWorkspace = false }
                self.packageModel = result.packageModel
                self.projectSidebar.swiftTargetsFailed = result.packageModel == nil
                self.replaceBuildDiagnostics(with: result.diagnostics)
                self.showProblemsIfNeeded()
                if let (step, failed) = result.failedStep {
                    self.reportingBootstrapFailure = true
                    self.workspaceStatus = .failed(failed.combinedOutput)
                    self.reportingBootstrapFailure = false
                    #if os(macOS) || os(Windows) || os(Linux)
                    self.publishRecovery(operation: .prepare, projectURL: projectURL, step: step, result: failed)
                    #else
                    self.reportProjectError(failed.combinedOutput)
                    #endif
                } else {
                    self.endRecoveryAttempt()
                    self.workspaceStatus = .ready
                }
                self.footer.setWorkspaceFooterTitle(self.workspaceStatus.title)
                if self.packageModel != nil, self.selectedRunProduct.map({ self.runProducts.contains($0) }) != true {
                    let savedProduct = self.buildTargets.targets.first { $0.id == self.buildTargets.activeID }?.product
                    self.selectedRunProduct = savedProduct.flatMap { self.runProducts.contains($0) ? $0 : nil } ?? self.soleRunProduct
                }
                self.appendOutput(result.resolveResult)
                self.appendOutput(result.describeResult)
                if let indexBuildResult = result.indexBuildResult {
                    self.appendOutput(indexBuildResult)
                }
                self.buildActivity?.finish(succeeded: result.succeeded)
                self.workspaceTask = nil
                self.refreshOtherReferenceDocuments()
                self.refreshPreviewForActiveDocument()
            }
        }
    }

    func refreshSourceControl() {
        guard EditorDistribution.current.supportsSwiftProjects else {
            return
        }
        guard !sourceControl.isRunning else {
            return
        }
        sourceControl.refreshTask?.cancel()
        let generation = UUID()
        sourceControl.refreshGeneration = generation
        guard let projectURL else {
            sourceControl.snapshot = .empty
            sourceControl.statusMessage = "No project is open."
            footer.setSourceControlFooterTitle(nil)
            updateOpenGitReviews()
            return
        }
        sourceControl.isRefreshing = true
        sourceControl.statusMessage = "Refreshing source control…"
        sourceControl.refreshTask = Task { [weak self, sourceControlService] in
            let result = await sourceControlService.snapshot(projectURL: projectURL)
            guard let self, self.projectURL == projectURL, self.sourceControl.refreshGeneration == generation, !Task.isCancelled else {
                return
            }
            self.sourceControl.snapshot = result.snapshot
            self.sourceControl.statusMessage = self.sourceControlStatusMessage(for: result)
            self.sourceControl.isRefreshing = false
            self.footer.setSourceControlFooterTitle(result.snapshot.footerTitle)
            if !result.succeeded {
                self.appendOutput(result.statusResult)
            }
            self.updateOpenGitReviews()
        }
    }

    func stageSourceControlFile(_ path: String) {
        executeSourceControlCommand(.stage(paths: [path]), statusTitle: "Stage \(path)")
    }

    func stageAllSourceControlFiles() {
        executeSourceControlCommand(.stage(paths: []), statusTitle: "Stage All")
    }

    func unstageSourceControlFile(_ path: String) {
        executeSourceControlCommand(.unstage(paths: [path]), statusTitle: "Unstage \(path)")
    }

    func unstageAllSourceControlFiles() {
        executeSourceControlCommand(.unstage(paths: []), statusTitle: "Unstage All")
    }

    func stashSourceControlChanges() {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        executeSourceControlCommand(.stash(message: "AdaEditor stash \(timestamp)"), statusTitle: "Stash")
    }

    func commitSourceControlChanges() {
        let message = sourceControl.trimmedCommitMessage
        guard !message.isEmpty else {
            sourceControl.statusMessage = "Enter a commit message."
            return
        }

        guard !sourceControl.snapshot.stagedFiles.isEmpty else {
            sourceControl.statusMessage = "Stage files before committing."
            return
        }

        executeSourceControlCommand(.commit(message: message), statusTitle: "Commit", clearsCommitMessage: true)
    }

    func pullSourceControlChanges() {
        executeSourceControlCommand(.pull, statusTitle: "Pull")
    }

    func pushSourceControlChanges() {
        executeSourceControlCommand(.push, statusTitle: "Push")
    }

    func checkoutSourceControlBranch(_ branch: GitBranch) {
        guard !branch.isCurrent else {
            return
        }

        executeSourceControlCommand(.checkout(branch: branch.name), statusTitle: "Checkout \(branch.name)")
    }

    func createSourceControlBranch() {
        let branchName = sourceControl.trimmedNewBranchName
        guard !branchName.isEmpty else {
            sourceControl.statusMessage = "Enter a branch name."
            return
        }

        executeSourceControlCommand(.createBranch(name: branchName), statusTitle: "Create Branch \(branchName)", clearsNewBranchName: true)
    }

    func createSourceControlRepository() {
        executeSourceControlCommand(.initializeRepository, statusTitle: sourceControl.provider.initializationTitle)
    }

    func buildAll() {
        guard saveDocumentsForNativeRun() else {
            return
        }
        if let projectURL,
            let settings = try? ProjectSystem.loadProject(at: projectURL, fileManager: fileManager),
            settings.build.system == .adaScript {
            #if os(macOS) && canImport(GravityAOT)
            if usesAppleBuild {
                runAppleBuild(launch: false)
                return
            }
            #endif
            buildAdaScriptProject(settings, at: projectURL, statusTitle: "Build AdaScript Project")
            return
        }
        executeWorkspaceCommand(.build(target: nil, buildTests: true), statusTitle: "Build")
    }

    func buildTarget(_ target: String) {
        guard saveDocumentsForNativeRun() else {
            return
        }
        if let projectURL,
            let settings = try? ProjectSystem.loadProject(at: projectURL, fileManager: fileManager),
            settings.build.system == .adaScript {
            buildAdaScriptProject(settings, at: projectURL, statusTitle: "Build AdaScript Project")
            return
        }
        executeWorkspaceCommand(.build(target: target, buildTests: false), statusTitle: "Build \(target)")
    }

    func saveDocumentsForNativeRun() -> Bool {
        guard workbench.activeSceneDocument?.previewOwner == nil else {
            return false
        }
        var requiresSave = nativeAdaScriptLauncher != nil
        #if canImport(StudioProjectPreview)
        if let projectURL, ProjectViewport.supports(projectURL) { requiresSave = true }
        #endif
        guard requiresSave else {
            return true
        }
        guard workbench.saveAllDocuments() else {
            let message = "Build/Run blocked: unable to save project documents."
            workspaceStatus = .failed(message)
            footer.setWorkspaceFooterTitle(workspaceStatus.title)
            appendOutput(message)
            return false
        }
        return true
    }

    func runSelectedTarget() {
        let canRepeatAdaPlayerRun = selectedRunDestination == .player && isAdaPlayerActive
        guard workspaceTask == nil, !isAdaPlayerBusy, !isProjectRunning || canRepeatAdaPlayerRun else {
            appendOutput("Stop the running game before launching again.")
            return
        }
        guard !movieMaker.isBusy else {
            return
        }
        guard saveDocumentsForNativeRun() else {
            return
        }
        guard !debugger.isActive else {
            return
        }
        if workbench.activeDocument?.isDirty == true {
            guard saveActiveDocumentIfNeeded() else {
                let detail = workbench.activeDocumentSaveFailureDescription ?? "the active document could not be saved"
                workspaceStatus = .failed("Run blocked: \(detail)")
                footer.setWorkspaceFooterTitle(workspaceStatus.title)
                appendOutput("Run blocked: \(detail)")
                return
            }
        }
        #if os(macOS) && canImport(GravityAOT)
        if usesAppleBuild {
            runAppleBuild(launch: true)
            return
        }
        #endif
        if selectedRunDestination == .player {
            runOnAdaPlayer()
            return
        }
        let projectSettings = projectURL.flatMap {
            try? ProjectSystem.loadProject(at: $0, fileManager: fileManager)
        }
        let product =
            projectSettings?.build.system == .swiftpm
            ? resolvedRunProduct
            : (selectedRunProduct ?? runProducts.first)
        let destination = selectedRunDestination.adaProjectDestination
        if let projectURL,
            let settings = projectSettings,
            settings.build.system == .adaScript,
            (selectedRunDestination == EditorRunDestination.local || selectedRunDestination == .visionOS
                || selectedRunDestination == .macOS || selectedRunDestination == .windows || selectedRunDestination == .linux) {
            let projectName = settings.project.displayName ?? settings.project.name ?? project?.name ?? "AdaScript Project"
            #if os(macOS) || os(Windows) || os(Linux)
                #if os(Linux)
                let needsDedicatedPlayer = (try? EditorNativeExtensions.hasEnabled(in: projectURL)) != false
                #else
                let needsDedicatedPlayer = true
                #endif
                buildingWindowPlayer = destination == WindowPlaySession.destination && needsDedicatedPlayer
                reloadAfterPlayerBuild = false
            #endif
            buildAdaScriptProject(
                settings,
                at: projectURL,
                statusTitle: "Build AdaScript Project"
            ) { [weak self] artifact in
                #if os(macOS) || os(Windows) || os(Linux)
                    if destination == WindowPlaySession.destination, needsDedicatedPlayer, let self {
                        do {
                            let player = try WindowPlaySession(editor: self, project: projectURL)
                            player.reloadWhenReady = self.reloadAfterPlayerBuild
                            self.gameWindowPlayRunID = EditorAgentManualPlay.started()
                            self.windowPlayer = player
                            self.inspectorSidebar.isInspectingPlayMode = true
                            self.inspectorSidebar.runtimeSelection = nil
                            self.workspaceStatus = .running("Run \(projectName)")
                            self.footer.setWorkspaceFooterTitle(self.workspaceStatus.title)
                            self.appendOutput("Starting \(projectName) in a separate process (PID \(player.pid)).")
                        } catch {
                            self.finishAdaScriptProjectBuildFailure(message: error.localizedDescription)
                        }
                        return
                    }
                #endif
                self?.launchAdaScriptProject(
                    artifact,
                    projectName: projectName,
                    diagnosticsOverlay: destination.supportsDiagnosticsOverlay && settings.run.diagnosticsOverlay
                )
            }
            return
        }
        if let projectURL,
            let settings = projectSettings,
            settings.build.system == .adaScript,
            selectedRunDestination == .web {
            #if os(macOS)
                buildAdaScriptProject(settings, at: projectURL, statusTitle: "Build AdaScript Project") { [weak self] artifact in
                    self?.runAdaScriptProjectOnWeb(settings, artifact: artifact, at: projectURL)
                }
            #elseif os(Windows)
                exportAdaScriptNativeGame(web: true, launch: true)
            #else
                let message = "Web run requires a macOS host with the Web Player template."
                workspaceStatus = .failed(message)
                footer.setWorkspaceFooterTitle(workspaceStatus.title)
                appendOutput(message)
            #endif
            return
        }
        switch selectedRunDestination {
        case .android:
            exportAndroidProject(launch: true)
        case .player:
            runOnAdaPlayer()
        case .macOS, .windows, .linux:
            if projectSettings?.build.system == .swiftpm, product == nil {
                let message =
                    runProducts.isEmpty
                    ? L10n.tr("Load a SwiftPM package with an executable product before running.")
                    : L10n.tr("Select an executable product in Edit Build Targets before running.")
                workspaceStatus = .failed(message)
                footer.setWorkspaceFooterTitle(workspaceStatus.title)
                appendOutput(message)
                if !runProducts.isEmpty { presentBuildTargets() }
                return
            }
            executeWorkspaceCommand(
                .run(
                    target: product,
                    arguments: projectSettings?.run.arguments ?? [],
                    diagnosticsOverlay: projectSettings?.run.diagnosticsOverlay ?? false
                ),
                statusTitle: product.map { "Run \($0) on \(selectedRunDestination.rawValue)" } ?? "Run on \(selectedRunDestination.rawValue)"
            )
        case .web:
            guard let product else {
                workspaceStatus = .failed("Select an executable product before running for Web.")
                return
            }
            executeWorkspaceCommand(
                .runWeb(target: product, outputPath: "dist/web", serve: true),
                statusTitle: "Run \(product) on Web · http://127.0.0.1:8080"
            )
        case .visionOS:
            let message = "Local visionOS Run requires an AdaScript project."
            workspaceStatus = .failed(message)
            footer.setWorkspaceFooterTitle(workspaceStatus.title)
            appendOutput(message)
        case .iPadOS:
            guard
                let projectURL,
                let settings = try? ProjectSystem.loadProject(at: projectURL, fileManager: fileManager)
            else {
                workspaceStatus = .failed("Unable to load project settings for iPadOS.")
                return
            }
            do {
                try ProjectSystem.validateRunCompatibility(of: settings, at: projectURL, destination: .iPadOS, fileManager: fileManager)
            } catch {
                workspaceStatus = .failed(error.message)
                footer.setWorkspaceFooterTitle(workspaceStatus.title)
                appendOutput(error.message)
            }
        }
    }

    func buildAdaScriptProject(
        _ settings: AdaProject,
        at projectURL: URL,
        statusTitle: String,
        onSuccess: @escaping @MainActor (EditorAdaScriptProjectBuildArtifact) -> Void = { _ in }
    ) {
        guard workspaceTask == nil else {
            return
        }
        let notificationRunID = beginWorkspaceActivity(title: statusTitle, source: .build, supportsCancellation: false)
        workspaceStatus = .running(statusTitle)
        buildActivity = EditorBuildActivity(title: statusTitle)
        footer.setWorkspaceFooterTitle(workspaceStatus.title)
        appendOutput("Compiling AdaScript sources (SwiftPM disabled)...")
        let destination = selectedRunDestination.adaProjectDestination
        workspaceTask = Task { [weak self] in
            let outcome =
                await Task.detached(priority: .userInitiated) {
                    await Self.prepareAdaScriptProject(
                        settings,
                        at: projectURL,
                        destination: destination
                    )
                }
                .value
            guard !Task.isCancelled, let self else {
                return
            }
            self.workspaceTask = nil
            #if os(macOS) || os(Windows) || os(Linux)
                self.buildingWindowPlayer = false
            #endif
            switch outcome {
            case .success(let artifact):
                self.finishWorkspaceActivity(notificationRunID, succeeded: true)
                self.finishAdaScriptProjectBuild(artifact)
                onSuccess(artifact)
            case .projectFailure(let error):
                self.finishAdaScriptProjectBuildFailure(message: error.message)
                self.finishWorkspaceActivity(notificationRunID, succeeded: false, detail: error.message)
            case .adaScriptFailure(let error):
                let message = error.errorDescription ?? error.localizedDescription
                self.finishAdaScriptProjectBuildFailure(message: message)
                self.finishWorkspaceActivity(
                    notificationRunID,
                    succeeded: false,
                    detail: message,
                    action: Self.notificationAction(for: error, projectID: self.project?.id)
                )
            case .failure(let message):
                self.finishAdaScriptProjectBuildFailure(message: message)
                self.finishWorkspaceActivity(notificationRunID, succeeded: false, detail: message)
            }
        }
    }

    nonisolated private static func prepareAdaScriptProject(
        _ settings: AdaProject,
        at projectURL: URL,
        destination: AdaProjectRunDestination
    ) async -> EditorAdaScriptProjectBuildOutcome {
        let fileManager = FileManager()
        do {
            try ProjectSystem.validateRunCompatibility(
                of: settings,
                at: projectURL,
                destination: destination,
                fileManager: fileManager
            )
            var artifact = try EditorAdaScriptProjectBuilder(fileManager: fileManager).prepare(project: settings, at: projectURL)
            if let model = artifact.sceneModel, model.requiresCSGPreparation {
                artifact.csgProducts = try await EditorCSGScene.prepare(
                    model, sourceURL: artifact.sceneSourceURL, resourceRootURL: artifact.assetsDirectory
                )
            }
            return .success(artifact)
        } catch let error as ProjectSystemError {
            return .projectFailure(error)
        } catch let error as EditorAdaScriptProjectBuildError {
            return .adaScriptFailure(error)
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    static func notificationAction(
        for error: EditorAdaScriptProjectBuildError,
        projectID: String?
    ) -> EditorNotificationAction? {
        switch error {
        case .entryViewMissing:
            EditorNotificationAction(
                title: "Open Runtime Entry",
                destination: .projectSettings,
                projectID: projectID,
                settingsPage: EditorSettingsPage.runtimeEntry
            )
        default:
            nil
        }
    }

    func finishAdaScriptProjectBuild(_ artifact: EditorAdaScriptProjectBuildArtifact) {
        let report = artifact.report
        packageModel = nil
        workspaceStatus = .ready
        footer.setWorkspaceFooterTitle(workspaceStatus.title)
        buildActivity?.finish(succeeded: true)
        appendOutput(
            "AdaScript build succeeded: \(report.sourceCount) source(s), \(report.systemCount) system(s), \(report.viewCount) view(s), entry \(report.entryDescription)."
        )
        appendOutput("Runtime plugins: \(report.pluginIDs.joined(separator: ", "))")
        refreshPreviewForActiveDocument()
    }

    func finishAdaScriptProjectBuildFailure(message: String) {
        workspaceStatus = .failed(message)
        footer.setWorkspaceFooterTitle(workspaceStatus.title)
        buildActivity?.finish(succeeded: false)
        appendOutput(message)
    }

    @discardableResult
    func launchAdaScriptProject(
        _ artifact: EditorAdaScriptProjectBuildArtifact,
        projectName: String,
        diagnosticsOverlay: Bool = false
    ) -> Bool {
        do {
            #if os(iOS)
            embeddedProjectPlay = try EditorAdaScriptProjectRuntimeSession(artifact: artifact)
            workspaceStatus = .running(L10n.text("Run \(projectName)"))
            footer.setWorkspaceFooterTitle(workspaceStatus.title)
            return true
            #else
            if let nativeAdaScriptLauncher {
                try nativeAdaScriptLauncher(artifact, projectName)
                workspaceStatus = .running("Run \(projectName)")
                footer.setWorkspaceFooterTitle(workspaceStatus.title)
                appendOutput("Running AdaScript project \(projectName) in a native visionOS Play window.")
                return true
            }
            let windowSettings = artifact.window
            let width = Float(windowSettings.size.width)
            let height = Float(windowSettings.size.height)
            let controls = EditorGameWindowControls(projectSize: Size(width: width, height: height))
            let runtimeView = try EditorAdaScriptProjectRuntimeView(
                artifact: artifact,
                controls: controls,
                diagnosticsOverlay: diagnosticsOverlay,
                openPerformance: { [weak self] in self?.presentGamePerformance($0) }
            )
            let windowManager = try requireWindowManager()
            adaScriptRuntimeWindow?.close()
            let windowTitle = windowSettings.title.flatMap { $0.isEmpty ? nil : $0 } ?? projectName
            let configuration = UIWindow.Configuration(
                title: windowTitle,
                frame: Rect(x: 0, y: 0, width: width, height: height + EditorGameWindowToolbar.height),
                minimumSize: Size(width: min(320, width), height: min(240, height) + EditorGameWindowToolbar.height),
                mode: .windowed,
                showsImmediately: false,
                makeKey: true,
                isResizable: windowSettings.isResizable,
                scenePresentation: .new
            )
            let window = windowManager.spawnWindow(configuration: configuration) {
                runtimeView
            }
            controls.attach(window: window, inspector: inspectorSidebar) { [weak self] in
                self?.presentSceneInspector()
            }
            window.onDidDisappear = { [weak self, weak window, performanceSession = runtimeView.performanceSession] in
                performanceSession.stop()
                controls.finish()
                guard let self, self.adaScriptRuntimeWindow === window else {
                    return
                }
                self.adaScriptRuntimeWindow = nil
                self.adaScriptRuntimeControls = nil
                self.adaScriptHotReloadTask?.cancel()
                self.workspaceStatus = .ready
                self.footer.setWorkspaceFooterTitle(self.workspaceStatus.title)
                self.appendOutput("AdaScript project \(windowTitle) stopped.")
                if self.debugger.status.hasPrefix("AdaScript runtime is running") {
                    self.debugger.status = "AdaScript debug run stopped."
                }
            }
            window.showWindow(makeFocused: true)
            gameWindowPlayRunID = EditorAgentManualPlay.started()
            adaScriptRuntimeWindow = window
            adaScriptRuntimeControls = controls
            workspaceStatus = .running("Run \(windowTitle)")
            footer.setWorkspaceFooterTitle(workspaceStatus.title)
            appendOutput("Running AdaScript project \(windowTitle) in a separate window scene.")
            return true
            #endif
        } catch {
            workspaceStatus = .failed(error.localizedDescription)
            footer.setWorkspaceFooterTitle(workspaceStatus.title)
            appendOutput("AdaScript launch failed: \(error.localizedDescription)")
            return false
        }
    }

    func requireWindowManager() throws -> UIWindowManager {
        guard let windowManager = UIWindowManager.shared else {
            throw EditorAdaScriptRuntimeError.windowManagerUnavailable
        }
        return windowManager
    }

    var isProjectRunning: Bool {
        #if os(macOS) || os(Windows) || os(Linux)
            if windowPlayer != nil {
                return true
            }
        #endif
        if movieMaker.isBusy {
            return true
        }
        if androidRunningSession != nil || isAdaPlayerActive {
            return true
        }
        if debugger.isActive {
            return true
        }
        if case .running = workspaceStatus {
            return true
        }
        return false
    }

    var activeActivities: [EditorActivityEvent] {
        EditorActivityPresentation.events(
            workspaceStatus: workspaceStatus,
            buildActivity: buildActivity,
            previewStatus: workbench.previewStatus,
            sourceControlIsRunning: sourceControl.isRunning,
            sourceControlTitle: sourceControl.statusMessage
        )
            + EditorNotificationCenter.shared.activities.active.filter { $0.source == .agent }
            .map {
                EditorActivityEvent(
                    id: $0.id,
                    kind: .agent,
                    title: $0.title,
                    detail: $0.detail,
                    fractionCompleted: $0.fractionCompleted.map { Float($0) }
                )
            }
    }

    func runActiveSceneInEditor() {
        runActiveSceneInEditor(tracking: nil)
    }

    func runActiveSceneInEditor(tracking run: EditorTrackedScenePlay?) {
        do {
            if let projectURL, try EditorNativeExtensions.hasEnabled(in: projectURL) {
                failPlayMode(L10n.text(EditorNativeExtensions.Failure.needsWindowPlay.message))
                return
            }
        } catch {
            failPlayMode(error.localizedDescription)
            return
        }
        #if os(macOS) || os(Windows) || os(Linux)
            guard windowPlayer == nil, !buildingWindowPlayer else {
                appendOutput("Stop the running game before starting Scene Play.")
                return
            }
        #endif
        guard csgPlayPreparation == nil else {
            return
        }
        guard !movieMaker.isBusy else {
            return
        }
        guard !debugger.isActive else {
            return
        }
        guard !playModeState.isPlaying else {
            return
        }
        reloadScriptableObjectSupport()

        guard let document = sceneDocumentForPlay(), !document.isLoading, document.previewOwner == nil else {
            return
        }

        guard let model = document.sceneModel ?? EditorSceneFileLoader.model(from: document.content) else {
            failPlayMode("Unable to play \(document.title): scene document is invalid.")
            return
        }

        #if os(macOS) || os(Windows) || os(Linux)
        warnAboutShaderPreview()
        #endif
        guard model.requiresCSGPreparation else {
            startScenePlay(document, tracking: run)
            return
        }
        let source = document.absolutePath.map { URL(fileURLWithPath: $0) }
        let assets = projectAssetsURL
        workspaceStatus = .running(L10n.text("CSG Rebuilding"))
        csgPlayPreparation = Task { [weak self] in
            guard let self else {
                return
            }
            defer { self.csgPlayPreparation = nil }
            do {
                let products = try await EditorCSGScene.prepare(model, sourceURL: source, resourceRootURL: assets)
                try Task.checkCancellation()
                guard let current = self.sceneDocumentForPlay(), current.id == document.id,
                    current.content == document.content else {
                    self.failPlayMode(L10n.text("Scene changed while preparing CSG. Start Play again."))
                    return
                }
                var prepared = current
                prepared.csgPlayProducts = products
                self.startScenePlay(prepared, tracking: run)
            } catch is CancellationError {
                self.workspaceStatus = .ready
            } catch let error as EditorCSGScene.Failure {
                switch error {
                case let .invalidGroup(name): self.failPlayMode(L10n.text("Invalid CSG geometry in ‘\(name)’."))
                }
            } catch {
                self.failPlayMode(error.localizedDescription)
            }
        }
    }

    private func startScenePlay(_ document: EditorSceneDocument, tracking run: EditorTrackedScenePlay?) {
        guard workbench.sceneDocument(id: document.id)?.previewOwner == nil else {
            return
        }
        workbench.open(.scene(document))
        toolbar.sceneName = URL(fileURLWithPath: document.title).deletingPathExtension().lastPathComponent
        trackedScenePlay = run
        scenePlayRunID = EditorAgentManualPlay.started()
        playModeState = .playing(sceneDocumentID: document.id, title: document.title)
        workspaceStatus = .running("Play \(document.title)")
        appendOutput("Playing \(document.relativePath)")
    }

    var canRunFromToolbar: Bool {
        guard project != nil, workspaceTask == nil else {
            return false
        }
        if selectedRunDestination == .android, selectedAndroidTarget?.isAvailable != true {
            return false
        }
        #if os(macOS) && canImport(GravityAOT)
        if usesAppleBuild {
            guard let choice = appleDestinations.selected, choice.platform.editor == selectedRunDestination,
                  choice.available, !choice.buildOnly else { return false }
        }
        #endif
        guard workbench.activeSceneDocument?.previewOwner == nil, !movieMaker.isBusy else {
            return false
        }
        return selectedRunDestination == .player ? !isAdaPlayerBusy : !isProjectRunning
    }

    func runFromToolbar() {
        runSelectedTarget()
    }

    func stopFromToolbar() {
        if let csgPlayPreparation {
            csgPlayPreparation.cancel()
            return
        }
        if movieMaker.isBusy {
            movieMaker.stop()
            return
        }
        if selectedRunDestination == .player, isAdaPlayerActive {
            stopAdaPlayer()
            return
        }
        if playModeState.isPlaying {
            stopPlayMode()
        } else {
            cancelWorkspaceCommand()
        }
    }

    func presentSceneInspector() {
        toolStrip.activeRightTool = "inspector"
        showRightPanel = true
    }

    func presentGamePerformance(_ targetID: String) {
        performance.selectTarget(targetID)
        performance.isExpanded = true
    }

    func stopPlayMode() {
        guard playModeState.isPlaying else {
            return
        }

        playModeState = .editing
        trackedScenePlay = nil
        workspaceStatus = .ready
        appendOutput("Stopped Play Mode")
    }

    func runTests(filter: String? = nil) {
        guard workspaceTask == nil, projectURL != nil else {
            return
        }
        let filter = filter ?? (selectedTestFilter.isEmpty ? nil : selectedTestFilter)
        tests.begin(filter: filter?.isEmpty == true ? nil : filter)
        if let projectURL,
            let settings = try? ProjectSystem.loadProject(at: projectURL, fileManager: fileManager),
            settings.build.system.isAdaScript {
            guard saveDocumentsForNativeRun() else {
                tests.finish()
                return
            }
            runAdaScriptTests(settings, at: projectURL, filter: filter)
            return
        }
        executeWorkspaceCommand(.test(filter: filter, eventStreamPath: tests.prepareSwiftReport().path), statusTitle: "Test")
    }

    func runTest(_ item: EditorTestItem) {
        guard workspaceTask == nil, projectURL != nil else {
            return
        }
        if let projectURL,
            let settings = try? ProjectSystem.loadProject(at: projectURL, fileManager: fileManager),
            settings.build.system.isAdaScript {
            guard saveDocumentsForNativeRun() else {
                return
            }
            tests.begin(filter: item.filter, exactID: item.id)
            runAdaScriptTests(settings, at: projectURL, filter: item.filter, exactName: item.filter)
        } else {
            runTests(filter: item.exactSwiftFilter)
            tests.begin(filter: nil, exactID: item.id)
        }
    }

    func updateDependencies() {
        executeWorkspaceCommand(.update, statusTitle: "Update Dependencies")
    }

    func cleanPackageCache() {
        executeWorkspaceCommand(.clean, statusTitle: "Clean")
    }

    func resetPackageCache() {
        executeWorkspaceCommand(.reset, statusTitle: "Reset")
    }

    func cancelWorkspaceCommand() {
        #if os(iOS)
        if embeddedProjectPlay != nil {
            stopEmbeddedProjectPlay()
            return
        }
        #endif
        #if os(macOS) && canImport(GravityAOT)
        if appleBuildActive {
            workspaceTask?.cancel()
            return
        }
        #endif
        #if os(macOS) || os(Windows) || os(Linux)
            if buildingWindowPlayer {
                buildingWindowPlayer = false
                if let id = notificationWorkspaceRunID {
                    EditorNotificationCenter.shared.activities.finish(id, state: .cancelled)
                    notificationWorkspaceRunID = nil
                }
                workspaceTask?.cancel()
                workspaceTask = nil
                buildActivity?.finish(succeeded: false)
                workspaceStatus = .cancelled
                footer.setWorkspaceFooterTitle(workspaceStatus.title)
                return
            }
            if let windowPlayer {
                windowPlayer.stop()
                return
            }
        #endif
        #if os(macOS) || os(Windows) || os(Linux)
        if androidRunner != nil, let workspaceTask {
            workspaceTask.cancel()
            return
        }
        #endif
        if androidRunningSession != nil {
            stopAndroidRun()
            return
        }
        #if os(macOS)
            if adaScriptWebServer != nil {
                stopAdaScriptWebServer()
                workspaceStatus = .ready
                footer.setWorkspaceFooterTitle(workspaceStatus.title)
                appendOutput("Stopped AdaScript Web run.")
                return
            }
        #endif
        if isAdaPlayerActive {
            stopAdaPlayer()
            return
        }
        if debugger.isActive {
            debugger.stop()
            return
        }
        if playModeState.isPlaying {
            stopPlayMode()
            return
        }
        if nativeAdaScriptStopper != nil, adaScriptRuntimeControls != nil {
            nativeAdaScriptStopper?()
            return
        }
        if let adaScriptRuntimeWindow {
            adaScriptRuntimeWindow.close()
            self.adaScriptRuntimeWindow = nil
            workspaceStatus = .ready
            footer.setWorkspaceFooterTitle(workspaceStatus.title)
            appendOutput("Stopped AdaScript project.")
            return
        }
        #if os(macOS) || os(Windows) || os(Linux)
            let cancellingAndroidRunner = androidRunner
        #endif
        workspaceTask?.cancel()
        preparingWorkspace = false
        if retryingFailure != nil, let id = notificationWorkspaceRunID {
            EditorNotificationCenter.shared.activities.finish(id, state: .cancelled)
            notificationWorkspaceRunID = nil
        }
        endRecoveryAttempt()
        if isChangingProjectBuildSystem {
            isChangingProjectBuildSystem = false
            projectSettingsStatusMessage = ""
        }
        workspaceStatus = .cancelled
        workspaceTask = Task { [weak self] in
            guard let self else {
                return
            }
            await workspaceService.cancel()
            tests.finish()
            #if os(macOS) || os(Windows) || os(Linux)
                await adaScriptWebExportRunner?.cancelAll()
                await cancellingAndroidRunner?.cancelAll()
            #endif
            if !Task.isCancelled { workspaceTask = nil }
        }
    }

    #if os(iOS)
    func stopEmbeddedProjectPlay() {
        guard let session = embeddedProjectPlay else {
            return
        }
        session.view.performanceSession.stop()
        embeddedProjectPlay = nil
        workspaceStatus = .ready
        footer.setWorkspaceFooterTitle(workspaceStatus.title)
    }
    #endif

    private func runProjectCommand() {
        #if os(iOS)
        runSelectedTarget()
        #else
        #if os(macOS) && canImport(GravityAOT)
        if supportsAppleDestinations {
            runSelectedTarget()
            return
        }
        #endif
        if projectBuildSystem == .swiftpm || selectedRunDestination == .android || selectedRunDestination == .web || selectedRunDestination == .player {
            runSelectedTarget()
        } else if workbench.activeSceneDocument != nil {
            runActiveSceneInEditor()
        } else {
            runSelectedTarget()
        }
        #endif
    }

    @discardableResult
    func handleMenuCommand(_ command: EditorMenuCommand) -> Bool {
        switch command {
        case .checkForUpdates:
            EditorUpdateCenter.shared.checkForUpdates()
        case .installCLI:
            return false  // The application router handles installation without a project owner.
        case .showSettings:
            presentSettings(.general)
        case .showMovieMaker:
            guard projectURL != nil else {
                return false
            }
            movieMaker.isPresented = true
        case .debugOverlayOff:
            showsDebugOverlay = nil
        case .debugOverlayRedraw:
            toggleDebugOverlay(.redraw)
        case .debugOverlayLayoutBounds:
            toggleDebugOverlay(.layoutBounds)
        case .debugOverlayHitTestTarget:
            toggleDebugOverlay(.hitTestTarget)
        case .debugOverlayFocusedNode:
            toggleDebugOverlay(.focusedNode)
        case .newFile, .newProject, .openProject, .importAssets, .save, .saveAll, .findInFile, .findInProject, .navigateBack, .navigateForward:
            return handleFileMenuCommand(command)
        #if os(Windows) || os(Linux)
        case .showStudioTools, .installStudioExtension:
            guard projectURL != nil else {
                return false
            }
            toolStrip.activeRightTool = "studioTools"
            showRightPanel = true
            if case .installStudioExtension = command {
                extensions.choosePackage()
            } else {
                extensions.selectedID = nil
                Task { await extensions.reload() }
            }
        #endif
        case .showProjectNavigator:
            toolStrip.activeLeftTopTool = "fileTree"
            showLeftPanel = true
        case .showInspector:
            toolStrip.activeRightTool = "inspector"
            showRightPanel = true
        case .showBuildOutput:
            showBuildOutput()
        case .showProblems:
            showBottomPanel = true
            selectOutputTab("Problems")
        case .refreshProjectFiles:
            refreshProjectFiles()
        case .revealProject:
            if let projectURL {
                _ = EditorPlatformFileActions.reveal(projectURL)
            }
        case .openProjectInTerminal:
            if let projectURL {
                _ = EditorPlatformFileActions.openInTerminal(projectURL)
            }
        case .showAssetStore:
            #if os(Windows) || os(macOS)
                guard projectURL != nil else {
                    return false
                }
                if interface.mode == .agent {
                    interface.showsArtifact = true
                }
                studioTools.showsPluginWorkbench = false
                activeStudioToolTab = nil
                workbench.openAssetStore()
            #else
                return false
            #endif
        case .shareSession:
            #if os(macOS) || os(Windows)
                isSessionPanelPresented = true
                return true
            #else
                return false
            #endif
        case .showProjectSettings:
            presentSettings(.project)
        case .showProjectDependencies:
            toolStrip.activeRightTool = "projectDependencies"
            showRightPanel = true
        case .showPackageTasks:
            toolStrip.activeRightTool = "swiftPackageTasks"
            showRightPanel = true
        case .build:
            buildAll()
        case .run:
            runProjectCommand()
        case .exportNativeMacOS:
            exportAdaScriptNativeGame(web: false)
        case .exportNativeWeb:
            exportAdaScriptNativeGame(web: true)
        case .exportNativeAndroid:
            exportAndroidProject()
        #if os(Windows) || os(Linux)
        case .exportPortableDesktop:
            exportPortableDesktopGame()
        #endif
        case .runTests:
            runTests()
        case .stop:
            cancelWorkspaceCommand()
        case .clean:
            cleanPackageCache()
        case .updateDependencies:
            updateDependencies()
        case .showPreview:
            showPreview()
        case .rebuildPreview:
            rebuildSelectedPreview()
        case .closeEditorTab:
            workbench.closeFocusedEditorTab()
        case .closeAllEditorTabs:
            workbench.closeAssetStore()
            workbench.closeAllDocuments()
        case .increaseCodeFontSize:
            workbench.increaseCodeFontSize()
        case .decreaseCodeFontSize:
            workbench.decreaseCodeFontSize()
        case .resetCodeFontSize:
            workbench.resetCodeFontSize()
        case .undo:
            return workbench.performDocumentHistory(redo: false)
        case .redo:
            return workbench.performDocumentHistory(redo: true)
        case .closeEditor,
            .cut,
            .copy,
            .paste,
            .selectAll,
            .enterFullScreen,
            .minimizeWindow,
            .zoomWindow,
            .bringAllToFront,
            .showDocumentation,
            .showSourceRepository:
            return false
        }
        return true
    }

    private func handleFileMenuCommand(_ command: EditorMenuCommand) -> Bool {
        switch command {
        case .newFile:
            presentNewFileDialog()
        case .newProject:
            ProjectEditorLauncher.openWelcome(beginCreatingProject: true)
        case .openProject:
            openProjectFromMenu()
        case .importAssets:
            importAssets()
        case .save:
            saveActiveDocument()
        case .saveAll:
            if workbench.saveAllDocuments(includeAnimationDrafts: true) {
                refreshSourceControl()
                reloadScriptableObjectSupport()
            }
        case .findInFile:
            guard workbench.presentFileSearch() else {
                return false
            }
            Task { @MainActor in
                await Task.yield()
                _ = EditorSearchShortcutMonitor.shared.focusSearchField(identifier: EditorCodeFileView.fileSearchFieldIdentifier)
            }
        case .findInProject:
            if isStudioToolsSelected, studioAuthoringTool == .audioMixer, showBottomPanel, audioMixer.history(redo: false, in: self) {
                return true
            }
            #if os(macOS) || os(Windows) || os(Linux)
                if isShaderToolSelected, showBottomPanel, shaderSession.moveAgentHistory(redo: false) {
                    return true
                }
            #endif
            presentTextSearch()
        case .navigateBack:
            if isStudioToolsSelected, studioAuthoringTool == .audioMixer, showBottomPanel, audioMixer.history(redo: true, in: self) {
                return true
            }
            #if os(macOS) || os(Windows) || os(Linux)
                if isShaderToolSelected, showBottomPanel, shaderSession.moveAgentHistory(redo: true) {
                    return true
                }
            #endif
            navigateBack()
        case .navigateForward:
            navigateForward()
        default:
            return false
        }
        return true
    }
}
