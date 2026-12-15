#if os(macOS) || os(Windows) || os(Linux)
@_spi(Internal) import AdaApp
@testable import AdaCorePipelines
import AdaECS
@_spi(Internal) @testable import AdaRender
@testable import AdaSprite
@testable import AdaTilemap
import AdaTransform
import AdaUtils
import Foundation
import Math
import Testing

/// Run one backend alone so the process does not share a previously initialized renderer.
@Suite("Sprite layout GPU rendering", .serialized)
@MainActor
struct SpriteMetalRenderingTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_SPRITE_SAGA_SMOKE"] == "1"))
    func rendersLayoutsAndPickingWithSAGA() async throws {
        try await renderCanvasMeshes(backend: .saga)
        let chunks = try await renderReferenceScene(backend: .saga)
        let sprites = try await renderReferenceScene(backend: .saga, tileMapMode: .sprites)
        #expect(chunks.data == sprites.data, "Chunk geometry must preserve the reference renderer's visible pixels.")
        let reference = try await renderReferenceScene(backend: .saga, spriteMode: .batched)
        let referenceSprites = try await renderReferenceScene(backend: .saga, tileMapMode: .sprites, spriteMode: .batched)
        #expect(chunks.data == reference.data, "SAGA instancing must match the expanded reference path.")
        #expect(sprites.data == referenceSprites.data)
        for mode in [SpriteRenderingMode.automatic, .batched] {
            let grouped = try await renderReferenceScene(backend: .saga, spriteMode: mode, grouped: true)
            #expect(grouped.data == reference.data, "Ordered sprite groups must preserve atlas UVs, tint and mixed draw order.")
        }
        // Three RGBA pixels require 12 bytes, whereas GPU copy rows require 256-byte alignment.
        let device = unsafe RenderEngine.shared.renderDevice
        let target = RenderTexture(size: SizeInt(width: 3, height: 2), scaleFactor: 1, format: .bgra8)
        let command = device.createCommandQueue().makeCommandBuffer()
        let pass = command.beginRenderPass(RenderPassDescriptor(colorAttachments: [
            .init(texture: target, operation: OperationDescriptor(loadAction: .clear, storeAction: .store), clearColor: .red)
        ]))
        pass.endRenderPass()
        command.commit()
        let image = try #require(try await device.readImage(from: target))
        #expect(image.data.count == 24)
        #expect(image.getPixel(x: 0, y: 0) == .red)
        #expect(image.getPixel(x: 2, y: 1) == .red)
        let samplingOnly = Texture2D(image: Image(width: 1, height: 1, color: .white))
        let sampledImage = try #require(try await device.readImage(from: samplingOnly))
        #expect(sampledImage.getPixel(x: 0, y: 0) == .white)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_SPRITE_SAGA_SMOKE"] == "1"))
    func rendersTileOcclusionWithSAGA() async throws { try await renderTileOcclusionMask(backend: .saga) }

    private func renderCanvasMeshes(backend: RenderBackendType) async throws {
        unsafe RenderEngine.configurations.preferredBackend = backend
        try RenderEngine.setupRenderEngine()
        try #require(unsafe RenderEngine.shared.type == backend)
        let device = unsafe RenderEngine.shared.renderDevice
        let mesh = Mesh.generate(from: Quad(size: [32, 32]).meshDescriptors(), renderDevice: device)
        let part = try #require(mesh.models.first?.parts.first)
        let material = CustomMaterial(ColorCanvasMaterial(color: .red))
        let pipeline = try #require(material.getOrCreatePipeline(for: part.vertexDescriptor, keys: [], device: device))
        let world = World()
        let projection = Transform3D(scale: [Float(2) / 128, Float(2) / 64, 0.01])
        let view = world.spawn {
            GlobalViewUniform(projectionMatrix: projection, viewProjectionMatrix: projection)
        }
        let target = RenderTexture(size: [128, 64], scaleFactor: 1, format: .bgra8)
        let command = device.createCommandQueue().makeCommandBuffer()
        let pass = command.beginRenderPass(RenderPassDescriptor(colorAttachments: [
            .init(texture: target, operation: OperationDescriptor(loadAction: .clear, storeAction: .store), clearColor: .black)
        ]))
        pass.setViewport(Rect(x: 0, y: 0, width: 128, height: 64))
        for mirrored in [false, true] {
            let model = Transform(scale: [mirrored ? -1 : 1, 1, 1], position: [mirrored ? 32 : -32, 0, 0]).matrix
            let entity = world.spawn {
                ExctractedMeshPart2d(
                    part: part,
                    material: material,
                    modelUniform: Mesh2DUniform(model: model, modelInverseTranspose: model.inverse.transpose)
                )
            }
            try Mesh2DDrawPass().render(
                with: pass,
                world: world,
                view: view,
                item: Transparent2DRenderItem(entity: entity.id, drawPass: Mesh2DDrawPass(), renderPipeline: pipeline, sortKey: 0)
            )
        }
        pass.endRenderPass()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            command.addCompletedHandler { continuation.resume() }
            command.commit()
        }
        let result = try #require(try await device.readImage(from: target))
        #expect(result.getPixel(x: 32, y: 32) == .red, "An ordinary canvas mesh must render.")
        #expect(result.getPixel(x: 96, y: 32) == .red, "A mirrored canvas mesh must render.")
        #expect(result.getPixel(x: 64, y: 32) == .black)
    }

    private func renderTileOcclusionMask(backend: RenderBackendType) async throws {
        unsafe RenderEngine.configurations.preferredBackend = backend
        try RenderEngine.setupRenderEngine()
        try #require(unsafe RenderEngine.shared.type == backend)
        TileMapComponent.registerComponent()
        Transform.registerComponent()
        GlobalTransform.registerComponent()
        Visibility.registerComponent()
        BoundingComponent.registerComponent()
        let device = unsafe RenderEngine.shared.renderDevice
        let main = World()
        main.addSystem(TileMapSystem.self)
        main.addSystem(TransformSystem.self, on: .postUpdate)
        let map = TileMap()
        let source = TextureAtlasTileSource(from: Image(width: 16, height: 16, color: .white), size: [16, 16])
        source.createTile(for: [0, 0])
        let sourceID = map.tileSet.addTileSource(source)
        try source.setOccluderPolygon([[-8, -8], [8, -8], [8, 8], [-8, 8]], at: [0, 0], referenceSize: [16, 16])
        for y in [-2, 0, 2] { map.layers[0].setCell(at: [0, y], sourceId: sourceID, atlasCoordinates: [0, 0], orientation: .mirrorX) }
        map.layers[0].setCellOcclusion(.disabled, at: [0, 2])
        map.layers[0].setCellOcclusion(try .polygon([[-8, -8], [8, -8], [0, 8]], referenceSize: [16, 16]), at: [0, -2])
        let owner = main.spawn { TileMapComponent(tileMap: map, tileDisplaySize: [16, 16]); Transform(scale: [-1, 1, 1]) }
        await main.runScheduler(.update)
        await main.runScheduler(.postUpdate)
        #expect(owner.children.isEmpty)
        let render = World()
        render.insertResource(MainWorld(world: main))
        render.insertResource(ExtractedLighting2D())
        render.addSystem(ExtractLighting2DSystem.self, on: .extract)
        render.addSystem(ExtractTileMapOccludersSystem.self, on: .extract)
        await render.runScheduler(.extract)
        let occluders = try #require(render.getResource(ExtractedLighting2D.self)?.occluders)
        #expect(occluders.count == 2)
        var scratch = Lighting2DGPUScratch()
        let light = ExtractedLight2DInstance(
            worldPosition: .zero,
            kind: .directional,
            color: .white,
            energy: 1,
            direction: [1, 0],
            radius: 64,
            spotAngle: 0,
            texture: nil,
            castsShadows: true
        )
        scratch.prepareShadowVertices(lights: [light], occluders: occluders)
        scratch.shadowVerts.write(to: device)
        let pipelines = Light2DRenderPipelines(device: device)
        let target = RenderTexture(size: [128, 128], scaleFactor: 1, format: .bgra8)
        let command = device.createCommandQueue().makeCommandBuffer()
        let pass = command.beginRenderPass(RenderPassDescriptor(colorAttachments: [
            .init(texture: target, operation: OperationDescriptor(loadAction: .clear, storeAction: .store), clearColor: .white)
        ]))
        let projection = Transform3D(scale: [Float(1) / 64, Float(1) / 64, 0.01])
        pass.setViewport(Rect(x: 0, y: 0, width: 128, height: 128))
        pass.setVertexBuffer(GlobalViewUniform(projectionMatrix: projection, viewProjectionMatrix: projection), slot: GlobalBufferIndex.viewUniform)
        pass.setVertexBuffer(scratch.shadowVerts, offset: 0, slot: 0)
        let white = Texture2D.whiteTexture
        pass.setResourceSet(RenderResourceSet(bindings: [
            .init(binding: 0, shaderStages: .fragment, resource: .texture(white)),
            .init(binding: 1, shaderStages: .fragment, resource: .sampler(white.sampler)),
        ]), index: 0)
        pass.setRenderPipelineState(pipelines.shadowFinPipeline)
        pass.draw(type: .triangle, vertexStart: 0, vertexCount: scratch.shadowVerts.count, instanceCount: 1)
        pass.endRenderPass()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            command.addCompletedHandler { continuation.resume() }
            command.commit()
        }
        let result = try #require(try await device.readImage(from: target))
        #expect(result.getPixel(x: 110, y: 64) == .black)
        #expect(result.getPixel(x: 110, y: 32) == .white)
        #expect(result.getPixel(x: 110, y: 96) == .black)
        #expect(result.getPixel(x: 16, y: 64) == .white)
        #if canImport(CoreGraphics) && canImport(ImageIO)
        let captureVariable = backend == .saga ? "ADAENGINE_TILE_OCCLUSION_SAGA_CAPTURE" : "ADAENGINE_TILE_OCCLUSION_METAL_CAPTURE"
        if let path = ProcessInfo.processInfo.environment[captureVariable] { try result.writePNG(to: URL(fileURLWithPath: path)) }
        #endif
    }

    func renderReferenceScene(
        backend: RenderBackendType,
        tileMapMode: TileMapRenderMode = .chunks,
        spriteMode: SpriteRenderingMode = .automatic,
        graphMode: Bool = false,
        canvas: [ImportedCanvasMaterial] = [],
        plainAtlas: Bool = false,
        grouped: Bool = false
    ) async throws -> Image {
        unsafe RenderEngine.configurations.preferredBackend = backend
        try RenderEngine.setupRenderEngine()
        try #require(unsafe RenderEngine.shared.type == backend, "Requested GPU backend must be active; fallback is not validation.")
        let device = unsafe RenderEngine.shared.renderDevice
        Sprite.registerComponent()
        TileMapComponent.registerComponent()
        Transform.registerComponent()
        GlobalTransform.registerComponent()
        Visibility.registerComponent()
        BoundingComponent.registerComponent()
        Camera.registerComponent()
        VisibleEntities.registerComponent()
        let mainWorld = World()
        mainWorld.addSystem(TileMapSystem.self, on: .update)
        mainWorld.addSystem(TransformSystem.self, on: .postUpdate)
        mainWorld.addSystem(UpdateBoundingsSystem.self, on: .postUpdate)

        var image = Image(width: 32, height: 16, color: .green)
        image.samplerDescription.magFilter = .nearest
        image.samplerDescription.minFilter = .nearest
        for y in 0..<16 {
            for x in 0..<32 {
                if x < 4 || x >= 28 || y < 4 || y >= 12 {
                    let color: Color = y < 8 ? (x < 16 ? .red : .green) : (x < 16 ? .blue : .yellow)
                    image.setPixel(in: [Float(x), Float(y)], color: color)
                }
            }
        }
        let atlas = TextureAtlas(from: image, size: [32, 16])
        let slice = try #require(atlas.textureSlice(in: RectInt(x: 0, y: 0, width: 32, height: 16)))
        let modes: [SpriteImageMode] = [.stretch, .fit, .fill, .sliced(SpriteSliceBorder(4)), .sliced(SpriteSliceBorder(4)), .tiled()]
        for (index, mode) in modes.enumerated() where !grouped || index != 0 {
            mainWorld.spawn {
                Sprite(texture: slice, flipX: index == 4, size: Size(width: 64, height: 64), imageMode: mode)
                Transform(position: [Float(index) * 80 - 208, 64, 0])
            }
        }
        mainWorld.spawn {
            Sprite(tintColor: .red, size: Size(width: 16, height: 16), anchor: .bottomLeft)
            Transform(position: [-240, 0, 0])
        }
        let back = mainWorld.spawn {
            Sprite(tintColor: .blue, size: Size(width: 32, height: 16))
            Transform(position: [-200, 0, 0])
        }
        let alphaTexture = Texture2D(image: Image(width: 2, height: 1, data: Data([255, 255, 255, 0, 255, 255, 255, 255])))
        let front = mainWorld.spawn {
            Sprite(texture: alphaTexture, size: Size(width: 32, height: 16))
            Transform(position: [-200, 0, 0.5])
        }

        // A reflected map with two layers must interleave with an ordinary sprite at world Z=1.
        let layeredMap = TileMap()
        let bottomSource = TextureAtlasTileSource(from: Image(width: 1, height: 1, color: .blue), size: [1, 1])
        bottomSource.createTile(for: [0, 0])
        let bottomID = layeredMap.tileSet.addTileSource(bottomSource)
        let topSource = TextureAtlasTileSource(
            from: Image(width: 2, height: 1, data: Data([0, 255, 0, 0, 0, 255, 0, 255])), size: [2, 1]
        )
        topSource.createTile(for: [0, 0])
        let topID = layeredMap.tileSet.addTileSource(topSource)
        layeredMap.layers[0].setCell(at: [0, 0], sourceId: bottomID, atlasCoordinates: [0, 0])
        let topLayer = layeredMap.createLayer()
        topLayer.zIndex = 2
        topLayer.setCell(at: [0, 0], sourceId: topID, atlasCoordinates: [0, 0])
        var layeredComponent = TileMapComponent(tileMap: layeredMap, tileDisplaySize: Size(width: 20, height: 20))
        layeredComponent.renderMode = tileMapMode
        mainWorld.spawn { layeredComponent; Transform(scale: [-1, 1, 1], position: [80, 0, 0]) }
        mainWorld.spawn { Sprite(tintColor: .red, size: Size(width: 20, height: 20)); Transform(position: [80, 0, 1]) }

        let tileMap = TileMap()
        let source = TextureAtlasTileSource(from: image, size: [32, 16])
        source.createTile(for: [0, 0])
        let sourceID = tileMap.tileSet.addTileSource(source)
        for orientation in TileOrientation.allCases {
            tileMap.setCell(for: 0, coordinates: [orientation.rawValue, 0], sourceId: sourceID, atlasCoordinates: [0, 0], orientation: orientation)
        }
        var mapComponent = TileMapComponent(tileMap: tileMap, tileDisplaySize: Size(width: 48, height: 48))
        mapComponent.renderMode = tileMapMode
        mainWorld.spawn {
            mapComponent
            Transform(position: [-224, -64, 0])
        }
        var atlasCandidates: [Entity] = []
        if !canvas.isEmpty || plainAtlas {
            var padded = Image(width: 32, height: 16, color: .green)
            padded.samplerDescription.magFilter = .nearest
            padded.samplerDescription.minFilter = .nearest
            for y in 0..<16 {
                for x in 0..<16 {
                    let solid = (4..<10).contains(x) && (4..<10).contains(y)
                    padded.setPixel(in: [Float(x), Float(y)], color: solid ? .white : .clear)
                }
            }
            let frames = TextureAtlas(from: padded, size: [16, 16])
            let frame = try #require(frames.textureSlice(in: RectInt(x: 0, y: 0, width: 16, height: 16)))
            for index in 0..<(plainAtlas ? 3 : canvas.count) {
                var sprite = Sprite(
                    texture: frame,
                    tintColor: index == 2 ? Color(1, 0.5, 1, 0.5) : .white,
                    flipX: index == 1,
                    flipY: index == 1,
                    size: Size(width: 32, height: 32)
                )
                if !plainAtlas { try sprite.setCanvasMaterial(canvas[index]) }
                let candidate = mainWorld.spawn {
                    sprite
                    Transform(position: [Float(136 + index * 40), 0, 0])
                }
                atlasCandidates.append(candidate)
            }
        }
        var graphMaterials: [ShaderGraphMaterial] = []
        if graphMode {
            var graph = ShaderGraph(target: .sprite, output: "output", nodes: [
                .init(id: "texture", operation: .spriteTexture, type: .color),
                .init(id: "output", operation: .output, inputs: ["color": .init("texture")])
            ])
            graph.renderSettings.mode = .blend
            graphMaterials = try [ShaderGraphMaterial(source: .init(graph: graph)), ShaderGraphMaterial(source: .init(graph: graph))]
            for (index, entity) in mainWorld.getEntities().sorted(by: { $0.id < $1.id }).enumerated() {
                if var sprite = entity.components[Sprite.self] {
                    sprite.graphMaterial = graphMaterials[index % 2]
                    entity.components[Sprite.self] = sprite
                }
            }
        }
        await mainWorld.runScheduler(.update)
        await mainWorld.runScheduler(.postUpdate)

        let world = World()
        world.insertResource(MainWorld(world: mainWorld))
        world.insertResource(ExtractedSprites())
        var additional = AdditionalExtractedSprites()
        if grouped {
            var run = SpriteRun(texture: slice, layer: 0)
            run.quads.append(.init(x: -208, y: 64, width: 64, height: 64))
            additional.runs.append(run)
        }
        world.insertResource(additional)
        world.insertResource(ExtractedTileMapChunks())
        world.insertResource(TileMapChunkGPUCache())
        world.insertResource(TileMapChunkRenderData())
        world.insertResource(RenderPipelines(configurator: TileMapChunkPipeline(from: world)))
        world.insertResource(RenderItems<Transparent2DRenderItem>())
        world.insertResource(SortedRenderItems<Transparent2DRenderItem>())
        world.insertResource(SpriteDrawPass())
        world.insertResource(SpriteBatches())
        var spriteData = SpriteDrawData.defaultValue
        spriteData.renderingMode = spriteMode
        world.insertResource(spriteData)
        world.insertResource(RenderPipelines(configurator: SpriteRenderPipeline()))
        world.insertResource(RenderDeviceHandler(renderDevice: device))
        world.addSystem(ExtractSpriteSystem.self, on: .extract)
        world.addSystem(ExtractTileMapSpritesSystem.self, on: .extract)
        world.addSystem(PrepareSpritesSystem.self, on: .preUpdate)
        world.addSystem(PrepareTileMapChunksSystem.self, on: .preUpdate)
        world.addSystem(Transparent2DBatchingSystem.self, on: .batching)
        world.addSystem(SpriteRenderSystem.self, on: .update)
        let view = world.spawn {
            Camera()
            VisibleEntities(entityIds: Set(mainWorld.getEntities().map(\.id)))
        }
        await world.runScheduler(.extract)
        await world.runScheduler(.preUpdate)
        await world.runScheduler(.batching)
        await world.runScheduler(.update)

        if !canvas.isEmpty {
            let batches = try #require(world.getResource(SpriteBatches.self))
            #expect(batches.batches.values.filter { $0.graphMaterial?.hasPreparedPipeline == true }.count == canvas.count)
        }
        for material in graphMaterials {
            try #require(material.compilationError == nil, Comment(rawValue: material.compilationError ?? "Expected the sprite graph to compile"))
            try #require(material.hasPreparedPipeline)
        }
        let prepared = try #require(world.getResource(SpriteDrawData.self))
        #expect(prepared.usesInstancing == (spriteMode == .automatic))
        if prepared.usesInstancing {
            #expect(prepared.vertexBuffer.isEmpty && prepared.indexBuffer.isEmpty)
            #expect(prepared.instancing.quad.count == 4 && prepared.instancing.indices.count == 6)
            #expect(!prepared.instancing.instances.isEmpty)
        }

        let target = RenderTexture(size: SizeInt(width: 512, height: 256), scaleFactor: 1, format: .bgra8)
        let commandBuffer = device.createCommandQueue().makeCommandBuffer()
        let encoder = commandBuffer.beginRenderPass(RenderPassDescriptor(colorAttachments: [
            .init(texture: target, operation: OperationDescriptor(loadAction: .clear, storeAction: .store), clearColor: .black)
        ]))
        let projection = Transform3D(scale: [Float(2) / 512, Float(2) / 256, 0.01])
        encoder.setVertexBuffer(GlobalViewUniform(projectionMatrix: projection, viewProjectionMatrix: projection), slot: GlobalBufferIndex.viewUniform)
        encoder.setViewport(Rect(x: 0, y: 0, width: 512, height: 256))
        let items = try #require(world.getResource(SortedRenderItems<Transparent2DRenderItem>.self))
        try items.items.render(with: encoder, world: world, view: view)
        encoder.endRenderPass()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            commandBuffer.addCompletedHandler { continuation.resume() }
            commandBuffer.commit()
        }
        let result = try #require(try await device.readImage(from: target))
        #expect(result.getPixel(x: 128, y: 40) == .black) // Fit leaves a margin.
        #expect(result.getPixel(x: 128, y: 64) == .green)
        #expect(result.getPixel(x: 257, y: 95) == .blue) // Nine-slice keeps the four-pixel corner.
        #expect(result.getPixel(x: 337, y: 95) == .yellow) // Flip exchanges left/right corners.
        #expect(result.getPixel(x: 30, y: 114) == .red) // Bottom-left anchor shifts geometry into the positive quadrant.
        #expect(result.getPixel(x: 10, y: 124) == .black)
        #expect(result.getPixel(x: 48, y: 128) == .blue)
        #expect(result.getPixel(x: 64, y: 128) == .white)
        #expect(result.getPixel(x: 341, y: 128) == .red)
        #expect(result.getPixel(x: 331, y: 128) == .green)
        let pickingCamera = SpritePickingCamera(entityID: view.id, viewport: Rect(x: 0, y: 0, width: 512, height: 256), projection: projection, worldTransform: .identity)
        let candidates = try [back, front].map { entity in
            SpritePickingCandidate(
                entityID: entity.id,
                sprite: try #require(entity.components[Sprite.self]),
                worldTransform: try #require(entity.components[GlobalTransform.self]).matrix
            )
        }
        #expect(SpritePicker.pick(at: [48, 128], camera: pickingCamera, candidates: candidates).first?.entityID == back.id)
        #expect(SpritePicker.pick(at: [64, 128], camera: pickingCamera, candidates: candidates).first?.entityID == front.id)
        if let entity = atlasCandidates.first {
            let item = SpritePickingCandidate(
                entityID: entity.id,
                sprite: try #require(entity.components[Sprite.self]),
                worldTransform: try #require(entity.components[GlobalTransform.self]).matrix
            )
            #expect(SpritePicker.pick(at: [376, 122], camera: pickingCamera, candidates: [item]).isEmpty)
            #expect(SpritePicker.pick(at: [386, 122], camera: pickingCamera, candidates: [item]).first?.entityID == entity.id)
        }
        // Every orientation, including reflections, reaches the real draw pass.
        for orientation in TileOrientation.allCases {
            #expect(result.getPixel(x: 32 + orientation.rawValue * 48, y: 192) != .black)
        }
        #if canImport(CoreGraphics) && canImport(ImageIO)
        let captureVariable = backend == .saga ? "ADAENGINE_SPRITE_SAGA_CAPTURE" : "ADAENGINE_SPRITE_METAL_CAPTURE"
        if tileMapMode == .chunks, let path = ProcessInfo.processInfo.environment[captureVariable] {
            try result.writePNG(to: URL(fileURLWithPath: path))
        }
        #endif
        return result
    }
}
#if os(macOS) || os(Windows) || os(Linux)
extension Render3DGPUTests {
    @MainActor @Suite("2D camera post-effects") struct PostCameraEffects {
        @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_CAMERA_FIXTURES"] != nil))
        func cameraPixels() async throws {
            let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ADA_CAMERA_FIXTURES"]))
            unsafe RenderEngine.configurations.preferredBackend = .saga
            try RenderEngine.setupRenderEngine()
            let device = unsafe RenderEngine.shared.renderDevice
            let world = World()
            world.insertResource(UpscalePipeline(device: device))
            let context = RenderContext(device: device, commandQueue: device.createCommandQueue())
            var chart = Image(width: 67, height: 35, color: .white)
            for y in 0..<chart.height {
                for x in 0..<chart.width {
                    let blue = Float((x + 3 * y) % 17) / 16
                    chart.setPixel(in: [Float(x), Float(y)], color: Color(Float(x) / 66, Float(y) / 34, blue, 1))
                }
            }
            try chart.data.write(to: root.appendingPathComponent("source.rgba"))
            let source = Texture2D(image: chart)
            let output = RenderTexture(size: source.size, scaleFactor: 1, format: .bgra8)
            func render(_ effect: CameraPostEffect, _ name: String) async throws -> Image {
                try CameraEffectPass.encode(effect: effect, source: source, destination: output, world: world, renderContext: context)
                let frame = try #require(try await device.readImage(from: output))
                try frame.data.write(to: root.appendingPathComponent(name + ".bgra"))
                return frame
            }
            let native = try CameraPostEffect(data: Data(contentsOf: root.appendingPathComponent("grayscale.cameraeffect")))
            try await checkViews(native, device: device)
            let gray = try await render(native, "gray")
            let sample = gray.getPixel(x: 45, y: 7)
            #expect(sample.red == sample.green && sample.green == sample.blue && sample.red > 0)
            try native.setValue([0], for: "amount")
            let identity = try await render(native, "identity")
            #expect(identity.getPixel(x: 23, y: 10) == chart.getPixel(x: 23, y: 10))
            var translucent = Image(width: 67, height: 35, color: .clear)
            translucent.setPixel(in: [2, 1], color: Color(0.5, 0, 0, 0.5))
            let alphaSource = Texture2D(image: translucent)
            try CameraEffectPass.encode(effect: native, source: alphaSource, destination: output, world: world, renderContext: context)
            let alphaFrame = try #require(try await device.readImage(from: output))
            #expect(alphaFrame.getPixel(x: 2, y: 1) == translucent.getPixel(x: 2, y: 1))
            #expect(alphaFrame.getPixel(x: 0, y: 0) == .clear)
            let pixel = try CameraPostEffect(data: Data(contentsOf: root.appendingPathComponent("pixelate.cameraeffect")))
            if ProcessInfo.processInfo.environment["ADA_CAMERA_PROFILE"] == "1" {
                try await measure(pixel, world: world, context: context, root: root)
            }
            for block in [1, 3, 4, 32] {
                try pixel.setValue([Float(block)], for: "pixel_size")
                for steps in [0, 1, 4, 16] {
                    try pixel.setValue([Float(steps)], for: "palette_steps")
                    for dither in [0, 1] {
                        try pixel.setValue([Float(dither)], for: "dither")
                        let frame = try await render(pixel, "pixel-\(block)-\(steps)-\(dither)")
                        try checkFrame(frame, chart: chart, block: block, steps: steps, dither: dither == 1)
                    }
                }
            }
        }

        private func checkViews(_ effect: CameraPostEffect, device: RenderDevice) async throws {
            Camera.registerComponent()
            CameraRenderGraph.registerComponent()
            RenderViewTarget.registerComponent()
            for width in [24, 37] {
                let world = World()
                world.insertResource(UpscalePipeline(device: device))
                let size = SizeInt(width: width, height: 15)
                let output = RenderTexture(size: SizeInt(width: width * 2, height: 15), scaleFactor: 1, format: .bgra8)
                for index in 0..<2 {
                    let scene = RenderTexture(size: size, scaleFactor: 1, format: .bgra8)
                    let commands = device.createCommandQueue().makeCommandBuffer()
                    let pass = commands.beginRenderPass(RenderPassDescriptor(colorAttachments: [
                        .init(texture: scene, operation: OperationDescriptor(loadAction: .clear, storeAction: .store), clearColor: .red)
                    ]))
                    pass.endRenderPass()
                    commands.commit()
                    var camera = Camera()
                    var target = RenderViewTarget()
                    target.mainTexture = scene
                    target.outputTexture = output
                    target.presentationViewport = Rect(x: Float(index * width), y: 0, width: Float(width), height: 15)
                    if index == 1 {
                        try camera.setPostEffect(effect)
                        target.postEffectOutput = RenderTexture(size: size, scaleFactor: 1, format: .bgra8)
                    }
                    let view = camera
                    let attachment = target
                    world.spawn {
                        view
                        attachment
                        CameraRenderGraph(subgraphLabel: .main2D, inputSlot: "view")
                    }
                }
                var graph = RenderGraph()
                var subgraph = RenderGraph()
                let entry = subgraph.addEntryNode(inputs: [.init(name: "view", kind: .entity)])
                subgraph.addNode(CameraEffectNode(), by: .Main2D.postEffect)
                subgraph.addNode(UpscaleNode())
                subgraph.addNodeEdge(from: entry, to: RenderNodeLabel.Main2D.postEffect)
                subgraph.addNodeEdge(from: RenderNodeLabel.Main2D.postEffect, to: UpscaleNode.name)
                graph.addSubgraph(subgraph, name: .main2D)
                graph.addNode(CameraRenderNode())
                graph.update(from: world)
                try await RenderGraphExecutor().execute(graph, renderDevice: device, in: world)
                let result = try #require(try await device.readImage(from: output))
                #expect(result.getPixel(x: width - 1, y: 7) == .red)
                let gray = result.getPixel(x: width, y: 7)
                #expect(abs(gray.red - 0.299) < 0.01 && gray.red == gray.green && gray.green == gray.blue)
            }
        }

        private func measure(_ effect: CameraPostEffect, world: World, context: RenderContext, root: URL) async throws {
            for size in [SizeInt(width: 1280, height: 720), SizeInt(width: 1920, height: 1080)] {
                let source = Texture2D(image: Image(width: size.width, height: size.height, color: .green))
                let target = RenderTexture(size: size, scaleFactor: 1, format: .bgra8)
                let screen = RenderTexture(size: size, scaleFactor: 1, format: .bgra8)
                let pipeline = try #require(world.getResource(UpscalePipeline.self))
                for enabled in [false, true] {
                    var samples: [Double] = []
                    for frame in 0..<13 {
                        var elapsed: Double? = enabled ? nil : 0
                        if enabled {
                            let stream = AsyncStream<Double>.makeStream()
                            try CameraEffectPass.encode(effect: effect, source: source, destination: target, world: world, renderContext: context) { seconds in
                                if let seconds { stream.continuation.yield(seconds * 1000) }
                                stream.continuation.finish()
                            }
                            for await milliseconds in stream.stream { elapsed = milliseconds }
                        }
                        let commands = context.commandQueue.makeCommandBuffer()
                        let pass = commands.beginRenderPass(RenderPassDescriptor(colorAttachments: [
                            .init(texture: screen, operation: OperationDescriptor(loadAction: .clear, storeAction: .store), clearColor: .black)
                        ]))
                        pass.setRenderPipelineState(pipeline.renderPipeline)
                        pass.setResourceSet(RenderResourceSet(bindings: [
                            .init(binding: 0, shaderStages: .fragment, resource: .texture(enabled ? target : source)),
                            .init(binding: 1, shaderStages: .fragment, resource: .sampler(pipeline.sampler))
                        ]), index: 0)
                        pass.draw(type: .triangle, vertexStart: 0, vertexCount: 3, instanceCount: 1)
                        pass.endRenderPass()
                        let timing = AsyncStream<Double>.makeStream()
                        commands.addCompletedTimingHandler { seconds in
                            if let seconds { timing.continuation.yield(seconds * 1000) }
                            timing.continuation.finish()
                        }
                        commands.commit()
                        for await milliseconds in timing.stream where frame > 2 {
                            if let elapsed { samples.append(elapsed + milliseconds) }
                        }
                    }
                    let image = try #require(try await context.device.readImage(from: screen))
                    #expect(image.getPixel(x: 101, y: 201) == .green)
                    try image.data.write(to: root.appendingPathComponent("present-\(size.width)-\(enabled).bgra"))
                    let median = samples.isEmpty ? "unavailable" : String(samples.sorted()[samples.count / 2])
                    print("Camera presentation \(size.width) enabled \(enabled) GPU ms \(median), samples \(samples.count)")
                }
                var samples: [Double] = []
                for frame in 0..<13 {
                    let stream = AsyncStream<Double>.makeStream()
                    try CameraEffectPass.encode(effect: effect, source: source, destination: target, world: world, renderContext: context) { seconds in
                        if let seconds { stream.continuation.yield(seconds * 1000) }
                        stream.continuation.finish()
                    }
                    for await milliseconds in stream.stream where frame > 2 {
                        samples.append(milliseconds)
                    }
                }
                let median = samples.isEmpty ? "unavailable" : String(samples.sorted()[samples.count / 2])
                print("Camera Pixelate \(size.width)x\(size.height) GPU ms \(median), samples \(samples.count), extra bytes \(size.width * size.height * 4)")
            }
        }

        private func checkFrame(_ frame: Image, chart: Image, block: Int, steps: Int, dither: Bool) throws {
            let bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
            for y in 0..<chart.height {
                for x in 0..<chart.width {
                    let col = x / block
                    let row = y / block
                    let input = chart.getPixel(x: min(col * block + block / 2, 66), y: min(row * block + block / 2, 34))
                    let output = frame.getPixel(x: x, y: y)
                    let threshold = dither ? (Float(bayer[row % 4 * 4 + col % 4]) + 0.5) / 16 : 0.5
                    func quantize(_ value: Float) -> Float {
                        let count = Float(max(2, steps) - 1)
                        return steps == 0 ? value : floor(value * count + threshold) / count
                    }
                    guard abs(quantize(input.red) - output.red) <= 2 / Float(255),
                        abs(quantize(input.green) - output.green) <= 2 / Float(255),
                        abs(quantize(input.blue) - output.blue) <= 2 / Float(255), output.alpha == 1 else {
                        Issue.record("Pixelate mismatch at \(x),\(y) for \(block), \(steps), \(dither): \(input) → \(output)")
                        return
                    }
                }
            }
        }
    }

    @MainActor @Suite("Sprite Shader Graph pixels") struct SpriteGraphs {
        @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_WESL_SPRITE_FIXTURES"] != nil))
        func weslSpritePixels() async throws {
            let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ADA_WESL_SPRITE_FIXTURES"]))
            let frost = try ImportedCanvasMaterial(data: Data(contentsOf: root.appendingPathComponent("frost.canvasmaterial")))
            let unchanged = try ImportedCanvasMaterial(artifact: frost.artifact)
            let faded = try ImportedCanvasMaterial(artifact: frost.artifact)
            try unchanged.setValue([0], for: "amount")
            let harness = SpriteMetalRenderingTests()
            for mode in [SpriteRenderingMode.batched, .automatic] {
                let plain = try await harness.renderReferenceScene(backend: .saga, spriteMode: mode, plainAtlas: true)
                let frame = try await harness.renderReferenceScene(backend: .saga, spriteMode: mode, canvas: [unchanged, frost, faded])
                for index in 0..<3 {
                    let opacity: Float = index == 2 ? 0.5 : 1
                    let strength: Float = index == 0 ? 0 : 0.65
                    let start = 376 + index * 40
                    var maxError: Float = 0
                    for y in 112..<144 {
                        for x in start..<(start + 32) {
                            let input = plain.getPixel(x: x, y: y)
                            let actual = frame.getPixel(x: x, y: y)
                            let mix = input == .black ? 0 : strength
                            func error(_ original: Float, _ ice: Float, _ channel: Float) -> Float {
                                abs(original * (1 - mix) + ice * mix * opacity - channel)
                            }
                            maxError = max(maxError, error(input.red, 0.2, actual.red), error(input.green, 0.85, actual.green), error(input.blue, 1, actual.blue))
                        }
                    }
                    #expect(maxError <= 2.0 / 255)
                }
            }
        }

        @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_CANVAS_FIXTURES"] != nil))
        func importedCanvasPixels() async throws {
            let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ADA_CANVAS_FIXTURES"]))
            let outline = try ImportedCanvasMaterial(data: Data(contentsOf: root.appendingPathComponent("outline.canvasmaterial")))
            let inside = try ImportedCanvasMaterial(artifact: outline.artifact)
            let tint = try ImportedCanvasMaterial(data: Data(contentsOf: root.appendingPathComponent("tint.canvasmaterial")))
            try outline.setValue([1, 0, 0, 1], for: "color")
            try outline.setValue([2], for: "width")
            try inside.setValue([0, 0, 1, 1], for: "color")
            try inside.setValue([1], for: "inside")
            try inside.setValue([2], for: "pattern")
            let harness = SpriteMetalRenderingTests()
            for mode in [SpriteRenderingMode.batched, .automatic] {
                let frame = try await harness.renderReferenceScene(backend: .saga, spriteMode: mode, canvas: [outline, inside, tint])
                try frame.data.write(to: root.appendingPathComponent("canvas-\(mode).bgra"))
                // First sprite begins at (376, 112), two screen pixels per texel.
                #expect(frame.getPixel(x: 384, y: 122) == .white)
                #expect(frame.getPixel(x: 380, y: 122) == .red)
                #expect(frame.getPixel(x: 378, y: 122) == .black)
                #expect(frame.getPixel(x: 380, y: 118) == .black)
                #expect(frame.getPixel(x: 406, y: 128) == .black)
                #expect(frame.getPixel(x: 428, y: 122) == .black)
                #expect(frame.getPixel(x: 428, y: 124) == .blue)
                #expect(frame.getPixel(x: 430, y: 126) == .white)
                let faded = frame.getPixel(x: 466, y: 124)
                #expect(abs(faded.red - 0.375) <= 2.0 / 255)
                #expect(abs(faded.green - 0.09375) <= 2.0 / 255)
            }
        }

        @Test(.enabled(if: GoldenFrame.activeBackend != nil), arguments: [SpriteRenderingMode.batched, .automatic])
        func identityGraphPreservesAtlasLayoutAlphaAndPainterOrder(mode: SpriteRenderingMode) async throws {
            let backend: RenderBackendType = .saga
            let harness = SpriteMetalRenderingTests()
            let stock = try await harness.renderReferenceScene(backend: backend, spriteMode: mode)
            let graph = try await harness.renderReferenceScene(backend: backend, spriteMode: mode, graphMode: true)
            #expect(stock.data == graph.data)
        }
    }
}
#endif

#endif
