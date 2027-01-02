//
//  UIDrawPass.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 19.12.2025.
//

import AdaCorePipelines
import AdaECS
@_spi(Internal) import AdaRender
import AdaText
import AdaUtils
import Math

// MARK: - UI Draw Data

struct LinearGradientUniform: Sendable {
    let startPoint: Vector2
    let endPoint: Vector2
    let stopCount: Int32
    let _padding: Int32
    let _padding1: Int32
    let _padding2: Int32
    let stopColor0: Vector4
    let stopColor1: Vector4
    let stopColor2: Vector4
    let stopColor3: Vector4
    let stopColor4: Vector4
    let stopColor5: Vector4
    let stopColor6: Vector4
    let stopColor7: Vector4
    let stopColor8: Vector4
    let stopColor9: Vector4
    let stopColor10: Vector4
    let stopColor11: Vector4
    let stopColor12: Vector4
    let stopColor13: Vector4
    let stopColor14: Vector4
    let stopColor15: Vector4
    let stopLocations0: Vector4
    let stopLocations1: Vector4
    let stopLocations2: Vector4
    let stopLocations3: Vector4

    init(startPoint: Vector2, endPoint: Vector2, stops: [Gradient.Stop]) {
        let normalizedStops = Gradient.normalizeStops(stops)
        // Read stops directly instead of building temporary color/location arrays per gradient.
        let clear = Color.clear.asVector
        let usedCount = min(normalizedStops.count, Gradient.maximumStops)
        func color(_ index: Int) -> Vector4 {
            index < usedCount ? normalizedStops[index].color.asVector : clear
        }
        func location(_ index: Int) -> Float {
            index < usedCount ? normalizedStops[index].location : 1
        }
        func locations(_ first: Int) -> Vector4 {
            Vector4(location(first), location(first + 1), location(first + 2), location(first + 3))
        }

        self.startPoint = startPoint
        self.endPoint = endPoint
        self.stopCount = Int32(normalizedStops.count)
        self._padding = 0
        self._padding1 = 0
        self._padding2 = 0
        self.stopColor0 = color(0)
        self.stopColor1 = color(1)
        self.stopColor2 = color(2)
        self.stopColor3 = color(3)
        self.stopColor4 = color(4)
        self.stopColor5 = color(5)
        self.stopColor6 = color(6)
        self.stopColor7 = color(7)
        self.stopColor8 = color(8)
        self.stopColor9 = color(9)
        self.stopColor10 = color(10)
        self.stopColor11 = color(11)
        self.stopColor12 = color(12)
        self.stopColor13 = color(13)
        self.stopColor14 = color(14)
        self.stopColor15 = color(15)
        self.stopLocations0 = locations(0)
        self.stopLocations1 = locations(4)
        self.stopLocations2 = locations(8)
        self.stopLocations3 = locations(12)
    }
}

/// Resource that holds GPU buffers for UI rendering.
public struct UIDrawData: Sendable {
    public struct IndexBatch: Sendable {
        public var textureIndex: Int
        public var indexOffset: Int
        public var indexCount: Int

        public init(textureIndex: Int, indexOffset: Int, indexCount: Int) {
            self.textureIndex = textureIndex
            self.indexOffset = indexOffset
            self.indexCount = indexCount
        }
    }

    public struct LinearGradientBatch: Sendable {
        public var indexOffset: Int
        public var indexCount: Int
        public var uniformOffset: Int

        public init(indexOffset: Int, indexCount: Int, uniformOffset: Int) {
            self.indexOffset = indexOffset
            self.indexCount = indexCount
            self.uniformOffset = uniformOffset
        }
    }

    public struct ShaderEffectBatch: Sendable {
        public var material: Material
        public var indexOffset: Int
        public var indexCount: Int

        public init(material: Material, indexOffset: Int, indexCount: Int) {
            self.material = material
            self.indexOffset = indexOffset
            self.indexCount = indexCount
        }
    }

    /// Vertex buffer for quads.
    public var quadVertexBuffer: BufferData<QuadVertexData>
    /// Index buffer for quads.
    public var quadIndexBuffer: BufferData<UInt32>

    /// Vertex buffer for linear gradients.
    public var gradientVertexBuffer: BufferData<QuadVertexData>
    /// Index buffer for linear gradients.
    public var gradientIndexBuffer: BufferData<UInt32>
    /// Uniform buffer for linear gradients.
    var gradientUniformBuffer: BufferData<LinearGradientUniform>

    /// Vertex buffer for shader effect quads.
    public var shaderEffectVertexBuffer: BufferData<QuadVertexData>
    /// Index buffer for shader effect quads.
    public var shaderEffectIndexBuffer: BufferData<UInt32>

    /// Vertex buffer for circles.
    public var circleVertexBuffer: BufferData<CircleVertexData>
    /// Index buffer for circles.
    public var circleIndexBuffer: BufferData<UInt32>

    /// Vertex buffer for lines.
    public var lineVertexBuffer: BufferData<LineVertexData>
    /// Index buffer for lines.
    public var lineIndexBuffer: BufferData<UInt32>

    /// Vertex buffer for glyphs.
    public var glyphVertexBuffer: BufferData<GlyphVertexData>
    /// Index buffer for glyphs.
    public var glyphIndexBuffer: BufferData<UInt32>

    /// Vertex buffer for glass quads.
    public var glassVertexBuffer: BufferData<GlassVertexData>
    /// Index buffer for glass quads.
    public var glassIndexBuffer: BufferData<UInt32>

    /// Textures used for quad rendering (max 16 per batch).
    public var textures: [Texture2D] = []

    /// Batches for quad rendering.
    public var quadBatches: [IndexBatch] = []

    /// Batches for linear gradient rendering.
    public var gradientBatches: [LinearGradientBatch] = []

    /// Batches for custom shader effect rendering.
    public var shaderEffectBatches: [ShaderEffectBatch] = []

    /// Font atlas textures used for text rendering (max 16 per batch).
    public var fontAtlases: [Texture2D] = []

    /// Batches for glyph rendering.
    public var glyphBatches: [IndexBatch] = []

    /// Batches for glass rendering (always uses the background texture).
    public var glassBatches: [IndexBatch] = []

    /// Optional clip rectangle in viewport coordinates.
    public var clipRect: Rect?

    var geometryLeases: [UIGeometryBufferPool.Lease] = []
    var shapeGeometry: UIShapeGeometry?
    var quadGlyphGeometry: UIQuadGlyphGeometry?
    var clippedRows: UIClippedRows?

    public init() {
        self.quadVertexBuffer = BufferData(label: "UI_QuadVertexBuffer", elements: [])
        self.quadIndexBuffer = BufferData(label: "UI_QuadIndexBuffer", elements: [])
        self.gradientVertexBuffer = BufferData(label: "UI_GradientVertexBuffer", elements: [])
        self.gradientIndexBuffer = BufferData(label: "UI_GradientIndexBuffer", elements: [])
        self.gradientUniformBuffer = BufferData(label: "UI_GradientUniformBuffer", elements: [])
        self.shaderEffectVertexBuffer = BufferData(label: "UI_ShaderEffectVertexBuffer", elements: [])
        self.shaderEffectIndexBuffer = BufferData(label: "UI_ShaderEffectIndexBuffer", elements: [])
        self.circleVertexBuffer = BufferData(label: "UI_CircleVertexBuffer", elements: [])
        self.circleIndexBuffer = BufferData(label: "UI_CircleIndexBuffer", elements: [])
        self.lineVertexBuffer = BufferData(label: "UI_LineVertexBuffer", elements: [])
        self.lineIndexBuffer = BufferData(label: "UI_LineIndexBuffer", elements: [])
        self.glyphVertexBuffer = BufferData(label: "UI_GlyphVertexBuffer", elements: [])
        self.glyphIndexBuffer = BufferData(label: "UI_GlyphIndexBuffer", elements: [])
        self.glassVertexBuffer = BufferData(label: "UI_GlassVertexBuffer", elements: [])
        self.glassIndexBuffer = BufferData(label: "UI_GlassIndexBuffer", elements: [])
        self.clipRect = nil
    }

    public mutating func write(to device: any RenderDevice) {
        write(to: device, using: nil)
    }

    mutating func write(to device: any RenderDevice, using pool: UIGeometryBufferPool?, deferGeometry: Bool = false) {
        shapeGeometry = nil
        quadGlyphGeometry = nil
        if !deferGeometry {
            uploadQuadAndGlyphBuffers(to: device, using: pool)
        }
        self.gradientVertexBuffer.write(to: device)
        self.gradientIndexBuffer.write(to: device)
        self.gradientUniformBuffer.write(to: device)
        self.shaderEffectVertexBuffer.write(to: device)
        self.shaderEffectIndexBuffer.write(to: device)
        if !deferGeometry {
            self.circleVertexBuffer.write(to: device)
            self.circleIndexBuffer.write(to: device)
            self.lineVertexBuffer.write(to: device)
            self.lineIndexBuffer.write(to: device)
        }
        self.glassVertexBuffer.write(to: device)
        self.glassIndexBuffer.write(to: device)
    }

    /// A large retained text slice outlives the upload window. Keep each
    /// lease with the data, just as we do for the smaller packed pages.
    mutating func uploadQuadAndGlyphBuffers(to device: any RenderDevice, using pool: UIGeometryBufferPool?) {
        if let pool {
            Self.borrowBuffer(for: &quadVertexBuffer, from: pool, device: device, leases: &geometryLeases)
            Self.borrowBuffer(for: &quadIndexBuffer, from: pool, device: device, leases: &geometryLeases)
            Self.borrowBuffer(for: &glyphVertexBuffer, from: pool, device: device, leases: &geometryLeases)
            Self.borrowBuffer(for: &glyphIndexBuffer, from: pool, device: device, leases: &geometryLeases)
        }
        quadVertexBuffer.write(to: device)
        quadIndexBuffer.write(to: device)
        glyphVertexBuffer.write(to: device)
        glyphIndexBuffer.write(to: device)
    }

    /// The caller holds a copy of the previous draw. Its index and glyph
    /// leases remain shared, but its old quad vertices belong to that draw.
    mutating func replaceQuadVertices(
        _ vertices: BufferData<QuadVertexData>,
        device: any RenderDevice,
        pool: UIGeometryBufferPool?
    ) {
        if let old = quadVertexBuffer.buffer {
            geometryLeases.removeAll { $0.buffer === old }
        }
        quadVertexBuffer = vertices
        quadVertexBuffer.buffer = nil
        if let pool {
            Self.borrowBuffer(for: &quadVertexBuffer, from: pool, device: device, leases: &geometryLeases)
        }
        quadVertexBuffer.write(to: device)
    }

    private static func borrowBuffer<Element>(
        for data: inout BufferData<Element>,
        from pool: UIGeometryBufferPool,
        device: any RenderDevice,
        leases: inout [UIGeometryBufferPool.Lease]
    ) {
        guard !data.isEmpty else {
            return
        }
        let lease = pool.acquire(label: data.label, byteCount: data.count * MemoryLayout<Element>.stride, device: device)
        data.buffer = lease.buffer
        leases.append(lease)
    }

    /// Clears all vertex, index, and texture data while keeping capacity.
    public mutating func clear() {
        shapeGeometry = nil
        quadGlyphGeometry = nil
        clippedRows = nil
        quadVertexBuffer.removeAll()
        quadIndexBuffer.removeAll()
        gradientVertexBuffer.removeAll()
        gradientIndexBuffer.removeAll()
        gradientUniformBuffer.removeAll()
        shaderEffectVertexBuffer.removeAll()
        shaderEffectIndexBuffer.removeAll()
        circleVertexBuffer.removeAll()
        circleIndexBuffer.removeAll()
        lineVertexBuffer.removeAll()
        lineIndexBuffer.removeAll()
        glyphVertexBuffer.removeAll()
        glyphIndexBuffer.removeAll()
        glassVertexBuffer.removeAll()
        glassIndexBuffer.removeAll()

        textures.removeAll(keepingCapacity: true)
        fontAtlases.removeAll(keepingCapacity: true)
        quadBatches.removeAll(keepingCapacity: true)
        gradientBatches.removeAll(keepingCapacity: true)
        shaderEffectBatches.removeAll(keepingCapacity: true)
        glyphBatches.removeAll(keepingCapacity: true)
        glassBatches.removeAll(keepingCapacity: true)
    }

    public var isEmpty: Bool {
        quadIndexBuffer.isEmpty
            && gradientIndexBuffer.isEmpty
            && shaderEffectIndexBuffer.isEmpty
            && circleIndexBuffer.isEmpty
            && lineIndexBuffer.isEmpty
            && glyphIndexBuffer.isEmpty
            && glassIndexBuffer.isEmpty
    }
}

// MARK: - UI Draw Pass

/// Draw pass for rendering UI primitives.
/// Note: The view uniform buffer is set by UIRenderNode, not here.
public struct UIDrawPass: DrawPass {
    public typealias Item = UITransparentRenderItem

    enum ScissorDecision: Equatable {
        case none
        case apply(Rect)
        case skipDraw
    }

    public init() {}

    public func render(
        with renderEncoder: RenderCommandEncoder,
        world: World,
        view: Entity,
        item: UITransparentRenderItem
    ) throws {
        try render(with: renderEncoder, world: world, view: view, item: item, data: item.drawData)
    }

    private func render(
        with renderEncoder: RenderCommandEncoder,
        world: World,
        view: Entity,
        item: borrowing UITransparentRenderItem,
        data uiDrawData: borrowing UIDrawData
    ) throws {
        let isOverlay = item.isWindowOverlay
        let panel = item.windowId.flatMap { world.getResource(SpatialUITargets.self)?.textures[$0] }
        let renderBounds = panel.map { Rect(x: 0, y: 0, width: Float($0.width), height: Float($0.height)) }
            ?? resolveRenderBounds(world: world, view: view, windowOutput: isOverlay)
        let viewportOrigin = isOverlay ? .zero : resolveViewportOrigin(world: world, view: view)
        let clipScale = panel.map { Vector2($0.scaleFactor, $0.scaleFactor) }
            ?? (isOverlay ? .one : world.get(Camera.self, from: view.id).map(Self.clipScale(for:)) ?? .one)

        let parent = resolveScissorDecision(
            clipRect: uiDrawData.clipRect,
            renderBounds: renderBounds,
            viewportOrigin: viewportOrigin,
            clipScale: clipScale
        )
        switch parent {
        case .none:
            break
        case let .apply(scissorRect):
            renderEncoder.setScissorRect(scissorRect)
        case .skipDraw:
            return
        }

        renderEncoder.allowIndexedDrawGrouping(.ui)
        defer { renderEncoder.allowIndexedDrawGrouping(nil) }

        if let rows = uiDrawData.clippedRows {
            let unitProjection = item.texturePipelines != nil && clipScale == .one
                && viewportOrigin == .zero && renderBounds != nil
                && (panel.map { $0.scaleFactor == 1 } ?? usesDevicePixels(world, view, overlay: item.isWindowOverlay))
            renderRows(
                unitProjection ? rows.grouped : rows.original,
                with: renderEncoder,
                item: item,
                parent: parent
            ) { rect in
                resolveScissorDecision(
                    clipRect: rect,
                    renderBounds: renderBounds,
                    viewportOrigin: viewportOrigin,
                    clipScale: clipScale
                )
            }
            return
        }

        // Note: The uniform buffer is already set by UIRenderNode with the
        // UI-specific orthographic projection (origin at top-left)

        // Render glass quads first (they sample from the captured background, must be below UI content)
        if !uiDrawData.glassIndexBuffer.isEmpty {
            renderGlass(
                renderEncoder: renderEncoder,
                uiDrawData: uiDrawData,
                pipeline: item.renderPipeline.glassPipeline,
                world: world
            )
        }

        // Render quads
        if !uiDrawData.quadIndexBuffer.isEmpty {
            renderQuads(renderEncoder: renderEncoder, item: item)
        }

        if !uiDrawData.gradientIndexBuffer.isEmpty {
            renderEncoder.setRenderPipelineState(item.renderPipeline.gradientPipeline)
            renderGradients(
                renderEncoder: renderEncoder,
                uiDrawData: uiDrawData
            )
        }

        if !uiDrawData.shaderEffectIndexBuffer.isEmpty {
            renderEncoder.allowIndexedDrawGrouping(nil)
            renderShaderEffects(
                renderEncoder: renderEncoder,
                uiDrawData: uiDrawData,
                world: world
            )
            renderEncoder.allowIndexedDrawGrouping(.ui)
        }

        // Render circles
        if !uiDrawData.circleIndexBuffer.isEmpty {
            renderEncoder.setRenderPipelineState(item.renderPipeline.circlePipeline)
            renderCircles(
                renderEncoder: renderEncoder,
                uiDrawData: uiDrawData
            )
        }

        // Render lines
        if !uiDrawData.lineIndexBuffer.isEmpty {
            renderEncoder.setRenderPipelineState(item.renderPipeline.linePipeline)
            renderLines(
                renderEncoder: renderEncoder,
                uiDrawData: uiDrawData
            )
        }

        // Render glyphs
        if !uiDrawData.glyphIndexBuffer.isEmpty {
            renderGlyphs(renderEncoder: renderEncoder, item: item)
        }
    }

    // MARK: - Private Render Methods

    /// Only a 1:1 UI projection permits testing vertex bounds against pixel
    /// scissors. Mirror UIRenderNode's scale choice and reject remapped views.
    private func usesDevicePixels(_ world: World, _ view: Entity, overlay: Bool) -> Bool {
        guard let target = world.get(RenderViewTarget.self, from: view.id),
              let texture = overlay ? target.outputTexture : target.mainTexture else { return false }
        if let camera = world.get(Camera.self, from: view.id) {
            if overlay {
                return camera.computedData.targetScaleFactor == 1
            }
            guard target.pixelPerfect == nil else {
                return false
            }
            if camera.logicalViewport.rect.width > 0 {
                return camera.logicalViewport.rect.size == camera.viewport.rect.size
            }
        }
        return texture.scaleFactor == 1
    }

    private func renderRows(
        _ slices: [UIClippedRows.Slice],
        with encoder: RenderCommandEncoder,
        item: UITransparentRenderItem,
        parent: ScissorDecision,
        labelScissor: (Rect) -> ScissorDecision
    ) {
        for (index, slice) in slices.enumerated() {
            if index > 0, !slice.quads.isEmpty || !slice.lines.isEmpty, case let .apply(rect) = parent {
                encoder.setScissorRect(rect)
            }
            if !slice.quads.isEmpty {
                renderQuads(renderEncoder: encoder, item: item, range: slice.quads)
            }
            if !slice.lines.isEmpty {
                encoder.setRenderPipelineState(item.renderPipeline.linePipeline)
                renderLines(renderEncoder: encoder, uiDrawData: item.drawData, range: slice.lines)
            }
            guard !slice.glyphs.isEmpty else { continue }
            switch labelScissor(slice.label) {
            case .none: break
            case let .apply(rect): encoder.setScissorRect(rect)
            case .skipDraw: continue
            }
            renderGlyphs(renderEncoder: encoder, item: item, range: slice.glyphs)
        }
    }

    private func renderGlass(
        renderEncoder: RenderCommandEncoder,
        uiDrawData: UIDrawData,
        pipeline: any RenderPipeline,
        world: World
    ) {
        renderEncoder.pushDebugName("UI Glass Render")
        defer { renderEncoder.popDebugName() }

        guard let glassBG = world.getResource(GlassBackgroundTexture.self) else {
            assertionFailure(
                "GlassBackgroundTexture missing on render world. Ensure UIPlugin is applied to the render subworld."
            )
            return
        }
        guard let bgTexture = glassBG.texture else {
            assertionFailure(
                "Glass background texture was never blitted. UIRenderNode should end the UI pass, blit the main target into GlassBackgroundTexture, then resume before each glass batch."
            )
            return
        }

        let filtered = glassBG.filteredBackground
        renderEncoder.setRenderPipelineState(filtered?.pipeline ?? pipeline)
        renderEncoder.setVertexBuffer(uiDrawData.glassVertexBuffer, offset: 0, slot: 0)
        renderEncoder.setIndexBuffer(uiDrawData.glassIndexBuffer, indexFormat: .uInt32)
        var bindings: [RenderResourceSet.Binding] = [
            .init(binding: 0, shaderStages: .fragment, resource: .texture(bgTexture)),
            .init(binding: 1, shaderStages: .fragment, resource: .sampler(bgTexture.sampler))
        ]
        if let filtered {
            bindings.append(.init(binding: 3, shaderStages: .fragment, resource: .texture(filtered.texture)))
        }
        renderEncoder.setResourceSet(RenderResourceSet(bindings: bindings), index: 0)

        for batch in uiDrawData.glassBatches {
            let indexBufferOffset = batch.indexOffset * MemoryLayout<UInt32>.stride
            renderEncoder.drawIndexed(
                indexCount: batch.indexCount,
                indexBufferOffset: indexBufferOffset,
                instanceCount: 1
            )
        }
    }

    private func renderQuads(renderEncoder: RenderCommandEncoder, item: UITransparentRenderItem, range: Range<Int>? = nil) {
        renderEncoder.pushDebugName("UI Quad Render")
        defer { renderEncoder.popDebugName() }

        let uiDrawData = item.drawData
        let draws = UITextureBatch(
            pipeline: item.renderPipeline.quadPipeline,
            indexed: item.texturePipelines?.quads,
            textures: uiDrawData.textures,
            batches: uiDrawData.quadBatches,
            groupsImages: true
        )
        renderEncoder.setRenderPipelineState(draws.pipeline)
        let geometry = uiDrawData.quadGlyphGeometry
        // A recolored layer can override the vertices without rewriting the
        // immutable page still used by its indices, glyphs and earlier frames.
        if let geometry, uiDrawData.quadVertexBuffer.buffer == nil {
            renderEncoder.setVertexBuffer(geometry.storage, offset: geometry.quadVertices, slot: 0)
        } else {
            renderEncoder.setVertexBuffer(uiDrawData.quadVertexBuffer, offset: 0, slot: 0)
        }
        if let geometry {
            renderEncoder.setIndexBuffer(geometry.storage, indexFormat: .uInt32)
        } else {
            renderEncoder.setIndexBuffer(uiDrawData.quadIndexBuffer, indexFormat: .uInt32)
        }

        draws.draw(
            with: renderEncoder,
            count: uiDrawData.quadIndexBuffer.count,
            byteOffset: geometry?.quadIndices ?? 0,
            range: range
        )
    }

    private func renderGradients(
        renderEncoder: RenderCommandEncoder,
        uiDrawData: UIDrawData
    ) {
        renderEncoder.pushDebugName("UI Linear Gradient Render")
        defer { renderEncoder.popDebugName() }

        renderEncoder.setVertexBuffer(uiDrawData.gradientVertexBuffer, offset: 0, slot: 0)
        renderEncoder.setIndexBuffer(uiDrawData.gradientIndexBuffer, indexFormat: .uInt32)

        for batch in uiDrawData.gradientBatches {
            renderEncoder.setFragmentBuffer(
                uiDrawData.gradientUniformBuffer,
                offset: batch.uniformOffset,
                slot: 0
            )

            let indexBufferOffset = batch.indexOffset * MemoryLayout<UInt32>.stride
            renderEncoder.drawIndexed(
                indexCount: batch.indexCount,
                indexBufferOffset: indexBufferOffset,
                instanceCount: 1
            )
        }
    }

    private func renderShaderEffects(
        renderEncoder: RenderCommandEncoder,
        uiDrawData: UIDrawData,
        world: World
    ) {
        renderEncoder.pushDebugName("UI Shader Effect Render")
        defer { renderEncoder.popDebugName() }

        guard let renderDevice = world.getResource(RenderDeviceHandler.self)?.renderDevice else {
            return
        }

        renderEncoder.setVertexBuffer(uiDrawData.shaderEffectVertexBuffer, offset: 0, slot: 0)
        renderEncoder.setIndexBuffer(uiDrawData.shaderEffectIndexBuffer, indexFormat: .uInt32)

        for batch in uiDrawData.shaderEffectBatches {
            guard
                let pipeline = batch.material.getOrCreateUIShaderEffectPipeline(device: renderDevice),
                let materialData = batch.material.renderBindings()
            else {
                continue
            }

            renderEncoder.setRenderPipelineState(pipeline)
            setMaterialResourceSets(
                renderEncoder: renderEncoder,
                materialData: materialData
            )

            let indexBufferOffset = batch.indexOffset * MemoryLayout<UInt32>.stride
            renderEncoder.drawIndexed(
                indexCount: batch.indexCount,
                indexBufferOffset: indexBufferOffset,
                instanceCount: 1
            )
        }
    }

    private func setMaterialResourceSets(
        renderEncoder: RenderCommandEncoder,
        materialData: Material.Bindings
    ) {
        for (groupIndex, descriptorSet) in materialData.reflectionData.descriptorSets.enumerated() {
            var bindings: [RenderResourceSet.Binding] = []

            for (_, buffer) in descriptorSet.uniformsBuffers {
                // The render pass owns the projection, even when an effect reflects that binding.
                guard
                    groupIndex != 0 || buffer.binding != GlobalBufferIndex.viewUniform,
                    let uniformBuffer = materialData.uniformBufferSet[buffer.name]
                else {
                    continue
                }

                bindings.append(
                    RenderResourceSet.Binding(
                        binding: buffer.binding,
                        shaderStages: buffer.shaderStage,
                        resource: .uniformBuffer(uniformBuffer, offset: 0)
                    )
                )
            }

            for (_, sampler) in descriptorSet.sampledImages {
                guard let materialTexture = materialData.textures[sampler.name] else {
                    continue
                }

                bindings.append(
                    RenderResourceSet.Binding(
                        binding: sampler.binding,
                        shaderStages: sampler.shaderStage,
                        arrayLength: sampler.arraySize,
                        resource: .texture(materialTexture.texture)
                    )
                )

                if let samplerResource = materialData.reflectionData.samplers[materialTexture.samplerName] {
                    bindings.append(
                        RenderResourceSet.Binding(
                            binding: samplerResource.binding,
                            shaderStages: samplerResource.shaderStage,
                            resource: .sampler(materialTexture.texture.sampler)
                        )
                    )
                }
            }

            if !bindings.isEmpty {
                renderEncoder.setResourceSet(RenderResourceSet(bindings: bindings), index: groupIndex)
            }
        }
    }

    private func renderCircles(
        renderEncoder: RenderCommandEncoder,
        uiDrawData: UIDrawData
    ) {
        renderEncoder.pushDebugName("UI Circle Render")
        defer { renderEncoder.popDebugName() }

        if let shapes = uiDrawData.shapeGeometry {
            renderEncoder.setVertexBuffer(shapes.storage, offset: shapes.circleVertices, slot: 0)
            renderEncoder.setIndexBuffer(shapes.storage, indexFormat: .uInt32)
        } else {
            renderEncoder.setVertexBuffer(uiDrawData.circleVertexBuffer, offset: 0, slot: 0)
            renderEncoder.setIndexBuffer(uiDrawData.circleIndexBuffer, indexFormat: .uInt32)
        }

        renderEncoder.drawIndexed(
            indexCount: uiDrawData.circleIndexBuffer.count,
            indexBufferOffset: uiDrawData.shapeGeometry?.circleIndices ?? 0,
            instanceCount: 1
        )
    }

    private func renderLines(
        renderEncoder: RenderCommandEncoder,
        uiDrawData: UIDrawData,
        range: Range<Int>? = nil
    ) {
        renderEncoder.pushDebugName("UI Line Render")
        defer { renderEncoder.popDebugName() }

        if let shapes = uiDrawData.shapeGeometry {
            renderEncoder.setVertexBuffer(shapes.storage, offset: shapes.lineVertices, slot: 0)
            renderEncoder.setIndexBuffer(shapes.storage, indexFormat: .uInt32)
        } else {
            renderEncoder.setVertexBuffer(uiDrawData.lineVertexBuffer, offset: 0, slot: 0)
            renderEncoder.setIndexBuffer(uiDrawData.lineIndexBuffer, indexFormat: .uInt32)
        }

        // Lines are rendered using line primitive type configured in the pipeline
        renderEncoder.drawIndexed(
            indexCount: range?.count ?? uiDrawData.lineIndexBuffer.count,
            indexBufferOffset: (uiDrawData.shapeGeometry?.lineIndices ?? 0) + (range?.lowerBound ?? 0) * MemoryLayout<UInt32>.stride,
            instanceCount: 1
        )
    }

    private func renderGlyphs(renderEncoder: RenderCommandEncoder, item: UITransparentRenderItem, range: Range<Int>? = nil) {
        renderEncoder.pushDebugName("UI Glyph Render")
        defer { renderEncoder.popDebugName() }

        let uiDrawData = item.drawData
        let draws = UITextureBatch(
            pipeline: item.renderPipeline.textPipeline,
            indexed: item.texturePipelines?.glyphs,
            textures: uiDrawData.fontAtlases,
            batches: uiDrawData.glyphBatches
        )
        renderEncoder.setRenderPipelineState(draws.pipeline)
        let geometry = uiDrawData.quadGlyphGeometry
        if let geometry {
            renderEncoder.setVertexBuffer(geometry.storage, offset: geometry.glyphVertices, slot: 0)
            renderEncoder.setIndexBuffer(geometry.storage, indexFormat: .uInt32)
        } else {
            renderEncoder.setVertexBuffer(uiDrawData.glyphVertexBuffer, offset: 0, slot: 0)
            renderEncoder.setIndexBuffer(uiDrawData.glyphIndexBuffer, indexFormat: .uInt32)
        }

        draws.draw(
            with: renderEncoder,
            count: uiDrawData.glyphIndexBuffer.count,
            byteOffset: geometry?.glyphIndices ?? 0,
            range: range
        )
    }

    private func resolveRenderBounds(world: World, view: Entity, windowOutput: Bool) -> Rect? {
        if let target = world.get(RenderViewTarget.self, from: view.id), let texture = windowOutput ? target.outputTexture : target.mainTexture {
            if texture.width > 0, texture.height > 0 {
                return Rect(x: 0, y: 0, width: Float(texture.width), height: Float(texture.height))
            }
        }

        if let windows = world.getResource(RenderWindows.self), let window = windows.windows.values.first?.value {
            let size = window.physicalSize
            if size.width > 0, size.height > 0 {
                return Rect(x: 0, y: 0, width: size.width, height: size.height)
            }
        }

        return nil
    }

    private func resolveViewportOrigin(world: World, view: Entity) -> Point {
        if let camera = world.get(Camera.self, from: view.id) {
            return camera.viewport.rect.origin
        }

        return .zero
    }

    static func clipScale(for camera: Camera) -> Vector2 {
        // Graphics contexts record clips in native display pixels. The camera's
        // render viewport may be smaller when spatial upscaling is enabled.
        let nativeSize = camera.logicalViewport.rect.size.asVector2 * camera.computedData.targetScaleFactor
        guard nativeSize.x > 0, nativeSize.y > 0 else {
            return .one
        }
        return camera.viewport.rect.size.asVector2 / nativeSize
    }

    func resolveScissorDecision(
        clipRect: Rect?,
        renderBounds: Rect?,
        viewportOrigin: Point,
        clipScale: Vector2 = .one
    ) -> ScissorDecision {
        guard let clipRect else {
            if let renderBounds {
                return .apply(renderBounds)
            }
            return .none
        }

        guard let renderBounds else {
            return .none
        }

        let adjustedClipRect = Rect(
            x: clipRect.minX * clipScale.x + viewportOrigin.x,
            y: clipRect.minY * clipScale.y + viewportOrigin.y,
            width: clipRect.width * clipScale.x,
            height: clipRect.height * clipScale.y
        )

        guard let scissorRect = clampScissorRect(adjustedClipRect, to: renderBounds) else {
            return .skipDraw
        }

        return .apply(scissorRect)
    }

    private func clampScissorRect(_ rect: Rect, to bounds: Rect) -> Rect? {
        let minX = max(bounds.minX, min(rect.minX, bounds.maxX))
        let minY = max(bounds.minY, min(rect.minY, bounds.maxY))
        let maxX = max(bounds.minX, min(rect.maxX, bounds.maxX))
        let maxY = max(bounds.minY, min(rect.maxY, bounds.maxY))

        guard maxX > minX, maxY > minY else {
            return nil
        }

        // Align to pixel boundaries to satisfy backend integer scissor validation.
        let x = minX.rounded(.down)
        let y = minY.rounded(.down)
        let width = maxX.rounded(.up) - x
        let height = maxY.rounded(.up) - y

        guard width > 0, height > 0 else {
            return nil
        }

        return Rect(x: x, y: y, width: width, height: height)
    }
}
