import AdaA2UI
import AdaAssets
import AdaEngine
import AdaScriptCompilerCore
import AdaScripting
import AdaStudioCore
import AdaUIDescription
import Foundation
#if os(WASI)
import JavaScriptKit
#endif

/// Fixed host tools: no filesystem, network or credentials are exposed to generator scripts.
@MainActor
final class PlayerAgentBridge {
    var runtimeDiagnostics: (() -> [String])?
    var gameInput: PlayerGameInput?
    var testProject: (project: AdaWebPlayerProject, directory: URL)?
    private var runningScriptTests = false
    #if os(WASI)
    private var callback: JSClosure?
    private var testCallback: JSClosure?
    #endif

    func install() {
        #if os(WASI)
        guard JSObject.global["__adaStudioPreview"].boolean == true else {
            return
        }
        let handler = JSClosure { [weak self] values in
            let input = values.first?.string ?? "{}"
            let result = MainActor.assumeIsolated { self?.execute(input) ?? "{\"error\":\"Host closed\"}" }
            return .string(result)
        }
        callback = handler
        JSObject.global["__adaStudioTool"] = handler.jsValue
        let tests = JSClosure.async { @MainActor [weak self] values in
            let input = values.first?.string ?? "{}"
            return .string(await self?.executeTest(input) ?? "{\"error\":\"Host closed\"}")
        }
        testCallback = tests
        JSObject.global["__adaStudioTestTool"] = tests.jsValue
        #endif
    }

    private func executeTest(_ input: String) async -> String {
        do {
            #if os(WASI)
            guard PlayerBrowserSession.testSession else { throw Failure("Gameplay test session required") }
            #endif
            guard input.utf8.count <= 16_384,
                  let fields = try JSONSerialization.jsonObject(with: Data(input.utf8)) as? [String: Any],
                  let name = fields["name"] as? String else {
                throw Failure("Invalid gameplay test request")
            }
            let result: [String: Any]
            switch name {
            case "test-snapshot":
                guard let gameInput, let entities = fields["entities"] as? [String], entities.count <= 24,
                      let components = fields["components"] as? [String], components.count <= 24 else {
                    throw Failure("Invalid test snapshot request")
                }
                result = try await gameInput.snapshot(entities: entities, components: components)
            case "test-step":
                guard let gameInput, let count = fields["count"] as? Int else { throw Failure("Invalid game tick count") }
                result = ["tick": try await gameInput.advance(count: count)]
            case "test-key":
                guard let gameInput, let key = fields["key"] as? String, let down = fields["down"] as? Bool else { throw Failure("Invalid test key") }
                try await gameInput.sendBetweenUpdates(key: key, down: down)
                result = ["ok": true]
            case "test-capture":
                guard let gameInput, fields["tick"] == nil || fields["tick"] is Int else {
                    throw Failure("Invalid game capture request")
                }
                result = ["image": try await gameInput.captureFrame(at: fields["tick"] as? Int)]
            case "script-tests":
                result = try await runScriptTests(filter: fields["filter"] as? String)
            default:
                throw Failure("Unknown gameplay test request")
            }
            let output = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
            let outputLimit = name == "test-capture" ? 4 * 1024 * 1024 : 96 * 1024
            guard output.count <= outputLimit, let response = String(bytes: output, encoding: .utf8) else {
                throw Failure("Test output exceeded its limit. Narrow the test filter or watched state.")
            }
            return response
        } catch {
            let value = ["error": String(describing: error)]
            let data = try? JSONSerialization.data(withJSONObject: value)
            return data.flatMap { String(bytes: $0, encoding: .utf8) } ?? "{}"
        }
    }

    private func runScriptTests(filter: String?) async throws -> [String: Any] {
        guard let (project, directory) = testProject, !runningScriptTests, (filter?.utf8.count ?? 0) <= 120 else {
            throw Failure("AdaScript test session is unavailable or already running")
        }
        runningScriptTests = true
        defer { runningScriptTests = false }
        PlayerScene.registerScriptComponents()
        let inputs = try project.loadTestSources(at: directory)
        guard inputs.reduce(0, { $0 + $1.source.utf8.count }) <= 2 * 1024 * 1024 else { throw Failure("AdaScript test sources exceed 2 MiB") }
        let plugin = try AdaScriptPlugin(
            sources: inputs,
            name: project.moduleName ?? project.title,
            startupSystemIdentifier: project.startupSystem,
            communityPolicy: .projectTests,
            includeTests: true
        )
        let outcomes = try await plugin.runTestsCooperatively(matching: filter)
        let passed = outcomes.filter { $0.outcome == .passed }.count
        let failed = outcomes.count - passed
        let status = outcomes.isEmpty ? (filter?.isEmpty == false ? "no_matches" : "no_tests") : failed == 0 ? "passed" : "failed"
        let tests = outcomes.map { outcome in
            [
                "name": String(outcome.test.displayName.prefix(160)),
                "path": outcome.test.path,
                "line": outcome.test.line,
                "passed": outcome.outcome == .passed,
                "durationSeconds": Double(outcome.duration.components.seconds) + Double(outcome.duration.components.attoseconds) / 1e18,
                "diagnostics": outcome.diagnostics.prefix(8).map { String($0.prefix(300)) }
            ] as [String: Any]
        }
        return ["status": status, "passed": passed, "failed": failed, "tests": tests]
    }

    func execute(_ input: String) -> String {
        do {
            guard input.utf8.count <= 1_048_576,
                  let fields = try JSONSerialization.jsonObject(with: Data(input.utf8)) as? [String: Any],
                  let name = fields["name"] as? String else {
                throw Failure("Invalid tool request")
            }
            let result = try run(name, fields)
            let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
            return String(bytes: data, encoding: .utf8) ?? "{}"
        } catch {
            let value = ["error": String(describing: error)]
            let data = try? JSONSerialization.data(withJSONObject: value)
            return data.flatMap { String(bytes: $0, encoding: .utf8) } ?? "{}"
        }
    }

    /// Match Web Player's build defaults. Only the player supplies platform, engine and host identity.
    private func scriptInputs(_ fields: [String: Any]) throws -> (build: AdaScriptProjectSettings.Build, context: AdaScriptBuildContext) {
        let data = try JSONSerialization.data(withJSONObject: ["build": fields["scriptBuild"] ?? [String: Any]()])
        let settings = try AdaScriptProjectSettings(data: data)
        let context = settings.context(configuration: settings.build.configuration ?? .release, target: .init(platform: .web))
        return (settings.build, context)
    }

    private func draft(_ fields: [String: Any], checking: Bool) throws -> [String: Any] {
        guard let revision = fields["revision"] as? String, UUID(uuidString: revision) != nil,
              let policy = AdaScriptContractMode(rawValue: fields["contracts"] as? String ?? ""),
              let types = AdaScriptTypeCheckingMode(rawValue: fields["typeMode"] as? String ?? ""),
              let inputs = fields["sources"] as? [[String: String]], inputs.count <= 512 else {
            throw Failure("Invalid AdaScript draft settings.")
        }
        func files(_ input: [[String: String]]) throws -> [String: AdaScriptCompilerSource] {
            var result: [String: AdaScriptCompilerSource] = [:]
            for item in input {
                guard let path = item["path"], let source = item["source"], path.hasPrefix("Sources/"),
                      path.hasSuffix(".ada"), path.utf8.count <= 512, source.utf8.count <= 524_288,
                      !path.contains("\\"), !path.contains(":"), !path.hasPrefix("Sources/Libraries/"),
                      path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }),
                      try AdaScriptModulePaths.canonicalSourcePath(path) == path, result[path.lowercased()] == nil else {
                    throw Failure("Invalid draft file.")
                }
                result[path.lowercased()] = .init(path: String(path.dropFirst(8)), source: source)
            }
            return result
        }
        let context = try scriptInputs(fields).context
        var sources = try files(inputs)
        let baseline = try AdaScriptDraftAnalysis.analyzeSerial(sources: Array(sources.values), mode: types, contracts: policy, context: context)
        let entry = fields["entry"] as? [String: Any] ?? [:]
        let plugins = fields["plugins"] as? [String: Any] ?? [:]
        let presets = [
            "game2d": ["audio", "core2d", "light2d", "mesh2d", "physics2d", "sprite", "tilemap", "upscale"],
            "game3d": ["audio", "core3d", "model3d", "physics3d", "upscale"],
            "ui": ["core2d", "upscale"]
        ]
        guard let defaults = presets[plugins["preset"] as? String ?? "game2d"],
              (plugins["presetVersion"] as? Int ?? 1) == 1 else { throw Failure("Unsupported plugin preset.") }
        let web = (plugins["platformOverrides"] as? [String: [String: Any]])?["web"] ?? [:]
        let dependencies = [
            "core2d": ["upscale"], "core3d": ["upscale"], "sprite": ["core2d"],
            "mesh2d": ["core2d"], "model3d": ["core3d"], "light2d": ["core2d", "mesh2d", "sprite"],
            "physics2d": ["core2d"], "physics3d": ["core3d"], "navigation3d": ["physics3d"],
            "multiplayer": ["core2d", "sprite"], "tilemap": ["core2d", "mesh2d", "sprite"],
            "audio": [], "upscale": []
        ]
        let localEnable = Set(web["enable"] as? [String] ?? [])
        let localDisable = Set(web["disable"] as? [String] ?? [])
        let enabled = Set(plugins["enable"] as? [String] ?? []).union(localEnable).subtracting(localDisable)
        let disabled = Set(plugins["disable"] as? [String] ?? []).union(localDisable).subtracting(localEnable)
        guard enabled.union(disabled).isSubset(of: dependencies.keys) else { throw Failure("Unknown runtime plugin.") }
        var active = Set(defaults).union(enabled).subtracting(disabled)
        var pending = active.sorted()
        while let plugin = pending.popLast() {
            for required in dependencies[plugin] ?? [] {
                guard !disabled.contains(required) else { throw Failure("Disabled plugin \(required) is required by \(plugin).") }
                if active.insert(required).inserted { pending.append(required) }
            }
        }
        let info = AdaScriptDraftPresentation(
            revision: revision,
            root: "Sources",
            typeMode: types,
            contracts: policy,
            entry: ["scene", "startupSystem", "view"].compactMap { entry[$0] as? String },
            plugins: active.sorted()
        )
        let json: String
        if checking {
            guard let edits = fields["edits"] as? [[String: String]], (1...64).contains(edits.count),
                  edits.reduce(0, { $0 + ($1["source"]?.utf8.count ?? 0) }) <= 512_000 else { throw Failure("Invalid draft size.") }
            for (key, value) in try files(edits) {
                guard sources[key] == nil || sources[key]?.path == value.path else { throw Failure("Ambiguous draft path.") }
                sources[key] = value
            }
            guard sources.count <= 512 else { throw Failure("Too many source files.") }
            let proposed = try AdaScriptDraftAnalysis.analyzeSerial(sources: Array(sources.values), mode: types, contracts: policy, context: context)
            json = try info.report(original: baseline, draft: proposed)
        } else {
            guard fields["symbol"] == nil || fields["symbol"] is String,
                  fields["conditions"] == nil || fields["conditions"] is String,
                  fields["examples"] == nil || fields["examples"] is [[String: String]] else { throw Failure("Invalid draft context.") }
            json = try info.context(
                baseline,
                symbol: fields["symbol"] as? String ?? "",
                conditions: fields["conditions"] as? String ?? "",
                examples: fields["examples"] as? [[String: String]] ?? []
            )
        }
        guard let result = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { throw Failure("Invalid draft response.") }
        return result
    }

    private func run(_ name: String, _ fields: [String: Any]) throws -> [String: Any] {
        if name == "capabilities" {
            return [
                "runtimeAPI": 4, "agentToolsVersion": 2, "sourceSchemas": true, "adaScriptDrafts": true,
                "playScenarios": true, "adaScriptTests": true
            ]
        }
        if name == "validate-component-values" {
            return try validateComponentValues(fields)
        }
        if name == "runtime-diagnostics" {
            return ["diagnostics": Array((runtimeDiagnostics?() ?? []).suffix(30))]
        }
        if name == "game-input" {
            guard let key = fields["key"] as? String, let down = fields["down"] as? Bool, let gameInput else { throw Failure("Gameplay input unavailable") }
            try gameInput.send(key: key, down: down)
            return ["ok": true]
        }
        if name == "adascript-context" || name == "adascript-check" {
            return try draft(fields, checking: name == "adascript-check")
        }
        if name == "inspect-sources" {
            guard let input = fields["sources"] as? [[String: String]], input.count <= 512 else { throw Failure("Expected at most 512 AdaScript source files") }
            var names = Set<String>()
            let sources = try input.map { item -> AdaScriptCompilerSource in
                guard let path = item["path"], path.hasPrefix("Sources/"), path.hasSuffix(".ada"),
                      !path.split(separator: "/").contains(".."), names.insert(path).inserted,
                      let source = item["source"], source.utf8.count <= 512 * 1024 else { throw Failure("Invalid AdaScript source path or size") }
                return AdaScriptCompilerSource(path: path, source: source)
            }
            let (build, context) = try scriptInputs(fields)
            let data = try AdaScriptAgentSchemaCatalog.encoded(sources: sources.filter { build.includes($0.path) }, context: context)
            guard let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw Failure("Invalid schema catalog")
            }
            return value
        }
        if name == "api-describe" {
            let query = (fields["query"] as? String ?? "").lowercased()
            let environment = AdaScriptTypeEnvironment.standard
            let types = environment.members.keys.sorted().filter { query.isEmpty || $0.lowercased().contains(query) }
            let listedTypes = types.prefix(30).map { type in
                let members = (environment.members[type] ?? [:]).sorted { $0.key < $1.key }.map { name, member in
                    ["name": name, "type": member.type.displayName, "description": member.detail ?? "", "insertText": member.insertText ?? name]
                }
                return ["name": type, "members": members] as [String: Any]
            }
            return ["source": "Linked AdaScript compiler type environment", "types": listedTypes]
        }
        if name == "a2ui-export" {
            guard let surface = fields["surface"] as? [String: Any], let id = surface["id"] as? String,
                  let components = surface["components"] as? [[String: Any]], let model = surface["data"] as? [String: Any] else {
                throw Failure("Invalid UI surface")
            }
            let client = A2UIClient()
            let envelopes: [[String: Any]] = [
                ["version": "v0.9.1", "createSurface": ["surfaceId": id, "catalogId": A2UIClient.catalogID]],
                ["version": "v0.9.1", "updateComponents": ["surfaceId": id, "components": components]],
                ["version": "v0.9.1", "updateDataModel": ["surfaceId": id, "value": model]]
            ]
            for envelope in envelopes { try client.receive(JSONSerialization.data(withJSONObject: envelope)) }
            guard let view = client.surfaces[id] else { throw Failure("Surface not created") }
            return ["content": try view.snapshot().encodedYAML()]
        }
        guard let source = fields["source"] as? String, source.utf8.count <= 65_536 else { throw Failure("Missing generator source (maximum 64 KiB)") }
        let data: Data
        switch name {
        case "editor_sprite_generate":
            let result = try AdaScriptSpriteGenerator.generate(source: source)
            data = try PNGWriter().encode(width: result.canvas.width, height: result.canvas.height, rgba: result.canvas.rgba())
        case "editor_audio_generate":
            data = try WAVWriter().encode(AdaScriptSoundGenerator.generate(source: source))
        case "editor_model_generate":
            data = try GLBWriter().encode(AdaScriptModelGenerator.generate(source: source))
        case "editor_voxel_generate":
            let result = try AdaScriptVoxelGenerator.generate(source: source)
            data = try VOXWriter().encode(model: result.model, palette: result.palette)
        default: throw Failure("Unavailable host tool: " + name)
        }
        guard data.count <= 16 * 1024 * 1024 else { throw Failure("Generated asset exceeds 16 MiB") }
        return ["data": data.base64EncodedString(), "bytes": data.count]
    }

    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    /// Decode complex values with the same native codecs as scene loading, without
    /// creating textures, worlds, scripts or gameplay systems. JSON is carried as
    /// text so JavaScript cannot round native 64-bit masks before decoding.
    private func validateComponentValues(_ fields: [String: Any]) throws -> [String: Any] {
        guard let components = fields["components"] as? [[String: String]], components.count <= 4096 else {
            throw Failure("Expected component payloads")
        }
        var diagnostics: [[String: String]] = []
        for item in components {
            guard let name = item["typeName"], let text = item["payloadJSON"], let entity = item["entityID"] else { throw Failure("Missing component payload") }
            let data = Data(text.utf8)
            do {
                switch name {
                case "AdaPhysics.PhysicsBody2DComponent": _ = try JSONDecoder().decode(PhysicsBody2DComponent.self, from: data)
                case "AdaScene.PointLightComponent": _ = try JSONDecoder().decode(PointLightComponent.self, from: data)
                case "AdaScene.SpotLightComponent":
                    try PlayerSceneComponents.validateSpotLight(JSONDecoder().decode(StudioValue.self, from: data))
                    _ = try JSONDecoder().decode(SpotLightComponent.self, from: data)
                case "AdaScene.ModelAnimationPlayback3DComponent":
                    // The Player fills missing keys with engine defaults, so the preflight does too.
                    struct PlaybackValues: Decodable { let clip: String?; let speed: Double?; let transitionDuration: Double? }
                    let values = try JSONDecoder().decode(PlaybackValues.self, from: data)
                    _ = try AdaWebPlayerModelAnimationPlayback(clip: values.clip, speed: values.speed, transitionDuration: values.transitionDuration)
                case "AdaPhysics.PhysicsBody3DComponent":
                    try PlayerSceneComponents.validatePhysicsBody3D(JSONDecoder().decode(StudioValue.self, from: data))
                    _ = try JSONDecoder().decode(PhysicsBody3DComponent.self, from: data)
                case "AdaRender.Environment3D", "AdaCorePipelines.Environment3D": _ = try JSONDecoder().decode(Environment3D.self, from: data)
                case "AdaSprite.Sprite":
                    struct SpriteValues: Decodable { let anchor: SpriteAnchor; let imageMode: SpriteImageMode }
                    _ = try JSONDecoder().decode(SpriteValues.self, from: data)
                default: throw Failure("Unsupported native preflight component: " + name)
                }
            } catch {
                let context: DecodingError.Context?
                switch error {
                case let DecodingError.dataCorrupted(value), let DecodingError.keyNotFound(_, value),
                     let DecodingError.typeMismatch(_, value), let DecodingError.valueNotFound(_, value): context = value
                default: context = nil
                }
                let field = context?.codingPath.map(\.stringValue).joined(separator: ".") ?? ""
                diagnostics.append([
                    "entityID": entity,
                    "component": name,
                    "path": "entities.\(entity).components.\(name)" + (field.isEmpty ? "" : "." + field),
                    "message": String(describing: error),
                    "repairTool": "editor_components_describe"
                ])
            }
        }
        return ["valid": diagnostics.isEmpty, "diagnostics": diagnostics]
    }
}
