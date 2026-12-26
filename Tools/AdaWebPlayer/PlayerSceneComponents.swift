@_spi(AdaEngine) import AdaEngine
import AdaScriptCompilerCore
import AdaStudioCore
import Foundation

/// Prepare every authored component before spawning anything: invalid scenes fail as a unit.
@MainActor enum PlayerSceneComponents {
    static func prepare(scene: PlayerSceneDocument, script: PlayerSceneScript, project: AdaWebPlayerProject, directory: URL) throws -> [String: [any Component]] {
        var result: [String: [any Component]] = [:]
        var meshTextures: [URL: Texture2D] = [:]
        let ids = Set(scene.entities.map(\.id))
        guard ids.count == scene.entities.count else { throw invalid("Duplicate scene entity ID") }
        let parents = Dictionary(uniqueKeysWithValues: scene.entities.compactMap { item in item.parent.map { (item.id, $0) } })
        for item in scene.entities {
            var visited = Set([item.id]), cursor = item.id
            while let parent = parents[cursor] {
                guard ids.contains(parent), visited.insert(parent).inserted else { throw invalid("Invalid scene hierarchy") }
                cursor = parent
            }
            var components: [any Component] = []
            for (name, payload) in item.components.raw.sorted(by: { $0.key < $1.key }) {
                let data = try payload.encoded()
                switch name {
                case "AdaTransform.Transform":
                    guard let value = item.components.transform, value.position.count == 3, value.rotation.count == 4, value.scale.count == 3,
                          (value.position + value.rotation + value.scale).allSatisfy(\.isFinite) else { throw invalid("Invalid Transform on \(item.name)") }
                case "AdaRender.Visibility":
                    guard ["visible", "hidden", "inherited"].contains(payload["value"].string ?? "") else { throw invalid("Invalid visibility") }
                case "AdaTilemap.TileMapComponent":
                    guard item.components.tileMap != nil else { throw invalid("Invalid tile map") }
                case "AdaRender.Camera":
                    var camera = Camera()
                    guard let projection = payload["projection"].string, ["orthographic", "perspective"].contains(projection) else { throw invalid("Unsupported camera projection") }
                    camera.projection = projection == "perspective" ? .perspective(PerspectiveProjection()) : .orthographic(OrthographicProjection())
                    camera.isActive = payload["isActive"] != .bool(false)
                    camera.renderOrder = Int(payload["renderOrder"].number ?? 0)
                    if payload["backgroundColor"] != .null { camera.backgroundColor = try decode(Color.self, payload["backgroundColor"]) }
                    components.append(camera)
                case "AdaSprite.Sprite":
                    let texture: AssetHandle<Texture2D>
                    if let source = payload["texture"].string, !source.isEmpty {
                        let url = try resource(source, project: project, directory: directory)
                        texture = AssetHandle(Texture2D(image: try Image(contentsOf: url)))
                    } else { texture = AssetHandle(Texture2D.whiteTexture) }
                    let dimensions = payload["size"]
                    let width = dimensions["width"].number ?? dimensions.array.first?.number
                    let height = dimensions["height"].number ?? dimensions.array.last?.number
                    let size = width.flatMap { width in height.map { Size(width: Float(width), height: Float($0)) } }
                    let tint = payload["tintColor"] == .null ? Color.white : try decode(Color.self, payload["tintColor"])
                    let anchor = payload["anchor"] == .null ? SpriteAnchor.center : try decode(SpriteAnchor.self, payload["anchor"])
                    let mode = payload["imageMode"] == .null ? SpriteImageMode.stretch : try decode(SpriteImageMode.self, payload["imageMode"])
                    components.append(Sprite(
                        texture: texture,
                        tintColor: tint,
                        flipX: payload["flipX"] == .bool(true),
                        flipY: payload["flipY"] == .bool(true),
                        size: size,
                        anchor: anchor,
                        imageMode: mode
                    ))
                case "AdaScene.Mesh3DComponent":
                    components.append(try mesh(payload, project: project, directory: directory, textures: &meshTextures))
                case "AdaSprite.Mesh2D": components.append(try mesh2D(payload))
                case "AdaScene.Model3DSource":
                    guard let source = payload["source"].string else { throw invalid("Model source is required") }
                    _ = try resource(source, project: project, directory: directory)
                    components.append(Model3DSource(
                        source: source,
                        animation: payload["animation"].string ?? "",
                        autoplay: !PlayerBrowserSession.editMode && payload["autoplay"] == .bool(true),
                        repeats: payload["repeats"] != .bool(false)
                    ))
                case "AdaScene.DirectionalLightComponent":
                    let color = payload["radiance"].array.compactMap(\.number)
                    guard color.isEmpty || (color.count == 3 && color.allSatisfy(\.isFinite)) else { throw invalid("Invalid light radiance") }
                    var light = DirectionalLightComponent(
                        radiance: color.isEmpty ? .one : Vector3(Float(color[0]), Float(color[1]), Float(color[2])),
                        intensity: Float(payload["intensity"].number ?? 1),
                        castShadows: payload["castShadows"] != .bool(false)
                    )
                    if payload["shadowDistance"] != .null {
                        guard let distance = payload["shadowDistance"].number.map(Float.init), distance.isFinite else {
                            throw invalid("Directional light shadow distance must be a finite number")
                        }
                        light.shadowDistance = distance
                    }
                    components.append(light)
                case "AdaScene.PointLightComponent": components.append(try decode(PointLightComponent.self, payload))
                case "AdaScene.SpotLightComponent":
                    try validateSpotLight(payload)
                    components.append(try decode(SpotLightComponent.self, payload))
                case "AdaScene.ModelAnimationPlayback3DComponent":
                    if payload["clip"] != .null, payload["clip"].string == nil { throw invalid("Model animation 'clip' must be a string") }
                    let playback = try AdaWebPlayerModelAnimationPlayback(
                        clip: payload["clip"].string,
                        speed: try number(payload, "speed", "Model animation"),
                        transitionDuration: try number(payload, "transitionDuration", "Model animation")
                    )
                    var control = ModelAnimationPlayback3DComponent()
                    control.clip = playback.clip
                    control.speed = playback.speed
                    control.transitionDuration = playback.transitionDuration
                    control.repeats = payload["repeats"] != .bool(false)
                    // The editor viewport shows the authored pose; the model system would otherwise start the clip there.
                    control.isPlaying = !PlayerBrowserSession.editMode && payload["isPlaying"] != .bool(false)
                    control.synchronizePhase = payload["synchronizePhase"] == .bool(true)
                    components.append(control)
                case "AdaPhysics.PhysicsBody3DComponent":
                    try validatePhysicsBody3D(payload)
                    components.append(try decode(PhysicsBody3DComponent.self, payload))
                // The editor writes the native module name for built-in pipeline components.
                case "AdaRender.Environment3D", "AdaCorePipelines.Environment3D":
                    var environment = try decode(Environment3D.self, payload)
                    if let source = payload["skybox"]["texture"]["assetPath"].string, source.hasPrefix("@res://") {
                        do {
                            let url = try resource(source, project: project, directory: directory)
                            let texture = try meshTextures[url] ?? Texture2D(image: Image(contentsOf: url))
                            meshTextures[url] = texture
                            environment.skybox.texture = AssetHandle(texture)
                        } catch {
                            environment.skybox.texture = nil
                            print("[AdaWebPlayer] Skybox texture unavailable: \(source)")
                        }
                    }
                    components.append(environment)
                case "AdaUI.UIComponent":
                    do {
                        let component = try PlayerSceneUI.decode(payload)
                        if PlayerBrowserSession.editMode, let source = component.source {
                            let data = try (item.components.raw["AdaScene.ScriptableComponents"] ?? .null).encoded()
                            let snapshot = try AdaScriptPreviewSnapshot(
                                source: source,
                                scriptables: JSONDecoder().decode(UIValue.self, from: data)
                            )
                            components.append(UIComponent(view: try snapshot.makeView(project: directory), behaviour: .overlay))
                        } else {
                            components.append(component)
                        }
                    } catch {
                        // On reload, propagate the diagnostic before replacing the last working world.
                        guard case .preview(_, canKeepPreview: false) = script else { throw error }
                        let message = "\(item.name) · \(error)"
                        print("[AdaWebPlayer] UI preview: \(message)")
                        components.append(UIComponent(view: Text(message).foregroundColor(.red), behaviour: .overlay))
                    }
                case "AdaScene.ScriptableComponents":
                    if !PlayerBrowserSession.editMode { components.append(try decode(ScriptableComponents.self, payload)) }
                case "AdaUI.CompanionPanel": components.append(try decode(CompanionPanel.self, payload))
                case "AdaPhysics.PhysicsBody2DComponent": components.append(try decode(PhysicsBody2DComponent.self, payload))
                case "AdaAudio.AudioSource":
                    guard let source = payload["source"].string else { throw invalid("Audio source is required") }
                    if !source.isEmpty {
                        _ = try resource(source, project: project, directory: directory, requireRegularFile: false)
                    }
                    components.append(AudioSource(
                        source: source,
                        volume: Float(payload["volume"].number ?? 1),
                        loops: payload["loops"] == .bool(true),
                        autoplay: !PlayerBrowserSession.editMode && payload["autoplay"] == .bool(true),
                        spatializationEnabled: payload["spatializationEnabled"] != .bool(false)
                    ))
                default:
                    guard let component = try script.decodeSceneComponent(named: name, data: data) else { throw invalid("Unsupported Web Player component '\(name)' on '\(item.name)'") }
                    components.append(component)
                }
            }
            result[item.id] = components
        }
        return result
    }

    private static func resource(
        _ source: String,
        project: AdaWebPlayerProject,
        directory: URL,
        requireRegularFile: Bool = true
    ) throws -> URL {
        let path = source.hasPrefix("@res://") ? "Assets/" + source.dropFirst(7) : source
        return try project.resourceURL(String(path), at: directory, requireRegularFile: requireRegularFile)
    }
    private static func decode<T: Decodable>(_ type: T.Type, _ value: StudioValue) throws -> T { try JSONDecoder().decode(type, from: value.encoded()) }
    private static func invalid(_ text: String) -> AdaWebPlayerProjectError { .invalid(text) }

    /// A present key of the wrong type must fail, not fall back to the default.
    private static func number(_ payload: StudioValue, _ key: String, _ label: String) throws -> Double? {
        if payload[key] == .null {
            return nil
        }
        guard let value = payload[key].number else { throw invalid("\(label) '\(key)' must be a number") }
        return value
    }

    /// Shared by scene loading and the editor's component preflight, so both reject the same values.
    static func validateSpotLight(_ payload: StudioValue) throws {
        _ = try AdaWebPlayerSpotLight(
            radiance: payload["radiance"] == .null ? nil : try numbers(payload["radiance"], "Spot light radiance"),
            intensity: try number(payload, "intensity", "Spot light"),
            range: try number(payload, "range", "Spot light"),
            innerConeAngle: try number(payload, "innerConeAngle", "Spot light"),
            outerConeAngle: try number(payload, "outerConeAngle", "Spot light")
        )
    }

    /// Shared by scene loading and the editor's component preflight, so both reject the same values.
    static func validatePhysicsBody3D(_ payload: StudioValue) throws {
        let material = payload["material"], mass = payload["massProperties"]
        _ = try AdaWebPlayerPhysicsBody3D(
            mode: try bodyMode(payload["mode"]),
            gravityScale: try number(payload, "gravityScale", "3D body"),
            linearVelocity: try vector(payload["linearVelocity"], "3D body linear velocity"),
            angularVelocity: try vector(payload["angularVelocity"], "3D body angular velocity"),
            friction: try number(material, "friction", "3D body"),
            restitution: try number(material, "restitution", "3D body"),
            density: try number(material, "density", "3D body"),
            mass: try number(mass, "mass", "3D body"),
            shapes: try payload["shapes"].array.map(bodyShape)
        )
    }

    /// A shape is `{"box": {"_0": {"halfExtents": {x, y, z}}}}` or `{"sphere": {"_0": {"radius": r}}}`.
    private static func bodyShape(_ item: StudioValue) throws -> AdaWebPlayerPhysicsBody3D.Shape {
        let fixture = item["fixture"]
        guard fixture.object.count == 1, let kind = fixture.object.keys.first else { throw invalid("3D body shape needs a fixture such as {\"box\": {...}}") }
        let values = fixture[kind]["_0"]
        switch kind {
        case "box": return .box(halfExtents: try vector(values["halfExtents"], "3D body box half extents") ?? [])
        case "sphere":
            guard let radius = values["radius"].number else { throw invalid("3D body sphere radius must be a number") }
            return .sphere(radius: radius)
        default: return .other
        }
    }

    private static func numbers(_ value: StudioValue, _ label: String) throws -> [Double] {
        let items = value.array
        let numbers = items.compactMap(\.number)
        guard numbers.count == items.count else { throw invalid("\(label) must be an array of numbers") }
        return numbers
    }

    /// Studio writes a vector as `{x, y, z}`; scene files written by tools may use `[x, y, z]`.
    private static func vector(_ value: StudioValue, _ label: String) throws -> [Double]? {
        if value == .null {
            return nil
        }
        if !value.array.isEmpty {
            return try numbers(value, label)
        }
        guard let x = value["x"].number, let y = value["y"].number, let z = value["z"].number else { throw invalid("\(label) must be three numbers") }
        return [x, y, z]
    }

    /// Swift's synthesized enum coding writes a mode as `{"dynamic": {}}`.
    private static func bodyMode(_ value: StudioValue) throws -> String? {
        if value == .null {
            return nil
        }
        guard value.object.count == 1, let name = value.object.keys.first else { throw invalid("3D body mode must be an object such as {\"dynamic\": {}}") }
        return name
    }

    /// Ada Studio's 2D mesh: a generated primitive drawn with a flat-color canvas material.
    private static func mesh2D(_ payload: StudioValue) throws -> Mesh2D {
        guard let engine = unsafe RenderEngine.shared else { throw invalid("Renderer unavailable") }
        // A present key of the wrong type must fail, not fall back to the default.
        if payload["mesh"] != .null, payload["mesh"].string == nil { throw invalid("2D mesh 'mesh' must be a string") }
        if payload["size"] != .null, payload["size"].number == nil { throw invalid("2D mesh 'size' must be a number") }
        let spec = try AdaWebPlayerMesh2D(mesh: payload["mesh"].string, size: payload["size"].number)
        let size = Float(spec.size), device = engine.renderDevice
        let mesh = switch spec.primitive {
        case .quad: Mesh.generate(from: Quad(size: Vector2(size, size)), renderDevice: device)
        case .circle: Mesh.generateCircle(radius: size / 2, renderDevice: device)
        }
        let color = payload["color"] == .null ? Color.white : try decode(Color.self, payload["color"])
        return Mesh2D(mesh: mesh, materials: [CustomMaterial(ColorCanvasMaterial(color: color))])
    }

    private static func mesh(
        _ payload: StudioValue,
        project: AdaWebPlayerProject,
        directory: URL,
        textures: inout [URL: Texture2D]
    ) throws -> Mesh3DComponent {
        guard let engine = unsafe RenderEngine.shared else { throw invalid("Renderer unavailable") }
        let size = Float(payload["size"].number ?? 1)
        guard size.isFinite, size > 0, size <= 100_000 else { throw invalid("Mesh size must be finite and positive") }
        let device = engine.renderDevice, mesh: Mesh
        switch payload["mesh"].string ?? "Cube" {
        case "Cube": mesh = Mesh.generateCube(size: Vector3(size, size, size), renderDevice: device)
        case "Sphere": mesh = Mesh.generateSphere(radius: size / 2, renderDevice: device)
        case "Plane": mesh = Mesh.generatePlane(size: Vector2(size, size), renderDevice: device)
        case "Quad": mesh = Mesh.generate(from: Quad(size: Vector2(size, size)), renderDevice: device)
        case "Circle": mesh = Mesh.generateCircle(radius: size / 2, renderDevice: device)
        default: throw invalid("Unsupported mesh primitive")
        }
        let color = payload["color"] == .null ? Color.white : try decode(Color.self, payload["color"])
        let material = PBRMaterial()
        material.baseColorFactor = Vector4(color.red, color.green, color.blue, color.alpha)
        material.metallicFactor = Float(min(1, max(0, payload["metallic"].number ?? 0)))
        material.roughnessFactor = Float(min(1, max(0, payload["roughness"].number ?? 0.6)))
        if payload["baseColorTexture"] != .null {
            guard let source = payload["baseColorTexture"].string,
                  source.hasPrefix("@res://"), source.lowercased().hasSuffix(".png") else {
                throw invalid("A mesh texture must be a project PNG")
            }
            let uv = payload["textureRepeat"] == .null ? [1.0, 1.0] : payload["textureRepeat"].array.compactMap(\.number)
            guard uv.count == 2, payload["textureRepeat"] == .null || payload["textureRepeat"].array.count == 2,
                  uv.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 1024 }) else {
                throw invalid("Invalid mesh texture repeat")
            }
            let url = try resource(source, project: project, directory: directory, requireRegularFile: false)
            // A removed dependency leaves the mesh editable with its existing tint.
            if FileManager.default.fileExists(atPath: url.path) {
                if textures[url] == nil {
                    textures[url] = try meshTexture(at: url)
                }
                material.baseColorTexture = textures[url]
                material.textureTransforms[0] = PBRTextureTransform(scale: Vector2(Float(uv[0]), Float(uv[1])))
            }
        }
        return Mesh3DComponent(mesh: mesh, materials: [material], castShadows: payload["castShadows"] != .bool(false), receiveShadows: payload["receiveShadows"] != .bool(false))
    }

    private static func meshTexture(at url: URL) throws -> Texture2D {
        let levels = try ImageMipmaps.make(from: Image(contentsOf: url), colorSpace: .sRGB)
        let image = levels[0]
        let sampler = SamplerDescriptor(
            minFilter: .linear, magFilter: .linear, mipFilter: .linear, addressModeU: .repeat, addressModeV: .repeat
        )
        let texture = Texture2D(descriptor: TextureDescriptor(
            width: image.width,
            height: image.height,
            pixelFormat: .rgba8,
            textureUsage: [.read],
            textureType: .texture2D,
            mipmapLevel: levels.count,
            image: image,
            debugLabel: url.lastPathComponent,
            samplerDescription: sampler
        ))
        for (index, mip) in levels.enumerated().dropFirst() {
            unsafe mip.data.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else {
                    return
                }
                unsafe texture.replaceRegion(
                    RectInt(x: 0, y: 0, width: mip.width, height: mip.height),
                    mipmapLevel: index,
                    withBytes: base,
                    bytesPerRow: mip.width * 4
                )
            }
        }
        return texture
    }
}
