import Foundation

struct EditorAndroidTarget: Identifiable, Equatable, Sendable {
  enum Kind: Equatable, Sendable { case device, emulator }
  let id: String
  let name: String
  let kind: Kind
  let serial: String?
  let avd: String?
  let state: String
  func validateHeadset(_ profile: ProjectOpenXR.Profile) throws {
    let model = name.components(separatedBy: " (").first?.lowercased() ?? ""
    guard kind == .device, state == "device", serial != nil,
          !(profile == .quest && model.contains("pico")),
          !(profile == .pico && model.contains("quest")) else {
      throw EditorPreviewBuildFailure(message: "Select an authorized headset matching the OpenXR profile.")
    }
  }

  var isAvailable: Bool { state == "device" || avd != nil }
  var title: String { name + (serial == nil ? " · Start emulator" : " · " + state) }

  func connected(at serial: String, avd: String? = nil) -> Self {
    let profile = avd ?? self.avd
    let identity = profile.map { "avd:" + $0 + ":" + serial } ?? id
    return Self(id: identity, name: profile ?? name, kind: kind, serial: serial, avd: profile, state: "device")
  }
}

struct EditorAndroidConfiguration: Equatable, Sendable {
  static let preferenceKey = "AdaStudio.Android.Tools"
  static let fields: [(String, String)] = [
    ("ANDROID_HOME", "Android SDK"), ("ANDROID_NDK_HOME", "Android NDK"),
    ("JAVA_HOME", "JDK home"), ("GRADLE_EXECUTABLE", "Gradle executable (optional)"),
    ("ANDROID_BUILD_TOOLS_VERSION", "Android build-tools version"),
    ("ANDROID_AVD_HOME", "Emulator data directory"),
    ("SWIFT_ANDROID_SWIFT", "Swift 6.4 executable"),
    ("SWIFT_ANDROID_SDKS_PATH", "Swift Android SDKs"),
    ("SWIFT_ANDROID_SDK", "Swift Android SDK identifier"),
    ("ADAENGINE_SAGA_PACKAGE_PATH", "SAGA checkout (optional)"),
  ]
  var environment: [String: String]

  static func load(
    engineRoot: URL? = nil, environment: [String: String] = ProcessInfo.processInfo.environment,
    preferences: [String: String]? = UserDefaults.standard.dictionary(forKey: preferenceKey)
      as? [String: String]
  ) -> Self {
    var values: [String: String] = [:]
    let fieldNames = Set(fields.map(\.0))
    // Development-only defaults are data, never sourced or executed as shell code.
    if let engineRoot,
      let data = try? String(
        contentsOf: engineRoot.appendingPathComponent(".build-android/local-env.sh"),
        encoding: .utf8)
    {
      for line in data.split(separator: "\n") where line.hasPrefix("export ") {
        let pair = line.dropFirst(7).split(separator: "=", maxSplits: 1).map(String.init)
        if pair.count == 2, fieldNames.contains(pair[0]) {
          values[pair[0]] = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
      }
    }
    for (key, value) in environment where fieldNames.contains(key) && !value.isEmpty {
      values[key] = value
    }
    for (key, value) in preferences ?? [:] where fieldNames.contains(key) && !value.isEmpty {
      values[key] = value
    }
    #if os(iOS) || os(tvOS) || os(visionOS)
      let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    #else
      let home = FileManager.default.homeDirectoryForCurrentUser
    #endif
    #if os(Windows)
    let androidDefault = URL(fileURLWithPath: environment["LOCALAPPDATA"] ?? home.appendingPathComponent("AppData/Local").path)
        .appendingPathComponent("Android/Sdk").path
    #elseif os(Linux)
    let androidDefault = home.appendingPathComponent("Android/Sdk").path
    #else
    let androidDefault = home.appendingPathComponent("Library/Android/sdk").path
    #endif
    values["ANDROID_HOME"] = values["ANDROID_HOME"] ?? androidDefault
    values["SWIFT_ANDROID_SDK"] = values["SWIFT_ANDROID_SDK"] ?? "swift-6.4.0-RELEASE_android"
    values["SWIFT_ANDROID_SDKS_PATH"] =
      values["SWIFT_ANDROID_SDKS_PATH"]
      ?? home.appendingPathComponent("Library/org.swift.swiftpm/swift-sdks").path
    #if os(Windows)
    let defaultSwift = EditorHostTools.executable("swift")
    #else
    let defaultSwift = home.appendingPathComponent(
        "Library/Developer/Toolchains/swift-6.4.0-RELEASE.xctoolchain/usr/bin/swift"
      ).path
    #endif
    values["SWIFT_ANDROID_SWIFT"] = values["SWIFT_ANDROID_SWIFT"] ?? defaultSwift
    if values["JAVA_HOME"] == nil {
      let jdk = "/Applications/Android Studio.app/Contents/jbr/Contents/Home"
      if FileManager.default.isExecutableFile(atPath: jdk + "/bin/java") { values["JAVA_HOME"] = jdk }
    }
    var toolPaths: [String] = []
    if let jdk = values["JAVA_HOME"] { toolPaths.append(URL(fileURLWithPath: jdk).appendingPathComponent("bin").path) }
    if let gradle = values["GRADLE_EXECUTABLE"] { toolPaths.append(URL(fileURLWithPath: gradle).deletingLastPathComponent().path) }
    #if os(Windows)
    let separator = ";"
    #else
    let separator = ":"
    #endif
    if !toolPaths.isEmpty { values["PATH"] = (toolPaths + [EditorHostTools.environmentValue("PATH", in: environment) ?? ""]).joined(separator: separator) }
    if values["ANDROID_NDK_HOME"] == nil, let sdk = values["ANDROID_HOME"] {
      let ndks =
        (try? FileManager.default.contentsOfDirectory(
          at: URL(fileURLWithPath: sdk).appendingPathComponent("ndk"),
          includingPropertiesForKeys: nil)) ?? []
      values["ANDROID_NDK_HOME"] =
        ndks.sorted {
          $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }.last?.path
    }
    if let saga = values["ADAENGINE_SAGA_PACKAGE_PATH"] {
      values["ADAENGINE_SAGA_PACKAGE_PATH"] = absoluteSAGAPath(saga)
    }
    values["ADAENGINE_ANDROID"] = "1"
    values["ADAENGINE_HEADLESS"] = "0"
    return Self(environment: values)
  }

  static func absoluteSAGAPath(
    _ path: String,
    relativeTo directory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
  ) -> String {
    let expanded = (path as NSString).expandingTildeInPath
    #if os(Windows)
      // Absolute Linux paths are interpreted by the WSL worker.
      if expanded.hasPrefix("/") {
        return expanded
      }
    #endif
    return URL(fileURLWithPath: expanded, relativeTo: directory).standardizedFileURL.path
  }

  var adb: String {
    #if os(Windows)
    let name = "platform-tools/adb.exe"
    #else
    let name = "platform-tools/adb"
    #endif
    return URL(fileURLWithPath: environment["ANDROID_HOME"] ?? "").appendingPathComponent(name).path
  }
  var emulator: String {
    #if os(Windows)
    let name = "emulator/emulator.exe"
    #else
    let name = "emulator/emulator"
    #endif
    return URL(fileURLWithPath: environment["ANDROID_HOME"] ?? "").appendingPathComponent(name).path
  }
  var swift: String { environment["SWIFT_ANDROID_SWIFT"] ?? "swift" }

  func validateBuildTools(engineRoot: URL) throws {
    #if os(Windows)
    let required = ["ANDROID_HOME"]
    #else
    let required = [
      "SWIFT_ANDROID_SWIFT", "SWIFT_ANDROID_SDKS_PATH", "ANDROID_HOME", "ANDROID_NDK_HOME",
    ]
    #endif
    for key in required {
      guard let path = environment[key], FileManager.default.fileExists(atPath: path) else {
        throw EditorPreviewBuildFailure(
          message: "Configure \(key) in Settings → Build & Export → Android. The path is missing or unavailable.")
      }
    }
    #if !os(Windows)
      if let saga = environment["ADAENGINE_SAGA_PACKAGE_PATH"],
        !FileManager.default.fileExists(atPath: URL(fileURLWithPath: saga).appendingPathComponent("Package.swift").path)
      {
        throw EditorPreviewBuildFailure(message: "The configured SAGA checkout is missing Package.swift: \(saga)")
      }
    #endif
    guard
      FileManager.default.fileExists(
        atPath: engineRoot.appendingPathComponent("Tools/Android/android.py").path)
    else {
      throw EditorPreviewBuildFailure(
        message: "This Studio build SDK does not include Android export tools.")
    }
  }

  static func applicationID(for name: String) -> String {
    let slug = name.lowercased().replacingOccurrences(
      of: "[^a-z0-9_]", with: "_", options: .regularExpression)
    var hash: UInt32 = 2_166_136_261
    for byte in name.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
    return "org.adaengine.games.g_" + String(slug.prefix(48)) + "_" + String(hash, radix: 16)
  }
}

#if os(macOS) || os(Windows) || os(Linux)
  actor EditorAndroidTools {
    private let runner: any EditorProcessRunning
    private var emulators: [String: Process] = [:]
    init(runner: any EditorProcessRunning = EditorProcessRunner()) { self.runner = runner }

    static func parseDevices(_ text: String) -> [EditorAndroidTarget] {
      text.split(whereSeparator: \.isNewline).compactMap { line in
        let fields = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard fields.count >= 2, !line.hasPrefix("List "), !line.hasPrefix("*"),
          ["device", "offline", "unauthorized", "no"].contains(fields[1])
        else { return nil }
        let serial = fields[0]
        let model =
          fields.first(where: { $0.hasPrefix("model:") }).map {
            String($0.dropFirst(6)).replacingOccurrences(of: "_", with: " ")
          } ?? serial
        return EditorAndroidTarget(
          id: "device:" + serial, name: model + " (" + serial + ")",
          kind: serial.hasPrefix("emulator-") ? .emulator : .device,
          serial: serial, avd: nil, state: fields[1])
      }
    }

    func discover(configuration: EditorAndroidConfiguration, at root: URL) async throws
      -> [EditorAndroidTarget]
    {
      let devices = try await execute(
        configuration.adb, ["devices", "-l"], configuration: configuration, at: root)
      var targets = Self.parseDevices(devices.standardOutput)
      var runningNames: [Int: String] = [:]
      for (index, target) in targets.enumerated() where target.kind == .emulator && target.state == "device" {
        if let serial = target.serial,
          let result = try? await execute(
            configuration.adb, ["-s", serial, "emu", "avd", "name"], configuration: configuration,
            at: root),
          let name = result.standardOutput.split(whereSeparator: \.isNewline).first
        {
          runningNames[index] = String(name)
        }
      }
      let liveProfiles = Set(runningNames.values)
      for (index, avd) in runningNames {
        let target = targets[index]
        guard let serial = target.serial else { continue }
        // Each live instance has its own identity, even when it is the only one.
        targets[index] = target.connected(at: serial, avd: avd)
      }
      guard FileManager.default.isExecutableFile(atPath: configuration.emulator) else {
        return targets
      }
      let avds: EditorProcessResult
      do {
        avds = try await execute(
          configuration.emulator, ["-list-avds"], configuration: configuration, at: root)
      } catch {
        try Task.checkCancellation()
        if !targets.isEmpty { return targets }
        throw error
      }
      for name in avds.standardOutput.split(whereSeparator: \.isNewline).map(String.init)
      where !name.isEmpty && !liveProfiles.contains(name) {
        targets.append(
          EditorAndroidTarget(
            id: "avd:" + name, name: name, kind: .emulator, serial: nil, avd: name, state: "stopped"
          ))
      }
      targets.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
      return targets
    }

    func resolve(
      _ target: EditorAndroidTarget, configuration: EditorAndroidConfiguration, at root: URL,
      log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void
    ) async throws -> String {
      if let serial = target.serial {
        guard target.state == "device" else {
          throw EditorPreviewBuildFailure(
            message:
              "Android device \(serial) is \(target.state). Authorize USB debugging and reconnect it."
          )
        }
        try await verify(target, serial: serial, configuration: configuration, at: root)
        return serial
      }
      guard let name = target.avd else {
        throw EditorPreviewBuildFailure(message: "Select an Android device or emulator.")
      }
      let devices = try await discover(configuration: configuration, at: root)
      let running = devices.filter { $0.avd == name && $0.serial != nil && $0.isAvailable }
      guard running.count <= 1 else {
        throw EditorPreviewBuildFailure(message: "Multiple instances of \(name) are running. Choose a specific emulator in Run Destination.")
      }
      if let serial = running.first?.serial {
        try await verify(target, serial: serial, configuration: configuration, at: root)
        return serial
      }
      let usedPorts = Set(
        devices.compactMap { $0.serial?.replacingOccurrences(of: "emulator-", with: "") }
          .compactMap(Int.init))
      guard
        let port = stride(from: 5554, through: 5680, by: 2).first(where: { !usedPorts.contains($0) }
        )
      else {
        throw EditorPreviewBuildFailure(message: "No Android emulator port is available.")
      }
      let serial = "emulator-\(port)"
      let process = Process()
      process.executableURL = URL(fileURLWithPath: configuration.emulator)
      process.arguments = ["-avd", name, "-port", String(port), "-no-snapshot-load"]
      process.environment = ProcessInfo.processInfo.environment.merging(configuration.environment) {
        _, value in value
      }
      let logDirectory = root.appendingPathComponent(".ada/android-logs")
      try FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
      let logURL = logDirectory.appendingPathComponent(UUID().uuidString + ".log")
      FileManager.default.createFile(atPath: logURL.path, contents: nil)
      let handle = try FileHandle(forWritingTo: logURL)
      process.standardOutput = handle
      process.standardError = handle
      try process.run()
      emulators[serial] = process
      await log(
        EditorProcessOutputEvent(
          stream: .standardOutput, text: "Starting Android emulator \(name). Log: \(logURL.path)\n")
      )
      do {
        for _ in 0..<120 {
          try Task.checkCancellation()
          guard process.isRunning else {
            throw EditorPreviewBuildFailure(
              message: "Android emulator exited before boot. See \(logURL.path).")
          }
          if let result = try? await execute(
            configuration.adb, ["-s", serial, "shell", "getprop", "sys.boot_completed"],
            configuration: configuration, at: root),
            result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines) == "1"
          {
            try handle.close()
            return serial
          }
          try await Task.sleep(for: .seconds(1))
        }
        throw EditorPreviewBuildFailure(
          message: "Android emulator did not finish booting. See \(logURL.path).")
      } catch {
        if process.isRunning { process.terminate() }
        emulators[serial] = nil
        try? handle.close()
        throw error
      }
    }

    func verify(
      _ target: EditorAndroidTarget, serial: String, configuration: EditorAndroidConfiguration, at root: URL
    ) async throws {
      let state = try await execute(configuration.adb, ["-s", serial, "get-state"], configuration: configuration, at: root)
      guard state.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines) == "device" else {
        throw EditorPreviewBuildFailure(message: "Android device \(serial) is unavailable.")
      }
      if let name = target.avd {
        let listing = try await execute(configuration.adb, ["-s", serial, "emu", "avd", "name"], configuration: configuration, at: root)
        guard listing.standardOutput.split(whereSeparator: \.isNewline).first.map(String.init) == name else {
          throw EditorPreviewBuildFailure(message: "Selected Android emulator \(name) is unavailable.")
        }
      }
    }

    func abi(serial: String, configuration: EditorAndroidConfiguration, at root: URL) async throws
      -> String
    {
      let value = try await execute(
        configuration.adb, ["-s", serial, "shell", "getprop", "ro.product.cpu.abi"],
        configuration: configuration, at: root)
      let abi = value.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
      guard ["arm64-v8a", "x86_64"].contains(abi) else {
        throw EditorPreviewBuildFailure(
          message: "Android ABI \(abi) is unsupported. Use an ARM64 or x86_64 device.")
      }
      return abi
    }

    func install(
      apk: URL, serial: String, configuration: EditorAndroidConfiguration, at root: URL,
      log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void = { _ in }
    ) async throws {
      guard !serial.isEmpty, apk.isFileURL, apk.pathExtension.lowercased() == "apk",
        (try? apk.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
        FileManager.default.isReadableFile(atPath: apk.path) else {
        throw EditorPreviewBuildFailure(message: "Choose a readable APK file.")
      }
      let state = try await execute(configuration.adb, ["-s", serial, "get-state"], configuration: configuration, at: root)
      guard state.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines) == "device" else {
        throw EditorPreviewBuildFailure(message: "Authorize USB debugging and reconnect the device.")
      }
      let result = try await execute(configuration.adb, ["-s", serial, "install", "--no-incremental", "-r", apk.path],
                                     configuration: configuration, at: root, log: log)
      guard result.standardOutput.split(whereSeparator: \.isNewline).contains("Success") else {
        throw EditorPreviewBuildFailure(message: result.combinedOutput)
      }
    }

    @discardableResult
    func launch(
      apk: URL, applicationID: String, serial: String, configuration: EditorAndroidConfiguration,
      at root: URL,
      requiresAOTReady: Bool = false, immersive: Bool = false,
      onAttemptStart: @MainActor @Sendable () throws -> Void = {},
      log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void = { _ in }
    ) async throws -> String {
      try await install(apk: apk, serial: serial, configuration: configuration, at: root, log: log)
      _ = try await execute(
        configuration.adb, ["-s", serial, "shell", "am", "force-stop", applicationID],
        configuration: configuration, at: root, log: log)
      var logWindow: [String] = []
      if immersive {
        let clock = try await execute(configuration.adb, ["-s", serial, "shell", "date", "+%s.%N"], configuration: configuration, at: root)
        let since = clock.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Double(since) != nil else { throw EditorPreviewBuildFailure(message: "Could not read the headset clock.") }
        logWindow = ["-T", since]
      }
      var processID = ""
      try Task.checkCancellation()
      try await onAttemptStart()
      try Task.checkCancellation()
      do {
        // Wait for the remote start before cancellation can trigger force-stop.
        _ = try await Task {
          try await execute(
            configuration.adb,
            [
              "-s", serial, "shell", "am", "start", "-W", "-n",
              applicationID + "/android.app.NativeActivity",
            ], configuration: configuration, at: root, log: log)
        }.value
        for _ in 0..<30 {
          try Task.checkCancellation()
          let pid = await runner.run(
            EditorProcessCommand(
              executablePath: configuration.adb,
              arguments: ["-s", serial, "shell", "pidof", applicationID], workingDirectory: root,
              environment: configuration.environment))
          if pid.succeeded {
            processID = pid.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            if !processID.isEmpty { break }
          }
          try await Task.sleep(for: .milliseconds(300))
        }
        guard !processID.isEmpty else {
          throw EditorPreviewBuildFailure(
            message: "Android did not start \(applicationID). Check logcat.")
        }
        var ready = false
        for _ in 0..<45 {
          try Task.checkCancellation()
          let logs = try await execute(
            configuration.adb,
            ["-s", serial, "logcat", "-d", "--pid=" + processID] + logWindow + ["-s", "AdaEngine:V"],
            configuration: configuration, at: root)
          if logs.standardOutput.contains("Android app failed:")
            || logs.standardOutput.contains("OpenXR startup or presentation failed:")
            || logs.standardOutput.contains("[AdaScript AOT] Startup failed:")
          {
            throw EditorPreviewBuildFailure(message: logs.standardOutput)
          }
          if logs.standardOutput.contains(immersive ? "OpenXR stereo frame submitted" : "Android frame loop started"),
            !requiresAOTReady || logs.standardOutput.contains("Native game ready")
          {
            let current = try await execute(configuration.adb, ["-s", serial, "shell", "pidof", applicationID],
                                            configuration: configuration, at: root)
            guard current.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines) == processID else { break }
            ready = true
            break
          }
          _ = try await execute(
            configuration.adb, ["-s", serial, "shell", "pidof", applicationID],
            configuration: configuration, at: root)
          try await Task.sleep(for: .seconds(1))
        }
        guard ready else {
          throw EditorPreviewBuildFailure(
            message: "Android app did not finish engine startup. Check logcat for \(applicationID).")
        }
        await log(
          EditorProcessOutputEvent(
            stream: .standardOutput, text: "Android app running on \(serial), PID \(processID).\n"))
        try Task.checkCancellation()
        return processID
      } catch {
        await cleanUpRun(applicationID: applicationID, serial: serial, processID: processID, configuration: configuration, at: root, log: log)
        throw error
      }
    }

    /// The launch task may already be cancelled. Limit cleanup to this package on the original device.
    func cleanUpRun(applicationID: String, serial: String, processID: String,
                    configuration: EditorAndroidConfiguration, at root: URL,
                    log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void) async {
      let confirmed = await Task {
        guard !processID.isEmpty else { return false }
        do {
          try await stop(applicationID: applicationID, serial: serial, processID: processID, configuration: configuration, at: root)
          return true
        } catch {
          return false
        }
      }.value
      if !confirmed {
        let warning = await MainActor.run { L10n.tr("Studio could not confirm that the app stopped. Check the device and close the app if needed.") }
        await log(EditorProcessOutputEvent(stream: .standardError, text: warning + "\n"))
      }
    }

    func stop(
      applicationID: String, serial: String, processID: String = "", configuration: EditorAndroidConfiguration, at root: URL
    ) async throws {
      if !processID.isEmpty {
        let current = await runner.run(EditorProcessCommand(
          executablePath: configuration.adb, arguments: ["-s", serial, "shell", "pidof", applicationID],
          workingDirectory: root, environment: configuration.environment))
        let actual = current.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.exitCode == 1, current.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        guard current.succeeded else {
          throw EditorPreviewBuildFailure(message: current.combinedOutput)
        }
        guard actual == processID else { return }
      }
      _ = try await execute(
        configuration.adb, ["-s", serial, "shell", "am", "force-stop", applicationID],
        configuration: configuration, at: root)
    }

    private func execute(
      _ executable: String, _ arguments: [String], configuration: EditorAndroidConfiguration,
      at root: URL,
      log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void = { _ in }
    ) async throws -> EditorProcessResult {
      try Task.checkCancellation()
      let result = await runner.run(
        EditorProcessCommand(
          executablePath: executable, arguments: arguments, workingDirectory: root,
          environment: configuration.environment), output: log)
      try Task.checkCancellation()
      guard result.succeeded else {
        let message = result.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        if arguments.contains("get-state") || message.contains("unauthorized") || message.contains("device offline") {
          throw EditorPreviewBuildFailure(message: "Authorize USB debugging and reconnect the device.")
        }
        if message.contains("INSTALL_FAILED_UPDATE_INCOMPATIBLE") {
          throw EditorPreviewBuildFailure(message: "Use an APK signed with the original key.")
        }
        if message.contains("INSTALL_FAILED_INSUFFICIENT_STORAGE") {
          throw EditorPreviewBuildFailure(message: "Free up space on the device and try again.")
        }
        throw EditorPreviewBuildFailure(
          message: message.isEmpty
            ? "Android command failed (\(result.exitCode)): \(arguments.joined(separator: " "))"
            : message)
      }
      return result
    }
  }
#endif
