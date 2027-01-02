//
//  UIRenderPlugin.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 04.12.2025.
//

import AdaApp
import AdaCorePipelines
import AdaECS
@_spi(Internal) import AdaRender
import AdaText
import AdaUtils
import Logging
import Math

public struct ExtractedUIComponents: Resource {
    public var components: ContiguousArray<UIComponent> = []
}

public struct ExtractedUIContexts: Resource {
    public var contexts: ContiguousArray<UIGraphicsContext> = []
}

public struct UIRenderBuildState: Resource {
    public var needsRebuild: Bool = true
}

/// Per-layer tessellation cache used during UI render build.
///
/// Cache keys are stable `UILayer` identifiers (`UILayer.id`).
/// A version hit reuses the whole cacheable layer. A new recording can
/// retain verified text geometry only after comparing its actual inputs.
///
/// Invalidation model:
/// - Re-recording a `UILayer` increments its command version. A version
///   mismatch requires fresh tessellation or a validated glyph recording.
/// - After each build pass, cache entries are pruned only for windows rebuilt
///   by that pass. An idle window keeps its retained layers intact.
///
/// Dirty-rect interaction:
/// - Dirty rectangles still trigger render build (`UIRenderBuildState.needsRebuild`),
///   but unchanged cacheable layers can bypass re-tessellation by reusing
///   cached `UIDrawData` items.
public struct UILayerDrawCache: Resource {
    /// Cached tessellated data keyed by `UILayer.id`.
    public var entries: [UInt64: UILayerDrawCacheEntry] = [:]
    public init() {}
}

/// Cached tessellation payload for a single `UILayer`.
public struct UILayerDrawCacheEntry: Sendable {
    // Only the tessellator knows which recordings produced its geometry.
    // Replacing any part of a public cache entry discards that proof.
    var glyphLayer: UIGlyphLayer?

    /// Layer command version at the moment the cache entry was built.
    public var version: UInt64 { didSet { glyphLayer = nil } }
    /// Tessellated draw data slices emitted by this layer in draw order.
    public var drawDataItems: [UIDrawData] { didSet { glyphLayer = nil } }
    /// Indicates whether this layer can safely be reused from cache.
    public var cacheable: Bool { didSet { glyphLayer = nil } }

    /// Window whose render list owns this cached payload.
    public var windowId: WindowID? { didSet { glyphLayer = nil } }

    /// Surrounding rectangular clip that was baked into the emitted draw item.
    /// A layer can move between scroll/clip containers without changing its own
    /// command revision, so the inherited clip participates in cache validity.
    public var clipRect: Rect? { didSet { glyphLayer = nil } }

    /// Inherited path mask baked into the cached geometry, in render coordinates.
    public var clipPolygons: [[Vector2]]? { didSet { glyphLayer = nil } }

    public init(
        version: UInt64,
        drawDataItems: [UIDrawData],
        cacheable: Bool,
        windowId: WindowID? = nil,
        clipRect: Rect? = nil,
        clipPolygons: [[Vector2]]? = nil
    ) {
        self.version = version
        self.drawDataItems = drawDataItems
        self.cacheable = cacheable
        self.windowId = windowId
        self.clipRect = clipRect
        self.clipPolygons = clipPolygons
    }
}

@System
public func ExtractUIComponents(
    _ uiComponents: Extract<
        Query<UIComponent>
    >,
    _ pendingViews: Extract<
        Res<UIWindowPendingDrawViews>
    >,
    _ contexts: Extract<
        Res<UIContextPendingDraw>
    >,
    _ redrawRequest: Extract<
        Res<UIRedrawRequest>
    >,
    _ extractedUIComponents: ResMut<ExtractedUIComponents>,
    _ extractedUIContexts: ResMut<ExtractedUIContexts>,
    _ buildState: ResMut<UIRenderBuildState>
) {
    extractedUIComponents.components.removeAll(keepingCapacity: true)
    extractedUIContexts.contexts.removeAll(keepingCapacity: true)

    pendingViews().windows
        .forEach {
            extractedUIComponents.components.append(
                UIComponent(view: $0, behaviour: .default, windowRef: .windowId($0.id))
            )
        }
    uiComponents()
        .forEach {
            if $0.behaviour != .worldSpace { extractedUIComponents.components.append($0) }
        }
    extractedUIContexts.contexts.append(contentsOf: contexts().contexts)

    buildState.needsRebuild =
        redrawRequest().needsRedraw
        || !pendingViews().windows.isEmpty
        || !contexts().contexts.isEmpty
}

public struct PendingUIGraphicsContext: Resource {
    public var graphicContexts: ContiguousArray<UIGraphicsContext> = []
}

@System(
    dependencies: [.after("AdaRender.ConfigurateRenderViewTargetSystem")]
)
@MainActor
public func UIRenderPreparing(
    _ uiComponents: Res<ExtractedUIComponents>,
    _ contexts: ResMut<PendingUIGraphicsContext>,
    _ extractedUIContexts: ResMut<ExtractedUIContexts>,
    _ buildState: ResMut<UIRenderBuildState>,
    _ primaryWindowId: Res<PrimaryWindowId>,
    _ spatial: Res<SpatialUITargets?>
) {
    if let spatial = spatial.wrappedValue, !spatial.contexts.isEmpty {
        buildState.needsRebuild = true
    }
    guard buildState.needsRebuild else {
        return
    }
    contexts.graphicContexts.removeAll(keepingCapacity: true)
    uiComponents.components.forEach { component in
        var context = UIGraphicsContext()
        context.windowId = component.windowRef.getWindowId(from: primaryWindowId.wrappedValue)
        component.view.draw(with: context)
        context.commitDraw()
        contexts.graphicContexts.append(context)
        if let window = component.view as? UIWindow {
            for case let overlay as UIWindowOverlayView in window.subviews {
                var overlayContext = UIGraphicsContext()
                overlayContext.windowId = window.id
                overlayContext.isWindowOverlay = true
                overlay.drawOverlay(with: overlayContext)
                overlayContext.commitDraw()
                contexts.graphicContexts.append(overlayContext)
            }
        }
    }
    contexts.graphicContexts.append(contentsOf: extractedUIContexts.contexts)
    if let spatial = spatial.wrappedValue { contexts.graphicContexts.append(contentsOf: spatial.contexts) }
}

// MARK: - UIRenderTesselationSystem

/// System that tessellates UI draw commands into vertex and index data.
@PlainSystem
public struct UIRenderTesselationSystem {
    /// Maximum number of textures per batch.
    private static let maxTexturesPerBatch = UITextureBatch.textureLimit

    @ResMut<RenderItems<UITransparentRenderItem>>
    private var renderItems

    @ResMut<PendingUIGraphicsContext>
    private var contexts

    @ResMut<UIRenderBuildState>
    private var buildState

    @ResMut<UILayerDrawCache>
    private var layerDrawCache

    @Res<UIGeometryBufferPool?>
    private var geometryBufferPool

    @Res<UIDrawPass>
    private var uiDrawPass

    @Res<RenderDeviceHandler>
    private var renderDevice

    @Res<UIRenderPipelines>
    private var renderPipelines

    public init(world _: World) {}

    public func update(context _: UpdateContext) {
        guard buildState.needsRebuild else {
            return
        }
        removeStaleRenderItems()

        let tessellator = UITessellator()
        let device = renderDevice.renderDevice
        let packGeometry = device.supportsPackedUIShapeBuffers
        let transientBuffers = device is RenderDeviceWithCommandCompletion
            ? geometryBufferPool
            : nil
        var sortKey: Float = 0
        var activeLayerIDs = Set<UInt64>()
        var rebuiltWindowIds = Set<WindowID?>()

        contexts.graphicContexts.forEach { graphicsContext in
            let windowId = graphicsContext.windowId
            rebuiltWindowIds.insert(windowId)
            var rootState = DrawBuildState(transientBuffers: transientBuffers)
            rootState.deferGeometry = packGeometry
            var pending: [UIDrawData] = []
            var cachedRuns: [CachedRun] = []
            var retainedIndices: [Int] = []
            var layersAwaitingGeometry: [(ActiveLayer, Range<Int>)] = []

            func emit(_ items: [UIDrawData]) {
                if packGeometry {
                    pending.append(contentsOf: items)
                } else {
                    appendRenderItems(items, to: &renderItems.items, sortKey: &sortKey, context: graphicsContext)
                }
            }

            func emitRetained(_ items: [UIDrawData]) {
                guard !items.isEmpty else { return }
                if packGeometry {
                    cachedRuns.append(CachedRun(offset: pending.count, items: items))
                } else {
                    emit(items)
                }
            }

            func flush(_ state: inout DrawBuildState) {
                if let item = flushStateIfNeeded(&state, renderDevice: device) {
                    state.drawDataItems.append(item)
                }
            }

            func build(_ commands: [UIGraphicsContext.RecordedCommand], in state: inout DrawBuildState) {
                for entry in commands {
                    switch entry {
                    case let .draw(command):
                        processCommand(command, state: &state, tessellator: tessellator, renderDevice: device)
                    case let .glyphs(glyphs, transform, opacity):
                        if state.currentClipPolygons == nil || state.preparedGlyphClip.map({ clip in
                            glyphs.allSatisfy {
                                tessellator.isGlyphFullyContained($0, transform: transform, offset: .zero, clip: clip)
                            }
                        }) == true {
                            appendGlyphRun(
                                glyphs,
                                transform: transform,
                                fullyContained: true,
                                opacity: opacity,
                                tessellator: tessellator,
                                state: &state,
                                renderDevice: device
                            )
                            continue
                        }
                        for glyph in glyphs {
                            tessellateGlyph(
                                glyph,
                                transform: transform,
                                opacity: opacity,
                                tessellator: tessellator,
                                state: &state,
                                renderDevice: device
                            )
                        }
                    case let .layer(id, version, cacheable, contents):
                        // Emit the preceding slice before descending. Only leaves are
                        // cacheable, so a hit never hides nested layer identities.
                        activeLayerIDs.insert(id)
                        flush(&state)
                        emit(state.drawDataItems)
                        state.drawDataItems.removeAll(keepingCapacity: true)
                        var previous: UILayerDrawCacheEntry?
                        if cacheable,
                            let cached = layerDrawCache.entries[id],
                            cached.cacheable,
                            cached.windowId == windowId,
                            cached.clipRect == state.currentClipRect,
                            cached.clipPolygons == state.currentClipPolygons {
                            if cached.version == version {
                                emitRetained(cached.drawDataItems)
                                continue
                            }
                            previous = cached
                        }

                        var layer = ActiveLayer(id: id, version: version, cacheable: cacheable, state: state)
                        if cacheable, state.currentClipPolygons == nil,
                            let recording = UIGlyphLayer(contents, device: device) {
                            layer.glyphLayer = recording
                            if let previous, let old = previous.glyphLayer,
                                let updated = recording.reusing(previous.drawDataItems, from: old, pool: transientBuffers) {
                                layer.state.drawDataItems = updated
                                emitRetained(updated)
                                cacheLayer(layer, windowId: windowId)
                                continue
                            }
                        }
                        if packGeometry, graphicsContext.environment.scaleFactor == 1,
                           let recording = layer.glyphLayer,
                           let rows = buildClippedRows(
                               contents,
                               recording: recording,
                               inheritedClip: state.currentClipRect,
                               tessellator: tessellator,
                               device: device
                           ) {
                            layer.state.drawDataItems = [rows]
                        } else {
                            layer.state.glyphCapacity = layer.glyphLayer?.firstGlyphCount ?? 0
                            layer.state.transientBuffers = cacheable ? nil : transientBuffers
                            build(contents, in: &layer.state)
                            flush(&layer.state)
                        }
                        if packGeometry && cacheable {
                            let start = pending.count
                            emit(layer.state.drawDataItems)
                            // Upload takes the arrays by mutable reference. Leave
                            // the only copy in pending until the cache is restored.
                            layer.state.drawDataItems = []
                            retainedIndices.append(contentsOf: start..<pending.count)
                            layersAwaitingGeometry.append((layer, start..<pending.count))
                        } else {
                            emit(layer.state.drawDataItems)
                            cacheLayer(layer, windowId: windowId)
                        }
                    }
                }
            }

            build(graphicsContext.commandQueue.snapshot().entries, in: &rootState)
            flush(&rootState)
            emit(rootState.drawDataItems)
            if packGeometry {
                rootState.drawDataItems = []
                if !retainedIndices.isEmpty {
                    // Fill immutable pages for retained leaves together. A single
                    // idle layer must not pin the window's transient geometry.
                    UIShapeGeometry.upload(&pending, device: device, pool: transientBuffers, indices: retainedIndices)
                    UIQuadGlyphGeometry.upload(&pending, device: device, pool: transientBuffers, indices: retainedIndices)
                }
                UIShapeGeometry.upload(&pending, device: device, pool: transientBuffers)
                UIQuadGlyphGeometry.upload(&pending, device: device, pool: transientBuffers)
                for (var layer, range) in layersAwaitingGeometry {
                    layer.state.drawDataItems = Array(pending[range])
                    cacheLayer(layer, windowId: windowId)
                }
                appendRenderItems(pending, cachedRuns: cachedRuns, to: &renderItems.items, sortKey: &sortKey, context: graphicsContext)
            }
        }

        if !layerDrawCache.entries.isEmpty {
            // Only windows represented by this partial rebuild can prove that
            // one of their former layers disappeared. Preserve idle windows.
            // In a steady window the dictionary is normally unchanged.
            // Copying it on every frame would retain every cached draw again.
            for (id, entry) in layerDrawCache.entries
                where rebuiltWindowIds.contains(entry.windowId) && !activeLayerIDs.contains(id) {
                layerDrawCache.entries.removeValue(forKey: id)
            }
        }

        buildState.needsRebuild = false
    }

    /// Record a common list shape directly into a single set of buffers.
    /// The outer clip controls decorations. Inner clips affect only glyphs.
    /// Any other command structure or a texture overflow uses ordinary replay.
    private func buildClippedRows(
        _ commands: [UIGraphicsContext.RecordedCommand],
        recording: UIGlyphLayer,
        inheritedClip: Rect?,
        tessellator: UITessellator,
        device: any RenderDevice
    ) -> UIDrawData? {
        guard recording.clippedLabelCount > 1, case let .draw(.pushClipRect(bounds)) = commands.first else {
            return nil
        }
        let parent = inheritedClip.map { intersectRects($0, bounds) ?? .zero } ?? bounds
        guard parent.width > 0, parent.height > 0 else {
            return nil
        }

        var rows = UIClippedRows.Builder()
        var state = DrawBuildState(currentClipRect: parent)
        state.deferGeometry = true
        state.glyphCapacity = recording.clippedGlyphCount
        var label: Rect?
        var ended = false
        for entry in commands.dropFirst() {
            if ended {
                guard case .draw(.commit) = entry else {
                    return nil
                }
                continue
            }
            switch entry {
            case let .draw(.pushClipRect(rect)) where label == nil:
                label = intersectRects(parent, rect) ?? .zero
            case .draw(.popClipRect):
                if let clip = label {
                    rows.finishLabel(clip, in: state.renderData)
                    label = nil
                } else {
                    ended = true
                }
            case let .glyphs(glyphs, transform, opacity):
                guard let label else {
                    return nil
                }
                if label.width > 0 && label.height > 0 {
                    appendGlyphRun(
                        glyphs,
                        transform: transform,
                        opacity: opacity,
                        tessellator: tessellator,
                        state: &state,
                        renderDevice: device
                    )
                }
            case let .draw(command) where label == nil:
                switch command {
                case .drawQuad, .drawLine:
                    processCommand(command, state: &state, tessellator: tessellator, renderDevice: device)
                default:
                    return nil
                }
            default:
                return nil
            }
            guard state.drawDataItems.isEmpty, state.renderData.fontAtlases.count <= 1 else {
                return nil
            }
        }

        guard ended, let ranges = rows.finish(in: state.renderData) else {
            return nil
        }
        state.renderData.clippedRows = ranges
        return state.renderData
    }

    private func cacheLayer(_ layer: ActiveLayer, windowId: WindowID?) {
        guard layer.cacheable else {
            layerDrawCache.entries[layer.id] = nil
            return
        }
        var entry = UILayerDrawCacheEntry(
            version: layer.version,
            drawDataItems: layer.state.drawDataItems,
            cacheable: true,
            windowId: windowId,
            clipRect: layer.inheritedClipRect,
            clipPolygons: layer.inheritedClipPolygons
        )
        entry.glyphLayer = layer.glyphLayer
        layerDrawCache.entries[layer.id] = entry
    }

    private func removeStaleRenderItems() {
        let rebuiltWindowIds = Set(contexts.graphicContexts.compactMap(\.windowId))
        let rebuildsGlobalItems = contexts.graphicContexts.contains { $0.windowId == nil }

        guard !rebuiltWindowIds.isEmpty, !rebuildsGlobalItems else {
            renderItems.items.removeAll()
            return
        }

        renderItems.items.removeAll { item in
            guard let windowId = item.windowId else {
                return false
            }
            return rebuiltWindowIds.contains(windowId)
        }
    }

    private struct DrawBuildState {
        var renderData: UIDrawData = UIDrawData()
        var drawDataItems: [UIDrawData] = []
        var currentLineWidth: Float = 1.0
        var currentClipRect: Rect?
        var clipStack: [Rect?] = []
        var currentClipPolygons: [[Vector2]]? {
            didSet {
                preparedGlyphClip = currentClipPolygons.flatMap { UITessellator().prepareGlyphClip($0) }
            }
        }
        var preparedGlyphClip: UITessellator.PreparedGlyphClip?
        var glyphCapacity = 0
        var clipPolygonStack: [[[Vector2]]?] = []
        var transientBuffers: UIGeometryBufferPool?
        var deferGeometry = false

        init(
            currentClipRect: Rect? = nil,
            clipStack: [Rect?] = [],
            currentClipPolygons: [[Vector2]]? = nil,
            clipPolygonStack: [[[Vector2]]?] = [],
            transientBuffers: UIGeometryBufferPool? = nil
        ) {
            self.currentClipRect = currentClipRect
            self.clipStack = clipStack
            self.currentClipPolygons = currentClipPolygons
            self.preparedGlyphClip = currentClipPolygons.flatMap { UITessellator().prepareGlyphClip($0) }
            self.clipPolygonStack = clipPolygonStack
            self.transientBuffers = transientBuffers
            renderData.textures = [.whiteTexture]
            renderData.fontAtlases = []
            renderData.clipRect = currentClipRect
        }
    }

    private struct ActiveLayer {
        var id: UInt64
        var version: UInt64
        var cacheable: Bool
        var state: DrawBuildState
        var glyphLayer: UIGlyphLayer?
        let inheritedClipRect: Rect?
        let inheritedClipPolygons: [[Vector2]]?

        init(id: UInt64, version: UInt64, cacheable: Bool, state: DrawBuildState) {
            self.id = id
            self.version = version
            self.cacheable = cacheable
            self.state = state
            self.inheritedClipRect = state.currentClipRect
            self.inheritedClipPolygons = state.currentClipPolygons
        }
    }

    /// Cached geometry already has buffers. Keep its insertion point instead
    /// of copying it into the window's upload list and scanning it again.
    private struct CachedRun {
        let offset: Int
        let items: [UIDrawData]
    }

    private func appendRenderItems(
        _ items: [UIDrawData],
        cachedRuns: [CachedRun] = [],
        to result: inout [UITransparentRenderItem],
        sortKey: inout Float,
        context: UIGraphicsContext
    ) {
        let pass = uiDrawPass
        let pipelines = renderPipelines
        func append(_ draws: [UIDrawData], _ range: Range<Int>) {
            for index in range {
                result.append(UITransparentRenderItem(
                    sortKey: sortKey,
                    context: context,
                    drawPass: pass,
                    renderPipeline: pipelines,
                    items: draws,
                    index: index
                ))
                sortKey += 1
            }
        }

        if !cachedRuns.isEmpty {
            result.reserveCapacity(result.count + items.count + cachedRuns.reduce(0) { $0 + $1.items.count })
        }
        var start = 0
        for run in cachedRuns {
            append(items, start..<run.offset)
            append(run.items, run.items.indices)
            start = run.offset
        }
        append(items, start..<items.count)
    }

    private func flushStateIfNeeded(
        _ state: inout DrawBuildState,
        renderDevice: any RenderDevice
    ) -> UIDrawData? {
        guard !state.renderData.isEmpty else {
            return nil
        }

        let transientBuffers = state.transientBuffers
        var flushed = state.renderData
        // The next slice uses the same clip and already prepared glyph bounds.
        state.renderData = UIDrawData()
        state.renderData.textures = [.whiteTexture]
        state.renderData.clipRect = state.currentClipRect
        state.currentLineWidth = 1.0

        // The draw pass cannot rasterize any of this slice through an empty scissor.
        if let clip = flushed.clipRect, clip.width <= 0 || clip.height <= 0 {
            return nil
        }
        flushed.write(to: renderDevice, using: transientBuffers, deferGeometry: state.deferGeometry)
        return flushed
    }

    private func processCommand(
        _ command: UIGraphicsContext.DrawCommand,
        state: inout DrawBuildState,
        tessellator: UITessellator,
        renderDevice: any RenderDevice
    ) {
        // These stacks contain optional values, making popLast() doubly optional.
        // swiftlint:disable redundant_nil_coalescing
        switch command {
        case .beginLayer,
            .endLayer:
            break
        case let .pushClipRect(rect):
            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }
            state.clipStack.append(state.currentClipRect)
            if let currentClipRect = state.currentClipRect {
                state.currentClipRect = intersectRects(currentClipRect, rect) ?? .zero
            } else {
                state.currentClipRect = rect
            }
            state.renderData.clipRect = state.currentClipRect
        case .popClipRect:
            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }
            state.currentClipRect = state.clipStack.popLast() ?? nil
            state.renderData.clipRect = state.currentClipRect
        case let .pushClipPath(path, transform):
            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }
            state.clipPolygonStack.append(state.currentClipPolygons)
            let polygons = tessellator.clipPathPolygons(path, transform: transform)
            if let currentClipPolygons = state.currentClipPolygons {
                state.currentClipPolygons = tessellator.clipPolygons(currentClipPolygons, to: polygons)
            } else {
                state.currentClipPolygons = polygons
            }
        case .popClipPath:
            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }
            state.currentClipPolygons = state.clipPolygonStack.popLast() ?? nil
        case let .setLineWidth(lineWidth):
            state.currentLineWidth = lineWidth

        case let .drawQuad(transform, texture, color):
            let textureToUse = texture ?? .whiteTexture
            var texIndex = findOrAddTexture(
                textureToUse,
                in: &state.renderData.textures
            )
            if texIndex == nil {
                flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }
                texIndex = findOrAddTexture(
                    textureToUse,
                    in: &state.renderData.textures
                )
            }
            guard let texIndex else {
                return
            }

            let indexStart = state.renderData.quadIndexBuffer.count
            let indexCount: Int
            if let clipPolygons = state.currentClipPolygons {
                let result = tessellator.tessellateClippedQuad(
                    transform: transform,
                    texture: texture,
                    color: color,
                    textureIndex: texIndex,
                    clipPolygons: clipPolygons
                )
                let vertexOffset = UInt32(state.renderData.quadVertexBuffer.count)
                state.renderData.quadVertexBuffer.elements.append(contentsOf: result.vertices)
                let indices = result.indices.map { $0 + vertexOffset }
                state.renderData.quadIndexBuffer.elements.append(contentsOf: indices)
                indexCount = indices.count
            } else {
                tessellator.appendQuad(
                    transform: transform,
                    texture: texture,
                    color: color,
                    textureIndex: texIndex,
                    vertices: &state.renderData.quadVertexBuffer.elements,
                    indices: &state.renderData.quadIndexBuffer.elements
                )
                indexCount = 6
            }
            guard indexCount > 0 else {
                return
            }
            appendBatch(
                textureIndex: texIndex,
                indexStart: indexStart,
                indexCount: indexCount,
                batches: &state.renderData.quadBatches
            )

        case let .drawShaderEffect(transform, material):
            // Keep custom material draws in their own item so each material can bind
            // its own pipeline and reflected resources without reordering UI content.
            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }

            let indexStart = state.renderData.shaderEffectIndexBuffer.count
            let indices: [UInt32]
            if let clipPolygons = state.currentClipPolygons {
                let result = tessellator.tessellateClippedShaderEffect(
                    transform: transform,
                    clipPolygons: clipPolygons
                )
                let vertexOffset = UInt32(state.renderData.shaderEffectVertexBuffer.count)
                state.renderData.shaderEffectVertexBuffer.elements.append(contentsOf: result.vertices)
                indices = result.indices.map { $0 + vertexOffset }
            } else {
                let vertexOffset = UInt32(state.renderData.shaderEffectVertexBuffer.count)
                let vertices = tessellator.tessellateShaderEffect(transform: transform)
                state.renderData.shaderEffectVertexBuffer.elements.append(contentsOf: vertices)
                indices = tessellator.generateQuadIndices(vertexOffset: vertexOffset)
            }
            guard !indices.isEmpty else {
                return
            }
            state.renderData.shaderEffectIndexBuffer.elements.append(contentsOf: indices)
            state.renderData.shaderEffectBatches.append(
                UIDrawData.ShaderEffectBatch(
                    material: material,
                    indexOffset: indexStart,
                    indexCount: indices.count
                )
            )

            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }

        case let .drawLinearGradient(transform, startPoint, endPoint, stops):
            // Gradients use their own pipeline, so keep them in a dedicated
            // draw item to preserve their position in the view hierarchy.
            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }

            let indexStart = state.renderData.gradientIndexBuffer.count
            let indexCount: Int
            if let clipPolygons = state.currentClipPolygons {
                let result = tessellator.tessellateClippedLinearGradient(
                    transform: transform,
                    clipPolygons: clipPolygons
                )
                let vertexOffset = UInt32(state.renderData.gradientVertexBuffer.count)
                state.renderData.gradientVertexBuffer.elements.append(contentsOf: result.vertices)
                state.renderData.gradientIndexBuffer.elements.append(contentsOf: result.indices.lazy.map { $0 + vertexOffset })
                indexCount = result.indices.count
            } else {
                tessellator.appendLinearGradient(
                    transform: transform,
                    vertices: &state.renderData.gradientVertexBuffer.elements,
                    indices: &state.renderData.gradientIndexBuffer.elements
                )
                indexCount = 6
            }
            guard indexCount > 0 else {
                return
            }

            let uniformIndex = state.renderData.gradientUniformBuffer.count
            state.renderData.gradientUniformBuffer.append(
                LinearGradientUniform(
                    startPoint: startPoint,
                    endPoint: endPoint,
                    stops: stops
                )
            )
            state.renderData.gradientBatches.append(
                UIDrawData.LinearGradientBatch(
                    indexOffset: indexStart,
                    indexCount: indexCount,
                    uniformOffset: uniformIndex * MemoryLayout<LinearGradientUniform>.stride
                )
            )

            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }

        case let .drawCircle(transform, thickness, fade, color):
            let vertexOffset = UInt32(state.renderData.circleVertexBuffer.count)
            let vertices = tessellator.tessellateCircle(
                transform: transform,
                thickness: thickness,
                fade: fade,
                color: color
            )
            state.renderData.circleVertexBuffer.elements.append(contentsOf: vertices)

            let indices = tessellator.generateCircleIndices(vertexOffset: vertexOffset)
            state.renderData.circleIndexBuffer.elements.append(contentsOf: indices)

        case let .drawLine(start, end, lineWidth, color):
            let vertexOffset = UInt32(state.renderData.lineVertexBuffer.count)
            let vertices = tessellator.tessellateLine(
                start: start,
                end: end,
                lineWidth: lineWidth,
                color: color
            )
            state.renderData.lineVertexBuffer.elements.append(contentsOf: vertices)

            let indices = tessellator.generateLineIndices(vertexOffset: vertexOffset)
            state.renderData.lineIndexBuffer.elements.append(contentsOf: indices)

        case let .drawPath(path, transform, mode):
            switch mode {
            case .legacy:
                let result = tessellator.tessellatePathStroke(
                    path,
                    lineWidth: state.currentLineWidth,
                    color: .white,
                    transform: transform
                )

                let vertexOffset = UInt32(state.renderData.lineVertexBuffer.count)
                state.renderData.lineVertexBuffer.elements.append(contentsOf: result.vertices)

                let indices = result.indices.map { $0 + vertexOffset }
                state.renderData.lineIndexBuffer.elements.append(contentsOf: indices)

            case let .stroke(color, style):
                let result = tessellator.tessellatePathStroke(
                    path,
                    lineWidth: style.lineWidth,
                    color: color,
                    transform: transform
                )

                let vertexOffset = UInt32(state.renderData.lineVertexBuffer.count)
                state.renderData.lineVertexBuffer.elements.append(contentsOf: result.vertices)

                let indices = result.indices.map { $0 + vertexOffset }
                state.renderData.lineIndexBuffer.elements.append(contentsOf: indices)

            case let .fill(color):
                let textureToUse = Texture2D.whiteTexture
                var texIndex = findOrAddTexture(
                    textureToUse,
                    in: &state.renderData.textures
                )
                if texIndex == nil {
                    flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }
                    texIndex = findOrAddTexture(
                        textureToUse,
                        in: &state.renderData.textures
                    )
                }
                guard let texIndex else {
                    return
                }

                let result = tessellator.tessellatePathFill(
                    path,
                    color: color,
                    transform: transform,
                    textureIndex: texIndex,
                    clipPolygons: state.currentClipPolygons
                )
                guard !result.indices.isEmpty else {
                    return
                }

                let vertexOffset = UInt32(state.renderData.quadVertexBuffer.count)
                state.renderData.quadVertexBuffer.elements.append(contentsOf: result.vertices)

                let indexStart = state.renderData.quadIndexBuffer.count
                let indices = result.indices.map { $0 + vertexOffset }
                state.renderData.quadIndexBuffer.elements.append(contentsOf: indices)
                appendBatch(
                    textureIndex: texIndex,
                    indexStart: indexStart,
                    indexCount: indices.count,
                    batches: &state.renderData.quadBatches
                )
            }

        case let .drawText(textLayout, transform, opacity):
            let textSize = textLayout.boundingSize()
            let textAlignment = textLayout.resolvedTextAlignment

            var offsetY: Float = 0

            if let firstLine = textLayout.textLines.first, !textLayout.textLines.isEmpty {
                let topY = firstLine.typographicBounds.rect.origin.y
                let bottomY = topY - textSize.height
                offsetY = -(topY + bottomY) / 2
            }

            for line in textLayout.textLines {
                let lineBounds = textLayout.visualBounds(for: line)
                let lineOffsetX: Float =
                    switch textAlignment {
                    case .center:
                        -((lineBounds.minX + lineBounds.maxX) / 2)
                    case .leading:
                        -lineBounds.minX
                    case .trailing:
                        -lineBounds.maxX
                    }

                for run in line {
                    appendGlyphRun(
                        run.glyphs,
                        transform: transform,
                        offset: Vector2(x: lineOffsetX, y: -offsetY),
                        opacity: opacity,
                        tessellator: tessellator,
                        state: &state,
                        renderDevice: renderDevice
                    )
                }
            }

        case let .drawGlyph(glyph, transform, opacity):
            tessellateGlyph(
                glyph,
                transform: transform,
                opacity: opacity,
                tessellator: tessellator,
                state: &state,
                renderDevice: renderDevice
            )

        case let .drawGlassRect(transform, halfSize, configuration, scaleFactor):
            // Flush any queued non-glass draws to preserve correct draw order.
            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }

            let vertexOffset = UInt32(state.renderData.glassVertexBuffer.count)
            let vertices = tessellator.tessellateGlassQuad(
                transform: transform,
                halfSize: halfSize,
                configuration: configuration,
                scaleFactor: scaleFactor
            )
            state.renderData.glassVertexBuffer.elements.append(contentsOf: vertices)

            let indexStart = state.renderData.glassIndexBuffer.count
            let indices = tessellator.generateQuadIndices(vertexOffset: vertexOffset)
            state.renderData.glassIndexBuffer.elements.append(contentsOf: indices)
            state.renderData.glassBatches.append(
                UIDrawData.IndexBatch(textureIndex: 0, indexOffset: indexStart, indexCount: indices.count)
            )

            // Flush immediately so that content drawn after this command renders on top.
            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }

        case .commit:
            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }
        }
        // swiftlint:enable redundant_nil_coalescing
    }

    // MARK: - Private Helpers

    private func findOrAddTexture(
        _ texture: Texture2D,
        in textures: inout [Texture2D]
    ) -> Int? {
        // Check if texture already exists
        if let existingIndex = textures.firstIndex(where: { $0 === texture }) {
            return existingIndex
        }

        // Add new texture if we have room.
        if textures.count < Self.maxTexturesPerBatch {
            textures.append(texture)
            return textures.count - 1
        }

        // Batch is full: caller should flush and retry.
        return nil
    }

    /// Atlas changes, including fallback fonts, split an otherwise contiguous
    /// run. Resolve and publish each batch just once, preserving glyph order.
    private func appendGlyphRun(
        _ glyphs: [Glyph],
        transform: Transform3D,
        offset: Vector2 = .zero,
        fullyContained: Bool = false,
        opacity: Float,
        tessellator: UITessellator,
        state: inout DrawBuildState,
        renderDevice: any RenderDevice
    ) {
        if state.currentClipPolygons != nil, !fullyContained {
            for glyph in glyphs {
                tessellateGlyph(
                    glyph, transform: transform, offset: offset, opacity: opacity,
                    tessellator: tessellator, state: &state, renderDevice: renderDevice
                )
            }
            return
        }
        if state.glyphCapacity > 256 {
            let count = min(state.glyphCapacity, 8_192)
            state.renderData.glyphVertexBuffer.elements.reserveCapacity(count * 4)
            state.renderData.glyphIndexBuffer.elements.reserveCapacity(count * 6)
            state.glyphCapacity = 0
        }
        var start = 0
        while start < glyphs.count {
            let atlas = glyphs[start].textureAtlas
            var end = start + 1
            while end < glyphs.count, glyphs[end].textureAtlas === atlas { end += 1 }
            let texture: Int
            if let slot = findOrAddTexture(atlas, in: &state.renderData.fontAtlases) {
                texture = slot
            } else {
                if let item = flushStateIfNeeded(&state, renderDevice: renderDevice) {
                    state.drawDataItems.append(item)
                }
                guard let slot = findOrAddTexture(atlas, in: &state.renderData.fontAtlases) else {
                    return
                }
                texture = slot
            }
            let indexStart = state.renderData.glyphIndexBuffer.count
            tessellator.appendGlyphs(
                glyphs[start..<end],
                transform: transform,
                textureIndex: texture,
                offset: offset,
                opacity: opacity,
                vertices: &state.renderData.glyphVertexBuffer.elements,
                indices: &state.renderData.glyphIndexBuffer.elements
            )
            appendBatch(
                textureIndex: texture,
                indexStart: indexStart,
                indexCount: (end - start) * 6,
                batches: &state.renderData.glyphBatches
            )
            start = end
        }
    }

    private func tessellateGlyph(
        _ glyph: Glyph,
        transform: Transform3D,
        offset: Vector2 = .zero,
        opacity: Float = 1,
        tessellator: UITessellator,
        state: inout DrawBuildState,
        renderDevice: any RenderDevice
    ) {
        var texIndex = findOrAddTexture(
            glyph.textureAtlas,
            in: &state.renderData.fontAtlases
        )
        if texIndex == nil {
            flushStateIfNeeded(&state, renderDevice: renderDevice).map { state.drawDataItems.append($0) }
            texIndex = findOrAddTexture(
                glyph.textureAtlas,
                in: &state.renderData.fontAtlases
            )
        }
        guard let texIndex else {
            return
        }

        let indexStart = state.renderData.glyphIndexBuffer.count
        let indexCount: Int
        if let preparedClip = state.preparedGlyphClip,
            tessellator.isGlyphFullyContained(glyph, transform: transform, offset: offset, clip: preparedClip) {
            tessellator.appendGlyph(
                glyph,
                transform: transform,
                textureIndex: texIndex,
                offset: offset,
                opacity: opacity,
                vertices: &state.renderData.glyphVertexBuffer.elements,
                indices: &state.renderData.glyphIndexBuffer.elements
            )
            indexCount = 6
        } else if let clipPolygons = state.currentClipPolygons {
            let result = tessellator.tessellateClippedGlyph(
                glyph,
                transform: transform,
                textureIndex: texIndex,
                offset: offset,
                opacity: opacity,
                clipPolygons: clipPolygons
            )
            let vertexOffset = UInt32(state.renderData.glyphVertexBuffer.count)
            state.renderData.glyphVertexBuffer.elements.append(contentsOf: result.vertices)
            let indices = result.indices.map { $0 + vertexOffset }
            state.renderData.glyphIndexBuffer.elements.append(contentsOf: indices)
            indexCount = indices.count
        } else {
            tessellator.appendGlyph(
                glyph,
                transform: transform,
                textureIndex: texIndex,
                offset: offset,
                opacity: opacity,
                vertices: &state.renderData.glyphVertexBuffer.elements,
                indices: &state.renderData.glyphIndexBuffer.elements
            )
            indexCount = 6
        }
        guard indexCount > 0 else {
            return
        }
        appendBatch(
            textureIndex: texIndex,
            indexStart: indexStart,
            indexCount: indexCount,
            batches: &state.renderData.glyphBatches
        )
    }

    private func appendBatch(
        textureIndex: Int,
        indexStart: Int,
        indexCount: Int,
        batches: inout [UIDrawData.IndexBatch]
    ) {
        if var lastBatch = batches.last, lastBatch.textureIndex == textureIndex {
            let expectedStart = lastBatch.indexOffset + lastBatch.indexCount
            if expectedStart == indexStart {
                lastBatch.indexCount += indexCount
                batches[batches.count - 1] = lastBatch
                return
            }
        }

        batches.append(
            UIDrawData.IndexBatch(
                textureIndex: textureIndex,
                indexOffset: indexStart,
                indexCount: indexCount
            )
        )
    }

    private func intersectRects(_ lhs: Rect, _ rhs: Rect) -> Rect? {
        let minX = max(lhs.minX, rhs.minX)
        let minY = max(lhs.minY, rhs.minY)
        let maxX = min(lhs.maxX, rhs.maxX)
        let maxY = min(lhs.maxY, rhs.maxY)

        guard maxX > minX, maxY > minY else {
            return nil
        }

        return Rect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

public struct UIRenderPipelines: Resource, WorldInitable {
    private(set) var texturePipelines: UITexturePipelines?
    public var textPipeline: RenderPipeline {
        didSet { texturePipelines = nil }
    }
    public var quadPipeline: RenderPipeline {
        didSet { texturePipelines = nil }
    }
    public var gradientPipeline: RenderPipeline
    public var linePipeline: RenderPipeline {
        didSet { texturePipelines = nil }
    }
    public var circlePipeline: RenderPipeline
    /// Pipeline for ``GlassEffectModifier`` / `glass.glsl` (requires `RenderPipelines<GlassPipeline>` on the render world).
    public var glassPipeline: RenderPipeline

    public init(from world: World) {
        let device = world.getResource(RenderDeviceHandler.self).unwrap().renderDevice
        self.textPipeline = world.getRefResource(RenderPipelines<TextPipeline>.self)
            .wrappedValue
            .pipeline(device: device)

        self.quadPipeline = world.getRefResource(RenderPipelines<QuadPipeline>.self)
            .wrappedValue
            .pipeline(device: device)

        self.texturePipelines = UITexturePipelines(device: device, quad: quadPipeline, text: textPipeline)

        self.gradientPipeline = world.getRefResource(RenderPipelines<LinearGradientPipeline>.self)
            .wrappedValue
            .pipeline(device: device)

        self.linePipeline = world.getRefResource(RenderPipelines<LinePipeline>.self)
            .wrappedValue
            .pipeline(device: device)

        self.circlePipeline = world.getRefResource(RenderPipelines<CirclePipeline>.self)
            .wrappedValue
            .pipeline(device: device)

        // Must succeed when UIPlugin registered `RenderPipelines<GlassPipeline>()` on this world.
        self.glassPipeline = world.getRefResource(RenderPipelines<GlassPipeline>.self)
            .wrappedValue
            .pipeline(device: device)
    }
}

// MARK: - UIRenderItem

/// Render item for UI primitives.
public struct UITransparentRenderItem: RenderItem {
    public var sortKey: Float
    public var windowId: WindowID?
    public var entity: Entity.ID
    public var drawPass: any DrawPass
    public var batchRange: Range<Int32>?
    // External items can provide arbitrary ranges and vertex indices. Only the
    // tessellator guarantees that the full buffer represents consecutive runs.
    var texturePipelines: UITexturePipelines?
    public var renderPipeline: UIRenderPipelines {
        didSet { texturePipelines = nil }
    }
    // The paint list is walked several times for each camera. Share the
    // immutable storage of the current window or retained layer. A public
    // mutation detaches only the addressed slice, preserving value semantics.
    private var items: [UIDrawData]
    private var index: Int
    public var drawData: UIDrawData {
        _read { yield items[index] }
        set {
            texturePipelines = nil
            items = [newValue]
            index = 0
        }
    }

    var isWindowOverlay = false

    /// Type of UI primitive being rendered.
    public enum PrimitiveType: Sendable {
        case quad
        case circle
        case line
        case glyph
    }

    public var primitiveType: PrimitiveType

    public init(
        sortKey: Float,
        windowId: WindowID? = nil,
        entity: Entity.ID,
        drawPass: any DrawPass,
        primitiveType: PrimitiveType,
        batchRange: Range<Int32>? = nil,
        renderPipeline: UIRenderPipelines,
        drawData: UIDrawData
    ) {
        self.sortKey = sortKey
        self.windowId = windowId
        self.entity = entity
        self.drawPass = drawPass
        self.primitiveType = primitiveType
        self.batchRange = batchRange
        self.renderPipeline = renderPipeline
        self.items = [drawData]
        self.index = 0
    }

    init(
        sortKey: Float,
        context: UIGraphicsContext,
        drawPass: UIDrawPass,
        renderPipeline: UIRenderPipelines,
        items: [UIDrawData],
        index: Int
    ) {
        self.sortKey = sortKey
        self.windowId = context.windowId
        self.entity = .zero
        self.drawPass = drawPass
        self.primitiveType = .quad
        self.renderPipeline = renderPipeline
        self.items = items
        self.index = index
        self.texturePipelines = renderPipeline.texturePipelines
        self.isWindowOverlay = context.isWindowOverlay
    }
}
