import Foundation
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

struct EditorAndroidRunSession: Sendable {
  let processID: String
  let applicationID: String
  let serial: String
  let projectURL: URL
  let configuration: EditorAndroidConfiguration
}

extension EditorAndroidConfiguration {
  static var studioEngineRoot: URL? {
    EditorEngineSource.locate()
  }
}

extension EditorViewModel {
  func refreshAndroidTargets() {
    #if os(macOS) || os(Windows) || os(Linux)
      androidDiscoveryTask?.cancel()
      let configuration = androidConfiguration
      let root = projectURL ?? FileManager.default.homeDirectoryForCurrentUser
      androidStatus = L10n.tr("Searching for Android devices…")
      androidDiscoveryTask = Task { [weak self] in
        guard let self else { return }
        do {
          let targets = try await EditorAndroidTools().discover(
            configuration: configuration, at: root)
          guard !Task.isCancelled, self.androidConfiguration == configuration else { return }
          androidTargets = targets
          if selectedAndroidTargetID == nil,
            targets.filter(\.isAvailable).count == 1
          {
            selectedAndroidTargetID = targets.first(where: \.isAvailable)?.id
          }
          updateAndroidStatus()
        } catch {
          guard !Task.isCancelled else { return }
          androidTargets = []
          androidStatus = L10n.tr("Android device search failed. Check platform tools.")
          appendOutput(androidStatus + " " + error.localizedDescription)
        }
        androidDiscoveryTask = nil
      }
    #else
      androidStatus = "Android export and device launch require standalone macOS Ada Studio."
    #endif
  }

  private func updateAndroidStatus() {
    if androidTargets.contains(where: { $0.id == selectedAndroidTargetID && $0.state == "device" }) {
      androidStatus = L10n.tr("Ready to install")
    } else {
      androidStatus = L10n.tr(androidTargets.contains(where: \.isAvailable)
        ? "Select a device" : "Connect a device and authorize USB debugging.")
    }
  }

  func selectAndroidTarget(_ target: EditorAndroidTarget) {
    selectedAndroidTargetID = target.id
    updateAndroidStatus()
    selectRunDestination(.android)
  }

  var canInstallAPK: Bool {
    workspaceTask == nil && androidRunningSession == nil && projectURL != nil && androidTargets.contains {
      $0.id == selectedAndroidTargetID && $0.serial != nil && $0.state == "device"
    }
  }

  func installAndroidAPK() {
    #if os(Windows) || os(macOS)
      guard canInstallAPK, let root = projectURL,
        let target = androidTargets.first(where: { $0.id == selectedAndroidTargetID }),
        let serial = target.serial else { return }
      let title = L10n.tr("Install APK…") + " · " + target.name
      let configuration = androidConfiguration
      Task { [weak self] in
        let apk: URL
        #if os(Windows)
          switch await WindowsProjectFilePicker.files(title: title, extensions: ["apk"], allowsMultipleSelection: false) {
          case .selected(let files):
            guard let file = files.first else { return }
            apk = file
          case .cancelled: return
          case .unavailable(let reason):
            self?.appendOutput(L10n.tr("Could not open the APK picker.") + " " + reason)
            return
          }
        #else
          let panel = NSOpenPanel()
          panel.title = title
          panel.allowsMultipleSelection = false
          if let type = UTType(filenameExtension: "apk") { panel.allowedContentTypes = [type] }
          guard await panel.begin() == .OK, let file = panel.url else { return }
          apk = file
        #endif
        guard let self else { return }
        guard canInstallAPK, root == projectURL, target.id == selectedAndroidTargetID,
              configuration == androidConfiguration else {
          appendOutput(L10n.tr("Device selection changed. Choose the APK again."))
          return
        }
        let runner = EditorProcessRunner()
        let tools = EditorAndroidTools(runner: runner)
        androidRunner = runner
        let activity = beginWorkspaceActivity(title: title, source: .build)
        workspaceStatus = .running(title)
        footer.setWorkspaceFooterTitle(title)
        workspaceTask = Task {
          defer {
            self.workspaceTask = nil
            self.androidRunner = nil
            self.footer.setWorkspaceFooterTitle(self.workspaceStatus.title)
          }
          do {
            try await tools.install(apk: apk, serial: serial, configuration: configuration, at: root)
            try Task.checkCancellation()
            self.workspaceStatus = .ready
            self.appendOutput(L10n.tr("APK installed") + " · " + apk.lastPathComponent + " · " + target.name)
            self.finishWorkspaceActivity(activity, succeeded: true)
          } catch is CancellationError {
            self.workspaceStatus = .cancelled
            self.finishWorkspaceActivity(activity, succeeded: false, detail: L10n.tr("Cancelled"))
          } catch {
            let detail = L10n.tr("APK installation failed") + " · " + L10n.tr(error.localizedDescription)
            self.workspaceStatus = .failed(detail)
            self.appendOutput(detail)
            self.finishWorkspaceActivity(activity, succeeded: false, detail: detail)
          }
        }
      }
    #endif
  }

  func exportAndroidProject(launch: Bool = false) {
    #if os(macOS) || os(Windows) || os(Linux)
      guard workspaceTask == nil, androidRunningSession == nil, let projectURL else { return }
      guard EditorDistribution.current.supportsSwiftProjects else {
        appendOutput("Android export requires standalone macOS Ada Studio.")
        return
      }
      guard workbench.saveAllDocuments() else {
        appendOutput("Android export blocked: project documents could not be saved.")
        return
      }
      let target = androidTargets.first { $0.id == selectedAndroidTargetID }
      guard !launch || target?.isAvailable == true else {
        appendOutput("Select an authorized Android device or emulator from Run Destination.")
        refreshAndroidTargets()
        return
      }
      let title = launch ? "Build and Run on Android" : "Export Android APK"
      let activity = beginWorkspaceActivity(title: title, source: .build)
      workspaceStatus = .running(title)
      buildActivity = EditorBuildActivity(title: title)
      footer.setWorkspaceFooterTitle(title)
      let runner = EditorProcessRunner()
      androidRunner = runner
      let tools = EditorAndroidTools(runner: runner)
      androidTools = tools
      let configuration = androidConfiguration
      let product = selectedRunProduct
      workspaceTask = Task { [weak self] in
        guard let self else { return }
        let log: @Sendable (EditorProcessOutputEvent) async -> Void = { [weak self] event in
          await MainActor.run { self?.appendOutputBlock(event.text) }
        }
        do {
          let project = try ProjectSystem.loadProject(at: projectURL)
          guard project.openXR == projectXR else {
            throw EditorPreviewBuildFailure(message: L10n.tr("Save the OpenXR settings before building."))
          }
          let sdk = try EditorBuildSDK.locate()
          try configuration.validateBuildTools(engineRoot: sdk.engineRoot)
          let serial: String?
          let abi: String
          if let target, launch {
            if project.openXR.enabled {
              try target.validateHeadset(project.openXR.profile)
            }
            serial = try await tools.resolve(
              target, configuration: configuration, at: projectURL, log: log)
            abi = try await tools.abi(
              serial: serial ?? "", configuration: configuration, at: projectURL)
          } else {
            serial = nil
            abi = "arm64-v8a"
          }
          var output = projectURL.appendingPathComponent("Exports/Android")
          if let directory = project.buildTargetExportSubdirectory { output.appendPathComponent(directory) }
          let result = try await EditorAndroidProjectExporter(runner: runner).export(
            project: project, at: projectURL, to: output,
            sdk: sdk, configuration: configuration, abi: abi, product: product,
            buildConfiguration: project.build.configuration ?? "debug", log: log)
          let apk = try EditorAndroidProjectExporter.apk(in: result)
          appendOutput("Android APK ready: \(apk.path)")
          if let serial {
            guard self.selectedAndroidTargetID == target?.id, self.projectURL == projectURL else {
              throw EditorPreviewBuildFailure(message: L10n.tr("Device selection changed. Choose the APK again."))
            }
            let applicationID = EditorAndroidConfiguration.applicationID(
              for: project.project.name ?? projectURL.lastPathComponent)
            let processID = try await tools.launch(
              apk: apk, applicationID: applicationID, serial: serial, configuration: configuration,
              at: projectURL, requiresAOTReady: project.build.system.isAdaScript, immersive: project.openXR.enabled, log: log)
            guard !Task.isCancelled, self.selectedAndroidTargetID == target?.id, self.projectURL == projectURL else {
              await tools.cleanUpRun(applicationID: applicationID, serial: serial, processID: processID,
                                     configuration: configuration, at: projectURL, log: log)
              throw CancellationError()
            }
            androidRunningSession = EditorAndroidRunSession(
              processID: processID,
              applicationID: applicationID, serial: serial, projectURL: projectURL,
              configuration: configuration)
            workspaceStatus = .running("Android · \(target?.name ?? serial)")
          } else {
            workspaceStatus = .ready
            _ = EditorPlatformFileActions.reveal(apk)
          }
          buildActivity?.finish(succeeded: true)
          finishWorkspaceActivity(activity, succeeded: true)
        } catch is CancellationError {
          workspaceStatus = .cancelled
          buildActivity?.finish(succeeded: false)
          finishWorkspaceActivity(activity, succeeded: false, detail: "Cancelled")
        } catch {
          appendOutput("Android export/run failed: " + L10n.tr(error.localizedDescription))
          workspaceStatus = .failed(error.localizedDescription)
          buildActivity?.finish(succeeded: false)
          finishWorkspaceActivity(activity, succeeded: false, detail: error.localizedDescription)
        }
        footer.setWorkspaceFooterTitle(workspaceStatus.title)
        workspaceTask = nil
        androidRunner = nil
      }
    #else
      appendOutput("Android export and device launch require standalone macOS Ada Studio.")
    #endif
  }

  func stopAndroidRun() {
    #if os(macOS) || os(Windows) || os(Linux)
      guard let session = androidRunningSession else { return }
      Task { [weak self] in
        do {
          try await EditorAndroidTools().stop(
            applicationID: session.applicationID, serial: session.serial, processID: session.processID,
            configuration: session.configuration, at: session.projectURL)
          guard self?.androidRunningSession?.processID == session.processID else { return }
          self?.androidRunningSession = nil
          self?.workspaceStatus = .ready
          self?.appendOutput("Stopped Android game on \(session.serial).")
        } catch {
          self?.workspaceStatus = .failed(error.localizedDescription)
          self?.appendOutput("Could not stop the Android game: \(error.localizedDescription)")
        }
        self?.footer.setWorkspaceFooterTitle(self?.workspaceStatus.title ?? "Android")
      }
    #endif
  }
}
