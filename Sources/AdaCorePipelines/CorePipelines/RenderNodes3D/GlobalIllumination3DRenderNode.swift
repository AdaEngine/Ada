import AdaECS
@_spi(Internal) import AdaRender
import AdaUtils
import Math

/// Keeps the scene distance field of every view that runs dynamic global illumination up to date.
public struct GlobalIllumination3DRenderNode: RenderNode {
    public static let name: RenderNodeLabel = "Main3D.GlobalIllumination"

    @Query<Entity, Camera, RenderViewTarget, GlobalViewUniform, ExtractedCameraSource> private var views
    @Res<ExtractedEnvironment3D> private var environments
    @Res<GlobalIlluminationProjectDefault3D> private var projectDefault
    @Res<MeshDistanceFieldRegistry3D> private var registry
    @Res<SceneDistanceField3DViews> private var fields
    @ResMut<SceneDistanceFieldResources3D> private var resources
    @ResMut<SurfaceCacheResources3D> private var cache
    @Res<ExtractedLighting3D> private var lighting
    @ResMut<SkyVisibility3DViews> private var sky
    @Res<Render3DGlobalIlluminationStatistics> private var statistics
    @Res<ExtractedCameraRenderViewTargets> private var cameraTargets
    @Res<RenderDeviceHandler> private var device
    @Res<Render3DPerformanceMetrics?> private var metrics

    public init() {}

    public func update(from world: World) {
        views.update(from: world)
        _environments.update(from: world)
        _projectDefault.update(from: world)
        _registry.update(from: world)
        _fields.update(from: world)
        _resources.update(from: world)
        _cache.update(from: world)
        _lighting.update(from: world)
        _sky.update(from: world)
        _statistics.update(from: world)
        _cameraTargets.update(from: world)
        _device.update(from: world)
        _metrics.update(from: world)
        let requesting = Set(cameraTargets.activeCameraIDs.filter { requestsDynamicLighting($0) })
        var rateMapped: Set<Entity.ID> = []
        views.forEach { _, camera, _, _, source in
            if camera.rasterizationRateMap != nil {
                rateMapped.insert(source.entityId)
            }
        }
        let active = requesting.filter { conditions(for: $0, usesRasterizationRateMap: rateMapped.contains($0)).fallbackReason == nil }
        let hadViews = !fields.activeViews.isEmpty
        fields.retain(active)
        resources.retain(active)
        cache.retain(active)
        sky.retain(active)
        statistics.retain(requesting)
        if active.isEmpty && hadViews {
            // Releases the mesh data; nothing is kept while the method is off.
            _ = registry.resolve([])
        }
    }

    /// A camera without its own environment follows the project default.
    private func environment(of camera: Entity.ID) -> Environment3D {
        environments.environments[camera] ?? Environment3D()
    }

    private func requestsDynamicLighting(_ camera: Entity.ID) -> Bool {
        environment(of: camera).requestsDynamicGlobalIllumination(projectDefault: projectDefault)
    }

    private func conditions(for camera: Entity.ID, usesRasterizationRateMap: Bool) -> GlobalIlluminationConditions3D {
        var conditions = GlobalIlluminationConditions3D()
        conditions.usesPathTracing = environment(of: camera).pathTracing.isEnabled
        conditions.usesRasterizationRateMap = usesRasterizationRateMap
        if conditions.isSupportedPlatform {
            let renderDevice = device.renderDevice
            conditions.filtersFloatTextures = renderDevice.supportsFloat32TextureFiltering
            conditions.supportsComputePasses = resources.composePipeline(device: renderDevice) != nil
                && cache.pipelines(device: renderDevice) != nil
                && sky.tracePipeline(device: renderDevice) != nil
            // A pass that failed to compile would leave the camera without indirect light while it still replaced the others.
            conditions.pipelineFailure = resources.pipelineFailure(device: renderDevice)
                ?? cache.pipelineFailure(device: renderDevice)
                ?? sky.pipelineFailure(device: renderDevice)
        }
        return conditions
    }

    public func execute(context: inout Context, renderContext: RenderContext) async throws -> [RenderSlotValue] {
        guard let view = context.viewEntity, let meshes = context.world.getResource(ExtractedMesh3DSources.self) else {
            return []
        }
        var submitted: CommandBuffer?
        // Every view that runs the method sees the same placements, so that one view cannot release the fields of another.
        var positions: [Vector3] = []
        views.forEach { _, _, _, uniform, source in
            if requestsDynamicLighting(source.entityId) {
                positions.append(uniform.viewMatrix.inverse.origin)
            }
        }
        views.forEach { entity, camera, target, uniform, source in
            guard entity == view, requestsDynamicLighting(source.entityId), let size = target.sceneColor3DTexture?.size else {
                return
            }
            var snapshot = Render3DGlobalIlluminationStatistics.Snapshot()
            snapshot.requested = environment(of: source.entityId).globalIllumination
            let conditions = conditions(for: source.entityId, usesRasterizationRateMap: camera.rasterizationRateMap != nil)
            if let reason = conditions.fallbackReason {
                snapshot.fallbackReason = reason
                statistics.record(snapshot, view: source.entityId)
                return
            }
            let renderDevice = device.renderDevice
            let placements = OccluderPlacement3D.collect(
                from: meshes.meshes,
                around: positions,
                radius: SceneDistanceField3D.placementRadius,
                keeping: registry.collected,
                materials: registry.materials
            )
            let resolution = registry.resolve(placements)
            let position = uniform.viewMatrix.inverse.origin
            // Pipelines compile in the background. Bricks scheduled before they can be written would be lost, and
            // volumes marked cleared without a clear would show uninitialised memory, so nothing is scheduled until then.
            guard resources.pipelinesReady(device: renderDevice), cache.pipelinesReady(device: renderDevice) else {
                snapshot.active = .dynamic
                snapshot.pendingMeshes = resolution.pendingMeshes
                statistics.record(snapshot, view: source.entityId)
                return
            }
            let update = fields.update(view: source.entityId, camera: position, instances: resolution.instances, screenSize: size)
            if update.reallocatesScreenResources {
                sky.remove(view: source.entityId)
            }
            let command = renderContext.commandQueue.makeCommandBuffer()
            command.label = "Dynamic global illumination"
            if resources.encode(
                update.field,
                meshData: .init(resolution.meshData, revision: resolution.meshDataRevision, layout: resolution.meshDataLayout),
                surfaceData: .init(resolution.surfaceData, revision: resolution.surfaceDataRevision, layout: resolution.surfaceDataLayout),
                view: source.entityId,
                command: command,
                device: renderDevice
            ) {
                submitted = command
            }
            if let frame = resources.frames[source.entityId] {
                let authored = lighting.directionalLights.isEmpty ? [lighting.directionalLight].compactMap { $0 } : lighting.directionalLights
                let lights = SurfaceCacheLights3D(directional: authored, local: lighting.localLights, camera: position)
                if let report = cache.encode(
                    composed: update.field, frame: frame, lights: lights, camera: position, view: source.entityId, command: command, device: renderDevice
                ) {
                    if submitted == nil {
                        submitted = command
                    }
                    snapshot.cachedVoxels = report.cachedVoxels
                    snapshot.bounces = report.bounces
                }
                snapshot.contributingLights = lights.directional + lights.local
                snapshot.leftOutLights = lights.leftOut.directional + lights.leftOut.local
                snapshot.leftOutReasons = lights.leftOut.reasons.map { $0.rawValue }.sorted()
                snapshot.sunShadowed = lights.directional
            }
            if submitted != nil, metrics != nil {
                // The composition and the cache; reported together with the trace of the same view, which runs every frame.
                command.addCompletedTimingHandler { [timing = resources.timing, view = source.entityId] in
                    timing.recordComposition(seconds: $0, view: view)
                }
            }
            snapshot.active = .dynamic
            let environment = environment(of: source.entityId)
            if environment.screenSpaceGI.isEnabled {
                snapshot.suppressed.append("screenSpaceGI")
            }
            if environment.irradianceProbes?.dynamic != nil {
                snapshot.suppressed.append("dynamicIrradiance")
            }
            snapshot.representedMeshes = resolution.representedMeshes
            snapshot.pendingMeshes = resolution.pendingMeshes
            snapshot.excludedMeshes = resolution.excludedMeshes
            snapshot.surfacelessMeshes = resolution.surfacelessMeshes
            snapshot.droppedInstances = update.field.droppedInstances
            let cacheBytes = SurfaceCache3D.materialBytesPerView
                + (cache.radiance(view: source.entityId) == nil ? 0 : SurfaceCache3D.radianceBytesPerView)
            let distanceBytes = resources.volumes[source.entityId]?.distanceBytes ?? 0
            snapshot.memoryBytes = distanceBytes + resolution.memoryBytes + SkyVisibility3DViews.bytes(for: size)
                + cacheBytes + resolution.surfaceMemoryBytes
            snapshot.cacheMemoryBytes = cacheBytes
            snapshot.updatedBricks = update.field.bricks.count
            if let grid = ScreenProbeGrid3D(renderSize: size) {
                snapshot.regularProbes = grid.tileCount
                snapshot.extraProbeBudget = grid.extraBudget
                snapshot.probeMemoryBytes = grid.memoryBytes + ScreenProbePixels3D.bytes(size: SkyVisibility3DViews.halfSize(size))
            }
            statistics.record(snapshot, view: source.entityId, probes: sky.latestProbes(view: source.entityId))
        }
        if let submitted {
            if let metrics {
                await metrics.commit(submitted)
            } else {
                submitted.commit()
            }
        }
        return []
    }
}
