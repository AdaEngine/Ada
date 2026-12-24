@_spi(AdaEngine) import AdaEngine
import AdaMultiplayer
import AdaScriptCompilerCore
import AdaStudioCore
import Foundation
import Yams

/// The portable subset of `.ascn` needed by the scene-backed Web Player.
struct PlayerSceneDocument: Decodable, Sendable {
    struct Identity: Decodable, Sendable {
        let id: String
        let name: String
    }

    struct Entity: Decodable, Sendable {
        struct Components: Decodable, Sendable {
            struct TransformValue: Decodable, Sendable {
                let position: [Float]
                let rotation: [Float]
                let scale: [Float]
            }

            struct VisibilityValue: Decodable, Sendable { let value: String }
            struct TileMapValue: Decodable, Sendable {
                let map: String
                let tileDisplaySize: [Float]
            }

            let raw: [String: StudioValue]
            init(from decoder: any Decoder) throws { raw = try [String: StudioValue](from: decoder) }
            private func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
                guard let value = raw[key], let data = try? value.encoded() else {
                    return nil
                }
                return try? JSONDecoder().decode(type, from: data)
            }
            var transform: TransformValue? { decode(TransformValue.self, "AdaTransform.Transform") }
            var visibility: VisibilityValue? { decode(VisibilityValue.self, "AdaRender.Visibility") }
            var tileMap: TileMapValue? { decode(TileMapValue.self, "AdaTilemap.TileMapComponent") }
        }

        let id: String
        let name: String
        let enabled: Bool
        let parent: String?
        let components: Components
    }

    let format: String
    let schemaVersion: Int
    let scene: Identity
    let entities: [Entity]

    static func load(project: AdaWebPlayerProject, directory: URL) throws -> Self {
        guard let entryScene = project.entryScene else {
            throw AdaWebPlayerProjectError.invalid("Scene profile has no entry scene.")
        }
        let url = try project.resourceURL(entryScene, at: directory)
        let scene = try YAMLDecoder().decode(Self.self, from: String(contentsOf: url, encoding: .utf8))
        guard scene.format == "ada.scene", scene.schemaVersion == 1 else {
            throw AdaWebPlayerProjectError.invalid("Unsupported scene format or version.")
        }
        return scene
    }
}

struct PlayerTileMap: Decodable, Sendable {
    struct PaletteLayer: Decodable, Sendable {
        let name: String
        let zIndex: Int
        let isEnabled: Bool
        let cells: [[Int]]
    }

    let atlasColors: [Color]
    let atlasTextures: [String]?
    let tileSetReference: String?
    let tileSetTiles: [TileMapSourceTile]?
    let cells: [[Int]]
    let paletteLayers: [PaletteLayer]?
}

struct PlayerTileMapResource: Sendable {
    let map: PlayerTileMap
    let images: [Image]
    let linkedImages: [Image]
}

private struct PlayerTileSet: Decodable {
    struct Tile: Decodable { let xy: [Int] }
    struct Data: Decodable {
        let id: Int
        let image: TileSourceImageDescriptor?
        let tiles: [Tile]
    }
    struct Source: Decodable {
        let type: String
        let data: Data
    }
    let sources: [Source]
}

struct PlayerAdaProjectSettings: Sendable {
    struct MultiplayerSettings: Sendable { let buildIdentifier: String; let gameIdentifier: String }
    struct PluginSettings: Sendable { let multiplayer: MultiplayerSettings }
    struct Runtime: Sendable { let plugins: Plugins }
    struct Plugins: Sendable {
        let enable: [String]
        let disable: [String]
        let settings: PluginSettings
        var multiplayerEnabled: Bool { enable.contains("multiplayer") && !disable.contains("multiplayer") }
    }
    /// Project 3D physics settings; Ada Studio's defaults when the project does not customize them.
    struct Physics3D: Sendable {
        let gravity: Vector3
        let subStepCount: Int32
    }
    let inputActions: [InputAction]
    let runtime: Runtime
    let physics3D: Physics3D
    static func load(from directory: URL) throws -> Self {
        let staged = directory.appendingPathComponent("runtime-settings.json")
        let source = FileManager.default.fileExists(atPath: staged.path) ? staged : directory.appendingPathComponent(".ada/project.json")
        let value = try StudioValue.decode(Data(contentsOf: source))
        let actions = value["inputActions"] == .null ? [] : try JSONDecoder().decode([InputAction].self, from: value["inputActions"].encoded())
        let plugins = value["runtime"]["plugins"]
        let settings = plugins["settings"]["multiplayer"]
        let multiplayer = MultiplayerSettings(
            buildIdentifier: settings["buildIdentifier"].string ?? "studio-v1",
            gameIdentifier: settings["gameIdentifier"].string ?? "StudioGame"
        )
        let runtime = Runtime(plugins: Plugins(
            enable: plugins["enable"].array.compactMap(\.string),
            disable: plugins["disable"].array.compactMap(\.string),
            settings: PluginSettings(multiplayer: multiplayer)
        ))
        let physics = plugins["settings"]["physics3d"]
        var gravity = Vector3(0, -9.81, 0)
        if physics["gravity"] != .null {
            let values = physics["gravity"].array.compactMap(\.number)
            guard values.count == 3, physics["gravity"].array.count == 3, values.allSatisfy(\.isFinite) else {
                throw AdaWebPlayerProjectError.invalid("3D physics gravity must be three finite numbers")
            }
            gravity = Vector3(Float(values[0]), Float(values[1]), Float(values[2]))
        }
        var subSteps: Int32 = 2
        if physics["subStepCount"] != .null {
            guard let count = physics["subStepCount"].number, count.isFinite, count >= 1, count <= 16, count == count.rounded() else {
                throw AdaWebPlayerProjectError.invalid("3D physics sub-step count must be a whole number from 1 to 16")
            }
            subSteps = Int32(count)
        }
        return Self(inputActions: actions, runtime: runtime, physics3D: Physics3D(gravity: gravity, subStepCount: subSteps))
    }
}

struct PlayerSceneEntryPlugin: Plugin {
    let scene: PlayerSceneDocument
    let tileMaps: [String: PlayerTileMapResource]
    let components: [String: [any Component]]
    let editor: PlayerEditorBridge

    @MainActor
    func setup(in app: borrowing AppWorlds) {
        var authored: [String: Entity] = [:]
        for item in scene.entities {
            let entity = app.main.spawn(item.name)
            authored[item.id] = entity
            entity.isActive = item.enabled
            for component in components[item.id] ?? [] { entity.components += component }
            SceneRuntimeBootstrap.prepareCamera(on: entity, in: app.main)
            if let value = item.components.transform,
                value.position.count == 3,
                value.rotation.count == 4,
                value.scale.count == 3 {
                app.main.insert(
                    Transform(
                        rotation: Quat(x: value.rotation[0], y: value.rotation[1], z: value.rotation[2], w: value.rotation[3]),
                        scale: Vector3(value.scale[0], value.scale[1], value.scale[2]),
                        position: Vector3(value.position[0], value.position[1], value.position[2])
                    ),
                    for: entity.id
                )
            }
            if item.components.visibility?.value == "hidden" {
                app.main.insert(Visibility.hidden, for: entity.id)
            }
            if let value = item.components.tileMap, let resource = tileMaps[value.map] {
                let tileMap = TileMap()
                let paletteLayers = resource.map.paletteLayers ?? []
                for (index, layer) in paletteLayers.enumerated() {
                    let target = index == 0 ? tileMap.layers[0] : tileMap.createLayer()
                    target.name = layer.name
                    target.zIndex = layer.zIndex
                    target.isEnabled = layer.isEnabled
                }
                let cellsByLayer = paletteLayers.isEmpty ? nil : paletteLayers.map(\.cells)
                do {
                    if !resource.images.isEmpty {
                        try tileMap.setImagePalette(resource.images, cells: resource.map.cells, cellsByLayer: cellsByLayer)
                    }
                    if !resource.linkedImages.isEmpty {
                        try tileMap.installLinkedImagePalette(
                            resource.linkedImages,
                            cells: resource.map.cells,
                            firstPaletteIndex: max(resource.map.atlasColors.count, resource.map.atlasTextures?.count ?? 0),
                            cellsByLayer: cellsByLayer
                        )
                    }
                } catch {
                    print("[AdaWebPlayer] Invalid tile map: \(error)")
                    continue
                }
                let size = value.tileDisplaySize
                if size.count == 2 {
                    app.main.insert(
                        TileMapComponent(tileMap: tileMap, tileDisplaySize: Size(width: size[0], height: size[1])),
                        for: entity.id
                    )
                }
            }
        }
        for item in scene.entities {
            if let parent = item.parent, let owner = authored[parent], let child = authored[item.id] { owner.addChild(child) }
        }
        editor.install(entities: authored, in: app.main)
    }
}

extension PlayerSceneDocument {
    func loadTileMaps(project: AdaWebPlayerProject, directory: URL) throws -> [String: PlayerTileMapResource] {
        var maps: [String: PlayerTileMapResource] = [:]
        for item in entities {
            guard let reference = item.components.tileMap?.map else { continue }
            guard reference.hasPrefix("@res://") else {
                throw AdaWebPlayerProjectError.invalid("Tile map reference must use @res://")
            }
            let path = "Assets/" + String(reference.dropFirst("@res://".count))
            let url = try project.resourceURL(path, at: directory)
            let map = try YAMLDecoder().decode(PlayerTileMap.self, from: String(contentsOf: url, encoding: .utf8))
            let images: [Image]
            if let paths = map.atlasTextures, !paths.isEmpty {
                var textured = try paths.map { path in
                    try Image(contentsOf: URL(fileURLWithPath: path, relativeTo: url.deletingLastPathComponent()).standardizedFileURL)
                }
                if let first = textured.first {
                    for color in map.atlasColors.dropFirst(textured.count) {
                        textured.append(Image(width: first.width, height: first.height, color: color))
                    }
                }
                images = textured
            } else {
                images = map.atlasColors.map { Image(width: 1, height: 1, color: $0) }
            }
            let linkedImages = try loadLinkedTileImages(map: map, project: project, directory: directory)
            maps[reference] = PlayerTileMapResource(map: map, images: images, linkedImages: linkedImages)
        }
        return maps
    }

    private func loadLinkedTileImages(map: PlayerTileMap, project: AdaWebPlayerProject, directory: URL) throws -> [Image] {
        guard let reference = map.tileSetReference, !reference.isEmpty else {
            return []
        }
        guard reference.hasPrefix("@res://") else {
            throw AdaWebPlayerProjectError.invalid("Tile set reference must use @res://")
        }
        let path = "Assets/" + String(reference.dropFirst("@res://".count))
        let tileSetURL = try project.resourceURL(path, at: directory)
        let tileSet = try YAMLDecoder().decode(PlayerTileSet.self, from: String(contentsOf: tileSetURL, encoding: .utf8))
        var sourceImages: [Int: Image] = [:]
        var result: [Image] = []
        for tile in map.tileSetTiles ?? [] {
            guard tile.atlasCoordinates.count == 2,
                let source = tileSet.sources.first(where: { $0.data.id == tile.sourceID }),
                source.type == String(reflecting: TextureAtlasTileSource.self),
                let descriptor = source.data.image,
                source.data.tiles.contains(where: { $0.xy == tile.atlasCoordinates }) else {
                throw AdaWebPlayerProjectError.invalid("Linked tile is missing from \(reference).")
            }
            let image: Image
            if let cached = sourceImages[tile.sourceID] {
                image = cached
            } else {
                let imageURL: URL
                if descriptor.path.hasPrefix("@res://") {
                    imageURL = try project.resourceURL("Assets/" + String(descriptor.path.dropFirst("@res://".count)), at: directory)
                } else {
                    let candidate = URL(fileURLWithPath: descriptor.path, relativeTo: tileSetURL.deletingLastPathComponent()).standardizedFileURL
                    let root = directory.standardizedFileURL.path
                    guard candidate.path.hasPrefix(root + "/") else {
                        throw AdaWebPlayerProjectError.invalid("Tile source image escapes the project.")
                    }
                    imageURL = try project.resourceURL(String(candidate.path.dropFirst(root.count + 1)), at: directory)
                }
                image = try Image(contentsOf: imageURL)
                sourceImages[tile.sourceID] = image
            }
            let x = descriptor.margin.width + tile.atlasCoordinates[0] * (descriptor.tileSize.width + descriptor.spacing.width)
            let y = descriptor.margin.height + tile.atlasCoordinates[1] * (descriptor.tileSize.height + descriptor.spacing.height)
            guard x >= 0, y >= 0, x + descriptor.tileSize.width <= image.width,
                y + descriptor.tileSize.height <= image.height else {
                throw AdaWebPlayerProjectError.invalid("Linked tile is outside its image.")
            }
            var sliced = Image(width: descriptor.tileSize.width, height: descriptor.tileSize.height)
            for row in 0..<descriptor.tileSize.height {
                for column in 0..<descriptor.tileSize.width {
                    sliced.setPixel(in: [Float(column), Float(row)], color: image.getPixel(x: x + column, y: y + row))
                }
            }
            result.append(sliced)
        }
        return result
    }
}

@MainActor
struct PlayerScene {
    let view: AnyView
    let script: PlayerSceneScript
    let gameInput = PlayerGameInput()

    static func registerScriptComponents() {
        RuntimeTypeRegistry.registerComponent(
            Transform.self,
            names: ["Transform"],
            makeDefault: { Transform() }
        )
        RuntimeTypeRegistry.registerComponent(
            Sprite.self,
            names: ["Sprite"],
            makeDefault: { Sprite(texture: Texture2D.whiteTexture) }
        )
        RuntimeTypeRegistry.registerComponent(AudioSource.self, names: ["AudioSource"], makeDefault: { AudioSource() })
        ComponentReflectionRegistry.register(AudioSource.componentDescriptor)
        ComponentReflectionRegistry.register(Transform.componentDescriptor)
        ComponentReflectionRegistry.register(Sprite.componentDescriptor)
    }

    init(
        project: AdaWebPlayerProject,
        sources: [AdaScriptSource],
        directory: URL,
        canKeepPreview: Bool = false,
        onFrameRendered: (@MainActor (Texture2D) -> Void)? = nil
    ) throws {
        let scene = try PlayerSceneDocument.load(project: project, directory: directory)
        let tileMaps = try scene.loadTileMaps(project: project, directory: directory)
        let settings = try PlayerAdaProjectSettings.load(from: directory)
        Self.registerScriptComponents()

        let script: PlayerSceneScript
        if PlayerBrowserSession.editMode {
            script = .preview(try AdaScriptSceneSchema(sources: sources), canKeepPreview: canKeepPreview)
        } else {
            script = .play(try AdaScriptPlugin(
                sources: sources,
                name: project.moduleName ?? project.title,
                startupSystemIdentifier: project.startupSystem
            ))
        }
        self.script = script
        let (scriptables, components) = try PlayerSceneUI.prepare(
            scene: scene, sources: sources, script: script, project: project, directory: directory
        )
        // 3D physics costs a Box3D world and a debug line pipeline, so only scenes that author a body pay for it.
        let usesPhysics3D = !PlayerBrowserSession.editMode && scene.entities.contains { $0.components.raw["AdaPhysics.PhysicsBody3DComponent"] != nil }
        let editor = PlayerEditorBridge()
        let configuration: MultiplayerConfiguration?
        let transport: (any MultiplayerTransport)?
        if settings.runtime.plugins.multiplayerEnabled {
            let compatibility = NetworkCompatibility(
                gameIdentifier: settings.runtime.plugins.settings.multiplayer.gameIdentifier,
                buildIdentifier: settings.runtime.plugins.settings.multiplayer.buildIdentifier
            )
            #if os(WASI)
                if let session = try PlayerBrowserSession.current() {
                    configuration = MultiplayerConfiguration(
                        role: session.role,
                        sessionID: SessionID(rawValue: session.sessionID),
                        localPeerID: PeerID(rawValue: session.peerID),
                        compatibility: compatibility,
                        snapshotsPerSecond: 20,
                        disconnectGracePeriod: 10
                    )
                    transport = CloudWebSocketTransport(credentials: CloudRelayCredentials(
                        url: session.relayURL,
                        connectionTicket: session.connectionTicket
                    ))
                } else if PlayerBrowserSession.soloMode {
                    configuration = MultiplayerConfiguration(role: .host, compatibility: compatibility)
                    transport = InMemoryTransport(hub: InMemoryTransportHub())
                } else {
                    throw AdaWebPlayerProjectError.invalid("Create or join a multiplayer room before starting the game.")
                }
            #else
                configuration = MultiplayerConfiguration(role: .host, compatibility: compatibility)
                transport = InMemoryTransport(hub: InMemoryTransportHub())
            #endif
        } else {
            configuration = nil
            transport = nil
        }
        let gameInput = self.gameInput
        self.view = AnyView(
            SceneView(
                isInteractive: !PlayerBrowserSession.editMode,
                useSceneCameras: true,
                make: { app in
                    app.addPlugin(TransformPlugin())
                    app.addPlugin(InputPlugin(actions: settings.inputActions))
                    app.addPlugin(RenderWorldPlugin())
                    app.addPlugin(EventsPlugin())
                    app.addPlugin(CameraPlugin())
                    app.addPlugin(AssetsPlugin(assetDirectory: directory.appendingPathComponent("Assets", isDirectory: true)))
                    app.addPlugin(VisibilityPlugin())
                    app.addPlugin(ScenePlugin())
                    app.addPlugin(Core2DPlugin())
                    app.addPlugin(Core3DPlugin())
                    app.addPlugin(Model3DPlugin())
                    if !PlayerBrowserSession.editMode { app.addPlugin(Physics2DPlugin()) }
                    if usesPhysics3D { app.addPlugin(Physics3DPlugin(gravity: settings.physics3D.gravity, subStepCount: settings.physics3D.subStepCount)) }
                    app.addPlugin(AudioPlugin())
                    app.addPlugin(Mesh2DPlugin())
                    app.addPlugin(SpritePlugin())
                    app.addPlugin(TileMapPlugin())
                    if !PlayerBrowserSession.editMode, let scriptables { app.addPlugin(scriptables) }
                    if scene.entities.contains(where: { $0.components.raw["AdaUI.UIComponent"] != nil }) {
                        if !PlayerBrowserSession.editMode {
                            let runtime = UIComponentRuntime(resourceRoot: directory.appendingPathComponent("Assets", isDirectory: true))
                            runtime.enableAdaScript(sourceRoot: directory)
                            app.main.insertResource(UIComponentRuntimeResource(runtime))
                        }
                        app.addPlugin(TextPlugin())
                        app.addPlugin(ViewportUIOverlayPlugin())
                    }
                    if let configuration, let transport {
                        app.addPlugin(MultiplayerPlugin(configuration: configuration, transport: transport))
                        app.addPlugin(AdaScriptMultiplayerBridgePlugin(configuration: configuration))
                    }
                    switch script {
                    case let .preview(schema, _): schema.registerSceneComponents(in: app.main)
                    case let .play(plugin): app.addPlugin(plugin)
                    }
                    app.addPlugin(PlayerSceneEntryPlugin(scene: scene, tileMaps: tileMaps, components: components, editor: editor))
                    gameInput.app = app
                    if PlayerBrowserSession.fixedTicks { gameInput.prepareFixedTicks() }
                },
                updateContent: { _, _ in },
                onFrameRendered: onFrameRendered
            )
            .activatesOnKeyboardFocus()
            #if os(WASI)
            .queuesCompletedFrames(PlayerBrowserSession.isStudioPlay)
            .onPrepareFramePresentation { PlayerBrowserSession.prepareFramePresentation() }
            .frameCaptureLabel(PlayerBrowserSession.testSession ? PlayerGameInput.captureLabel : nil)
            .onPrepareRenderedFrame(
                PlayerBrowserSession.fixedTicks ? { @MainActor @Sendable _, _ in gameInput.prepareRenderedTick() } : nil
            )
            #endif
        )
    }
}
