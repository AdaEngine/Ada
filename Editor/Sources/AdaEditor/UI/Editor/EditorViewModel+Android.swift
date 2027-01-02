import Foundation
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

struct EditorAndroidRunSession: Sendable {
  var processID = ""
  let applicationID: String
  let serial: String
  let target: EditorAndroidTarget
  let projectURL: URL
  let configuration: EditorAndroidConfiguration
}

extension EditorAndroidTarget {
  var pickerSymbol: String { kind == .emulator ? "\u{E325}" : "\u{E324}" }

  @MainActor var pickerDetail: String {
    if state == "unauthorized" {
      return L10n.tr("Authorize USB debugging")
    }
    if !isAvailable {
      return L10n.tr("Unavailable")
    }
    return L10n.tr(kind == .emulator ? "Emulator" : "Device")
  }
}

extension EditorAndroidConfiguration {
  static var studioEngineRoot: URL? {
    EditorEngineSource.locate()
  }
}

extension EditorViewModel {
  var supportsAndroidDestinations: Bool {
    #if os(macOS) || os(Windows) || os(Linux)
      project != nil && EditorDistribution.current == .standalone
    #else
      false
    #endif
  }

  var selectedAndroidTarget: EditorAndroidTarget? {
    androidTargets.first { $0.id == selectedAndroidTargetID }
  }

  var availableAndSelectedAndroidTargets: [EditorAndroidTarget] {
    guard selectedRunDestination == .android, selectedAndroidTarget == nil,
          let target = lastSelectedAndroidTarget else {
      return androidTargets
    }
    let missing = EditorAndroidTarget(
      id: target.id, name: target.name, kind: target.kind, serial: target.serial, avd: nil, state: "disconnected"
    )
    return [missing] + androidTargets
  }

  var androidStatus: String {
    androidDiscoveryNotice.map(L10n.text) ?? ""
  }

  func refreshAndroidTargets() {
    #if os(macOS) || os(Windows) || os(Linux)
      guard supportsAndroidDestinations, let root = projectURL else {
        return
      }
      androidDiscoveryTask?.cancel()
      let configuration = androidConfiguration
      androidDiscoveryNotice = "Looking for Android devices and emulators…"
      androidDiscoveryTask = Task { [weak self] in
        guard let self else { return }
        defer { if !Task.isCancelled { androidDiscoveryTask = nil } }
        do {
          let targets = try await EditorAndroidTools().discover(configuration: configuration, at: root)
          guard !Task.isCancelled, androidConfiguration == configuration, projectURL == root else {
            return
          }
          androidTargets = targets
          if let previous = lastSelectedAndroidTarget, previous.serial == nil, let avd = previous.avd,
             !targets.contains(where: { $0.id == previous.id }) {
            let matching = targets.filter { $0.avd == avd && $0.isAvailable }
            if matching.count == 1, let connected = matching.first {
              lastSelectedAndroidTarget = connected
              selectedAndroidTargetID = connected.id
            }
          }
          if selectedRunDestination == .android, selectedAndroidTargetID != nil, selectedAndroidTarget?.isAvailable != true {
            androidDiscoveryNotice = "Reconnect the device or choose another destination."
          } else {
            androidDiscoveryNotice = targets.isEmpty
              ? "Connect an Android device or create an emulator in Android Studio."
              : nil
          }
        } catch {
          guard !Task.isCancelled, androidConfiguration == configuration, projectURL == root else {
            return
          }
          androidTargets = []
          androidDiscoveryNotice = "Android discovery failed: \(error.localizedDescription)"
        }
      }
    #endif
  }

  func selectAndroidTarget(_ target: EditorAndroidTarget) {
    guard canChangeBuildTarget, supportsAndroidDestinations,
          let current = androidTargets.first(where: { $0.id == target.id }), current.isAvailable else {
      return
    }
    selectedAndroidTargetID = target.id
    lastSelectedAndroidTarget = current
    if selectedRunDestination != .android { selectRunDestination(.android) }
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
      guard workspaceTask == nil, let projectURL, !launch || androidRunningSession == nil else {
        return
      }
      guard EditorDistribution.current.supportsSwiftProjects else {
        appendOutput("Android export requires standalone macOS Ada Studio.")
        return
      }
      guard workbench.saveAllDocuments() else {
        appendOutput("Android export blocked: project documents could not be saved.")
        return
      }
      let target = selectedAndroidTarget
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
          if let serial, let target {
            try await tools.verify(target, serial: serial, configuration: configuration, at: projectURL)
            let applicationID = EditorAndroidConfiguration.applicationID(
              for: project.project.name ?? projectURL.lastPathComponent)
            let connected = target.connected(at: serial)
            let session = EditorAndroidRunSession(
              applicationID: applicationID,
              serial: serial,
              target: connected,
              projectURL: projectURL,
              configuration: configuration
            )
            let processID = try await tools.launch(
              apk: apk,
              applicationID: applicationID,
              serial: serial,
              configuration: configuration,
              at: projectURL,
              requiresAOTReady: project.build.system.isAdaScript,
              immersive: project.openXR.enabled,
              onAttemptStart: { [weak self] in
                guard let self, self.projectURL == projectURL, selectedAndroidTargetID == target.id else {
                  throw CancellationError()
                }
                androidDiscoveryTask?.cancel()
                androidRunningSession = session
                androidStopNeedsRecovery = false
                selectedAndroidTargetID = connected.id
                lastSelectedAndroidTarget = connected
                androidTargets.removeAll { $0.id == target.id || $0.id == connected.id }
                androidTargets.append(connected)
              },
              log: log
            )
            androidRunningSession?.processID = processID
            try Task.checkCancellation()
            guard self.projectURL == projectURL, selectedAndroidTargetID == connected.id else {
              throw CancellationError()
            }
            workspaceStatus = .running("Android · \(target.name)")
          } else {
            workspaceStatus = .ready
            _ = EditorPlatformFileActions.reveal(apk)
          }
          buildActivity?.finish(succeeded: true)
          finishWorkspaceActivity(activity, succeeded: true)
        } catch is CancellationError {
          if launch { await cleanUpAndroidLaunch() }
          workspaceStatus = .cancelled
          buildActivity?.finish(succeeded: false)
          finishWorkspaceActivity(activity, succeeded: false, detail: "Cancelled")
        } catch {
          if launch { await cleanUpAndroidLaunch() }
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

  #if os(macOS) || os(Windows) || os(Linux)
  private nonisolated static func stopAndroidSession(_ session: EditorAndroidRunSession) async throws {
    let tools = EditorAndroidTools()
    try await tools.verify(session.target, serial: session.serial, configuration: session.configuration, at: session.projectURL)
    try await tools.stop(
      applicationID: session.applicationID, serial: session.serial, processID: session.processID,
      configuration: session.configuration, at: session.projectURL
    )
  }

  private func cleanUpAndroidLaunch() async {
    guard let session = androidRunningSession else {
      return
    }
    do {
      // The launch task may already be cancelled. Cleanup still has to reach ADB.
      try await Task { try await Self.stopAndroidSession(session) }.value
      androidRunningSession = nil
      androidStopNeedsRecovery = false
    } catch {
      androidStopNeedsRecovery = true
      appendOutput(L10n.text("Could not stop the Android game: \(error.localizedDescription)"))
    }
    refreshAndroidTargets()
  }
  #endif

  func forgetAndroidRun() {
    guard androidStopNeedsRecovery, workspaceTask == nil else {
      return
    }
    androidRunningSession = nil
    androidStopNeedsRecovery = false
    workspaceStatus = .ready
    footer.setWorkspaceFooterTitle(workspaceStatus.title)
  }

  func stopAndroidRun() {
    #if os(macOS) || os(Windows) || os(Linux)
      guard let session = androidRunningSession, workspaceTask == nil else {
        return
      }
      workspaceTask = Task { [weak self] in
        guard let self else {
          return
        }
        defer { workspaceTask = nil }
        do {
          try await Self.stopAndroidSession(session)
          androidRunningSession = nil
          androidStopNeedsRecovery = false
          workspaceStatus = .ready
          appendOutput("Stopped Android game on \(session.serial).")
        } catch {
          workspaceStatus = .failed(error.localizedDescription)
          appendOutput("Could not stop the Android game: \(error.localizedDescription)")
          androidStopNeedsRecovery = true
          refreshAndroidTargets()
        }
        footer.setWorkspaceFooterTitle(workspaceStatus.title)
      }
    #endif
  }
}
