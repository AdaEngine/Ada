//
//  Main3DRenderNode.swift
//  AdaEngine
//
//  Created by Codex on 07/06/26.
//

import AdaAssets
import AdaECS
@_spi(Internal) import AdaRender
import AdaUtils
import Math

/// This render node is responsible for rendering opaque 3D meshes.
public struct Main3DRenderNode: RenderNode {
    /// Input slots of render node.
    public enum InputNode {
        public static let view: RenderSlot.Label = "view"
    }

    @Query<
        Entity,
        Camera,
        RenderViewTarget,
        GlobalViewUniform,
        ExtractedCameraSource
    >
    private var query

    @ResMut<VisibleMesh3DLists> private var lists
    @ResMut<GPUVisibility3DState> private var gpuVisibility
    @ResMut<Active3DInstanceBuffers> private var activeInstances
    @ResMut<PBR3DUniforms> private var materials
    @Res<Render3DVisibilityStatistics> private var statistics
    @ResMut<Meshlet3DState> private var meshlets
    @Res<Render3DMeshletStatistics> private var meshletStatistics
    @ResMut<MeshletMap3DResources> private var meshletMap
    @ResMut<Wireframe3DResources> private var wireframe
    @Res<ExtractedCameraRenderViewTargets> private var cameraTargets

    @Res<ExtractedLighting3D>
    private var lighting

    @Res<ExtractedEnvironment3D> private var environments
    @ResMut<IBL3DScratch> private var ibl
    @ResMut<SurfaceLighting3DViews> private var surfaceLighting
    @ResMut<SkyVisibility3DViews> private var sky

    @ResMut<LocalLighting3DGPUScratch> private var localUniforms

    @ResMut<LightTiles3DScratch> private var lightTiles

    @ResMut<Lighting3DGPUScratch>
    private var lightingScratch

    @ResMut<View3DGPUScratch> private var viewUniforms

    @Res<RenderDeviceHandler>
    private var renderDevice

    @Res<Render3DPerformanceMetrics?> private var metrics

    private let pathTracingOverlaysOnly: Bool

    public init() { pathTracingOverlaysOnly = false }
    init(pathTracingOverlaysOnly: Bool) { self.pathTracingOverlaysOnly = pathTracingOverlaysOnly }

    public let inputResources: [RenderSlot] = [
        RenderSlot(name: InputNode.view, kind: .entity)
    ]

    public func update(from world: World) {
        _metrics.update(from: world)
        query.update(from: world)
        _lighting.update(from: world)
        _lists.update(from: world)
        _gpuVisibility.update(from: world)
        _activeInstances.update(from: world)
        _materials.update(from: world)
        _statistics.update(from: world)
        _meshlets.update(from: world)
        _meshletStatistics.update(from: world)
        _meshletMap.update(from: world)
        _wireframe.update(from: world)
        _cameraTargets.update(from: world)
        _lightingScratch.update(from: world)
        _viewUniforms.update(from: world)
        _localUniforms.update(from: world)
        _lightTiles.update(from: world)
        _environments.update(from: world)
        _ibl.update(from: world)
        _surfaceLighting.update(from: world)
        _sky.update(from: world)
        _renderDevice.update(from: world)
        let activeViews = Array(cameraTargets.activeCameraIDs)
        lightingScratch.cache.retainViews(activeViews)
        viewUniforms.cache.retainViews(activeViews)
        ibl.cache.retainViews(activeViews)
        ibl.probes.retainViews(activeViews)
        surfaceLighting.retain(activeViews)
        lightTiles.retainViews(activeViews)
        lists.retainViews(activeViews)
        gpuVisibility.retainViews(activeViews)
        meshlets.retain(activeViews)
        meshletMap.retainViews(activeViews)
        meshletStatistics.retain(activeViews)
    }

    public func execute(context: inout Context, renderContext: RenderContext) async throws -> [RenderSlotValue] {
        // Keep geometry only while encoding this view. A retained Res snapshot
        // forces extraction to copy the whole array when even one mesh moves.
        guard let view = context.viewEntity,
            let candidates = context.world.getResource(ExtractedMesh3DSources.self) else {
            return []
        }
        // The shadow node updates this resource earlier in the same graph execution. Fetch it here instead of
        // caching it in update(from:) so the sampled texture and its projection matrix always belong to one frame.
        guard let shadow = context.world.getResource(DirectionalShadow3D.self) else {
            return []
        }

        var submitted: CommandBuffer?
        var visibilityCommand: CommandBuffer?
        // Submitted before the main pass when the sky trace is timed on its own.
        var precedingCommands: [any CommandBuffer] = []

        func encodeView(
            _ camera: Camera,
            _ target: RenderViewTarget,
            _ uniform: GlobalViewUniform,
            _ source: ExtractedCameraSource
        ) throws {
            let showsWireframe = environments.environments[source.entityId]?.debugView.showsWireframe == true
            let tracingRequested = environments.environments[source.entityId]?.pathTracing.isEnabled == true
                && environments.environments[source.entityId]?.debugView != .meshlets && !showsWireframe
            if pathTracingOverlaysOnly && !tracingRequested {
                return
            }
            let uniformPass = pathTracingOverlaysOnly ? 1 : 0
            let localPass = pathTracingOverlaysOnly ? 1000 : 0

            guard
                target.rendering3DUsesEnvironmentTargets,
                let sceneColor = target.sceneColor3DTexture,
                let normalRoughness = target.normalRoughness3DTexture,
                let viewPositionMetallic = target.viewPositionMetallic3DTexture,
                let indirect = target.indirectLighting3DTexture
            else {
                return
            }

            var visibleItems = prepareVisibleItems(candidates, view: source.entityId, uniform: uniform)
            if tracingRequested {
                visibleItems.removeAll { item in
                    let overlay = PathTracing3DScene.isRasterOverlay(item.material, castsShadows: item.castShadows)
                    return pathTracingOverlaysOnly ? !overlay : overlay
                }
            }
            if pathTracingOverlaysOnly && visibleItems.isEmpty {
                return
            }
            _activeInstances.wrappedValue = lists.buffers(view: source.entityId, pass: -1)
            if !pathTracingOverlaysOnly { statistics.record(lists.count(view: source.entityId, pass: -1), view: source.entityId, pass: -1) }

            let drawUniform = temporalViewUniform(uniform, target: target)
            if !pathTracingOverlaysOnly && !tracingRequested && environments.environments[source.entityId]?.meshVisibility.gpuOcclusion == true
                && environments.environments[source.entityId]?.debugView != .meshlets && !showsWireframe {
                visibilityCommand = gpuVisibility.encode(
                    view: source.entityId,
                    size: sceneColor.size,
                    projection: drawUniform.viewProjectionMatrix,
                    items: &visibleItems,
                    candidates: lists.gpuCandidates(view: source.entityId, pass: -1),
                    buffers: &_activeInstances.wrappedValue,
                    device: renderDevice.renderDevice,
                    queue: renderContext.commandQueue,
                    materials: _materials.wrappedValue,
                    identityPalette: context.world.getResource(Skinning3DUniforms.self)?.identityBuffer,
                    metrics: metrics
                )
            } else if !pathTracingOverlaysOnly {
                gpuVisibility.clearOutput(for: source.entityId)
            }
            var directionalLight =
                lighting.directionalLight
                ?? ExtractedDirectionalLight3D(
                    directionToLight: Vector3(0.35, 0.7, 0.45).normalized,
                    radiance: .one,
                    intensity: lighting.hasAuthoredLights ? 0 : 3.2
                )
            if let atmosphere = environments.environments[source.entityId]?.atmosphere, atmosphere.changesImage, atmosphere.tintsSunLight,
                lighting.directionalLight != nil, environments.environments[source.entityId]?.debugView.replacesFinalImage != true {
                // The air between the camera and the sun dims and reddens the light; opt-in so existing light setups keep their look.
                directionalLight.radiance *= Atmosphere3DMath.sunTransmittance(
                    atmosphere: atmosphere.sanitized, altitude: uniform.viewMatrix.inverse.origin.y, sunDirection: directionalLight.directionToLight
                )
            }
            let viewDirectionToLight = (uniform.viewMatrix * Vector4(directionalLight.directionToLight, 0)).xyz.normalized
            let shadowsEnabled = shadow.isEnabled && directionalLight.castsShadows && shadow.colorTexture != nil
            let lightConstants = lightingScratch.cache.write(
                DirectionalLight3DUniform(
                    directionIntensity: Vector4(viewDirectionToLight, directionalLight.intensity),
                    radianceAmbient: Vector4(directionalLight.radiance, 0.035),
                    shadowViewProjection: shadow.viewProjection,
                    shadowParameters: Vector4(
                        shadowsEnabled ? 1 : 0,
                        max(0, directionalLight.shadowBias),
                        max(0, directionalLight.shadowSlopeBias),
                        1 / Float(shadow.colorTexture?.size.height ?? DirectionalShadow3D.resolution)
                    ),
                    shadowViewProjection1: shadow.viewProjection1,
                    shadowViewProjection2: shadow.viewProjection2,
                    cascadeSplits: shadow.cascadeSplits,
                    shadowAtlas: Vector4(
                        1 / Float(shadow.colorTexture?.size.width ?? 1024),
                        1 / Float(shadow.colorTexture?.size.height ?? 1024),
                        shadow.blendFraction,
                        environments.environments[source.entityId]?.debugView.mainPassMode ?? 0
                    ),
                    shadowViewProjection3: shadow.viewProjection3,
                    cascadeStarts: shadow.cascadeStarts
                ),
                view: source.entityId,
                pass: uniformPass,
                device: renderDevice.renderDevice
            )

            let localShadows = context.world.getResource(LocalShadow3DViews.self)?.entries[source.entityId]
            let localConstants = localUniforms.write(view: source.entityId, pass: localPass, count: 135, device: renderDevice.renderDevice) {
                packLocalLighting(_lighting.wrappedValue, view: uniform.viewMatrix, shadows: localShadows, into: &$0)
            }
            let localMatrices = localUniforms.write(view: source.entityId, pass: localPass + 1, count: 97, device: renderDevice.renderDevice) {
                packLocalShadowMatrices(localShadows, into: &$0)
            }
            let localTexture = localShadows?.color ?? Texture2D.whiteTexture

            // Tiles let the main pass skip local lights that cannot reach a pixel. Foveated rendering maps pixels
            // through a rate map the CPU bounds do not model, so it keeps the flat loop.
            let localLights = localShadows?.lights ?? []
            let tileLayout = LightTiles3DMath.layout(width: sceneColor.size.width, height: sceneColor.size.height)
            let tilesActive = (environments.environments[source.entityId]?.tiledLocalLights ?? true) && camera.rasterizationRateMap == nil
            let tileMasks = tilesActive
                ? LightTiles3DMath.masks(
                    spheres: localLights.map { ((uniform.viewMatrix * Vector4($0.position, 1)).xyz, $0.range) },
                    projection: drawUniform.projectionMatrix,
                    viewport: camera.viewport.rect,
                    layout: tileLayout
                )
                : []
            let tileConstants = localUniforms.write(view: source.entityId, pass: localPass + 2, count: 6, device: renderDevice.renderDevice) {
                $0[0] = drawUniform.projectionMatrix.x
                $0[1] = drawUniform.projectionMatrix.y
                $0[2] = drawUniform.projectionMatrix.z
                $0[3] = drawUniform.projectionMatrix.w
                $0[4] = [camera.viewport.rect.origin.x, camera.viewport.rect.origin.y, camera.viewport.rect.size.width, camera.viewport.rect.size.height]
                $0[5] = [Float(tileLayout.tileSize), Float(tileLayout.columns), Float(tileLayout.rows), tilesActive ? 1 : 0]
            }
            let tileMaskBuffer = lightTiles.write(view: source.entityId, masks: tileMasks, device: renderDevice.renderDevice)

            var commandBuffer = renderContext.commandQueue.makeCommandBuffer()
            if !pathTracingOverlaysOnly && !tracingRequested {
                var meshletSettings = environments.environments[source.entityId]?.meshVisibility ?? .init()
                if showsWireframe { meshletSettings.meshlets = .cpuReference; meshletSettings.gpuOcclusion = false }
                let meshletStall = PerformanceStallProbe.begin()
                defer { PerformanceStallProbe.end("Main3D.Meshlets", since: meshletStall, count: visibleItems.count) }
                let count = meshlets.prepare(
                    items: &visibleItems,
                    view: source.entityId,
                    projection: drawUniform.viewProjectionMatrix,
                    settings: meshletSettings,
                    command: commandBuffer,
                    device: renderDevice.renderDevice,
                    map: environments.environments[source.entityId]?.debugView == .meshlets,
                    viewport: target.outputTexture?.size ?? sceneColor.size,
                    lodProjection: uniform.viewProjectionMatrix,
                    requiresMotionGuides: target.temporalUpscalingActive
                )
                meshletStatistics.record(count, view: source.entityId)
            }
            commandBuffer.label = "Main 3d Render Pass"

            let environmentSettings = environments.environments[source.entityId] ?? Environment3D()
            let distanceField = DistanceField3DUniform(settings: environmentSettings.distanceField)
            let distanceFieldConstants = surfaceLighting.distanceFields.write(
                distanceField,
                view: source.entityId,
                pass: uniformPass,
                device: renderDevice.renderDevice
            )
            let contact = environmentSettings.contactShadows.sanitized
            let contactEnabled = !pathTracingOverlaysOnly && contact.isEnabled && camera.rasterizationRateMap == nil
                && environmentSettings.debugView == .none
            var contactTexture: Texture2D = .whiteTexture
            if contactEnabled {
                let depth = surfaceLighting.target(view: source.entityId, size: sceneColor.size, scale: sceneColor.scaleFactor)
                contactTexture = depth.color
                let contactStall = PerformanceStallProbe.begin()
                defer { PerformanceStallProbe.end("Main3D.ContactPrepass", since: contactStall) }
                let encoder = commandBuffer.beginRenderPass(.init(
                    label: "Contact depth prepass",
                    colorAttachments: [
                        .init(texture: depth.color, operation: .init(loadAction: .clear, storeAction: .store), clearColor: .white)
                    ],
                    depthStencilAttachment: .init(
                    texture: depth.depth,
                    depthOperation: .init(loadAction: .clear, storeAction: .dontCare),
                    stencilOperation: .init(loadAction: .clear, storeAction: .dontCare)
                )
                ))
                let constants = surfaceLighting.depthUniforms.write(
                    DirectionalShadowViewUniform(
                            viewProjection: drawUniform.viewProjectionMatrix,
                            tileBounds: [0, 0, Float(sceneColor.size.width), Float(sceneColor.size.height)]
                        ),
                    view: source.entityId,
                    device: renderDevice.renderDevice
                )
                encoder.setVertexBuffer(constants, offset: 0, slot: GlobalBufferIndex.viewUniform)
                let active = context.world.getRefResource(ActiveContactDepth3DPass.self)
                active.wrappedValue.isEnabled = true
                do {
                    defer { active.wrappedValue.isEnabled = false }
                    let casters = visibleItems.filter { $0.castShadows && ($0.material as? PBRMaterial)?.effectiveAlphaMode != .blend }
                    try RenderItems<Opaque3DRenderItem>(items: casters).render(with: encoder, world: context.world, view: view)
                }
                encoder.endRenderPass()
            } else if !pathTracingOverlaysOnly {
                surfaceLighting.textures.removeValue(forKey: source.entityId)
            }
            // The visibility of the sky is traced from its own depth before the surfaces are shaded.
            var skyTraced = false
            if !pathTracingOverlaysOnly && !tracingRequested && !showsWireframe && environmentSettings.debugView != .meshlets
                && camera.rasterizationRateMap == nil {
                let skyView = SkyVisibility3DViews.View(
                    camera: source.entityId,
                    entity: view,
                    size: sceneColor.size,
                    viewport: camera.viewport.rect,
                    uniform: uniform,
                    drawUniform: drawUniform,
                    sun: directionalLight.intensity > 0 ? directionalLight.directionToLight : nil,
                    // In the order of the additional lights that the surfaces are drawn with.
                    additional: lighting.directionalLights.dropFirst().prefix(3).map { $0.intensity > 0 ? $0.directionToLight : nil },
                    probeEvaluation: Self.probeEvaluation(for: environmentSettings.globalIlluminationDebugView)
                )
                skyTraced = try sky.encode(
                    view: skyView,
                    items: visibleItems,
                    world: context.world,
                    queue: renderContext.commandQueue,
                    metrics: metrics,
                    command: &commandBuffer,
                    preceding: &precedingCommands,
                    device: renderDevice.renderDevice
                )
            }
            let shadowSettings = environmentSettings.shadows
            let surfaceConstants = surfaceLighting.uniforms.write(
                SurfaceLighting3DUniform(
                    projection: drawUniform.projectionMatrix,
                    inverseProjection: drawUniform.projectionMatrix.inverse,
                    contact: [contactEnabled ? 1 : 0, contact.rayLength, contact.thickness, contact.bias],
                    quality: [Float(contact.steps), contact.maxDistance, directionalLight.castsShadows ? 1 : 0, 0],
                    shadowFilter: [
                        shadowSettings.filter == .pcss ? 1 : 0,
                        Math.tanf(finiteRenderValue(shadowSettings.lightAngularRadius, fallback: 0.27, range: 0...10) * .pi / 180),
                        finiteRenderValue(shadowSettings.maximumPenumbraTexels, fallback: 16, range: 1...32),
                        finiteRenderValue(shadowSettings.blockerSearchTexels, fallback: 8, range: 1...32)
                    ]
                ),
                view: source.entityId,
                pass: uniformPass,
                device: renderDevice.renderDevice
            )

            let depthAttachment = target.depthTexture.map {
                DepthStencilAttachmentDescriptor(
                    texture: $0,
                    depthOperation: OperationDescriptor(loadAction: pathTracingOverlaysOnly ? .load : .clear, storeAction: .store),
                    stencilOperation: target.temporalUpscalingActive ? nil : OperationDescriptor(loadAction: pathTracingOverlaysOnly ? .load : .clear, storeAction: .store)
                )
            }

            var descriptor = RenderPassDescriptor(
                label: "Main 3d Render Pass",
                colorAttachments: [
                    .init(
                        texture: sceneColor,
                        operation: OperationDescriptor(loadAction: pathTracingOverlaysOnly ? .load : .clear, storeAction: .store),
                        // The environment pass supplies the sky. Preserve transparent coverage here so
                        // world-space particles over empty GBuffer pixels can composite over that sky.
                        clearColor: Color(red: 0, green: 0, blue: 0, alpha: 0)
                    ),
                    .init(
                        texture: normalRoughness,
                        operation: OperationDescriptor(loadAction: pathTracingOverlaysOnly ? .load : .clear, storeAction: .store),
                        clearColor: .black
                    ),
                    .init(
                        texture: viewPositionMetallic,
                        operation: OperationDescriptor(loadAction: pathTracingOverlaysOnly ? .load : .clear, storeAction: .store),
                        clearColor: .black
                    ),
                    .init(texture: indirect, operation: OperationDescriptor(loadAction: pathTracingOverlaysOnly ? .load : .clear, storeAction: .store), clearColor: .black),
                ],
                depthStencilAttachment: depthAttachment
            )
            if let response = target.reflectionResponse3DTexture {
                descriptor.colorAttachments.append(.init(texture: response, operation: .init(loadAction: pathTracingOverlaysOnly ? .load : .clear, storeAction: .store), clearColor: .black))
            }
            if let surface = target.diffuseSurface3DTexture {
                descriptor.colorAttachments.append(.init(texture: surface, operation: .init(loadAction: pathTracingOverlaysOnly ? .load : .clear, storeAction: .store), clearColor: .black))
            }
            // Late path-tracing overlays load the already resolved logical targets.
            let geometryRateMap = pathTracingOverlaysOnly ? nil : camera.rasterizationRateMap
            let foveatedPass = try geometryRateMap.map {
                try commandBuffer.beginFoveatedRenderPass(descriptor, rateMap: $0)
            }
            let renderPass = foveatedPass?.encoder ?? commandBuffer.beginRenderPass(descriptor)

            // Stable in-flight buffer identities keep material bind groups reusable
            // across frames; inline bytes allocate a new WebGPU buffer every pass.
            let viewConstants = viewUniforms.cache.write(drawUniform, view: source.entityId, pass: uniformPass, device: renderDevice.renderDevice)
            renderPass.setVertexBuffer(viewConstants, offset: 0, slot: GlobalBufferIndex.viewUniform)
            renderPass.setVertexBuffer(lightConstants, offset: 0, slot: 1)
            renderPass.setFragmentBuffer(lightConstants, offset: 0, slot: 1)
            renderPass.setFragmentBuffer(localConstants, offset: 0, slot: 25)
            renderPass.setFragmentBuffer(localMatrices, offset: 0, slot: 28)
            renderPass.setFragmentBuffer(tileConstants, offset: 0, slot: 27)
            renderPass.setFragmentBuffer(tileMaskBuffer, offset: 0, slot: 29)
            renderPass.setFragmentBuffer(surfaceConstants, offset: 0, slot: 23)
            renderPass.setFragmentBuffer(distanceFieldConstants, offset: 0, slot: 30)
            renderPass.setResourceSet(.init(bindings: [
                .init(binding: 41, shaderStages: .fragment, resource: .texture(contactTexture)),
                .init(
                    binding: 49,
                    shaderStages: .fragment,
                    resource: .texture(environmentSettings.distanceField?.asset.asset?.texture ?? Texture2D.whiteTexture)
                )
            ]), index: 0)
            renderPass.setResourceSet(
                RenderResourceSet(bindings: [
                    .init(binding: 26, shaderStages: .fragment, resource: .texture(localTexture))
                ]),
                index: 0
            )
            let shadowTexture = shadow.colorTexture ?? Texture2D.whiteTexture
            renderPass.setResourceSet(
                RenderResourceSet(
                    bindings: [
                        .init(binding: 10, shaderStages: .fragment, resource: .texture(shadowTexture)),
                        .init(binding: 11, shaderStages: .fragment, resource: .sampler(localShadows?.color?.sampler ?? shadowTexture.sampler)),
                    ]
                ),
                index: 0
            )
            let usesEnvironmentMap = bindEnvironment(
                view: source.entityId,
                uniform: uniform,
                world: context.world,
                environmentSettings: environmentSettings,
                uniformPass: uniformPass,
                renderPass: renderPass
            )
            renderPass.setViewport(camera.viewport.rect)
            meshletMap.isEnabled = environments.environments[source.entityId]?.debugView == .meshlets && !pathTracingOverlaysOnly
            meshletMap.configureLOD(
                projection: uniform.viewProjectionMatrix,
                viewport: target.outputTexture?.size ?? sceneColor.size,
                pixelError: environments.environments[source.entityId]?.meshVisibility.meshletLODPixelError ?? 0,
                requiresMotionGuides: target.temporalUpscalingActive,
                motionLODIDs: meshlets.preparedMotionLODIDs,
                view: source.entityId
            )
            defer { meshletMap.isEnabled = false }
            wireframe.isEnabled = showsWireframe && !pathTracingOverlaysOnly
            defer { wireframe.isEnabled = false; wireframe.drawingEdges = false }

            let skyPass = context.world.getRefResource(ActiveSkyVisibility3DPass.self)
            let probes = skyTraced ? sky.latestProbes(view: source.entityId) : nil
            skyPass.wrappedValue.isEnabled = probes != nil
            defer { skyPass.wrappedValue.isEnabled = false }
            if let probes {
                sky.viewsUsingResolvedLight.insert(source.entityId)
                bindGlobalIllumination(probes: probes, view: source.entityId, renderPass: renderPass)
            }

            activeInstances.supportsDirectPCF = Flat3DPipeline.supportsDirectPCF(
                filter: shadowSettings.filter,
                contact: contactEnabled,
                distanceField: distanceField.trace.w > 0.5,
                localShadowSlots: localShadows?.allocator.slots.isEmpty == false,
                environmentMap: usesEnvironmentMap
            )
            defer { activeInstances.supportsDirectPCF = false }

            let drawStall = PerformanceStallProbe.begin()
            defer { PerformanceStallProbe.end("Main3D.EncodeDraws", since: drawStall, count: visibleItems.count) }
            if !visibleItems.isEmpty {
                let ordered = Self.forwardDrawOrder(visibleItems, viewMatrix: uniform.viewMatrix)
                if !meshletMap.isEnabled, !wireframe.isEnabled,
                   let geometry = ordered.first?.drawPass as? any Flat3DGeometryPass,
                   ordered.allSatisfy({ ($0.drawPass as? any Flat3DGeometryPass) === geometry }) {
                    try geometry.renderGeometry(with: renderPass, world: context.world, view: view, items: ordered)
                } else {
                    try RenderItems<Opaque3DRenderItem>(items: ordered).render(with: renderPass, world: context.world, view: view)
                }
            }

            if meshletMap.isEnabled { meshlets.recordMapCut(meshletMap.acceptedCut(for: source.entityId), view: source.entityId) }
            renderPass.endRenderPass()
            try foveatedPass?.resolve()
            if let metrics {
                let passName = pathTracingOverlaysOnly ? "pathTracingOverlays" : "geometry"
                commandBuffer.addCompletedTimingHandler { metrics.record(pass: passName, seconds: $0) }
            }
            submitted = commandBuffer
        }

        try query.forEach { entity, camera, target, uniform, source in
            if entity == view {
                try encodeView(camera, target, uniform, source)
            }
        }

        if let visibilityCommand {
            if let metrics { await metrics.commit(visibilityCommand) } else { visibilityCommand.commit() }
        }
        for command in precedingCommands {
            if let metrics { await metrics.commit(command) } else { command.commit() }
        }
        if let submitted {
            if let metrics { await metrics.commit(submitted) } else { submitted.commit() }
        }
        return []
    }

    private func prepareVisibleItems(
        _ candidates: ExtractedMesh3DSources,
        view: Entity.ID,
        uniform: GlobalViewUniform
    ) -> [Opaque3DRenderItem] {
        let prepareStall = PerformanceStallProbe.begin()
        if !pathTracingOverlaysOnly {
            lists.prepareMain(
                sources: candidates,
                view: view,
                viewMatrix: uniform.viewMatrix,
                projection: uniform.projectionMatrix,
                cullingProjection: uniform.viewProjectionMatrix,
                settings: environments.environments[view]?.meshVisibility ?? MeshVisibilitySettings3D(),
                device: renderDevice.renderDevice,
                materials: &_materials.wrappedValue
            )
        }
        let visibleItems = lists.items(view: view, pass: -1)
        PerformanceStallProbe.end("Main3D.PrepareVisible", since: prepareStall, count: visibleItems.count)
        return visibleItems
    }

    /// Binds the visibility of the directional lights (the sun in alpha), the prepass normals that its upsampling
    /// weighs texels by, and the screen probe light resolved at every pixel that carries the sky and the bounced light.
    /// Bind the specular environment and irradiance probes for this view.
    /// Returns whether an environment map participates in forward shading.
    private func bindEnvironment(
        view: Entity.ID,
        uniform: GlobalViewUniform,
        world: World,
        environmentSettings: Environment3D,
        uniformPass: Int,
        renderPass: RenderCommandEncoder
    ) -> Bool {
        let settings = environments.environments[view]?.imageBasedLighting
        let environment = settings?.asset.asset
        let probe = environments.environments[view]?.localEnvironmentProbe
        let probeActive = probe?.isValid == true
        let iblConstants = ibl.cache.write(
            IBL3DUniform(
                inverseView: uniform.viewMatrix.inverse,
                parameters: Vector4(environment == nil ? 0 : 1, max(0, settings?.intensity ?? 1), Float(environment?.specularLevels ?? 2), settings?.rotation ?? 0),
                probePosition: Vector4(probe?.capturePosition ?? .zero, probeActive ? 1 : 0),
                probeMinimum: Vector4(probe?.minimum ?? .zero, 0),
                probeMaximum: Vector4(probe?.maximum ?? .zero, 0)
            ),
            view: view,
            pass: uniformPass,
            device: renderDevice.renderDevice
        )
        let diffuse = environment?.irradiance ?? Texture2D.whiteTexture
        let specular = environment?.specular ?? Texture2D.whiteTexture
        let lut = environment?.brdf ?? Texture2D.whiteTexture
        renderPass.setResourceSet(
            RenderResourceSet(bindings: [
                .init(binding: 18, shaderStages: .fragment, resource: .texture(diffuse)),
                .init(binding: 19, shaderStages: .fragment, resource: .texture(specular)),
                .init(binding: 20, shaderStages: .fragment, resource: .texture(lut)),
                .init(binding: 3, shaderStages: .fragment, resource: .sampler(diffuse.sampler)),
            ]),
            index: 0
        )
        renderPass.setFragmentBuffer(iblConstants, offset: 0, slot: 22)
        let gridSettings = environmentSettings.irradianceProbes
        let grid = gridSettings?.asset.asset
        let dynamic = world.getResource(DynamicIrradiance3DViews.self)?.entries[view]?.output
        let gridConstants = ibl.probes.write(
            IrradianceGrid3DUniform(
                originIntensity: Vector4(grid?.origin ?? .zero, finiteRenderValue(gridSettings?.intensity ?? 1, fallback: 1, range: 0...16)),
                spacingNormalBias: Vector4(grid?.spacing ?? .one, finiteRenderValue(gridSettings?.normalBias ?? 0.08, fallback: 0.08, range: 0...0.5)),
                countsVisibilityBias: [
                    Float(grid?.counts[0] ?? 2),
                    Float(grid?.counts[1] ?? 2),
                    Float(grid?.counts[2] ?? 2),
                    finiteRenderValue(gridSettings?.visibilityBias ?? 0.04, fallback: 0.04, range: 0...1)
                ],
                quality: [Float(grid?.visibilityResolution ?? 16), grid == nil ? 0 : 1, 3, dynamic == nil ? 0 : 1]
            ),
            view: view,
            pass: uniformPass,
            device: renderDevice.renderDevice
        )
        renderPass.setFragmentBuffer(gridConstants, offset: 0, slot: 45)
        renderPass.setResourceSet(.init(bindings: [
            .init(binding: 43, shaderStages: .fragment, resource: .texture(grid?.coefficients ?? Texture2D.whiteTexture)),
            .init(binding: 44, shaderStages: .fragment, resource: .texture(grid?.visibility ?? Texture2D.whiteTexture)),
            .init(binding: 48, shaderStages: .fragment, resource: .texture(dynamic ?? Texture2D.whiteTexture))
        ]), index: 0)
        return environment != nil
    }

    private func bindGlobalIllumination(probes: ScreenProbeSet3D, view: Entity.ID, renderPass: RenderCommandEncoder) {
        renderPass.setResourceSet(.init(bindings: [
            .init(binding: 63, shaderStages: .fragment, resource: .texture(sky.latestDirectionalVisibility(view: view) ?? Self.unblockedLights)),
            .init(binding: 64, shaderStages: .fragment, resource: .texture(sky.latestNormals(view: view) ?? Self.noSurface)),
            .init(binding: 65, shaderStages: .fragment, resource: .texture(probes.pixels?.light[probes.index] ?? Self.noProbeLight))
        ]), index: 0)
    }

    /// What the probe evaluation pass writes for a debug view, if the view shows the probes.
    private static func probeEvaluation(for view: GlobalIlluminationDebugView3D) -> ScreenProbeEvaluation3D? {
        switch view {
        case .skyVisibility, .indirectLight: .light
        case .screenProbes: .markers
        case .none, .distanceField, .surfaceColor, .surfaceLight: nil
        }
    }

    /// As normals, no surface, so that upsampling falls back to bilinear weights.
    private static var noSurface: Texture2D { .fallback(.black) }

    /// No probe light: zero harmonics, so no sky and no bounced light, until the probes have resolved a frame.
    private static var noProbeLight: Texture2D { .fallback(.clear) }

    /// No directional light is blocked.
    private static var unblockedLights: Texture2D { .whiteTexture }

    /// Keep pipeline specialization independent of material ordering and transparent depth order.
    private static func forwardDrawOrder(_ items: [Opaque3DRenderItem], viewMatrix: Transform3D) -> [Opaque3DRenderItem] {
        let blendFlags = items.map { ($0.material as? PBRMaterial)?.effectiveAlphaMode == .blend }
        guard blendFlags.contains(true) else {
            return groupedByMaterial(items)
        }
        let groups = materialGroups(items)
        let keys: [(isBlend: Bool, depth: Float)] = items.indices.map { index in
            blendFlags[index] ? (true, (viewMatrix * items[index].worldTransform.w).z) : (false, 0)
        }
        return items.indices.sorted { left, right in
            let leftKey = keys[left]
            let rightKey = keys[right]
            if leftKey.isBlend != rightKey.isBlend {
                return !leftKey.isBlend
            }
            if !leftKey.isBlend {
                return groups[left] != groups[right] ? groups[left] < groups[right] : left < right
            }
            return leftKey.depth == rightKey.depth ? left < right : leftKey.depth > rightKey.depth
        }.map { items[$0] }
    }

    /// Orders opaque draws so items sharing a material are consecutive, keeping the first-appearance order of
    /// materials and the original order within each material. Consecutive draws then reuse the material bind
    /// group instead of switching it per draw. Order is deterministic for a given input.
    static func groupedByMaterial(_ items: [Opaque3DRenderItem]) -> [Opaque3DRenderItem] {
        guard items.count > 2 else {
            return items
        }
        return groupedOrder(items) { $0.material }.map { items[$0] }
    }

    /// Indices of `items`, grouped by owner in first-appearance order and stable within each group.
    static func groupedOrder<Item>(_ items: [Item], owner: (Item) -> AnyObject) -> [Int] {
        let keys = firstAppearanceGroups(items, owner: owner)
        return items.indices.sorted { keys[$0] != keys[$1] ? keys[$0] < keys[$1] : $0 < $1 }
    }

    /// The first-appearance index of each item's material.
    static func materialGroups(_ items: [Opaque3DRenderItem]) -> [Int] {
        firstAppearanceGroups(items) { $0.material }
    }

    /// For each item, the index of its owner object in order of first appearance.
    static func firstAppearanceGroups<Item>(_ items: [Item], owner: (Item) -> AnyObject) -> [Int] {
        var groups: [ObjectIdentifier: Int] = [:]
        groups.reserveCapacity(items.count)
        return items.map { item -> Int in
            let id = ObjectIdentifier(owner(item))
            if let group = groups[id] {
                return group
            }
            let group = groups.count
            groups[id] = group
            return group
        }
    }
}
