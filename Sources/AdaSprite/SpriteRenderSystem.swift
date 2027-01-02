//
//  Render2DSystem.swift
//  AdaEngine
//
//  Created by v.prusakov on 5/10/22.
//

import AdaAssets
import AdaCorePipelines
import AdaECS
@_spi(Internal) import AdaRender
import AdaTransform
import AdaUtils
import Math

// MARK: - Sprite Batching

/// A batch of sprites with the same texture.
public struct SpriteBatch: Sendable {
    /// The texture for this batch.
    public var texture: Texture2D
    /// The range of prepared quads; instancing uses it directly, batching expands each quad to six indices.
    public var range: Range<Int32>
    public var graphMaterial: ShaderGraphMaterial?
}

/// A resource that contains all sprite batches for rendering.
public struct SpriteBatches: Resource {
    /// Map from batch entity ID to sprite batch data.
    public var batches: [Entity.ID: SpriteBatch]

    /// Initialize a new sprite batches resource.
    public init(batches: [Entity.ID: SpriteBatch] = [:]) {
        self.batches = batches
    }
}

// MARK: - Extraction to Render World

/// A resource that contains the extracted sprites.
public struct ExtractedSprites: Resource {
    /// The extracted sprites.
    public var sprites: SparseSet<Entity.ID, ExtractedSprite>

    /// Initialize a new extracted sprites.
    ///
    /// - Parameter sprites: The extracted sprites.
    public init(sprites: SparseSet<Entity.ID, ExtractedSprite> = [:]) {
        self.sprites = sprites
    }
}

/// Sprite data contributed by render features that do not materialize one ECS entity per sprite.
public struct AdditionalExtractedSprites: Resource {
    /// Ordered, already culled groups shared by all camera views. Replace or clear every frame.
    public var runs: [SpriteRun] = []
    /// Extracted sprites keyed by their frame-local render identifier.
    public var sprites: [Entity.ID: ExtractedSprite]

    /// Initialize additional extracted sprites.
    public init(sprites: [Entity.ID: ExtractedSprite] = [:]) {
        self.sprites = sprites
    }
}

/// A sprite that contains the extracted sprite.
public struct ExtractedSprite: Sendable {
    /// The entity id of the extracted sprite.
    public var entityId: Entity.ID
    /// The texture of the extracted sprite.
    public var texture: Texture2D?
    /// Custom size of extracted sprite.
    public var size: Size?
    /// The flip x of the extracted sprite.
    public var flipX: Bool
    /// The flip y of the extracted sprite.
    public var flipY: Bool
    /// The tint color of the extracted sprite.
    public var tintColor: Color
    /// The transform of the extracted sprite.
    public var transform: Transform
    /// The world transform of the extracted sprite.
    public var worldTransform: Transform3D
    /// The source entity used for per-camera visibility, or `nil` to render for every camera.
    public var visibilityEntityId: Entity.ID?
    /// Local sprite layout, copied during extraction.
    public var anchor: SpriteAnchor
    public var imageMode: SpriteImageMode
    public var graphMaterial: ShaderGraphMaterial?

    /// Initialize an extracted sprite.
    public init(
        entityId: Entity.ID,
        texture: Texture2D?,
        size: Size?,
        flipX: Bool,
        flipY: Bool,
        tintColor: Color,
        transform: Transform,
        worldTransform: Transform3D,
        visibilityEntityId: Entity.ID? = nil,
        anchor: SpriteAnchor = .center,
        imageMode: SpriteImageMode = .stretch
    ) {
        self.entityId = entityId
        self.texture = texture
        self.size = size
        self.flipX = flipX
        self.flipY = flipY
        self.tintColor = tintColor
        self.transform = transform
        self.worldTransform = worldTransform
        self.visibilityEntityId = visibilityEntityId
        self.anchor = anchor
        self.imageMode = imageMode
        self.graphMaterial = nil
    }
}

/// A data for drawing sprites.
public struct SpriteDrawData: Resource, DefaultValue {
    public var vertexBuffer: BufferData<SpriteVertexData>
    public var indexBuffer: BufferData<UInt32>
    /// Automatic instancing on capable devices, or the expanded-vertex reference path.
    public var renderingMode: SpriteRenderingMode = .automatic
    var instancing = SpriteInstancingData()
    #if os(WASI)
    var webRuns = WebSpriteRuns()
    #endif
    var usesInstancing = false

    public static let defaultValue: SpriteDrawData = {
        Self(
            vertexBuffer: .init(label: "SpriteRenderSystem_VertexBuffer", elements: []),
            indexBuffer: .init(label: "SpriteRenderSystem_IndexBuffer", elements: [])
        )
    }()
}

/// Exctract sprites to RenderWorld for future rendering.
@System
@inline(__always)
public func ExtractSprite(
    _ world: World,
    _ sprites: Extract<
        Query<Entity, Sprite, GlobalTransform, Transform, Visibility>
    >,
    _ hierarchy: Extract<Query<RelationshipComponent>>,
    _ extractedSprites: ResMut<ExtractedSprites>
) {
    _ = hierarchy.wrappedValue
    // Fill a local set and swap it in once: writing through `ResMut`'s keypath-based dynamic member
    // per sprite costs runtime keypath access, allocations and change-tick bookkeeping for every row.
    var extracted = SparseSet<Entity.ID, ExtractedSprite>()
    swap(&extracted, &extractedSprites.wrappedValue.sprites)
    extracted.removeAll(keepingCapacity: true)
    sprites.wrappedValue.forEach { entity, sprite, globalTransform, transform, visible in
        guard visible.isVisible(inHierarchyOf: entity) else {
            return
        }
        var extractedSprite = ExtractedSprite(
            entityId: entity.id,
            texture: sprite.texture?.asset,
            size: sprite.size,
            flipX: sprite.flipX,
            flipY: sprite.flipY,
            tintColor: sprite.tintColor,
            transform: transform,
            worldTransform: globalTransform.matrix,
            visibilityEntityId: entity.id,
            anchor: sprite.anchor,
            imageMode: sprite.imageMode
        )
        if let canvas = sprite.canvasMaterial {
            do {
                try sprite.validateMaterials()
                var region: [Float] = [0, 0, 1, 1]
                if let coords = extractedSprite.texture?.textureCoordinates, coords.count == 4 {
                    let first = coords[0]
                    let last = coords[2]
                    region = [
                        min(first.x, last.x), min(first.y, last.y),
                        abs(last.x - first.x), abs(last.y - first.y)
                    ]
                }
                let seconds = world.getResource(ShaderGraphClock.self)?.elapsed ?? 0
                extractedSprite.graphMaterial = try canvas.prepare(region: region, seconds: seconds)
            } catch {
                canvas.binding.reportCompilationError(error)
            }
        } else {
            sprite.graphMaterial?.updateAutomaticTime(world.getResource(ShaderGraphClock.self)?.elapsed ?? 0)
            extractedSprite.graphMaterial = sprite.graphMaterial
        }
        extracted[entity.id] = extractedSprite
    }
    swap(&extracted, &extractedSprites.wrappedValue.sprites)
}

@System
@inline(__always)
func UpdateBoundings(
    _ sprites: FilterQuery<
        Entity, Sprite, Ref<BoundingComponent>,
        And<
            With<Sprite>,
            Or<Changed<Transform>, Changed<Sprite>>,
            Without<NoFrustumCulling>
        >,
    >,
    _ meshes: FilterQuery<
        Mesh2D, Ref<BoundingComponent>,
        Or<Changed<Mesh2D>, Without<NoFrustumCulling>>
    >
) async {
    await sprites.parallel()
        .forEach { _, sprite, bounds in
            guard let size = (sprite.size ?? sprite.texture?.asset.size.toSize())?.asVector2 else {
                return
            }
            let geometry = SpriteGeometry(size: size, sourceSize: size, anchor: sprite.anchor, imageMode: sprite.imageMode)
            guard geometry.isValid else {
                bounds.bounds = .aabb(.empty)
                return
            }
            // Fit can occupy less space; the nominal rectangle conservatively contains every mode.
            bounds.bounds = .aabb(
                AABB(
                    center: Vector3(-sprite.anchor.x * size.x, -sprite.anchor.y * size.y, 0),
                    halfExtents: Vector3(0.5 * size, 0)
                )
            )
        }

    await meshes.parallel()
        .forEach { mesh2d, bounds in
            bounds.bounds = .aabb(mesh2d.mesh.bounds)
        }
}

@System
package func PrepareSprites(
    _ camera: Query<
        Camera,
        VisibleEntities
    >,
    _ renderItems: ResMut<RenderItems<Transparent2DRenderItem>>,
    _ spriteRenderPipeline: ResMut<RenderPipelines<SpriteRenderPipeline>>,
    _ renderDevice: Res<RenderDeviceHandler>,
    _ extractedSprites: Res<ExtractedSprites>,
    _ additionalSprites: Res<AdditionalExtractedSprites>,
    _ particleSprites: Res<ExtractedParticleSprites?>,
    _ spriteDrawPass: Res<SpriteDrawPass>
) {
    let pipeline = spriteRenderPipeline.wrappedValue.pipeline(device: renderDevice.renderDevice)
    let drawPass = spriteDrawPass.wrappedValue
    // Append to a local array and swap it back once: per-item writes through `ResMut`'s keypath-based
    // dynamic member cost allocations and retains for every render item.
    var items: [Transparent2DRenderItem] = []
    swap(&items, &renderItems.wrappedValue.items)
    var hasView = false
    camera.forEach { _, entities in
        hasView = true
        for sprite in extractedSprites.wrappedValue.sprites {
            if !entities.entityIds.contains(sprite.entityId) {
                continue
            }

            items.append(
                Transparent2DRenderItem(
                    entity: sprite.entityId,
                    drawPass: drawPass,
                    renderPipeline: pipeline,
                    sortKey: sprite.worldTransform.w.z,
                    batchRange: 0..<0
                )
            )
        }

        func prepareAdditionalSprite(_ sprite: ExtractedSprite) {
            if let visibilityEntityId = sprite.visibilityEntityId,
                !entities.entityIds.contains(visibilityEntityId) {
                return
            }
            items.append(
                Transparent2DRenderItem(
                    entity: sprite.entityId,
                    drawPass: drawPass,
                    renderPipeline: pipeline,
                    sortKey: sprite.worldTransform.w.z,
                    batchRange: 0..<0
                )
            )
        }
        additionalSprites.wrappedValue.sprites.values.forEach(prepareAdditionalSprite)
        particleSprites.wrappedValue?.sprites.values.forEach(prepareAdditionalSprite)
    }
    // Every view consumes the shared sorted list. Submit a global group only once.
    if hasView {
        for (index, run) in additionalSprites.wrappedValue.runs.enumerated() where !run.quads.isEmpty {
            // A nil range prevents the generic sorter from coalescing placeholder IDs.
            items.append(Transparent2DRenderItem(
                entity: 0, drawPass: SpriteDrawPass(runIndex: index), renderPipeline: pipeline, sortKey: run.layer
            ))
        }
    }
    swap(&items, &renderItems.wrappedValue.items)
}

@PlainSystem
public struct SpriteRenderSystem {
    @ResMut<SortedRenderItems<Transparent2DRenderItem>>
    private var renderItems

    @Res
    private var spriteDrawPass: SpriteDrawPass

    @Res<ExtractedSprites>
    private var extractedSprites

    @Res<AdditionalExtractedSprites>
    private var additionalSprites

    @Res<ExtractedParticleSprites?>
    private var particleSprites

    @ResMut
    private var spriteRenderPipeline: RenderPipelines<SpriteRenderPipeline>

    @Res
    private var renderDevice: RenderDeviceHandler

    @ResMut
    private var spriteBatches: SpriteBatches

    @ResMut
    private var spriteData: SpriteDrawData

    static let quadPosition: [Vector4] = [
        [-0.5, -0.5, 0.0, 1.0],
        [0.5, -0.5, 0.0, 1.0],
        [0.5, 0.5, 0.0, 1.0],
        [-0.5, 0.5, 0.0, 1.0],
    ]

    public init(world _: World) {}

    public func update(context _: UpdateContext) {
        spriteBatches.batches.removeAll(keepingCapacity: true)
        let device = renderDevice.renderDevice
        let usesInstancing = spriteData.renderingMode == .automatic && device.supportsInstancedVertexInputs
        spriteData.usesInstancing = usesInstancing
        spriteData.instancing.instances.elements.removeAll(keepingCapacity: true)
        let runs = additionalSprites.runs
        #if os(WASI)
        // A mixed list needs the full affine layout and one continuous batch range.
        let onlyRuns = usesInstancing && !runs.isEmpty && !renderItems.items.items.isEmpty && renderItems.items.items.allSatisfy {
            ($0.drawPass as? SpriteDrawPass)?.runIndex != nil
        }
        spriteData.webRuns.begin(runs, enabled: onlyRuns)
        #endif
        let pipeline: RenderPipeline
        if usesInstancing {
            #if os(WASI)
            pipeline = onlyRuns ? spriteData.webRuns.pipeline(device: device) : spriteData.instancing.pipeline(device: device)
            #else
            pipeline = spriteData.instancing.pipeline(device: device)
            #endif
        } else {
            pipeline = spriteRenderPipeline.pipeline(device: device)
        }

        // Clear previous frame data
        spriteData.vertexBuffer.elements.removeAll(keepingCapacity: true)
        spriteData.indexBuffer.elements.removeAll(keepingCapacity: true)

        var currentTexture: Texture2D?
        var batchStartIndex: Int32 = 0
        var instanceCount: Int32 = 0
        var batchEntityId: Entity.ID?
        var batchItemIndex: Int?
        var currentMaterial: ShaderGraphMaterial?
        var currentPipeline = pipeline

        func finishCurrentBatch() {
            if let batchEntity = batchEntityId,
                let texture = currentTexture,
                batchStartIndex < instanceCount {
                spriteBatches.batches[batchEntity] = SpriteBatch(
                    texture: texture,
                    range: batchStartIndex..<instanceCount,
                    graphMaterial: currentMaterial
                )
                if let batchItemIndex {
                    renderItems.items.items[batchItemIndex].batchRange = batchStartIndex..<instanceCount
                    renderItems.items.items[batchItemIndex].renderPipeline = currentPipeline
                }
            }
        }

        var runID = -1
        let occupied = runs.isEmpty ? Set<Entity.ID>() : Set(renderItems.items.items.lazy.map(\.entity))
        for index in renderItems.items.items.indices {
            if !runs.isEmpty, let offset = (renderItems.items.items[index].drawPass as? SpriteDrawPass)?.runIndex {
                finishCurrentBatch()
                currentTexture = nil
                batchEntityId = nil
                batchItemIndex = nil
                currentMaterial = nil
                while occupied.contains(runID) { runID -= 1 }
                let run = runs[offset].drawable
                guard !run.quads.isEmpty else {
                    renderItems.items.items[index].batchRange = 0..<0
                    continue
                }
                appendRun(run, index: offset, instanced: usesInstancing)
                let end = instanceCount + Int32(run.quads.count)
                let range = instanceCount..<end
                spriteBatches.batches[runID] = SpriteBatch(texture: run.texture, range: range, graphMaterial: nil)
                renderItems.items.items[index].entity = runID
                renderItems.items.items[index].batchRange = range
                renderItems.items.items[index].renderPipeline = pipeline
                runID -= 1
                instanceCount = end
                batchStartIndex = end
                continue
            }
            let renderEntityID = renderItems.items.items[index].entity
            guard renderItems.items.items[index].drawPass is SpriteDrawPass,
                let sprite = extractedSprites.sprites[renderEntityID] ?? additionalSprites.sprites[renderEntityID] ?? particleSprites?.sprites[renderEntityID] else {
                finishCurrentBatch()
                currentTexture = nil
                batchEntityId = nil
                batchItemIndex = nil
                batchStartIndex = instanceCount
                continue
            }
            // Only the leading item encodes a draw. Repeated entity IDs may belong to separate batches.
            renderItems.items.items[index].batchRange = 0..<0

            let texture = sprite.texture ?? .whiteTexture

            // Check if we need to start a new batch (texture changed)
            let needsNewBatch = (currentTexture.map { !isSameTexture($0, texture) } ?? true) || currentMaterial !== sprite.graphMaterial

            if needsNewBatch {
                finishCurrentBatch()

                if let material = sprite.graphMaterial {
                    do {
                        currentPipeline = try SpriteGraphPipeline.make(material: material, base: pipeline, instanced: usesInstancing, device: device)
                    } catch {
                        material.reportCompilationError(error)
                        currentTexture = nil
                        currentMaterial = nil
                        batchEntityId = nil
                        batchItemIndex = nil
                        batchStartIndex = instanceCount
                        continue
                    }
                } else { currentPipeline = pipeline }
                currentMaterial = sprite.graphMaterial

                // Start new batch
                currentTexture = texture
                batchStartIndex = instanceCount
                batchEntityId = renderItems.items.items[index].entity
                batchItemIndex = index
            }

            // Get texture coordinates with flip support
            let textureCoords = getTextureCoordinates(
                texture: texture,
                flipX: sprite.flipX,
                flipY: sprite.flipY
            )

            let geometry = SpriteGeometry(
                size: (sprite.size ?? texture.size.toSize()).asVector2,
                sourceSize: texture.size.toSize().asVector2,
                anchor: sprite.anchor,
                imageMode: sprite.imageMode,
                flipX: sprite.flipX,
                flipY: sprite.flipY
            )
            geometry.forEachQuad { destination, source in
                if usesInstancing {
                    spriteData.instancing.instances.append(SpriteInstanceData(
                        destination: destination,
                        source: source,
                        textureCoordinates: textureCoords,
                        transform: sprite.worldTransform,
                        color: sprite.tintColor
                    ))
                } else {
                    appendQuad(destination: destination, source: source, textureCoords: textureCoords, sprite: sprite)
                }
                instanceCount += 1
            }
        }

        finishCurrentBatch()
        if usesInstancing {
            #if os(WASI)
            if onlyRuns && !spriteData.webRuns.quads.isEmpty {
                if spriteData.instancing.indices.buffer == nil { spriteData.instancing.indices.write(to: device) }
                spriteData.webRuns.upload(to: device)
            }
            #endif
            if !spriteData.instancing.instances.isEmpty {
                spriteData.instancing.upload(to: device)
            }
            return
        }

        // Early exit if no sprites to render
        if spriteData.vertexBuffer.isEmpty {
            return
        }

        // Write buffers to GPU
        spriteData.vertexBuffer.write(to: device)
        spriteData.indexBuffer.write(to: device)
    }

    // MARK: - Private

    private func appendRun(_ run: SpriteRun, index: Int, instanced: Bool) {
        #if os(WASI)
        if spriteData.webRuns.isActive {
            spriteData.webRuns.append(run, index: index)
            return
        }
        #endif
        let coords = run.texture.textureCoordinates
        if instanced {
            SpriteRun.write(run.quads, layer: run.layer, uv: coords, into: &spriteData.instancing.instances.elements)
            return
        }
        for quad in run.quads {
            let position = Vector3(quad.x, quad.y, run.layer)
            let sprite = ExtractedSprite(
                entityId: 0,
                texture: run.texture,
                size: nil,
                flipX: false,
                flipY: false,
                tintColor: quad.tint,
                transform: Transform(position: position),
                worldTransform: Transform3D(translation: position)
            )
            appendQuad(
                destination: Rect(x: -quad.width / 2, y: -quad.height / 2, width: quad.width, height: quad.height),
                source: Rect(x: 0, y: 0, width: 1, height: 1),
                textureCoords: coords,
                sprite: sprite
            )
        }
    }

    private func appendQuad(destination: Rect, source: Rect, textureCoords: [Vector2], sprite: ExtractedSprite) {
        let vertexOffset = UInt32(spriteData.vertexBuffer.count)
        for corner in Self.quadPosition {
            let u = corner.x + 0.5
            let v = corner.y + 0.5
            let sourceU = source.origin.x + u * source.size.width
            let sourceV = source.origin.y + v * source.size.height
            // Interpolate the slice's own corners, never the full GPU atlas dimensions.
            let bottom = textureCoords[0] + (textureCoords[1] - textureCoords[0]) * sourceU
            let top = textureCoords[3] + (textureCoords[2] - textureCoords[3]) * sourceU
            spriteData.vertexBuffer.append(SpriteVertexData(
                position: sprite.worldTransform * Vector4(
                    destination.origin.x + u * destination.size.width,
                    destination.origin.y + v * destination.size.height,
                    0,
                    1
                ),
                color: sprite.tintColor,
                textureCoordinate: bottom + (top - bottom) * sourceV
            ))
        }
        spriteData.indexBuffer.append(vertexOffset)
        spriteData.indexBuffer.append(vertexOffset + 1)
        spriteData.indexBuffer.append(vertexOffset + 2)
        spriteData.indexBuffer.append(vertexOffset + 2)
        spriteData.indexBuffer.append(vertexOffset + 3)
        spriteData.indexBuffer.append(vertexOffset)
    }

    /// Get texture coordinates with flip support.
    @inline(__always)
    private func getTextureCoordinates(
        texture: Texture2D,
        flipX: Bool,
        flipY: Bool
    ) -> [Vector2] {
        var coords = texture.textureCoordinates

        if flipX {
            // Swap left and right coordinates
            coords.swapAt(0, 1)
            coords.swapAt(2, 3)
        }

        if flipY {
            // Swap top and bottom coordinates
            coords.swapAt(0, 3)
            coords.swapAt(1, 2)
        }

        return coords
    }

    func isSameTexture(_ lhs: Texture2D, _ rhs: Texture2D) -> Bool {
        return lhs.gpuTexture === rhs.gpuTexture && lhs.sampler === rhs.sampler
    }
}
