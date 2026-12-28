#if os(macOS) || os(Windows) || os(Linux)
  @testable import AdaEditor
  @_spi(AdaEngine) import AdaEngine
  @_spi(Internal) @testable import AdaUI
  import Foundation
  import SwiftParser
  import Testing

  private actor APKRunner: EditorProcessRunning {
    var commands: [[String]] = []
    var warnings: [String] = []
    func recordWarning(_ text: String) { warnings.append(text) }
    let state: String
    let exitCode: Int32

    init(state: String, exitCode: Int32 = 0) {
      self.state = state
      self.exitCode = exitCode
    }

    func run(_ command: EditorProcessCommand) async -> EditorProcessResult {
      commands.append(command.arguments)
      let text = command.arguments.contains("get-state") || command.arguments.contains("pidof") ? state : "Success\n"
      return EditorProcessResult(command: command, exitCode: exitCode, standardOutput: text, standardError: "")
    }

    func cancelAll() async {}
  }

  @Suite("Studio Android export")
  struct EditorAndroidExportTests {
    @MainActor
    @Test func openXRControlsChangeTheProjectDraft() async throws {
      if unsafe RenderEngine.shared == nil {
        unsafe RenderEngine.configurations.preferredBackend = .headless
        RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "OpenXR settings")))
      }
      let model = EditorViewModel()
      let container = UIContainerView(rootView: VStack(alignment: .leading, spacing: 10) {
        EditorOpenXRSettings(model: model)
      }.theme(.adaEditor))
      container.frame = Rect(x: 0, y: 0, width: 520, height: 480)
      container.bounds.size = container.frame.size
      container.layoutIfNeeded()
      for option in ["Enabled", "Hands", "Grab", "Haptics"] {
        let control = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.OpenXR." + option))
        #expect(control.absoluteFrame.height >= 44)
      }
      _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.OpenXR.Enabled"))
      #expect(model.projectXR.enabled)
      for _ in 0..<8 {
        await Task.yield()
        container.layoutIfNeeded()
        container.update(1 / 60)
      }
      var profiles: ContextMenuPresentation?
      let previous = ContextMenuPresentationCenter.present
      defer { ContextMenuPresentationCenter.present = previous }
      ContextMenuPresentationCenter.present = { profiles = $0 }
      _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.OpenXR.Profile"))
      let choices = try #require(profiles?.items)
      #expect(choices.map(\.title) == ["Meta Quest 3 / 3S", "PICO 4"])
      #expect(choices.first?.isSelected == true)
      let selectPico = try #require(choices.last?.action)
      selectPico()
      #expect(model.projectXR.profile == .pico)
      _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.OpenXR.Hands"))
      #expect(!model.projectXR.handTracking)
      #expect(model.projectXR.handGrab)
      #expect(model.projectXR.arguments.contains("--no-hand-grab"))
    }

    @MainActor
    @Test func androidMenuAlignsActionsAndKeepsDeviceSelectionSeparate() throws {
      if unsafe RenderEngine.shared == nil {
        unsafe RenderEngine.configurations.preferredBackend = .headless
        RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "Android destinations")))
      }
      let targets = EditorAndroidTools.parseDevices("first device model:Quest_3\nsecond device model:PICO_4")
      let first = try #require(targets.first)
      let second = try #require(targets.last)
      var selected: String?
      var installed = false
      let menu = EditorRunDestinationMenu(
        selectedDestination: .android, onSelect: { _ in }, androidTargets: targets,
        selectedAndroidTargetID: first.id, androidStatus: L10n.tr("Authorize USB debugging and reconnect the device."), onSelectAndroid: { selected = $0.id },
        onRefreshAndroid: {}, canInstallAPK: true, onInstallAPK: { installed = true })
      let container = UIContainerView(rootView: menu.theme(.adaEditor))
      container.frame = Rect(x: 0, y: 0, width: 340, height: 480)
      container.bounds.size = container.frame.size
      container.layoutIfNeeded()
      let labels = container.viewTree.rootNode.uiCollectNodes { $0 is TextViewNode }.compactMap { $0 as? TextViewNode }
      let firstPlatform = try #require(EditorRunDestination.toolbarDestinations.first)
      let platform = try #require(labels.first { $0.selectableText == firstPlatform.pickerLabel })
      let install = try #require(labels.first { $0.selectableText == L10n.text("Install APK…") })
      let refresh = try #require(labels.first { $0.selectableText == L10n.text("Refresh") })
      let bounds = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.RunDestination.Menu"))
      #expect(refresh.visualAbsoluteFrame().maxX <= bounds.absoluteFrame.maxX)
      #expect(platform.visualAbsoluteFrame().minX >= bounds.absoluteFrame.minX)
      #expect(install.visualAbsoluteFrame().maxX <= bounds.absoluteFrame.maxX)
      _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Android.Target." + second.id))
      #expect(selected == second.id)
      #expect(!installed)
      _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Android.InstallAPK"))
      #expect(installed)
    }

    @Test func openXRProjectMetadataRoundTripsAndOldProjectsStayFlat() throws {
      let decoder = JSONDecoder()
      let legacy = try decoder.decode(AdaProject.self, from: Data(#"{"schemaVersion":3}"#.utf8))
      #expect(legacy.openXR.arguments.isEmpty)
      var project = legacy
      project.openXR.enabled = true
      project.openXR.profile = .pico
      project.openXR.handTracking = false
      project.openXR.haptics = false
      let restored = try decoder.decode(AdaProject.self, from: JSONEncoder().encode(project))
      #expect(restored.openXR == project.openXR)
      #expect(restored.openXR.arguments == ["--openxr", "pico", "--no-hand-tracking", "--no-hand-grab", "--no-haptics"])
      #expect(restored.openXR.handGrab)
      #expect(legacy.openXR.profile == .quest)
    }

    @Test(arguments: [AdaProjectBuildSystem.adaScript, .swiftpm])
    func openXRSettingsSurviveTargetChangesAndReopening(_ build: AdaProjectBuildSystem) throws {
      let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      let other = root.appendingPathComponent("Other")
      try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: root) }
      if build == .swiftpm {
        let manifest = """
        // swift-tools-version: 6.2
        import PackageDescription
        let package = Package(name: "Room", targets: [.executableTarget(name: "Room")])
        """
        for directory in [root, other] {
          try manifest.write(to: directory.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        }
      }
      var project = try ProjectSystem.createDefaultProject(at: root, buildSystem: build)
      _ = try ProjectSystem.createDefaultProject(at: other, buildSystem: build)
      project.ensureBuildTargets(defaultName: "Debug")
      let second = AdaProjectBuildTarget(name: "Release", project: project, product: nil)
      project.buildTargets.append(second)
      project.openXR.enabled = true
      project.openXR.profile = .pico
      project.openXR.handTracking = false
      let expected = project.openXR
      try project.activateBuildTarget(id: second.id)
      try ProjectSystem.saveProject(project, at: root)
      let restored = try ProjectSystem.loadProject(at: root)
      #expect(restored.openXR == expected)
      #expect(restored.activeBuildTargetID == second.id)
      #expect(try ProjectSystem.loadProject(at: other).openXR == ProjectOpenXR())
    }

    @Test func immersiveBuildRequiresAnImmersiveEntry() throws {
      let flat = ["@main struct Game: App {}"]
      #expect(throws: EditorPreviewBuildFailure.self) {
        try EditorAndroidAppBootstrap.prepare(flat, immersive: true)
      }
      let unused = [#"@_cdecl("ada_android_start") func start() { flat() }; func unused() { AndroidRuntime.startImmersive {} }"#]
      #expect(throws: EditorPreviewBuildFailure.self) {
        try EditorAndroidAppBootstrap.prepare(unused, immersive: true)
      }
      let xr = [#"@_cdecl("ada_android_start") public func start() { AndroidRuntime.startImmersive { } }"#]
      #expect(try EditorAndroidAppBootstrap.prepare(xr, immersive: true) == xr)
    }

    @Test func installOnlyPinsTheDeviceAndNeverLaunches() async throws {
      let root = FileManager.default.temporaryDirectory
      let file = root.appendingPathComponent("My game \(UUID()).apk")
      try Data("fixture".utf8).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let config = EditorAndroidConfiguration(environment: ["ANDROID_HOME": root.path])
      let runner = APKRunner(state: "device\n")
      try await EditorAndroidTools(runner: runner).install(apk: file, serial: "second", configuration: config, at: root)
      let commands = await runner.commands
      #expect(commands == [["-s", "second", "get-state"], ["-s", "second", "install", "--no-incremental", "-r", file.path]])
      let offline = APKRunner(state: "offline")
      await #expect(throws: EditorPreviewBuildFailure.self) {
        try await EditorAndroidTools(runner: offline).install(apk: file, serial: "second", configuration: config, at: root)
      }
      let attempted = await offline.commands
      #expect(attempted.count == 1)
    }

    @Test func cleanupPreservesOtherInstancesAndReportsDisconnection() async throws {
      let root = FileManager.default.temporaryDirectory
      let config = EditorAndroidConfiguration(environment: ["ANDROID_HOME": root.path])
      let lookup = ["-s", "quest", "shell", "pidof", "org.example.game"]
      let replaced = APKRunner(state: "22\n")
      let tools = EditorAndroidTools(runner: replaced)
      await tools.cleanUpRun(applicationID: "org.example.game", serial: "quest", processID: "", configuration: config, at: root) { event in
        if event.stream == .standardError { await replaced.recordWarning(event.text) }
      }
      let warnings = await replaced.warnings
      #expect(warnings.count == 1)
      try await tools.stop(applicationID: "org.example.game", serial: "quest", processID: "21", configuration: config, at: root)
      let commands = await replaced.commands
      #expect(commands == [lookup])

      let offline = APKRunner(state: "device offline", exitCode: 1)
      await #expect(throws: EditorPreviewBuildFailure.self) {
        try await EditorAndroidTools(runner: offline).stop(
          applicationID: "org.example.game", serial: "quest", processID: "21", configuration: config, at: root)
      }
      let failed = await offline.commands
      #expect(failed == [lookup])
      let current = APKRunner(state: "21\n")
      try await EditorAndroidTools(runner: current).stop(
        applicationID: "org.example.game", serial: "quest", processID: "21", configuration: config, at: root)
      let stopped = await current.commands
      #expect(stopped == [lookup, ["-s", "quest", "shell", "am", "force-stop", "org.example.game"]])
    }

    @Test func headsetProfileRejectsEmulatorsAndKnownMismatches() throws {
      let targets = EditorAndroidTools.parseDevices("one device model:Quest_3\ntwo device model:PICO_4\nemulator-5554 device")
      try #require(targets.count == 3)
      try targets[0].validateHeadset(.quest)
      try targets[1].validateHeadset(.pico)
      #expect(throws: EditorPreviewBuildFailure.self) { try targets[0].validateHeadset(.pico) }
      #expect(throws: EditorPreviewBuildFailure.self) { try targets[2].validateHeadset(.quest) }
    }

    #if canImport(GravityAOT)
    @Test(arguments: [false, true])
    func adaScriptXRUsesAuthoredSceneAndImmersiveEntry(interpreted: Bool) throws {
      var project = AdaProject(schemaVersion: 3)
      project.project.name = "VRGame"
      project.runtime.entry.scene = "Assets/Room.ascn"
      project.openXR.enabled = true
      let plugins = try EditorAdaScriptRuntimePluginResolver.resolve(project.runtime.plugins)
      let player = try EditorAdaScriptNativeExporter.player(
        project: project, sources: [], plugins: plugins, destination: .android, interpreted: interpreted)
      #expect(!Parser.parse(source: player).hasError)
      #expect(player.contains("AndroidRuntime.startImmersive"))
      #expect(player.contains("OpenXRHost.scenePlayer"))
      #expect(player.contains("ui.enableAdaScript(sourceRoot: assets)"))
      #expect(player.contains("app.insertResource(UIComponentRuntimeResource(ui))"))
      #expect(player.contains("scriptable-types.json") == interpreted)
      #expect(!player.contains("ScenePanelPlugin()"))
      #expect(player.contains("load(\"Room.ascn\")"))
    }
    #endif

    @Test func adbDestinationsKeepSerialAuthorizationAndKind() {
      let targets = EditorAndroidTools.parseDevices(
        """
        * daemon started successfully
        List of devices attached
        emulator-5556 device product:sdk model:Pixel_9 device:emu
        R58ABC unauthorized usb:1-3 model:Galaxy_S24
        phone2 offline
        """)
      #expect(targets.count == 3)
      #expect(targets[0].serial == "emulator-5556")
      #expect(targets[0].kind == .emulator)
      #expect(targets[1].kind == .device)
      #expect(!targets[1].isAvailable)
      #expect(!targets[2].isAvailable)
    }

    @Test func discoveryKeepsTheSameLiveEmulatorIDWhenAnotherInstanceCloses() async throws {
      let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      let configuration = EditorAndroidConfiguration(environment: ["ANDROID_HOME": root.path])
      let withTwo = EditorAndroidTools(runner: AndroidDiscoveryRunner(serials: ["emulator-5554", "emulator-5556"]))
      let withOne = EditorAndroidTools(runner: AndroidDiscoveryRunner(serials: ["emulator-5556"]))

      let simultaneous = try await withTwo.discover(configuration: configuration, at: root)
      let remaining = try await withOne.discover(configuration: configuration, at: root)
      let selected = try #require(simultaneous.first { $0.serial == "emulator-5556" })

      #expect(Set(simultaneous.map(\.id)).count == 2)
      #expect(selected.avd == "Pixel")
      #expect(remaining == [selected])
    }

    @Test func androidCLIOptionsAndMetadataRoundTrip() throws {
      #if os(macOS)
      let invocation = try EditorCLIInvocation(arguments: [
        "export", "--target", "android", "--device", "R58ABC", "--abi", "arm64-v8a", "--saga", "/src/SAGA",
      ])
      #expect(invocation.options["device"] == "R58ABC")
      #expect(invocation.options["saga"] == "/src/SAGA")
      #expect(throws: EditorCLIError.self) {
        try EditorCLIInvocation(arguments: [
          "export", "--target", "android", "--device", "R58ABC", "--emulator", "Pixel",
        ])
      }
      #expect(throws: EditorCLIError.self) {
        try EditorCLIInvocation(arguments: ["export", "--target", "macos", "--device", "R58ABC"])
      }
      #endif
      let encoded = try JSONEncoder().encode(AdaProjectRun(destination: .android))
      #expect(try JSONDecoder().decode(AdaProjectRun.self, from: encoded).destination == .android)
      #expect(
        EditorAndroidConfiguration.applicationID(for: "Space Game")
          == EditorAndroidConfiguration.applicationID(for: "Space Game"))
      #expect(
        EditorAndroidConfiguration.applicationID(for: "Игра")
          != EditorAndroidConfiguration.applicationID(for: "Game"))
    }

    @Test func androidBuildToolsUsePinnedSAGAUnlessOverridden() throws {
      let root = FileManager.default.temporaryDirectory.appendingPathComponent("Android Tools \(UUID())")
      defer { try? FileManager.default.removeItem(at: root) }
      let tool = root.appendingPathComponent("Tools/Android/android.py")
      try FileManager.default.createDirectory(at: tool.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data().write(to: tool)
      var environment = [
        "SWIFT_ANDROID_SWIFT": root.path,
        "SWIFT_ANDROID_SDKS_PATH": root.path,
        "ANDROID_HOME": root.path,
        "ANDROID_NDK_HOME": root.path,
        "ADAENGINE_SAGA_NATIVE": "1",
      ]
      let configuration = EditorAndroidConfiguration.load(engineRoot: root, environment: environment, preferences: [:])
      #expect(configuration.environment["ADAENGINE_SAGA_PACKAGE_PATH"] == nil)
      #expect(configuration.environment["ADAENGINE_SWAN_PACKAGE_PATH"] == nil)
      try configuration.validateBuildTools(engineRoot: root)

      try Data().write(to: root.appendingPathComponent("Package.swift"))
      environment["ADAENGINE_SAGA_PACKAGE_PATH"] = root.path
      let overridden = EditorAndroidConfiguration.load(engineRoot: root, environment: environment, preferences: [:])
      #expect(overridden.environment["ADAENGINE_SAGA_PACKAGE_PATH"] == root.path)
      try overridden.validateBuildTools(engineRoot: root)
    }

    @Test func relativeSAGACheckoutsAreAnchoredBeforeAndroidStaging() throws {
      let directory = FileManager.default.temporaryDirectory
      let path = "Local dependencies/SAGA"
      let invocation = try EditorCLIInvocation(arguments: ["export", "--target", "android", "--saga", path], directory: directory)
      #expect(invocation.options["saga"] == directory.appendingPathComponent(path).standardizedFileURL.path)
      let configuration = EditorAndroidConfiguration.load(environment: ["ADAENGINE_SAGA_PACKAGE_PATH": path], preferences: [:])
      let current = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
      #expect(configuration.environment["ADAENGINE_SAGA_PACKAGE_PATH"] == current.appendingPathComponent(path).standardizedFileURL.path)
    }

    @Test(arguments: [false, true])
    func stagedSwiftAppPreservesSourcesAndPreparesResources(manualEntry: Bool) async throws {
      let root = FileManager.default.temporaryDirectory.appendingPathComponent(
        "Android Rewrite \(UUID().uuidString)")
      let stage = root.appendingPathComponent("Stage")
      let original = root.appendingPathComponent("Original")
      defer { try? FileManager.default.removeItem(at: root) }
      for directory in [stage, original] {
        try FileManager.default.createDirectory(
          at: directory.appendingPathComponent("Sources/Game"), withIntermediateDirectories: true)
      }
      let source = """
        import AdaEngine
        // A comment containing @main must not become an entry point.
        \(manualEntry ? "" : "@main ")private struct Game: App {
            var body: some AppScene {
                WindowGroup(content: { Text("Hello") }, assetBundle: .module)
            }
        }
        """ + (manualEntry ? """

        #if os(Android)
        @_cdecl("ada_android_start")
        public func startAndroidGame() { AndroidRuntime.start { Game() } }
        #endif

        """ : "")
      let manifest = """
        // swift-tools-version: 6.2
        import PackageDescription
        let package = Package(name: "SpaceGame", products: [.executable(name: "Game", targets: ["Game"])], dependencies: [
          .package(name: "AdaEngine", path: "../../Engine")
        ], targets: [.executableTarget(name: "Game", dependencies: [.product(name: "AdaEngine", package: "AdaEngine")], sources: ["Game.swift"], resources: [.copy("Assets")])])
        """
      for directory in [stage, original] {
        try manifest.write(
          to: directory.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        try source.write(
          to: directory.appendingPathComponent("Sources/Game/Game.swift"), atomically: true,
          encoding: .utf8)
      }
      let model = SwiftPackageModel(
        name: "SpaceGame",
        products: [SwiftPackageProduct(name: "Game", type: "executable", targets: ["Game"])],
        targets: [
          SwiftPackageTarget(
            name: "Game", type: "executable", path: "Sources/Game", sources: ["Game.swift"],
            targetDependencies: [], productDependencies: ["AdaEngine"])
        ], dependencies: [])
      try EditorAndroidSwiftPackage.prepare(
        at: stage, originalRoot: original, engineRoot: root.appendingPathComponent("Engine"),
        model: model, product: "Game")
      #expect(
        try String(contentsOf: original.appendingPathComponent("Package.swift"), encoding: .utf8)
          == manifest)
      #expect(
        try String(
          contentsOf: original.appendingPathComponent("Sources/Game/Game.swift"), encoding: .utf8)
          == source)
      let game = try String(
        contentsOf: stage.appendingPathComponent("Sources/Game/Game.swift"), encoding: .utf8)
      #expect(!Parser.parse(source: game).hasError)
      #expect(game.contains("AndroidResourceBundle.bundle(named: \"SpaceGame_Game\")"))
      #expect(game.contains("AndroidRuntime.start { Game() }"))
      #expect(game.contains("Generated by Ada Studio") == !manualEntry)
      let package = try String(
        contentsOf: stage.appendingPathComponent("Package.swift"), encoding: .utf8)
      #expect(!Parser.parse(source: package).hasError)
      #expect(package.contains("type: .dynamic"))
      #expect(package.contains(".target(name:"))
      #expect(package.contains("sources: [\"Game.swift\"]"))
      #expect(package.contains("https://github.com/AdaEngine/Ada.git"))
      #expect(!package.contains(root.appendingPathComponent("Engine").path))
      let dump = await EditorProcessRunner().run(EditorProcessCommand(
        executablePath: EditorHostTools.executable("swift"), arguments: ["package", "dump-package"], workingDirectory: stage))
      #expect(dump.succeeded, Comment(rawValue: dump.combinedOutput))
    }
  }

  private struct AndroidDiscoveryRunner: EditorProcessRunning {
    let serials: [String]

    func run(_ command: EditorProcessCommand) async -> EditorProcessResult {
      let stdout = command.arguments == ["devices", "-l"]
        ? "List of devices attached\n" + serials.map { "\($0) device model:Pixel" }.joined(separator: "\n")
        : "Pixel\nOK\n"
      return EditorProcessResult(command: command, exitCode: 0, standardOutput: stdout, standardError: "")
    }

    func cancelAll() async {}
  }

  @Suite("Studio Android real export", .serialized)
  struct EditorAndroidExportIntegrationTests {
    @Test("Export authored OpenXR games without a connected device",
          .enabled(if: ProcessInfo.processInfo.environment["ADA_STUDIO_XR_EXPORT"] != nil))
    @MainActor
    func exportImmersiveGames() async throws {
      let sdk = try EditorBuildSDK.locate()
      let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ADA_STUDIO_XR_EXPORT"]))
      let config = EditorAndroidConfiguration.load(engineRoot: sdk.engineRoot)
      let files = FileManager.default
      let exporter = EditorAndroidProjectExporter()
      let pico = ProcessInfo.processInfo.environment["ADA_STUDIO_XR_PROFILE"] == "pico"
      let scriptOnly = ProcessInfo.processInfo.environment["ADA_STUDIO_XR_SCRIPT_ONLY"] == "1"
      for script in scriptOnly ? [true] : [false, true] {
        let projectURL = root.appendingPathComponent(script ? "XRScript" : "XRSwift")
        if !files.fileExists(atPath: projectURL.path) {
          if script {
            try files.createDirectory(at: projectURL.appendingPathComponent("Sources"), withIntermediateDirectories: true)
            try files.createDirectory(at: projectURL.appendingPathComponent("Assets"), withIntermediateDirectories: true)
          } else {
            try files.copyItem(at: sdk.engineRoot.appendingPathComponent("Tools/OpenXR/StudioExample"), to: projectURL)
          }
          var project = try ProjectSystem.createDefaultProject(at: projectURL, buildSystem: script ? .adaScript : .swiftpm)
          project.openXR.enabled = true
          if pico {
            project.openXR.profile = .pico
            project.openXR.handTracking = false
            project.openXR.haptics = false
          }
          if script {
            project.editor.startupScene = "Assets/Room.ascn"
            project.runtime.entry = AdaProjectRuntimeEntry(scene: "Assets/Room.ascn")
            project.runtime.plugins = AdaProjectRuntimePlugins(preset: .game3D)
            let motion = """
            @system(id: "xr.motion", scheduler: "update")
            @access(write: [Transform], read: [Mesh3DComponent])
            class Motion {
                @query(Mesh3DComponent, Transform) var cubes;
                func update(context) {
                    for (var cube in cubes) {
                        var x = cube.transform.position[0] + 0.25 * context.deltaTime;
                        if (x > 0.4) { x = -0.4; }
                        cube.transform.position = [x, 0.0, 0.0];
                    }
                }
            }
            """
            try motion.write(to: projectURL.appendingPathComponent("Sources/Main.ada"), atomically: true, encoding: .utf8)
            EditorComponentRegistry.registerBuiltIns()
            var room = EditorSceneModel.default(projectName: "Room")
            let camera = room.addEntity(template: .camera3D, parentID: nil)
            let index = try #require(room.entities.firstIndex { $0.id == camera.id })
            room.entities[index].components[EditorBuiltInComponentType.transform]?["position"] = .array([.double(0), .double(0), .double(-2)])
            _ = room.addEntity(template: .model3D, parentID: nil)
            _ = room.addEntity(template: .directionalLight3D, parentID: nil)
            try room.encodedYAML().write(to: projectURL.appendingPathComponent("Assets/Room.ascn"), atomically: true, encoding: .utf8)
          }
          try ProjectSystem.saveProject(project, at: projectURL)
        }
        let project = try ProjectSystem.loadProject(at: projectURL)
        try #require(project.openXR.enabled)
        try #require(project.openXR.profile == (pico ? .pico : .quest))
        try #require(project.openXR.handTracking == !pico)
        let result = try await exporter.export(
          project: project, at: projectURL, to: projectURL.appendingPathComponent("Exports/Android"),
          sdk: sdk, configuration: config, product: script ? nil : "VRGame",
          log: { event in print(event.text, terminator: "") })
        let apk = try EditorAndroidProjectExporter.apk(in: result)
        #expect((try apk.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0 > 1_000_000)
      }
    }

    @Test(
      "Exports, signs and launches Swift and AdaScript through Studio services",
      .enabled(if: ProcessInfo.processInfo.environment["ADA_ANDROID_STUDIO_PROOF"] != nil))
    @MainActor
    func swiftAndAdaScriptOnAndroid() async throws {
      guard let proof = ProcessInfo.processInfo.environment["ADA_ANDROID_STUDIO_PROOF"] else {
        return
      }
      let root = URL(fileURLWithPath: proof)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      let sdk = try EditorBuildSDK.locate()
      let configuration = EditorAndroidConfiguration.load(engineRoot: sdk.engineRoot)
      let runner = EditorProcessRunner()
      let tools = EditorAndroidTools(runner: runner)
      let targets = try await tools.discover(configuration: configuration, at: root)
      let target = try #require(
        targets.first {
          $0.serial == ProcessInfo.processInfo.environment["ADA_ANDROID_TEST_SERIAL"]
        })
      let serial = try await tools.resolve(
        target, configuration: configuration, at: root, log: { _ in })
      let abi = try await tools.abi(serial: serial, configuration: configuration, at: root)
      let scratch = ProcessInfo.processInfo.environment["ADA_ANDROID_TEST_SCRATCH"].map {
        URL(fileURLWithPath: $0)
      }
      for isScript in [false, true] {
        let projectRoot = root.appendingPathComponent(isScript ? "ScriptGame" : "SwiftGame")
        try FileManager.default.createDirectory(
          at: projectRoot.appendingPathComponent("Sources/Counter"),
          withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
          at: projectRoot.appendingPathComponent("Assets"), withIntermediateDirectories: true)
        if !isScript {
          try
            "// swift-tools-version: 6.2\nimport PackageDescription\nlet package = Package(name: \"Counter\", targets: [])\n"
            .write(
              to: projectRoot.appendingPathComponent("Package.swift"), atomically: true,
              encoding: .utf8)
        }
        var project = try ProjectSystem.createDefaultProject(
          at: projectRoot, buildSystem: isScript ? .adaScript : .swiftpm)
        project.runtime.entry.view = nil
        if isScript {
          project.runtime.entry.scene = "Assets/Main.ascn"
          try "func main() { return 42; }".write(
            to: projectRoot.appendingPathComponent("Sources/Main.ada"), atomically: true,
            encoding: .utf8)
          EditorComponentRegistry.registerBuiltIns()
          var scene = EditorSceneModel.default(projectName: "Android AOT")
          var sprite = EditorComponentRegistry.defaultPayload(
            for: EditorBuiltInComponentType.sprite)
          sprite["size"] = .object(["x": .double(160), "y": .double(160)])
          sprite["tintColor"] = .object([
            "red": .double(0.2), "green": .double(0.6), "blue": .double(1), "alpha": .double(1),
          ])
          scene.entities.append(
            EditorSceneEntity(
              id: "box", name: "Android box", enabled: true, parent: nil,
              components: [
                EditorBuiltInComponentType.transform: EditorComponentRegistry.defaultPayload(
                  for: EditorBuiltInComponentType.transform),
                EditorBuiltInComponentType.sprite: sprite,
                EditorBuiltInComponentType.visibility: EditorComponentRegistry.defaultPayload(
                  for: EditorBuiltInComponentType.visibility),
              ]))
          try scene.encodedYAML().write(
            to: projectRoot.appendingPathComponent("Assets/Main.ascn"), atomically: true,
            encoding: .utf8)
        } else {
          try """
          // swift-tools-version: 6.2
          import PackageDescription
          let package = Package(name: "Counter", products: [.executable(name: "Counter", targets: ["Counter"])], dependencies: [
              .package(name: "AdaEngine", path: \(String(reflecting: sdk.engineRoot.path)))
          ], targets: [.executableTarget(name: "Counter", dependencies: [.product(name: "AdaEngine", package: "AdaEngine")], resources: [.copy("Assets")])])
          """.write(
            to: projectRoot.appendingPathComponent("Package.swift"), atomically: true,
            encoding: .utf8)
          try FileManager.default.createDirectory(
            at: projectRoot.appendingPathComponent("Sources/Counter/Assets"),
            withIntermediateDirectories: true)
          try Data("bundled asset".utf8).write(
            to: projectRoot.appendingPathComponent("Sources/Counter/Assets/fixture.txt"))
          try """
          import AdaEngine
          @main struct Counter: App {
              var body: some AppScene { WindowGroup(content: { CounterView() }, assetBundle: .module) }
          }
          struct CounterView: View {
              @State private var taps = 0
              var body: some View {
                  VStack(spacing: 20) {
                      Text("Exported by Ada Studio").foregroundColor(.white)
                      Text("Taps: \\(taps)").foregroundColor(.white)
                      Button("Tap +1") { taps += 1; AndroidRuntime.log("StudioCounter taps=\\(taps)") }
                  }
              }
          }
          """.write(
            to: projectRoot.appendingPathComponent("Sources/Counter/Counter.swift"),
            atomically: true, encoding: .utf8)
        }
        try ProjectSystem.saveProject(project, at: projectRoot)
        let output = projectRoot.appendingPathComponent("Exports/Android")
        let fixtureID = EditorAndroidConfiguration.applicationID(
          for: project.project.name ?? projectRoot.lastPathComponent)
        _ = await runner.run(
          EditorProcessCommand(
            executablePath: configuration.adb, arguments: ["-s", serial, "uninstall", fixtureID],
            workingDirectory: projectRoot))
        let exporter = EditorAndroidProjectExporter(runner: runner)
        let result = try await exporter.export(
          project: project, at: projectRoot, to: output, sdk: sdk, configuration: configuration,
          abi: abi,
          product: isScript ? nil : "Counter", scratchDirectory: scratch,
          log: { event in print(event.text, terminator: "") })
        let apk = try EditorAndroidProjectExporter.apk(in: result)
        #expect((try apk.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0 > 1_000_000)
        let applicationID = EditorAndroidConfiguration.applicationID(
          for: project.project.name ?? projectRoot.lastPathComponent)
        try await tools.launch(
          apk: apk, applicationID: applicationID, serial: serial, configuration: configuration,
          at: projectRoot, requiresAOTReady: isScript)
        try await Task.sleep(for: .seconds(3))
        let pid = await runner.run(
          EditorProcessCommand(
            executablePath: configuration.adb,
            arguments: ["-s", serial, "shell", "pidof", applicationID],
            workingDirectory: projectRoot))
        #expect(pid.succeeded)
        let processID = pid.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let logs = await runner.run(
          EditorProcessCommand(
            executablePath: configuration.adb,
            arguments: ["-s", serial, "logcat", "-d", "--pid=" + processID, "-s", "AdaEngine:V"],
            workingDirectory: projectRoot))
        #expect(logs.standardOutput.contains("Android frame loop started"))
        #expect(!logs.standardOutput.contains("WebGPU error"))
        if isScript { #expect(logs.standardOutput.contains("Native game ready")) }
      }
    }
  }
#endif
