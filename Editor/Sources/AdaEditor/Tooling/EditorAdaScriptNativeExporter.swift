#if (os(macOS) || os(Windows) || os(Linux)) && canImport(GravityAOT)
import AdaEngine
import AdaScriptCompilerCore
import CGravity
#if os(Windows)
import WinSDK
#elseif canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation
import GravityAOT

struct EditorAdaScriptNativeExportOptions: Sendable {
    enum Destination: String, Sendable { case macOS, web, android }
    typealias Configuration = AdaScriptBuildContext.Configuration
    let destination: Destination
    let gravityRoot: URL
    let engineRoot: URL
    let swiftExecutable: String
    var buildEnvironment: [String: String] = [:]
    var swiftSDK = "swift-6.3.2-RELEASE_wasm"
    var buildsPlayer = true
    var configuration: Configuration = .release
    var engineVersion: AdaScriptVersion? = .engineRelease
    var reportsScriptWarnings = true
    var scratchDirectory: URL?
    var hostScratchDirectory: URL?
    var androidConfiguration: EditorAndroidConfiguration?
    var androidABI = "arm64-v8a"
    var androidApplicationID = "org.adaengine.nativegame"
    var androidSigningKey: URL?
}

/// Each export is prepared in an unpublished directory. The old export remains
/// available until compilation, resource staging and platform packaging succeed.
actor EditorAdaScriptNativeExporter {
    private let runner: any EditorProcessRunning
    private let distribution: EditorDistribution
    init(runner: any EditorProcessRunning = EditorProcessRunner(), distribution: EditorDistribution = .current) {
        self.runner = runner
        self.distribution = distribution
    }

    func export(
        project: AdaProject,
        at root: URL,
        to output: URL,
        options: EditorAdaScriptNativeExportOptions,
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void = { _ in }
    ) async throws -> URL {
        try distribution.validate(buildSystem: .swiftpm)
        guard project.build.system.isAdaScript else { throw EditorPreviewBuildFailure(message: "Native export requires an AdaScript project.") }
        let extensions: EditorNativeExtensions.Payload
        if options.destination == .android, options.androidABI == "arm64-v8a" {
            extensions = try EditorNativeExtensions.payload(in: root, needsApproval: true, platform: .androidArm64)
        } else {
            try await EditorWindowsGameExportError.validateOtherPlatform(at: root)
            extensions = .init(entries: [], managedIDs: [])
        }
        let hasNativeExtensions = !extensions.entries.isEmpty
        guard project.runtime.entry.view == nil else { throw EditorAdaScriptProjectBuildError.uiViewsUnavailable }
        _ = try EditorProjectStorageIdentity.resolve(project, nativeFallback: true)
        let root = root.resolvingSymlinksInPath()
        let output = output.standardizedFileURL
        guard output != root, !root.path.hasPrefix(output.path + "/"), output.lastPathComponent != ".ada" else {
            throw EditorPreviewBuildFailure(message: "Export output must be a separate directory.")
        }
        let parent = output.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let stage = parent.appendingPathComponent(".ada-aot-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stage) }
        let player = stage.appendingPathComponent("Sources/AdaNativeGame", isDirectory: true)
        try FileManager.default.createDirectory(at: player, withIntermediateDirectories: true)
        let assets = player.appendingPathComponent("GameAssets", isDirectory: true)
        let originalAssets = root.appendingPathComponent(project.paths.assets ?? "Assets", isDirectory: true)
        if FileManager.default.fileExists(atPath: originalAssets.path) {
            try FileManager.default.copyItem(at: originalAssets, to: assets)
        } else {
            try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        }
        try Self.rejectLegacyShaders(in: assets)
        let platform: AdaScriptPlatform = switch options.destination {
        case .macOS: .macOS
        case .android: .android
        case .web: .web
        }
        let context = project.scriptContext(
            platform: platform, configuration: options.configuration, engineVersion: options.engineVersion
        )
        var warnings: [AdaScriptConditionDiagnostic] = []
        let originalCatalog = try EditorScriptableObjectCatalogLoader.load(project: project, at: root, context: context) { issue in
            if options.reportsScriptWarnings { warnings.append(issue) }
        }
        try context.selectScriptResources(in: assets) { warnings.append($0) }
        for issue in warnings {
            await log(.init(stream: .standardError, text: issue.description + "\n"))
        }
        let declarations = extensions.declarations
        let originalSources = originalCatalog.playRuntime.sources
        let sources = try originalSources + declarations.modules(attachingTo: originalSources)
        let catalog = hasNativeExtensions
            ? try EditorScriptableObjectCatalogLoader.makeResult(project: project, sources: sources, context: context)
            : originalCatalog
        let interpreted = hasNativeExtensions || AdaScriptNativeSourceBuilder.requiresInterpretedRuntime(sources: sources, context: context)
        try extensions.stageAndroid(in: stage, assets: assets)
        guard !sources.isEmpty else { throw EditorAdaScriptProjectBuildError.noSources(path: project.paths.sources ?? "Sources") }
        // The analyzer and Gravity compiler both run before publishing any output.
        var environment = AdaScriptTypeEnvironment.standard
        environment.register(schemas: try AdaScriptSchemaParser.parse(sources: sources))
        try AdaScriptAnalyzer.analyze(sources: sources, environment: environment, nativeExtensions: declarations.apis, context: context)
            .requireValidTypes(mode: project.build.adaScriptTypeChecking)
        _ = try AdaScriptUIActionDeclarations.parse(sources: sources)
        let exportedContracts = try AdaScriptSwiftProtocol.contracts(at: root)
        let interfaces = AdaScriptSwiftProtocolAnalyzer.analyze(sources: sources, contracts: exportedContracts)
        guard interfaces.diagnostics.isEmpty else { throw AdaScriptSwiftProtocolValidationError(diagnostics: interfaces.diagnostics) }
        let missingPluginContracts = Set(interfaces.conformances.map(\.protocolID)).subtracting([AdaScriptSwiftProtocol.noise2D.id])
        guard missingPluginContracts.isEmpty else {
            let names = missingPluginContracts.sorted().joined(separator: ", ")
            throw EditorPreviewBuildFailure(message: "This native export target cannot link Swift plugins for AdaScript protocols: \(names).")
        }
        if interpreted {
            try AdaScriptPlugin.validate(
                sources: sources,
                name: project.runtime.moduleName,
                startupSystemIdentifier: project.runtime.entry.startupSystem,
                context: context
            )
        } else {
            let constructors = await MainActor.run {
                EditorComponentRegistry.registerBuiltIns()
                return Dictionary(uniqueKeysWithValues: AdaEngine.RuntimeTypeRegistry.registeredRuntimeComponentConstructors().map { ($0.name, $0.parameters.map(\.name)) })
            }
            let nativeSources = try AdaScriptNativeSourceBuilder.prepare(
                sources: sources, constructors: constructors, contracts: project.build.adaScriptContracts, context: context
            )
            let sourceDirectory = stage.appendingPathComponent("AdaScriptSources", isDirectory: true)
            try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
            var inputPaths: [String] = []
            for (index, source) in nativeSources.enumerated() {
                let url = sourceDirectory.appendingPathComponent("\(index)-\(URL(fileURLWithPath: source.path).lastPathComponent)")
                try source.source.write(to: url, atomically: true, encoding: .utf8)
                inputPaths.append(url.path)
            }
            let native = stage.appendingPathComponent("Sources/GameplayNative", isDirectory: true)
            let archive = native.appendingPathComponent("libada_game.a")
            let compilerEnvironment = try await hostCompilerEnvironment(options.buildEnvironment, at: stage, log: log)
            #if os(Windows)
            let hostCompiler = options.gravityRoot.appendingPathComponent("gravity.exe")
            guard FileManager.default.isExecutableFile(atPath: hostCompiler.path) else {
                throw EditorPreviewBuildFailure(message: "Run script/ensure_windows_export_tools.py to prepare the AdaScript native compiler.")
            }
            #else
            if !FileManager.default.isExecutableFile(atPath: options.gravityRoot.appendingPathComponent("gravity").path) {
                try await run("/usr/bin/make", ["-j4"], at: options.gravityRoot, environment: compilerEnvironment, log: log)
            }
            #endif
            let tool = options.gravityRoot.appendingPathComponent("tools/aot_build.py")
            guard FileManager.default.fileExists(atPath: tool.path) else { throw EditorPreviewBuildFailure(message: "The Gravity checkout does not contain tools/aot_build.py.") }
            #if os(Windows)
            try await run(
                EditorHostTools.executable("python3", windowsName: "python.exe"),
                [tool.path] + inputPaths + ["--module", "ada_game", "--output", native.appendingPathComponent("ada_game.c").path, "--gravity", hostCompiler.path],
                at: stage,
                environment: compilerEnvironment,
                log: log
            )
            let inspection = stage.appendingPathComponent("ada_game-inspection.dll")
            try await run(
                EditorHostTools.executable("clang"),
                ["-std=c11", "-shared", native.appendingPathComponent("ada_game.c").path, "-I", native.path, "-Wl,/EXPORT:ada_game_get_module", "-o", inspection.path],
                at: stage,
                environment: compilerEnvironment,
                log: log
            )
            #else
            try await run(
                "/usr/bin/python3",
                [tool.path] + inputPaths + ["--module", "ada_game", "--output", archive.path],
                at: stage,
                environment: compilerEnvironment,
                log: log
            )
            let inspection = stage.appendingPathComponent("libada_game-inspection.dylib")
            try await run(
                "/usr/bin/clang",
                ["-std=c11", "-dynamiclib", native.appendingPathComponent("ada_game.c").path, "-I", native.path, "-o", inspection.path],
                at: stage,
                environment: compilerEnvironment,
                log: log
            )
            #endif
            try await Self.validateMetadata(at: inspection, project: project, sources: sources)
            try FileManager.default.removeItem(at: inspection)
            let include = native.appendingPathComponent("include", isDirectory: true)
            try FileManager.default.createDirectory(at: include, withIntermediateDirectories: true)
            try "#include <shared/gravity_aot_runtime.h>\nconst gravity_aot_module *ada_game_get_module(void);\n".write(
                to: include.appendingPathComponent("GameplayNative.h"),
                atomically: true,
                encoding: .utf8
            )
        }
        let assetsPrefix = (project.paths.assets ?? "Assets") + "/"
        let entry = project.runtime.entry.scene ?? ""
        let scene = entry.hasPrefix(assetsPrefix) ? String(entry.dropFirst(assetsPrefix.count)) : entry
        let immersive = options.destination == .android && project.openXR.enabled
        if immersive {
            // Scene panel references are project-relative and can import sibling views.
            let directory = assets.appendingPathComponent("Sources", isDirectory: true)
            let root = assets.resolvingSymlinksInPath().standardizedFileURL
            for source in sources {
                let file = directory.appendingPathComponent(source.path).standardizedFileURL.resolvingSymlinksInPath()
                guard file.path.hasPrefix(root.appendingPathComponent("Sources").path + "/") else {
                    throw CocoaError(.fileReadInvalidFileName)
                }
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try source.source.write(to: file, atomically: true, encoding: .utf8)
            }
        }
        if interpreted && (immersive || hasNativeExtensions) {
            try JSONEncoder().encode(catalog.playRuntime.schemas).write(to: assets.appendingPathComponent("scriptable-types.json"))
        }
        let (usesCSG, usesCameraEffect) = try await Self.convertSceneAssets(
            at: assets, originalRoot: originalAssets, sources: sources, entry: assets.appendingPathComponent(scene), immersive: immersive
        )
        try Self.convertShaderGraphs(at: assets, originalRoot: originalAssets)
        try JSONEncoder().encode(project.inputActions).write(to: assets.appendingPathComponent("input-actions.json"))
        try JSONEncoder().encode(project).write(to: stage.appendingPathComponent("project.json"))
        let plugins = try EditorAdaScriptRuntimePluginResolver.resolve(project.runtime.plugins, platform: immersive ? .android : .current)
        if usesCSG, !plugins.contains(.model3D) || !plugins.contains(.physics3D) {
            let message = await L10n.text("CSG export requires the Model 3D and Physics 3D runtime plugins.")
            throw EditorPreviewBuildFailure(message: message)
        }
        if immersive && (!plugins.contains(.core3D) || scene.isEmpty) {
            throw EditorPreviewBuildFailure(message: "OpenXR requires a 3D entry scene and the Core 3D plugin.")
        }
        try Self.manifest(options: options, interpreted: interpreted, immersive: immersive).write(to: stage.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        let gameSource = try Self.player(
            project: project,
            sources: sources,
            plugins: plugins,
            destination: options.destination,
            interpreted: interpreted,
            hasNativeExtensions: hasNativeExtensions,
            usesCameraEffect: usesCameraEffect
        )
        try gameSource.write(to: player.appendingPathComponent("Game.swift"), atomically: true, encoding: .utf8)
        let scriptDirectory = stage.appendingPathComponent("script")
        try FileManager.default.createDirectory(at: scriptDirectory, withIntermediateDirectories: true)
        let script = scriptDirectory.appendingPathComponent("build_and_run.sh")
        try Self.buildRunScript(options: options, openXR: project.openXR, nativeExtensions: hasNativeExtensions)
            .write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let codexDirectory = stage.appendingPathComponent(".codex/environments")
        try FileManager.default.createDirectory(at: codexDirectory, withIntermediateDirectories: true)
        try """
        # THIS IS AUTOGENERATED. DO NOT EDIT MANUALLY
        version = 1
        name = "AdaNativeGame"
        [setup]
        script = ""
        [[actions]]
        name = "Run"
        icon = "run"
        command = "./script/build_and_run.sh"
        """.write(to: codexDirectory.appendingPathComponent("environment.toml"), atomically: true, encoding: .utf8)
        let env = options.buildEnvironment.merging([
            "ADAENGINE_PACKAGE_PATH": options.engineRoot.path,
            "ADAENGINE_GRAVITY_PACKAGE_PATH": options.gravityRoot.path
        ]) { _, value in value }
        if !options.buildsPlayer {
            // Package-only mode is used for reusable library exports and compiler QA.
        } else if options.destination == .android {
            guard let configuration = options.androidConfiguration else {
                throw EditorPreviewBuildFailure(message: "Android toolchain configuration is missing.")
            }
            _ = try await EditorAndroidProjectExporter.buildAPK(
                at: stage,
                product: "AdaNativeGame",
                applicationID: options.androidApplicationID,
                label: project.project.displayName ?? project.project.name ?? "AdaScript Game",
                engineRoot: options.engineRoot,
                configuration: configuration,
                abi: options.androidABI,
                scratch: options.scratchDirectory ?? stage.appendingPathComponent("build-android"),
                buildConfiguration: options.configuration.rawValue,
                signingKey: options.androidSigningKey,
                openXR: project.openXR,
                nativeExtensions: hasNativeExtensions,
                runner: runner,
                log: log
            )
        } else if options.destination == .macOS {
            let scratch = options.scratchDirectory ?? stage.appendingPathComponent("build-native")
            try await run(
                options.swiftExecutable,
                ["build", "--product", "AdaNativeGame", "-c", options.configuration.rawValue, "--scratch-path", scratch.path, "--jobs", "4"],
                at: stage,
                environment: env,
                log: log
            )
            let result = await runner.run(
                EditorProcessCommand(
                    executablePath: options.swiftExecutable,
                    arguments: ["build", "-c", options.configuration.rawValue, "--scratch-path", scratch.path, "--show-bin-path"],
                    workingDirectory: stage,
                    environment: env
                )
            )
            guard result.succeeded, let path = result.standardOutput.split(separator: "\n").last else { throw EditorPreviewBuildFailure(message: result.combinedOutput) }
            try Self.packageApp(
                binaryDirectory: URL(fileURLWithPath: String(path)),
                to: stage.appendingPathComponent("AdaNativeGame.app"),
                title: project.project.displayName ?? project.project.name ?? "AdaScript Game",
                bundleIdentifier: project.project.bundleIdentifier ?? "org.adaengine.nativegame"
            )
        } else {
            #if os(Windows)
            let command = EditorWindowsBuildWorker.webCommand(
                package: stage,
                output: stage.appendingPathComponent("web"),
                product: "AdaNativeGame",
                engineRoot: options.engineRoot,
                gravityRoot: options.gravityRoot,
                swift: options.swiftExecutable,
                sdk: options.swiftSDK,
                configuration: options.configuration.rawValue,
                serve: false,
                scratch: options.scratchDirectory,
                environment: options.buildEnvironment
            )
            let result = await runner.run(command, output: log)
            try Task.checkCancellation()
            guard result.succeeded else { throw EditorPreviewBuildFailure(message: result.combinedOutput) }
            #else
            var webEnv = env
            webEnv["ADAENGINE_WEB_EXPORT"] = "1"
            webEnv["BUILD_WASM"] = "1"
            webEnv["PATH"] = URL(fileURLWithPath: options.swiftExecutable).deletingLastPathComponent().path + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")
            var arguments = ["package", "--disable-sandbox"]
            if let hostScratch = options.hostScratchDirectory { arguments += ["--scratch-path", hostScratch.path] }
            arguments += [
                "--allow-writing-to-package-directory", "--allow-network-connections", "all",
                "export-web", "--product", "AdaNativeGame", "--output", stage.appendingPathComponent("web").path
            ]
            if let wasmScratch = options.scratchDirectory { arguments += ["--scratch-path", wasmScratch.path] }
            arguments += ["--swift-sdk", options.swiftSDK]
            arguments += [options.configuration == .debug ? "--debug" : "--release"]
            try await run(options.swiftExecutable, arguments, at: stage, environment: webEnv, log: log)
            #endif
        }
        let exportMetadata = "{\"version\":1,\"destination\":\"\(options.destination.rawValue)\",\"runtime\":\"\(interpreted ? "interpreted" : "aot")\"}"
        try Data(exportMetadata.utf8).write(to: stage.appendingPathComponent("ada-native-export.json"))
        try Task.checkCancellation()
        // Build paths are absolute in Bundle.module: ship a relative resource
        // fallback in the player and preserve the generated package for rebuilding.
        let backup = parent.appendingPathComponent(".ada-aot-backup-\(UUID().uuidString)")
        let existed = FileManager.default.fileExists(atPath: output.path)
        if existed {
            guard FileManager.default.fileExists(atPath: output.appendingPathComponent("ada-native-export.json").path) else {
                throw EditorPreviewBuildFailure(message: "Output already exists and is not an AdaScript native export: \(output.path)")
            }
            try FileManager.default.moveItem(at: output, to: backup)
        }
        do { try FileManager.default.moveItem(at: stage, to: output) } catch {
            if existed { try? FileManager.default.moveItem(at: backup, to: output) }
            throw error
        }
        if existed { try? FileManager.default.removeItem(at: backup) }
        return output
    }

    @MainActor
    private static func validateMetadata(at url: URL, project: AdaProject, sources: [AdaScriptSource]) throws {
        let library = try NativeExportLibrary(url: url)
        let module = unsafe try NativeModule(module: library.module(), retaining: library)
        let plugin = try AdaScriptNativePlugin(module: module, name: project.runtime.moduleName, sources: sources, startupSystemIdentifier: project.runtime.entry.startupSystem)
        try plugin.validateBindings()
    }

    private func hostCompilerEnvironment(
        _ environment: [String: String],
        at directory: URL,
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void
    ) async throws -> [String: String] {
        #if os(macOS)
            if EditorHostTools.mergedEnvironment(environment)["SDKROOT"]?.isEmpty != false {
                let result = try await run(
                    "/usr/bin/xcrun",
                    ["--sdk", "macosx", "--show-sdk-path"],
                    at: directory,
                    environment: environment,
                    log: log
                )
                let sdk = result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !sdk.isEmpty else { throw EditorPreviewBuildFailure(message: "Xcode did not report a macOS SDK path.") }
                var resolved = environment
                resolved["SDKROOT"] = sdk
                return resolved
            }
        #endif
        return environment
    }

    @discardableResult
    private func run(
        _ executable: String,
        _ arguments: [String],
        at directory: URL,
        environment: [String: String] = [:],
        log: @Sendable @escaping (EditorProcessOutputEvent) async -> Void
    ) async throws -> EditorProcessResult {
        try Task.checkCancellation()
        let result = await runner.run(EditorProcessCommand(executablePath: executable, arguments: arguments, workingDirectory: directory, environment: environment), output: log)
        try Task.checkCancellation()
        guard result.succeeded else { throw EditorPreviewBuildFailure(message: result.combinedOutput) }
        return result
    }

    private static func rejectLegacyShaders(in directory: URL) throws {
        guard let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return
        }
        let legacyExtensions: Set<String> = ["glsl", "vert", "frag", "comp", "geom", "tesc", "tese"]
        let legacyDirective = #"(?m)^\s*#\s*(?:version\b|pragma\s+stage\b)"#
        for case let file as URL in files {
            guard try file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory != true else { continue }
            let fileExtension = file.pathExtension.lowercased()
            var isLegacyShader = legacyExtensions.contains(fileExtension)
            if fileExtension == "mat" || fileExtension == "shader",
               let source = try? String(contentsOf: file, encoding: .utf8) {
                isLegacyShader = source.range(of: legacyDirective, options: .regularExpression) != nil
            }
            if isLegacyShader {
                let relativePath = file.pathComponents.dropFirst(directory.pathComponents.count).joined(separator: "/")
                throw EditorPreviewBuildFailure(
                    message: "Export found legacy GLSL shader '\(relativePath)'. Port it to WESL or WGSL. See the WESL shaders guide."
                )
            }
        }
    }

    static func convertShaderGraphs(at assets: URL, originalRoot: URL) throws {
        if let files = FileManager.default.enumerator(at: assets, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let file as URL in files where file.pathExtension == "shadergraph" {
                var graph = try AssetsManager.loadFreshSync(ShaderGraphAsset.self, at: file.path).graph
                for index in graph.nodes.indices {
                    if graph.nodes[index].kind == ShaderGraph.Operation.texture.rawValue,
                        let path = graph.nodes[index].reference {
                        graph.nodes[index].reference = Self.detachReferences(path, originalRoot: originalRoot) as? String
                    }
                    if let path = graph.nodes[index].defaultTexture {
                        graph.nodes[index].defaultTexture = Self.detachReferences(path, originalRoot: originalRoot) as? String
                    }
                }
                try JSONEncoder().encode(graph).write(to: file)
            }
        }
    }

    @MainActor
    static func convertScenes(at assets: URL, originalRoot: URL, sources: [AdaScriptSource]) async throws -> Bool {
        try await convertSceneAssets(at: assets, originalRoot: originalRoot, sources: sources, entry: nil).0
    }

    @MainActor
    static func convertSceneAssets(
        at assets: URL, originalRoot: URL, sources: [AdaScriptSource], entry: URL?, immersive: Bool = false
    ) async throws -> (usesCSG: Bool, usesCameraEffect: Bool) {
        var hasEntryCamera = false
        var usesCameraEffect = false
        if unsafe RenderEngine.shared == nil {
            // CLI exports decode textured components without starting Studio's render world.
            let previousBackend = unsafe RenderEngine.configurations.preferredBackend
            defer { unsafe RenderEngine.configurations.preferredBackend = previousBackend }
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "Native scene export")))
        }
        EditorComponentRegistry.registerBuiltIns()
        let schemas = try AdaScriptSchemaParser.parse(sources: sources).filter { $0.kind == .component }
        let nativeNames = Set(schemas.flatMap { [$0.name, $0.id] + $0.aliases })
        guard let files = FileManager.default.enumerator(at: assets, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return (false, false)
        }
        let scenes = try files.compactMap { file -> (staged: URL, original: URL, model: EditorSceneModel)? in
            guard let url = file as? URL, url.pathExtension == "ascn" else {
                return nil
            }
            let original = originalRoot.appendingPathComponent(String(url.path.dropFirst(assets.path.count + 1)))
            let model = try EditorSceneModel.decode(from: String(contentsOf: url, encoding: .utf8))
            return (url, original, model)
        }
        // Resolve original reference paths against the same staged snapshot being exported.
        let stagedScenes = Dictionary(
            scenes.map { ($0.original.resolvingSymlinksInPath().standardizedFileURL, $0.model) },
            uniquingKeysWith: { first, _ in first }
        )
        for (_, original, model) in scenes where model.entities.contains(where: { $0.components[EditorBuiltInComponentType.sceneInstance] != nil }) {
            _ = try await EditorCSGScene.prepare(
                model, sourceURL: original, resourceRootURL: originalRoot, stagedScenes: stagedScenes, textureRootURL: assets
            )
        }
        var usesCSG = false
        for (url, originalSceneURL, authored) in scenes {
            let products = try await EditorCSGScene.prepare(authored, stagedScenes: [:], textureRootURL: assets)
            usesCSG = usesCSG || !products.isEmpty
            let model = authored.withoutCSGAuthoring()
            let animations = Dictionary(grouping: model.animations ?? [], by: \.targetEntityID)
            guard Set(animations.keys).isSubset(of: Set(model.entities.map(\.id))) else {
                throw EditorPreviewBuildFailure(message: "Animation references a missing scene entity in \(url.lastPathComponent).")
            }
            var items = try model.entities.map { item in
                var values: [String: Data] = [:]
                for (name, originalPayload) in item.components {
                    let payload = try EditorSceneFileLoader.resolvedComponentPayload(typeName: name, payload: originalPayload, sourceURL: originalSceneURL, resourceRootURL: originalRoot)
                    if nativeNames.contains(name) || name == String(reflecting: ScriptableComponents.self) {
                        let fields = payload.mapValues(\.jsonCompatibleValue)
                        let resolution = AdaScriptSceneSchemaResolver.resolve(key: name, in: schemas)
                        let errors = resolution == nil ? [] : AdaScriptSceneSchemaResolver.diagnose(key: name, fields: fields, schemas: schemas).filter { $0.severity == .error }
                        guard errors.isEmpty else {
                            throw EditorPreviewBuildFailure(message: "Scene \(url.lastPathComponent) does not match the script schema: " + errors.map(\.description).joined(separator: "; "))
                        }
                        // Scenes are exported under the stable ID so a later rename or alias cannot orphan the data.
                        let key = resolution?.canonicalKey ?? name
                        values[key] = try JSONSerialization.data(withJSONObject: fields)
                    } else if name == String(reflecting: Camera.self), let camera = try EditorComponentRegistry.decode(typeName: name, payload: payload) as? Camera {
                        guard let committed = try EditorShaderFields.apply(camera, payload: payload, root: originalRoot, preview: false) as? Camera else {
                            throw CanvasError.invalidArtifact
                        }
                        if immersive, item.enabled, committed.isActive, case .perspective = committed.projection,
                           entry?.standardizedFileURL.path == url.standardizedFileURL.path {
                            var parent = item.parent
                            var remaining = model.entities.count
                            while let id = parent, remaining > 0,
                                  let ancestor = model.entities.first(where: { $0.id == id }), ancestor.enabled {
                                parent = ancestor.parent
                                remaining -= 1
                            }
                            if parent == nil { hasEntryCamera = true }
                        }
                        if item.enabled, committed.isActive, committed.postEffect != nil, entry?.standardizedFileURL.path == url.standardizedFileURL.path {
                            usesCameraEffect = true
                        }
                        values[name] = try JSONEncoder().encode(SceneCameraSettings(camera: committed))
                    } else if name == String(reflecting: TileMapComponent.self) {
                        let reference: String
                        if let path = originalPayload["map"]?.stringValue, !path.isEmpty {
                            if path.hasPrefix("@res://") { reference = path } else {
                                let url = URL(fileURLWithPath: path, relativeTo: originalSceneURL.deletingLastPathComponent()).standardizedFileURL
                                guard url.path.hasPrefix(originalRoot.path + "/") else { throw EditorPreviewBuildFailure(message: "Tile map is outside project assets.") }
                                reference = "@res://" + String(url.path.dropFirst(originalRoot.path.count + 1))
                            }
                        } else {
                            let inline = assets.appendingPathComponent("NativeInlineMaps")
                            try FileManager.default.createDirectory(at: inline, withIntermediateDirectories: true)
                            let file = inline.appendingPathComponent("\(UUID().uuidString).tilemap")
                            let content = detachReferences(payload.mapValues(\.jsonCompatibleValue), originalRoot: originalRoot)
                            try JSONSerialization.data(withJSONObject: content).write(to: file)
                            reference = "@res://NativeInlineMaps/" + file.lastPathComponent
                        }
                        let size = originalPayload["tileDisplaySize"]?.vector2Value
                        values[name] = try JSONEncoder().encode(AdaScriptNativeTileMapReference(path: reference, width: size?.x ?? 16, height: size?.y ?? 16))
                    } else if name == EditorBuiltInComponentType.mesh3D {
                        let data = try JSONEncoder().encode(EditorSceneValue.object(payload))
                        let reference = try JSONDecoder().decode(PrimitiveMesh3DSource.self, from: data)
                        try reference.validate()
                        if let source = reference.graphMaterial {
                            let graph = try ShaderGraphMaterial(source: source, resourceRootPath: originalRoot.path)
                            guard graph.program.target == .pbrSurface else { throw ShaderGraphDiagnostic(code: .typeMismatch, nodeID: name) }
                        }
                        values[name] = try JSONEncoder().encode(reference)
                    } else if payload.isEmpty, AdaEngine.RuntimeTypeRegistry.makeDefaultComponent(named: name) != nil {
                        values[name] = Data("{}".utf8)
                    } else {
                        let decoded = try ShaderGraphResourceScope.$rootPath.withValue(originalRoot.path) {
                            try EditorComponentRegistry.decode(typeName: name, payload: payload)
                        }
                        let committed = try decoded.map { try EditorShaderFields.apply($0, payload: payload, root: originalRoot, preview: false) }
                        guard let value = committed as? any Encodable else {
                            throw EditorPreviewBuildFailure(message: "Native export cannot encode component '\(name)' in \(url.lastPathComponent).")
                        }
                        values[name] = try JSONEncoder().encode(value)
                    }
                    // Detach resource references from the developer's absolute paths.
                    if let data = values[name] {
                        let json = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
                        values[name] = try JSONSerialization.data(withJSONObject: detachReferences(json, originalRoot: originalRoot), options: [.fragmentsAllowed])
                    }
                }
                let entityClips = animations[item.id] ?? []
                guard Set(entityClips.map(\.name)).count == entityClips.count else {
                    throw EditorPreviewBuildFailure(message: "Duplicate animation clip name on '\(item.id)'.")
                }
                let clips = try entityClips.map { clip in
                    guard !clip.name.isEmpty, clip.duration.isFinite, clip.duration > 0,
                        clip.tracks.allSatisfy({ track in track.keyframes.allSatisfy { $0.time.isFinite && $0.time >= 0 && $0.value.isFinite } })
                    else { throw EditorPreviewBuildFailure(message: "Invalid animation clip '\(clip.name)'.") }
                    guard let payload = item.components[String(reflecting: Transform.self)],
                          let transform = try EditorComponentRegistry.decode(typeName: String(reflecting: Transform.self), payload: payload) as? Transform else {
                        throw EditorPreviewBuildFailure(message: "Animation target '\(item.id)' requires Transform.")
                    }
                    return try clip.makeSerializableClip(initialTransform: transform).encodeToJSONData()
                }
                return AdaScriptNativeSceneDocument.Item(id: item.id, name: item.name, enabled: item.enabled, parent: item.parent, components: values, animationClips: clips)
            }
            items += try await bakeCSG(products, at: assets)
            try JSONEncoder().encode(AdaScriptNativeSceneDocument(name: model.scene.name, entities: items)).write(to: url, options: .atomic)
        }
        if immersive && !hasEntryCamera {
            throw EditorPreviewBuildFailure(message: "OpenXR needs an active perspective camera in the entry scene.")
        }
        return (usesCSG, usesCameraEffect)
    }

    @concurrent
    private static func bakeCSG(_ products: [EditorCSGScene.Product], at assets: URL) async throws -> [AdaScriptNativeSceneDocument.Item] {
        guard !products.isEmpty else {
            return []
        }
        let folder = assets.appendingPathComponent("NativeCSG", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        let transform = try encoder.encode(Transform())
        return try products.map { product -> AdaScriptNativeSceneDocument.Item in
            try Task.checkCancellation()
            let baseID = UUID().uuidString
            let filename = baseID + ".glb"
            try product.surface.modelData().write(to: folder.appendingPathComponent(filename), options: .atomic)
            let model = try encoder.encode(Model3DSource(source: "@res://NativeCSG/" + filename))
            let shape = try encoder.encode(StaticTriangleMesh3DSource(surface: product.surface.surface))
            return .init(id: baseID, name: "CSG Geometry", enabled: true, parent: product.groupID, components: [
                EditorBuiltInComponentType.transform: transform,
                EditorBuiltInComponentType.model3DSource: model,
                String(reflecting: StaticTriangleMesh3DSource.self): shape,
            ])
        }
    }

    private static func detachReferences(_ value: Any, originalRoot: URL) -> Any {
        if let string = value as? String, string.hasPrefix(originalRoot.path + "/") {
            return "@res://" + String(string.dropFirst(originalRoot.path.count + 1))
        }
        if let values = value as? [Any] {
            return values.map { detachReferences($0, originalRoot: originalRoot) }
        }
        if let values = value as? [String: Any] {
            return values.mapValues { detachReferences($0, originalRoot: originalRoot) }
        }
        return value
    }

    private static func quote(_ value: String) -> String {
        let escaped = value.unicodeScalars.map { scalar -> String in
            switch scalar.value {
            case 34: "\\\""
            case 92: "\\\\"
            case 10: "\\n"
            case 13: "\\r"
            case 9: "\\t"
            case 0...31: "\\u{\(String(scalar.value, radix: 16))}"
            default: String(scalar)
            }
        }.joined()
        return "\"" + escaped + "\""
    }

    private static func manifest(options: EditorAdaScriptNativeExportOptions, interpreted: Bool, immersive: Bool) -> String {
        let product = options.destination == .android
            ? ".library(name: \"AdaNativeGame\", type: .dynamic, targets: [\"AdaNativeGame\"])"
            : ".executable(name: \"AdaNativeGame\", targets: [\"AdaNativeGame\"])"
        let targetKind = options.destination == .android ? "target" : "executableTarget"
        let nativeTarget = interpreted ? "" : """
        .target(
            name: "GameplayNative",
            dependencies: [.product(name: "CGravity", package: gravityPackageName)],
            exclude: ["libada_game.a", "ada_game.h", "ada_game.sources.json"],
            publicHeadersPath: "include"
        ),
        """
        let xrDependency = immersive ? ".product(name: \"AdaOpenXR\", package: \"AdaEngine\")," : ""
        let nativeDependency = interpreted ? "" : "\"GameplayNative\", "
        return """
        // swift-tools-version: 6.2
        import Foundation
        import PackageDescription
        let gravityPath = ProcessInfo.processInfo.environment["ADAENGINE_GRAVITY_PACKAGE_PATH"].flatMap {
            $0.isEmpty ? nil : $0
        }
        let gravityPackageName = gravityPath == nil ? "AdaEngine" : "gravity-lang"
        let gravityPackages: [Package.Dependency] = gravityPath.map {
            [.package(name: "gravity-lang", path: $0)]
        } ?? []
        let package = Package(name: "AdaNativeGame", platforms: [.macOS(.v15)], products: [\(product)], dependencies: [
            ProcessInfo.processInfo.environment["ADAENGINE_PACKAGE_PATH"]
                .map { Package.Dependency.package(name: "AdaEngine", path: $0) }
                ?? .package(name: "AdaEngine", url: "https://github.com/AdaEngine/Ada.git", branch: "main"),
            .package(url: "https://github.com/swiftwasm/JavaScriptKit.git", exact: "0.59.0")
        ] + gravityPackages, targets: [
            \(nativeTarget)
            .\(targetKind)(
                name: "AdaNativeGame",
                dependencies: [
                    \(nativeDependency).product(name: "AdaEngine", package: "AdaEngine"),
                    \(xrDependency)
                    .product(name: "AdaMultiplayer", package: "AdaEngine"),
                    .product(name: "GravityAOT", package: gravityPackageName),
                    .product(name: "JavaScriptKit", package: "JavaScriptKit", condition: .when(platforms: [.wasi]))
                ],
                resources: [.copy("GameAssets")],
                \(immersive ? "swiftSettings: [.define(\"ADA_STUDIO_XR_PLAYER\")]," : "")
                linkerSettings: [
                    .unsafeFlags([
                        "-Xclang-linker", "-mexec-model=reactor",
                        "-Xlinker", "--export-if-defined=main",
                        "-Xlinker", "--export-if-defined=__main_argc_argv"
                    ], .when(platforms: [.wasi])),
                    // Match AdaWebPlayer's debug stack budget during renderer startup.
                    .unsafeFlags(["-Xlinker", "-z", "-Xlinker", "stack-size=4194304"], .when(platforms: [.wasi], configuration: .debug)),
                    .unsafeFlags(["-Xlinker", "--strip-debug"], .when(platforms: [.wasi], configuration: .release))
                ]
            )
        ])
        """
    }

    static func player(
        project: AdaProject,
        sources: [AdaScriptSource],
        plugins: EditorAdaScriptResolvedRuntimePlugins,
        destination: EditorAdaScriptNativeExportOptions.Destination,
        interpreted: Bool,
        hasNativeExtensions: Bool = false,
        usesCameraEffect: Bool = false,
        appleApplication: Bool = false
    ) throws -> String {
        let storageIdentifier = try EditorProjectStorageIdentity.resolve(project, nativeFallback: true)
        let assetsPlugin = storageIdentifier.map {
            "AssetsPlugin(directories: try ProjectDirectories(source: assets.deletingLastPathComponent(), assetsDirectory: assets, storageIdentifier: \(quote($0))))"
        } ?? "AssetsPlugin(assetDirectory: assets)"
        let immersive = destination == .android && project.openXR.enabled
        let entryPoint = immersive ? """
        import AdaOpenXR
        @_cdecl("ada_android_start")
        public func adaNativeGameStart() {
            AndroidRuntime.startImmersive {
                \(hasNativeExtensions ? "defer { GameExtensions.shutdown() }" : "")
                let host = try OpenXRHost.scenePlayer { app in try GameView.configure(app) }
                try await host.run(update: { _, _ in })
            }
        }
        """ : destination == .android ? """
        #if os(Android)
        @_cdecl("ada_android_start")
        public func adaNativeGameStart() {
            \(hasNativeExtensions ? "AndroidRuntime.start(onStop: { GameExtensions.shutdown() })" : "AndroidRuntime.start") { AdaNativeGame() }
        }
        #endif
        """ : ""
        let entryScene = project.runtime.entry.scene ?? ""
        let assetsPrefix = (project.paths.assets ?? "Assets") + "/"
        // Project metadata uses project-relative paths; the standalone player starts at GameAssets.
        let scene = entryScene.hasPrefix(assetsPrefix) ? String(entryScene.dropFirst(assetsPrefix.count)) : entryScene
        let title = project.runtime.window.title ?? project.project.displayName ?? project.project.name ?? "AdaScript Game"
        let metadata = sources.map { "AdaScriptSource(path: \(quote($0.path)), source: \(quote($0.source)))" }.joined(separator: ",\n")
        let pluginType = interpreted ? "AdaScriptPlugin" : "AdaScriptNativePlugin"
        let usesScriptRegistration = appleApplication || immersive || hasNativeExtensions
        let extensionArgument = hasNativeExtensions ? ", nativeExtensions: nativeExtensions" : ""
        let extensionSetup = hasNativeExtensions ? "let nativeExtensions = try GameExtensions.load(assets)" : ""
        let extensionHost = hasNativeExtensions ? """
        @MainActor private enum GameExtensions {
            private static var session: AdaScriptNativeExtensionSession?

            static func load(_ assets: URL) throws -> AdaScriptNativeExtensionSession {
                if let session { return session }
                guard let directory = AndroidRuntime.nativeLibraryDirectory else {
                    throw AdaScriptNativeExtensionSession.Failure.invalidInventory
                }
                let loaded = try AdaScriptNativeExtensionSession.startInstalled(
                    at: assets.appendingPathComponent("native-extension-inventory.json"), libraries: directory
                )
                session = loaded
                return loaded
            }

            static func shutdown() {
                session?.shutdown()
                session = nil
            }
        }
        """ : ""

        let uiSetup = """
        let ui = UIComponentRuntime(resourceRoot: assets)
        ui.enableAdaScript(sourceRoot: assets)
        app.insertResource(UIComponentRuntimeResource(ui))
        """
        let scriptSetup = """
        let sources: [AdaScriptSource] = [\(metadata)]
        let schemaData = try Data(contentsOf: assets.appendingPathComponent("scriptable-types.json"))
        let schemas = try JSONDecoder().decode([AdaScriptObjectSchema].self, from: schemaData)
        try AdaScriptObjectRegistration.register(
            schemas: schemas, sources: sources, moduleName: \(quote(project.runtime.moduleName))\(extensionArgument), context: .init(target: .running())
        )
        """
        let moduleSetup = interpreted ? (usesScriptRegistration ? scriptSetup : "") : """
        guard let pointer = ada_game_get_module() else { throw NativeRuntimeError.malformedMetadata("Missing native gameplay module") }
        let module = unsafe try NativeModule(module: pointer)
        """
        let appleMaps = """
        var maps: [String: TileMap] = [:]
        for path in GameView.preloadedAssetPaths(assets) where path.hasSuffix(".tilemap") {
            maps[path] = try AssetsManager.loadSync(TileMap.self, at: path).asset
        }
        let tileMaps = maps
        """
        let initializerArguments = interpreted
            ? "sources: \(usesScriptRegistration ? "sources" : "[\(metadata)]"), name: \(quote(project.runtime.moduleName))"
            : "module: module, name: \(quote(project.runtime.moduleName)), sources: [\(metadata)]"
        let upscalingModifier: String = switch plugins.rendering.upscaling {
        case .none: ""
        case .disabled: "\n                    .renderUpscaling(.disabled)"
        case .spatial: "\n                    .renderUpscaling(.spatial(renderScale: \(plugins.rendering.renderScale)))"
        }
        let preloadPaths = plugins.assets.preload.map { path in
            "@res://" + (path.hasPrefix(assetsPrefix) ? String(path.dropFirst(assetsPrefix.count)) : path)
        }
        let preloadExpression = preloadPaths.isEmpty
            ? "Self.preloadedAssetPaths(assets)"
            : "[" + preloadPaths.map(quote).joined(separator: ", ") + "] + Self.preloadedAssetPaths(assets).filter { $0.hasSuffix(\".shadergraphlib\") }"
        let runtimeArgument = interpreted
            ? (hasNativeExtensions ? "nativeExtensions: nativeExtensions, " : "") + "context: .init(target: .running())"
            : "preloadedAssets: " + preloadExpression
        let pluginCode = plugins.pluginIDs.compactMap { id -> String? in
            switch id {
            case .core2D: "app.addPlugin(Core2DPlugin())"
            case .core3D: "app.addPlugin(Core3DPlugin())"
            case .light2D: "app.addPlugin(Light2DPlugin())"
            case .mesh2D: "app.addPlugin(Mesh2DPlugin())"
            case .sprite: "app.addPlugin(SpritePlugin())"
            case .upscale: "app.addPlugin(UpscalePlugin())"
            case .audio: "app.addPlugin(AudioPlugin(masterVolume: \(plugins.audio.masterVolume)))"
            case .tilemap: "app.addPlugin(TileMapPlugin())"
            case .physics2D: "app.addPlugin(Physics2DPlugin(gravity: [\(plugins.physics2DGravity[0]), \(plugins.physics2DGravity[1])]))"
            case .navigation3D: "app.addPlugin(Navigation3DPlugin())"
            case .physics3D:
                "app.addPlugin(Physics3DPlugin(gravity: Vector3(\(plugins.physics3D.gravity[0]), \(plugins.physics3D.gravity[1]), \(plugins.physics3D.gravity[2])), "
                    + "subStepCount: \(plugins.physics3D.subStepCount)))"
            case .model3D: nil
            case .multiplayer: "app.addPlugin(NativeGameNetwork())"
            default: nil
            }
        }.joined(separator: "\n")
        return """
            import AdaEngine
            import AdaMultiplayer
            import Foundation
            import GravityAOT
            \(interpreted ? "" : "import GameplayNative")
            #if os(WASI)
            import JavaScriptKit
            #endif
            \(entryPoint)
            \(extensionHost)
            private var gameBundle: Bundle {
                #if os(Android)
                AndroidResourceBundle.bundle(named: "AdaNativeGame_AdaNativeGame")
                #else
                \(appleApplication ? ".main" : ".module")
                #endif
            }
            #if !ADA_STUDIO_XR_PLAYER
            \(destination == .android ? "" : "@main ")struct AdaNativeGame: App {
                var body: some AppScene {
                WindowGroup(content: { GameView() }, assetBundle: gameBundle)
                    .windowTitle(\(quote(title)))
                    .windowMode(.windowed)
                    .minimumSize(width: \(project.runtime.window.size.width), height: \(project.runtime.window.size.height))
                    .windowResizable(\(project.runtime.window.isResizable))\(upscalingModifier)
            }
            }
            #endif
            @MainActor private struct GameView: View {
                var body: some View { SceneView(useSceneCameras: \(plugins.contains(.core3D) || usesCameraEffect), make: { app in
                    do { try Self.configure(app) }
                    catch { NativeGameLog.write("[AdaScript AOT] Startup failed: \\(error)") }
                }, updateContent: { _, _ in }) }
                static func configure(_ app: AppWorlds) throws {
                        let base = Bundle.main.bundleURL
                        let candidates = ["AdaNativeGame_AdaNativeGame.bundle", "AdaNativeGame_AdaNativeGame.resources"].map { base.appendingPathComponent($0 + "/GameAssets") }
                        guard let assetURL = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) })
                            ?? gameBundle.resourceURL?.appendingPathComponent("GameAssets") else {
                            throw AdaScriptError.invalidManifest("Native game assets are missing")
                        }
                        let assets = assetURL.resolvingSymlinksInPath().standardizedFileURL
                        let actions = try JSONDecoder().decode([InputAction].self, from: Data(contentsOf: assets.appendingPathComponent("input-actions.json")))
                        app.addPlugin(TransformPlugin()).addPlugin(InputPlugin(actions: actions\(appleApplication ? ", mapsTouchToMouse: true" : "")))
                            .addPlugin(RenderWorldPlugin()).addPlugin(EventsPlugin()).addPlugin(CameraPlugin())
                        app.addPlugin(\(assetsPlugin)).addPlugin(VisibilityPlugin()).addPlugin(TextPlugin())
                            .addPlugin(ScenePlugin(includesModel3D: \(plugins.contains(.model3D))))
                            .addPlugin(ScriptableObjectPlugin())
                        \(pluginCode)
                        \(appleApplication ? "app.addPlugin(ViewportUIOverlayPlugin()).addPlugin(ScenePanelPlugin())" : "")
                        \(appleApplication || immersive ? uiSetup : "")
                        \(extensionSetup)
                        \(moduleSetup)
                        let plugin = try \(pluginType)(
                            \(initializerArguments),
                            startupSystemIdentifier: \(project.runtime.entry.startupSystem.map(quote) ?? "nil"),
                            \(runtimeArgument)
                        )
                        app.addPlugin(plugin)
                        app.addPlugin(NativeGameEntry(plugin: plugin, assets: assets))
                        NativeGameLog.write("\(interpreted ? "[AdaScript] Interpreter module loaded" : "[AdaScript AOT] Native module linked")")
                }
                fileprivate static func preloadedAssetPaths(_ assets: URL) -> [String] {
                    guard let files = FileManager.default.enumerator(at: assets, includingPropertiesForKeys: [.isRegularFileKey]) else {
                        return []
                    }
                    return files.compactMap { entry in
                        guard let url = entry as? URL, url.pathExtension != "ascn", (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                            return nil
                        }
                        return "@res://" + String(url.path.dropFirst(assets.path.count + 1))
                    }
                }
            }
            private enum NativeGameLog {
            static func write(_ message: String) {
                #if os(Android)
                AndroidRuntime.log(message)
                #else
                FileHandle.standardOutput.write(Data((message + "\\n").utf8))
                #endif
            }
        }
        private struct NativeGameNetwork: Plugin {
                @MainActor func setup(in app: borrowing AppWorlds) {
                    let compatibility = NetworkCompatibility(gameIdentifier: \(quote(plugins.multiplayer.gameIdentifier)), buildIdentifier: \(quote(plugins.multiplayer.buildIdentifier)))
                    #if os(WASI)
                    struct Session: Decodable {
                        let sessionID: UUID; let peerID: UUID; let role: NetworkRole
                        let relayURL: URL; let connectionTicket: String
                    }
                    do {
                        if let json = JSObject.global["__adaMultiplayerSession"].string {
                            let session = try JSONDecoder().decode(Session.self, from: Data(json.utf8))
                            let config = MultiplayerConfiguration(
                                role: session.role,
                                sessionID: SessionID(rawValue: session.sessionID),
                                localPeerID: PeerID(rawValue: session.peerID),
                                compatibility: compatibility
                            )
                            let credentials = CloudRelayCredentials(url: session.relayURL, connectionTicket: session.connectionTicket)
                            MultiplayerPlugin(configuration: config, transport: CloudWebSocketTransport(credentials: credentials)).setup(in: app)
                        } else {
                            MultiplayerPlugin(
                                configuration: MultiplayerConfiguration(role: .host, compatibility: compatibility),
                                transport: InMemoryTransport(hub: InMemoryTransportHub())
                            ).setup(in: app)
                        }
                    } catch { NativeGameLog.write("[AdaScript AOT] Multiplayer startup failed: \\(error)") }
                    #else
                    let role: NetworkRole = \(quote(plugins.multiplayer.role)) == "peer" ? .peer : .host
                    let sessionID = SessionID(rawValue: UUID(uuid: (0x4d, 0x45, 0x44, 0x49, 0x45, 0x56, 0x41, 0x4c, 0x80, 0, 0, 0, 0, 0, 0, 1)))
                    let config = MultiplayerConfiguration(role: role, sessionID: sessionID, compatibility: compatibility)
                    MultiplayerPlugin(configuration: config, transport: LocalTCPTransport(host: \(quote(plugins.multiplayer.host)), port: \(plugins.multiplayer.port))).setup(in: app)
                    #endif
                }
            }
            private struct NativeGameEntry: Plugin {
                let plugin: \(pluginType)
                let assets: URL
                @MainActor func setup(in app: borrowing AppWorlds) {
                    do {
                        guard plugin.diagnostics.isEmpty else { throw AdaScriptError.invalidManifest(plugin.diagnostics.joined(separator: "\\n")) }
                        if !\(quote(scene)).isEmpty, let navigator = app.main.getResource(SceneNavigator.self) {
                            \(appleApplication ? appleMaps : "")
                            let load: @MainActor @Sendable (String) throws -> Scene = { path in
                                let relative = path.hasPrefix("@res://") ? String(path.dropFirst(7)) : path
                                let url = assets.appendingPathComponent(relative).resolvingSymlinksInPath().standardizedFileURL
                                guard url.path.hasPrefix(assets.path + "/") else { throw AdaScriptError.invalidManifest("Scene path is outside assets") }
                                let document = try JSONDecoder().decode(AdaScriptNativeSceneDocument.self, from: Data(contentsOf: url))
                                return try document.makeScene(
                                    components: plugin.componentDescriptors,
                                    resourceRoot: assets,
                                    sourceURL: url,
                                    tileMaps: \(appleApplication ? "tileMaps" : interpreted ? "[:]" : "plugin.preloadedTileMaps")
                                )
                            }
                            navigator.setSceneLoader { path in try await load(path) }
                            navigator.installInitialScene(try load(\(quote(scene))), make: { try load(\(quote(scene))) })
                        }
                        NativeGameLog.write("[AdaScript AOT] Native game ready")
                    } catch { NativeGameLog.write("[AdaScript AOT] Startup failed: \\(error)") }
                }
            }
        """
    }

    private static func buildRunScript(
        options: EditorAdaScriptNativeExportOptions, openXR: ProjectOpenXR, nativeExtensions: Bool
    ) -> String {
        func shellQuote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'" }
        if options.destination == .android {
            return """
            #!/usr/bin/env bash
            set -euo pipefail
            ANDROID_EXPORT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
            ENGINE_ROOT="${ADAENGINE_PACKAGE_PATH:-${ADA_STUDIO_SDK:+$ADA_STUDIO_SDK/AdaEngine}}"
            : "${ENGINE_ROOT:?Set ADAENGINE_PACKAGE_PATH or ADA_STUDIO_SDK to an installed build SDK.}"
            exec /usr/bin/python3 "$ENGINE_ROOT/Tools/Android/android.py" run \
              --package "$ANDROID_EXPORT_ROOT" --product AdaNativeGame --application-id \(shellQuote(options.androidApplicationID)) \
              \(openXR.arguments.joined(separator: " ")) \(nativeExtensions ? "--native-extensions" : "") "$@"
            """
        }
        return """
        #!/usr/bin/env bash
        set -euo pipefail
        MODE="${1:-run}"
        ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
        cd "$ROOT_DIR"
        SWIFT="${SWIFT_EXECUTABLE:-swift}"
        BUILD_DIR="${ADA_NATIVE_SCRATCH_PATH:-$ROOT_DIR/build-native}"
        APP_BUNDLE="$ROOT_DIR/AdaNativeGame.app"
        APP_BINARY="$APP_BUNDLE/Contents/MacOS/AdaNativeGame"
        for pid in $(pgrep -x AdaNativeGame || true); do
            command="$(ps -p "$pid" -o command= || true)"
            if [[ "$command" == "$APP_BINARY" || "$command" == "$APP_BINARY "* ]]; then kill "$pid"; fi
        done
        "$SWIFT" build --product AdaNativeGame -c \(options.configuration.rawValue) --scratch-path "$BUILD_DIR" --jobs 4
        BIN_DIR="$("$SWIFT" build -c \(options.configuration.rawValue) --scratch-path "$BUILD_DIR" --show-bin-path)"
        mkdir -p "$APP_BUNDLE/Contents/MacOS"
        cp "$BIN_DIR/AdaNativeGame" "$APP_BINARY"
        for resource in "$BIN_DIR"/*.bundle "$BIN_DIR"/*.resources; do
            [[ -e "$resource" ]] || continue
            name="$(basename "$resource")"
            rm -rf "$APP_BUNDLE/$name"
            cp -R "$resource" "$APP_BUNDLE/$name"
        done
        [[ -f "$APP_BUNDLE/Contents/Info.plist" ]] || { echo "Export the macOS player before running this script." >&2; exit 1; }
        case "$MODE" in
            run) /usr/bin/open -n "$APP_BUNDLE" ;;
            --debug|debug) lldb -- "$APP_BINARY" ;;
            --logs|logs) /usr/bin/open -n "$APP_BUNDLE"; /usr/bin/log stream --info --style compact --predicate 'process == "AdaNativeGame"' ;;
            --telemetry|telemetry) /usr/bin/open -n "$APP_BUNDLE"; /usr/bin/log stream --info --style compact --predicate 'subsystem == "org.adaengine.nativegame"' ;;
            --verify|verify) /usr/bin/open -n "$APP_BUNDLE" --stdout /tmp/ada-native-game-launch.log --stderr /tmp/ada-native-game-launch.log; sleep 2; pgrep -x AdaNativeGame >/dev/null ;;
            *) echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2; exit 2 ;;
        esac
        """
    }

    static func packageApp(binaryDirectory: URL, to bundle: URL, title: String, bundleIdentifier: String = "org.adaengine.nativegame") throws {
        try ProjectDirectories.validateStorageIdentifier(bundleIdentifier)
        let macOS = bundle.appendingPathComponent("Contents/MacOS")
        let resources = bundle.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: binaryDirectory.appendingPathComponent("AdaNativeGame"), to: macOS.appendingPathComponent("AdaNativeGame"))
        for url in try FileManager.default.contentsOfDirectory(at: binaryDirectory, includingPropertiesForKeys: nil) where url.pathExtension == "bundle" || url.pathExtension == "resources" {
            try FileManager.default.copyItem(at: url, to: bundle.appendingPathComponent(url.lastPathComponent))
        }
        let plist: [String: Any] = [
            "CFBundleExecutable": "AdaNativeGame", "CFBundleIdentifier": bundleIdentifier, "CFBundleName": title, "CFBundlePackageType": "APPL",
            "NSPrincipalClass": "NSApplication", "LSMinimumSystemVersion": "15.0",
        ]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: bundle.appendingPathComponent("Contents/Info.plist"))
    }
}
/// Immutable loader ownership is retained by NativeModule for all metadata reads.
private final class NativeExportLibrary {
    #if os(Windows)
    private let handle: HMODULE
    init(url: URL) throws {
        guard let handle = url.path.withCString(encodedAs: UTF16.self, { LoadLibraryW($0) }) else {
            throw EditorPreviewBuildFailure(message: "Could not load the generated AdaScript module for metadata validation.")
        }
        self.handle = handle
    }
    deinit { FreeLibrary(handle) }
    func module() throws -> UnsafePointer<gravity_aot_module> {
        guard let symbol = GetProcAddress(handle, "ada_game_get_module") else {
            throw EditorPreviewBuildFailure(message: "Generated module accessor is missing.")
        }
        let get = unsafeBitCast(symbol, to: (@convention(c) () -> UnsafePointer<gravity_aot_module>?).self)
        guard let module = get() else { throw EditorPreviewBuildFailure(message: "Generated module metadata is missing.") }
        return module
    }
    #else
    private let handle: UnsafeMutableRawPointer
    init(url: URL) throws {
        guard let handle = dlopen(url.path, RTLD_NOW | RTLD_LOCAL) else { throw EditorPreviewBuildFailure(message: "Could not load the generated AdaScript module for metadata validation.") }
        self.handle = handle
    }
    deinit { dlclose(handle) }
    func module() throws -> UnsafePointer<gravity_aot_module> {
        guard let symbol = dlsym(handle, "ada_game_get_module") else { throw EditorPreviewBuildFailure(message: "Generated module accessor is missing.") }
        let get = unsafeBitCast(symbol, to: (@convention(c) () -> UnsafePointer<gravity_aot_module>?).self)
        guard let module = get() else { throw EditorPreviewBuildFailure(message: "Generated module metadata is missing.") }
        return module
    }
    #endif
}
#endif
