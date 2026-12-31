import AdaECS
@_spi(Internal) import AdaRender
import AdaUtils
import Math
import Tracing

/// Math used to position the primary directional shadow map around the active camera.
public enum DirectionalShadow3DMath {
    public static func makeViewProjection(
        cameraViewMatrix: Transform3D,
        directionToLight: Vector3,
        shadowDistance: Float,
        shadowMapResolution: Int = DirectionalShadow3D.resolution
    ) -> Transform3D {
        let distance = max(1, shadowDistance)
        let inverseView = cameraViewMatrix.inverse
        let cameraPosition = inverseView.w.xyz
        let cameraForward = inverseView.z.xyz.normalized
        let center = cameraPosition + cameraForward * (distance * 0.5)
        let rayDirection = -directionToLight.normalized
        let up: Vector3 = Swift.abs(rayDirection.dot(.up)) > 0.95 ? .right : .up
        let right = up.cross(rayDirection).normalized
        let viewUp = rayDirection.cross(right)
        let halfExtent = distance * 0.5
        let resolution = Float(max(1, shadowMapResolution))
        let worldUnitsPerTexel = halfExtent * 2 / resolution
        let centerRight = center.dot(right)
        let centerUp = center.dot(viewUp)
        let snappedRight = (centerRight / worldUnitsPerTexel).rounded() * worldUnitsPerTexel
        let snappedUp = (centerUp / worldUnitsPerTexel).rounded() * worldUnitsPerTexel
        let stabilizedCenter =
            center
                + right * (snappedRight - centerRight)
                + viewUp * (snappedUp - centerUp)
        let eye = stabilizedCenter - rayDirection * distance
        let view = Transform3D(
            [right.x, viewUp.x, rayDirection.x, 0],
            [right.y, viewUp.y, rayDirection.y, 0],
            [right.z, viewUp.z, rayDirection.z, 0],
            [-right.dot(eye), -viewUp.dot(eye), -rayDirection.dot(eye), 1]
        )
        let projection = Transform3D.orthographic(
            left: -halfExtent,
            right: halfExtent,
            top: halfExtent,
            bottom: -halfExtent,
            zNear: 0.1,
            zFar: distance * 2
        )
        return projection * view
    }
}

/// Renders opaque 3D instances from the primary directional light before the main PBR pass.
public struct DirectionalShadow3DRenderNode: RenderNode {
    @Query<Entity, Camera, GlobalViewUniform, ExtractedCameraSource>
    private var query

    @ResMut<VisibleMesh3DLists> private var lists
    @Res<Render3DVisibilityStatistics> private var statistics

    @Res<ExtractedEnvironment3D> private var environments

    @Res<ExtractedLighting3D>
    private var lighting

    @ResMut<PBR3DUniforms>
    private var materialUniforms

    @Res<Skinning3DUniforms>
    private var skinningUniforms

    @ResMut<DirectionalShadow3D>
    private var shadow

    @ResMut<DirectionalShadow3DScratch>
    private var scratch

    @Res<ShadowCasterRegistry3D>
    private var shadowCasterSettings

    @ResMut<RenderPipelines<DirectionalShadow3DPipeline>>
    private var pipelines

    @Res<RenderDeviceHandler>
    private var renderDevice

    @Res<Render3DPerformanceMetrics?> private var metrics

    public init() {}

    public func update(from world: World) {
        _metrics.update(from: world)
        query.update(from: world)
        _lighting.update(from: world)
        _environments.update(from: world)
        _lists.update(from: world)
        _statistics.update(from: world)
        _skinningUniforms.update(from: world)
        _materialUniforms.update(from: world)
        _shadow.update(from: world)
        _scratch.update(from: world)
        _shadowCasterSettings.update(from: world)
        _pipelines.update(from: world)
        _renderDevice.update(from: world)
        let activeViews: [Entity.ID]
        if let targets = world.getResource(ExtractedCameraRenderViewTargets.self) {
            // Keep per-view buffers through transient extraction gaps; a deleted source camera is still retired.
            activeViews = Array(targets.activeCameraIDs)
        } else {
            var extracted: [Entity.ID] = []
            query.forEach { _, _, _, source in extracted.append(source.entityId) }
            activeViews = extracted
        }
        scratch.cache.retainViews(activeViews)
        scratch.shadowMapCache.retainViews(activeViews)
        #if os(Windows)
        scratch.cascadeCameras = scratch.cascadeCameras.filter { activeViews.contains($0.key) }
        #endif
        scratch.gpuCull.retainViews(activeViews)
        scratch.preparedCascades = scratch.preparedCascades.filter { activeViews.contains($0.key) }
        if activeViews.isEmpty { scratch.cpuCasters = DirectionalShadowCasters3D() }
    }

    public func execute(context: inout Context, renderContext: RenderContext) async throws -> [RenderSlotValue] {
        guard let view = context.viewEntity,
            let candidates = context.world.getResource(ExtractedMesh3DSources.self) else {
            return []
        }

        var submitted: CommandBuffer?

        func encodeView(_ camera: Camera, _ viewUniform: GlobalViewUniform, _ source: ExtractedCameraSource) {
            for index in 0 ..< ShadowSettings3D.maximumCascadeCount {
                statistics.record(Visibility3DCount(), view: source.entityId, pass: index)
            }
            let settings = environments.environments[source.entityId]?.shadows ?? ShadowSettings3D()
            guard
                settings.isEnabled,
                let light = lighting.directionalLight,
                light.castsShadows,
                !candidates.meshes.isEmpty
            else {
                shadow.isEnabled = false
                releaseUnusedCascades(view: source.entityId, keeping: 0)
                scratch.preparedCascades.removeValue(forKey: source.entityId)
                #if os(Windows)
                scratch.cascadeCameras.removeValue(forKey: source.entityId)
                #endif
                scratch.shadowMapCache.discard(view: source.entityId)
                return
            }

            let count = ShadowSettings3D.clampedCascadeCount(settings.cascadeCount)
            let tileResolution = settings.tileResolution
            if prepareTexturesIfNeeded(count: count, resolution: tileResolution) {
                scratch.preparedCascades.removeValue(forKey: source.entityId)
                scratch.shadowMapCache.discard(view: source.entityId)
            }
            guard
                let colorTexture = shadow.colorTexture,
                let depthTexture = shadow.depthTexture
            else {
                shadow.isEnabled = false
                releaseUnusedCascades(view: source.entityId, keeping: 0)
                return
            }

            releaseUnusedCascades(view: source.entityId, keeping: count)
            let far = min(light.shadowDistance, camera.projection.far)
            let cascades: [ShadowCascade3D]
            if count == 1 {
                let matrix = DirectionalShadow3DMath.makeViewProjection(
                    cameraViewMatrix: viewUniform.viewMatrix,
                    directionToLight: light.directionToLight,
                    shadowDistance: far,
                    shadowMapResolution: tileResolution
                )
                cascades = [.init(viewProjection: matrix, farDepth: far, radius: far / 2, corners: [])]
            } else {
                cascades = DirectionalShadow3DMath.cascades(
                    view: viewUniform.viewMatrix,
                    projection: viewUniform.projectionMatrix,
                    near: camera.projection.near,
                    far: far,
                    directionToLight: light.directionToLight,
                    count: count,
                    lambda: settings.splitLambda,
                    blendFraction: settings.blendFraction,
                    resolution: tileResolution
                )
            }
            let visibility = environments.environments[source.entityId]?.meshVisibility ?? MeshVisibilitySettings3D()
            shadow.viewProjection = cascades[0].viewProjection
            shadow.viewProjection1 = cascades.count > 1 ? cascades[1].viewProjection : .identity
            shadow.viewProjection2 = cascades.count > 2 ? cascades[2].viewProjection : .identity
            shadow.viewProjection3 = cascades.count > 3 ? cascades[3].viewProjection : .identity
            let limit = cascades[count - 1].farDepth
            let second = count > 1 ? cascades[1].farDepth : limit
            shadow.cascadeSplits = Vector4(cascades[0].farDepth, second, limit, Float(count))
            // The first blend must stay inside the fitted overlap. Existing modes start their fade at zero.
            let start: Float = count == 4 ? DirectionalShadow3DMath.clippedNear(camera.projection.near) : 0
            shadow.cascadeStarts = Vector4(start, cascades[0].farDepth, second, count > 2 ? cascades[2].farDepth : limit)
            shadow.blendFraction = finiteRenderValue(settings.blendFraction, fallback: 0.1, range: 0 ... 0.25)
            shadow.isEnabled = true
            if context.world.getResource(StudioShadowCache.self) != nil, ShadowMapCache3D.supports(colorTexture),
                scratch.shouldCacheCascades(view: source.entityId, matrix: viewUniform.viewMatrix, count: count),
                scratch.shadowMapCache.isUsable(for: source.entityId) {
                let layers = ShadowCasterLayers3D(candidates.meshes)
                if !layers.staticCasters.isEmpty {
                    submitted = encodeCachedCascades(
                        layers,
                        cascades: cascades,
                        view: source.entityId,
                        uniform: viewUniform,
                        visibility: visibility,
                        resolution: tileResolution,
                        color: colorTexture,
                        depth: depthTexture,
                        queue: renderContext.commandQueue
                    )
                    return
                }
            }
            scratch.shadowMapCache.discard(view: source.entityId)
            scratch.shadowMapCache.invalidateOutput(colorTexture)
            let commandBuffer = renderContext.commandQueue.makeCommandBuffer()
            commandBuffer.label = "Directional Shadow 3D Pass"
            // Static casters are culled for every cascade in one GPU pass; the rest keep the CPU lists.
            scratch.casterRegistry.isEnabled = shadowCasterSettings.isEnabled
            scratch.casterRegistry.update(
                sources: candidates.meshes,
                materials: &_materialUniforms.wrappedValue,
                identityPalette: skinningUniforms.identityBuffer,
                device: renderDevice.renderDevice,
                transformChanges: candidates.transformChanges
            )
            let distanceCamera = visibility.distanceCulling ? viewUniform.viewMatrix.inverse.origin : nil
            let views = cascades.map {
                GPUShadowCullView(viewProjection: $0.viewProjection, culls: visibility.frustumCulling, distanceCamera: distanceCamera)
            }
            let culled = scratch.cullCasters(camera: source.entityId, views: views, command: commandBuffer, device: renderDevice.renderDevice)
            let registry = scratch.casterRegistry
            let cpuSources = culled == nil ? candidates.meshes : registry.cpuSources
            if PerformanceStallProbe.isEnabled {
                let gpuParts = culled?.casters == nil ? 0 : registry.input.casters.count
                let gpuClusters = culled?.clusters == nil ? 0 : registry.clusterInput.clusters.count
                PerformanceStallProbe.mark("DirectionalShadow3D casters cpuSources=\(cpuSources.count) gpuParts=\(gpuParts) gpuClusters=\(gpuClusters)")
            }
            let reconcile = scratch.cpuCasters.update(
                sources: candidates.meshes,
                cpuIndices: culled == nil ? nil : registry.cpuSourceIndices,
                changes: candidates.transformChanges,
                frame: materialUniforms.frame
            )
            let retained = reconcile != nil
            if reconcile == true { lists.reconcileHistory(sources: cpuSources) }
            let stableSources = retained ? scratch.cpuCasters.stable : cpuSources
            let movingSources = retained ? scratch.cpuCasters.dynamic : []
            let sourceRevision = retained ? scratch.cpuCasters.stableRevision : nil
            let pass = commandBuffer.beginRenderPass(
                RenderPassDescriptor(
                    label: "Directional Shadow 3D Pass",
                    colorAttachments: [
                        .init(
                            texture: colorTexture,
                            operation: OperationDescriptor(loadAction: .clear, storeAction: .store),
                            clearColor: .white
                        ),
                    ],
                    depthStencilAttachment: DepthStencilAttachmentDescriptor(
                        texture: depthTexture,
                        depthOperation: OperationDescriptor(loadAction: .clear, storeAction: .dontCare),
                        stencilOperation: OperationDescriptor(loadAction: .clear, storeAction: .dontCare)
                    )
                )
            )
            let resolution = Float(tileResolution)
            // Cascades draw overlapping batch sets: resolve each batch's draw state once.
            var batches = ShadowBatchEncoder3D(requiresMaterialBuffer: false)
            for cascadeIndex in cascades.indices {
                pass.setViewport(Rect(x: Float(cascadeIndex) * resolution, y: 0, width: resolution, height: resolution))
                let preparationStart = PerformanceStallProbe.begin()
                let preparationSpan = AdaTrace.startSpan("Render3D.ShadowPrepare")
                let prepared = sourceRevision.map {
                    DirectionalShadow3DScratch.PreparedCascade(
                        sourceRevision: $0,
                        cameraView: viewUniform.viewMatrix,
                        cameraProjection: viewUniform.projectionMatrix,
                        cascadeProjection: cascades[cascadeIndex].viewProjection,
                        atlasSize: colorTexture.size,
                        frustumCulling: visibility.frustumCulling,
                        usesLOD: visibility.lod,
                        distanceCulling: visibility.distanceCulling
                    )
                }
                let reuse = prepared != nil && scratch.preparedCascades[source.entityId]?[cascadeIndex] == prepared
                    && lists.refreshShadowMaterials(
                        view: source.entityId, pass: cascadeIndex, device: renderDevice.renderDevice, materials: &_materialUniforms.wrappedValue
                    )
                if !reuse {
                    lists.prepare(
                        sources: stableSources,
                        view: source.entityId,
                        pass: cascadeIndex,
                        viewMatrix: viewUniform.viewMatrix,
                        projection: viewUniform.projectionMatrix,
                        cullingProjection: cascades[cascadeIndex].viewProjection,
                        settings: visibility,
                        device: renderDevice.renderDevice,
                        materials: &_materialUniforms.wrappedValue,
                        reconcileMembership: !retained
                    )
                    scratch.preparedCascades[source.entityId, default: [:]][cascadeIndex] = prepared
                }
                // The second set of buffers is only written for moving casters.
                // Keep moving lists disjoint from all stable lists, even after changing cascade count.
                let movingPass = cascadeIndex + ShadowSettings3D.maximumCascadeCount
                if !movingSources.isEmpty {
                    lists.prepare(
                        sources: movingSources,
                        view: source.entityId,
                        pass: movingPass,
                        viewMatrix: viewUniform.viewMatrix,
                        projection: viewUniform.projectionMatrix,
                        cullingProjection: cascades[cascadeIndex].viewProjection,
                        settings: visibility,
                        device: renderDevice.renderDevice,
                        materials: &_materialUniforms.wrappedValue,
                        reconcileMembership: false
                    )
                }
                preparationSpan.end()
                PerformanceStallProbe.end("DirectionalShadow3D.PrepareCascade", since: preparationStart)
                let visibleItems = lists.items(view: source.entityId, pass: cascadeIndex)
                let buffers = lists.buffers(view: source.entityId, pass: cascadeIndex)
                var count = lists.count(view: source.entityId, pass: cascadeIndex)
                if !movingSources.isEmpty { count.merge(lists.count(view: source.entityId, pass: movingPass)) }
                if culled != nil { count.drawCalls += registry.partCount + registry.clusterParts.count }
                statistics.record(count, view: source.entityId, pass: cascadeIndex)
                let constants = scratch.cache.write(
                    DirectionalShadowViewUniform(
                        viewProjection: cascades[cascadeIndex].viewProjection,
                        tileBounds: Vector4(Float(cascadeIndex) * resolution, 0, Float(cascadeIndex + 1) * resolution, resolution)
                    ),
                    view: source.entityId,
                    pass: cascadeIndex,
                    device: renderDevice.renderDevice
                )
                pass.setVertexBuffer(constants, offset: 0, slot: GlobalBufferIndex.viewUniform)

                let encodingSpan = AdaTrace.startSpan("Render3D.ShadowEncode")
                if let instances = buffers.instances {
                    batches.encode(
                        items: visibleItems,
                        instances: instances,
                        defaults: buffers.defaults,
                        pass: pass,
                        pipelines: &_pipelines.wrappedValue,
                        materials: materialUniforms,
                        identityPalette: skinningUniforms.identityBuffer,
                        device: renderDevice.renderDevice
                    )
                }
                if !movingSources.isEmpty {
                    let movingBuffers = lists.buffers(view: source.entityId, pass: movingPass)
                    if let instances = movingBuffers.instances {
                        batches.encode(
                            items: lists.items(view: source.entityId, pass: movingPass),
                            instances: instances,
                            defaults: movingBuffers.defaults,
                            pass: pass,
                            pipelines: &_pipelines.wrappedValue,
                            materials: materialUniforms,
                            identityPalette: skinningUniforms.identityBuffer,
                            device: renderDevice.renderDevice
                        )
                    }
                }
                if let culled {
                    GPUShadowCull3D.draw(
                        registry: registry,
                        output: culled,
                        view: cascadeIndex,
                        pass: pass,
                        pipelines: &_pipelines.wrappedValue,
                        device: renderDevice.renderDevice
                    )
                }
                encodingSpan.end()
            }
            pass.endRenderPass()
            if let metrics {
                commandBuffer.addCompletedTimingHandler { metrics.record(pass: "shadows", seconds: $0) }
            }
            submitted = commandBuffer
        }

        query.forEach { entity, camera, viewUniform, source in
            if entity == view {
                encodeView(camera, viewUniform, source)
            }
        }

        if let submitted {
            if let metrics { await metrics.commit(submitted) } else { submitted.commit() }
        }
        return []
    }

    private static func cachedPass(for index: Int) -> Int { 200 + 2 * index }

    /// The camera, local-light faces, direct casters and cached layers share a list store.
    /// A smaller atlas no longer visits the retired passes to overwrite their entries.
    private func releaseUnusedCascades(view: Entity.ID, keeping count: Int) {
        let maximum = ShadowSettings3D.maximumCascadeCount
        for index in count ..< maximum {
            lists.discard(view: view, pass: index)
            lists.discard(view: view, pass: index + maximum)
            let first = Self.cachedPass(for: index)
            lists.discard(view: view, pass: first)
            lists.discard(view: view, pass: first + 1)
        }
    }

    private func encodeCachedCascades(
        _ layers: ShadowCasterLayers3D,
        cascades: [ShadowCascade3D],
        view: Entity.ID,
        uniform: GlobalViewUniform,
        visibility: MeshVisibilitySettings3D,
        resolution: Int,
        color: RenderTexture,
        depth: RenderTexture,
        queue: CommandQueue
    ) -> (any CommandBuffer)? {
        let device = renderDevice.renderDevice
        lists.reconcileHistory(sources: layers.staticCasters + layers.movingCasters)
        let tiles = cascades.indices.map { index in
            let projection = cascades[index].viewProjection
            let rect = Rect(x: Float(index * resolution), y: 0, width: Float(resolution), height: Float(resolution))
            let firstList = Self.cachedPass(for: index)
            let key = layers.preparationKey(uniform: uniform, lightProjection: projection, settings: visibility)
            let prepared = scratch.shadowMapCache.preparedDigest(view: view, tile: index, key: key, output: color, light: nil)
            let pair = lists.prepareShadowCacheLayers(
                layers,
                view: view,
                pass: firstList,
                uniform: uniform,
                lightProjection: projection,
                settings: visibility,
                device: device,
                materials: &_materialUniforms.wrappedValue,
                preparedDigest: prepared
            )
            var count = lists.count(view: view, pass: firstList)
            count.merge(lists.count(view: view, pass: firstList + 1))
            statistics.record(count, view: view, pass: index)
            let constants = scratch.cache.write(
                .init(viewProjection: projection, tileBounds: [rect.minX, rect.minY, rect.maxX, rect.maxY]),
                view: view,
                pass: index,
                device: device
            )
            return ShadowMapCache3D.Tile(
                index: index,
                rect: rect,
                projection: projection,
                light: nil,
                staticDigest: pair.digest,
                preparationKey: key,
                hasMovingCasters: pair.hasMoving,
                firstList: firstList,
                constants: constants
            )
        }
        var batches = ShadowBatchEncoder3D(requiresMaterialBuffer: false)
        let identity = skinningUniforms.identityBuffer
        let preparedLists = lists
        let materials = materialUniforms
        let update = scratch.shadowMapCache.encode(
            view: view,
            output: color,
            depth: depth,
            tiles: tiles,
            device: device,
            queue: queue,
            label: "Directional Shadow 3D Pass"
        ) { tile, moving, encoder in
            encodeCachedShadowTile(
                tile,
                isMoving: moving,
                pass: encoder,
                view: view,
                lists: preparedLists,
                batches: &batches,
                pipelines: &_pipelines.wrappedValue,
                materials: materials,
                identity: identity,
                device: device
            )
        }
        if PerformanceStallProbe.isEnabled {
            PerformanceStallProbe.mark("StudioShadowCache.directional static=\(update.staticTiles) output=\(update.composedTiles)")
        }
        if let metrics { update.command?.addCompletedTimingHandler { metrics.record(pass: "shadows", seconds: $0) } }
        return update.command
    }

    /// Returns true if cached tiles now refer to a different atlas.
    private func prepareTexturesIfNeeded(count: Int, resolution: Int) -> Bool {
        let size = SizeInt(
            width: resolution * count,
            height: resolution
        )
        let replaceColor = shadow.colorTexture?.size != size
            || shadow.colorTexture?.pixelFormat != DirectionalShadow3DPipeline.mapFormat
        let replaceDepth = shadow.depthTexture?.size != size
        if replaceColor {
            shadow.colorTexture = RenderTexture(
                size: size,
                scaleFactor: 1,
                format: DirectionalShadow3DPipeline.mapFormat,
                debugLabel: "Directional Shadow 3D Map",
                samplerDescription: SamplerDescriptor(
                    minFilter: .nearest,
                    magFilter: .nearest,
                    mipFilter: .notMipmapped
                )
            )
        }
        if replaceDepth {
            shadow.depthTexture = RenderTexture(
                size: size,
                scaleFactor: 1,
                format: .depth_32f_stencil8,
                debugLabel: "Directional Shadow 3D Depth"
            )
        }
        return replaceColor || replaceDepth
    }
}
