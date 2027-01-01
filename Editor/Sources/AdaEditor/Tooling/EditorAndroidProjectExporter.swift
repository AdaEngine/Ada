#if os(macOS) || os(Windows) || os(Linux)
  import Foundation

  actor EditorAndroidProjectExporter {
    private let runner: any EditorProcessRunning
    init(runner: any EditorProcessRunning = EditorProcessRunner()) { self.runner = runner }

    func export(
      project: AdaProject, at root: URL, to output: URL, sdk: EditorBuildSDK,
      configuration: EditorAndroidConfiguration, abi: String = "arm64-v8a", product: String? = nil,
      buildConfiguration: String? = nil, scratchDirectory: URL? = nil, reportsScriptWarnings: Bool = true,
      log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void = { _ in }
    ) async throws -> URL {
      guard EditorDistribution.current.supportsSwiftProjects else {
        throw EditorPreviewBuildFailure(
          message: "Android export requires standalone macOS Ada Studio.")
      }
      guard !project.openXR.enabled || abi == "arm64-v8a" else {
        throw EditorPreviewBuildFailure(message: "OpenXR requires an ARM64 headset.")
      }
      let buildConfiguration = buildConfiguration ?? project.build.configuration ?? "debug"
      var configuration = configuration
      if project.openXR.enabled {
        configuration.environment["ADAENGINE_OPENXR"] = "1"
        let staged = sdk.engineRoot.deletingLastPathComponent().appendingPathComponent("SAGA")
        if configuration.environment["ADAENGINE_SAGA_PACKAGE_PATH"] == nil,
           FileManager.default.fileExists(atPath: staged.appendingPathComponent("Package.swift").path) {
          configuration.environment["ADAENGINE_SAGA_PACKAGE_PATH"] = staged.path
        }
      }
      configuration.environment["ADAENGINE_PACKAGE_PATH"] = sdk.engineRoot.path
      configuration.environment["ADAENGINE_GRAVITY_PACKAGE_PATH"] = sdk.compilerRoot.path
      try configuration.validateBuildTools(engineRoot: sdk.engineRoot)
      let applicationID = EditorAndroidConfiguration.applicationID(
        for: project.project.name ?? root.lastPathComponent)
      let scratch = scratchDirectory ?? root.appendingPathComponent(".ada/android-build")
      if project.build.system.isAdaScript {
        #if canImport(GravityAOT)
          let options = EditorAdaScriptNativeExportOptions(
            destination: .android, gravityRoot: sdk.compilerRoot, engineRoot: sdk.engineRoot,
            swiftExecutable: configuration.swift,
            configuration: buildConfiguration == "release" ? .release : .debug,
            engineVersion: sdk.engineVersion,
            reportsScriptWarnings: reportsScriptWarnings,
            scratchDirectory: scratch,
            androidConfiguration: configuration, androidABI: abi,
            androidApplicationID: applicationID,
            androidSigningKey: root.appendingPathComponent(".ada/android-signing/debug.keystore"))
          return try await EditorAdaScriptNativeExporter(runner: runner).export(
            project: project, at: root, to: output, options: options, log: log)
        #else
          throw EditorPreviewBuildFailure(
            message: "This Studio build does not include AdaScript AOT export.")
        #endif
      }
      try await EditorWindowsGameExportError.validateOtherPlatform(at: root)
      let root = root.resolvingSymlinksInPath()
      let output = output.standardizedFileURL
      guard output != root, !root.path.hasPrefix(output.path + "/"), !output.path.contains("/.ada/")
      else {
        throw EditorPreviewBuildFailure(
          message: "Android export output must be separate from project sources and build caches.")
      }
      let description = await runner.run(
        EditorProcessCommand(
          executablePath: configuration.swift,
          arguments: ["package", "describe", "--type", "json"],
          workingDirectory: root,
          environment: [
            "ADAENGINE_ANDROID": "0", "ADAENGINE_HEADLESS": "1", "ADAENGINE_PACKAGE_PATH": sdk.engineRoot.path,
            "ADAENGINE_GRAVITY_PACKAGE_PATH": sdk.compilerRoot.path,
          ]), output: log)
      try Task.checkCancellation()
      guard description.succeeded,
        let model = SwiftPackageModel.parse(from: description.standardOutput),
        let product = product ?? project.run.executable ?? model.executableProducts.first?.name
      else {
        throw EditorPreviewBuildFailure(
          message: "Cannot inspect the Swift game package. \(description.standardError)")
      }
      let parent = output.deletingLastPathComponent()
      try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
      let stage = parent.appendingPathComponent(".ada-android-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: stage) }
      try copyProject(root, to: stage, excluding: output)
      try EditorAndroidSwiftPackage.prepare(
        at: stage, originalRoot: root, engineRoot: sdk.engineRoot, model: model, product: product,
        compilerRoot: sdk.compilerRoot, immersive: project.openXR.enabled)
      _ = try await Self.buildAPK(
        at: stage, product: product, applicationID: applicationID,
        label: project.project.displayName ?? product,
        engineRoot: sdk.engineRoot, configuration: configuration, abi: abi, scratch: scratch,
        buildConfiguration: buildConfiguration,
        signingKey: root.appendingPathComponent(".ada/android-signing/debug.keystore"),
        openXR: project.openXR, runner: runner, log: log)
      try Data(
        "{\"version\":1,\"applicationID\":\(String(reflecting: applicationID)),\"product\":\(String(reflecting: product))}"
          .utf8
      )
      .write(to: stage.appendingPathComponent("ada-android-export.json"))
      try Task.checkCancellation()
      try Self.publish(stage: stage, output: output)
      return output
    }

    static func buildAPK(
      at package: URL, product: String, applicationID: String, label: String, engineRoot: URL,
      configuration: EditorAndroidConfiguration, abi: String, scratch: URL,
      buildConfiguration: String = "debug", signingKey: URL? = nil,
      openXR: ProjectOpenXR = ProjectOpenXR(), nativeExtensions: Bool = false,
      runner: any EditorProcessRunning,
      log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void
    ) async throws -> URL {
      let output = package.appendingPathComponent("android")
      let signingArguments = signingKey.map { ["--debug-keystore", $0.path] } ?? []
      var command = EditorProcessCommand(
        executablePath: EditorHostTools.executable("python3", windowsName: "python.exe"),
        arguments: [
          engineRoot.appendingPathComponent("Tools/Android/android.py").path,
          "build", "--package", package.path, "--product", product, "--application-id",
          applicationID, "--label", label,
          "--abi", abi, "--configuration", buildConfiguration, "--scratch", scratch.path,
          "--output", output.path,
        ] + signingArguments + openXR.arguments + (nativeExtensions ? ["--native-extensions"] : []),
        workingDirectory: package, environment: configuration.environment)
      #if os(Windows)
      command = EditorWindowsBuildWorker.androidCommand(
        package: package, product: product, applicationID: applicationID, label: label,
        engineRoot: engineRoot, configuration: configuration, abi: abi, scratch: scratch,
        buildConfiguration: buildConfiguration, signingKey: signingKey, openXR: openXR,
        nativeExtensions: nativeExtensions)
      #endif
      let result = await runner.run(command, output: log)
      try Task.checkCancellation()
      guard result.succeeded else {
        throw EditorPreviewBuildFailure(message: result.combinedOutput)
      }
      let apk = output.appendingPathComponent(product + "-" + buildConfiguration + ".apk")
      guard FileManager.default.fileExists(atPath: apk.path) else {
        throw EditorPreviewBuildFailure(message: "Android build did not produce an APK.")
      }
      return apk
    }

    static func apk(in output: URL) throws -> URL {
      let files = try FileManager.default.contentsOfDirectory(
        at: output.appendingPathComponent("android"), includingPropertiesForKeys: nil)
      let apks = files.filter {
        $0.pathExtension == "apk"
          && ($0.lastPathComponent.hasSuffix("-debug.apk")
            || $0.lastPathComponent.hasSuffix("-release.apk"))
      }
      guard apks.count == 1, let apk = apks.first else {
        throw EditorPreviewBuildFailure(message: "The export does not contain one signed game APK.")
      }
      return apk
    }

    private func copyProject(_ root: URL, to stage: URL, excluding output: URL) throws {
      var directories = [root]
      var count = 0
      while let directory = directories.popLast() {
        count += 1
        guard count <= 10_000 else { throw EditorPreviewBuildFailure(message: "The project contains too many directories to export.") }
        for source in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) {
          let name = source.lastPathComponent
          if name.hasPrefix(".build")
            || [".git", ".lore", ".ada", ".swiftpm", ".codegraph", "Exports"].contains(name)
            || source.standardizedFileURL == output || source.standardizedFileURL == stage
          {
            continue
          }
          let relative = String(source.path.dropFirst(root.path.count + 1))
          let target = stage.appendingPathComponent(relative)
          let properties = try source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
          guard properties.isSymbolicLink != true else { throw EditorPreviewBuildFailure(message: "Android export cannot copy a symbolic link: \(source.path)") }
          if properties.isDirectory == true {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            directories.append(source)
          } else {
            try FileManager.default.createDirectory(
              at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: target)
          }
        }
      }
    }

    private static func publish(stage: URL, output: URL) throws {
      let backup = output.deletingLastPathComponent().appendingPathComponent(
        ".ada-android-backup-\(UUID().uuidString)")
      let existed = FileManager.default.fileExists(atPath: output.path)
      if existed {
        guard
          FileManager.default.fileExists(
            atPath: output.appendingPathComponent("ada-android-export.json").path)
        else {
          throw EditorPreviewBuildFailure(
            message: "Existing output is not an Android game export: \(output.path)")
        }
        try FileManager.default.moveItem(at: output, to: backup)
      }
      do { try FileManager.default.moveItem(at: stage, to: output) } catch {
        if existed { try? FileManager.default.moveItem(at: backup, to: output) }
        throw error
      }
      if existed { try? FileManager.default.removeItem(at: backup) }
    }
  }
#endif
