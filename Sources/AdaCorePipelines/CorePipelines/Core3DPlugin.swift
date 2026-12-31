//
//  Core3DPlugin.swift
//  AdaEngine
//
//  Created by v.prusakov on 04/21/26.
//

import AdaApp
import AdaAssets
import AdaECS
import AdaRender
import AdaUtils
import Math

/// Plugin for RenderWorld added 3D render capatibilites.
public struct Core3DPlugin: Plugin, DeferredRenderSnapshotPlugin {
    private let includes2D: Bool
    private let pathTracingPresentation: Bool
    private var studioShadowCache = false

    /// Enables depth-tested 2D content in the 3D graph. Requires `Core2DPlugin`.
    public init(includes2D: Bool = false) {
        self.includes2D = includes2D
        self.pathTracingPresentation = false
    }

    /// Uses a presentation shader that consumes already traced surface HDR without another reflection pass.
    public init(includes2D: Bool = false, pathTracingPresentation: Bool) {
        self.includes2D = includes2D
        self.pathTracingPresentation = pathTracingPresentation
    }

    @_spi(AdaEngine)
    public func cachingStudioEditShadows() -> Self {
        var plugin = self
        plugin.studioShadowCache = true
        return plugin
    }

    #if os(Android)
    /// Populate the device's module cache without creating pipelines or touching
    /// the viewport world. Plugin setup still validates and loads every variant.
    @_spi(AdaEngine)
    @concurrent public static func prepareStudioShaders() async throws {
        _ = try ShaderModule.createBuiltinVariant(
            at: Flat3DPipeline.shaderPath, from: .adaModule, defines: Flat3DPipeline.defines(for: Flat3DPipeline.shaderPath)
        )
        for name in [
            "clouds_march", "clouds_layer", "clouds_resolve",
            "clouds_noise_shape", "clouds_noise_detail", "clouds_noise_weather",
            "atmosphere_transmittance", "atmosphere_multiscatter", "atmosphere_skyview", "atmosphere_aerial"
        ] {
            _ = try ShaderModule.createBuiltinVariant(at: "Shaders/\(name)_3d.wesl", from: .adaModule, defines: [])
        }
    }
    #endif

    /// Input slots of render graph.
    public enum InputNode {
        public static let view: RenderSlot.Label = "view"
    }

    public func setup(in app: AppWorlds) {
        GLTFLoaderResolver.shared.setLoader(NativeGLTFLoader())
        OBJLoaderResolver.shared.setLoader(NativeOBJLoader())
        Environment3D.registerComponent()
        GlobalIlluminationOccluder3D.registerComponent()
        // An application may choose its project default before or after adding the plugin.
        if app.getResource(GlobalIlluminationProjectDefault3D.self) == nil {
            app.insertResource(GlobalIlluminationProjectDefault3D())
        }
        AssetsManager.registerAssetType(ImageBasedLighting3D.self)
        AssetsManager.registerAssetType(LightmapSet3D.self)
        AssetsManager.registerAssetType(IrradianceProbeGrid3D.self)
        AssetsManager.registerAssetType(ProbeTransport3D.self)
        AssetsManager.registerAssetType(DistanceField3D.self)

        app.insertResource(DebugDraw3D())
        RenderFrameWork.register(in: app.main) { world in
            (world.getResource(DebugDraw3D.self)?.lineCount ?? 0) > 0
        }

        guard let app = app.getSubworldBuilder(by: .renderWorld) else {
            return
        }

        RenderFrameWork.register(in: app.main) { world in
            guard let clouds = world.getResource(Clouds3DViews.self) else {
                return false
            }
            return clouds.store.retiredCount > 0 || clouds.noise.retiredCount > 0
        }

        let renderDevice = app.getResource(RenderDeviceHandler.self)
            .unwrap(message: "Failed to fetch RenderDevice from world")
            .renderDevice

        if studioShadowCache && renderDevice.supportsStudioShadowCache {
            app.insertResource(StudioShadowCache())
        }

        if GlobalIlluminationConditions3D.isPlatformSupported {
            app
                .insertResource(ActiveGIDepthNormal3DPass())
                .insertResource(RenderPipelines(configurator: GlobalIlluminationDepthNormal3DPipeline()))
        }

        var graph = RenderGraph(label: .main3D)
        let entryNode = graph.addEntryNode(inputs: [
            RenderSlot(name: InputNode.view, kind: .entity),
        ])

        graph.addNode(EmptyNode(), by: .Main3D.beginPass)
        graph.addNode(DirectionalShadow3DRenderNode())
        graph.addNode(LocalShadow3DRenderNode())
        graph.addNode(DynamicIrradiance3DRenderNode())
        graph.addNode(GlobalIllumination3DRenderNode())
        graph.addNode(Main3DRenderNode())
        graph.addNode(PathTracing3DRenderNode())
        graph.addNode(PathTracingOverlays3DRenderNode())
        graph.addNode(Particles3DRenderNode())
        graph.addNode(ScreenSpaceGI3DRenderNode())
        graph.addNode(ScreenSpaceAO3DRenderNode())
        graph.addNode(AutoExposure3DRenderNode())
        graph.addNode(Bloom3DRenderNode())
        graph.addNode(AntiAliasing3DRenderNode(notifiesCompletion: !includes2D))
        graph.addNode(VolumetricFog3DRenderNode())
        graph.addNode(Atmosphere3DRenderNode())
        graph.addNode(Clouds3DRenderNode())
        graph.addNode(ScreenSpaceReflectionRenderNode(notifiesCompletion: !includes2D))
        graph.addNode(Temporal3DRenderNode())
        graph.addNode(DepthOfField3DRenderNode(notifiesCompletion: !includes2D))
        graph.addNode(CameraEffects3DRenderNode(notifiesCompletion: !includes2D))
        graph.addNode(DebugView3DRenderNode(notifiesCompletion: !includes2D))
        graph.addNode(GlobalIlluminationDebug3DRenderNode(notifiesCompletion: !includes2D))
        graph.addNode(DebugDraw3DRenderNode(notifiesCompletion: !includes2D))
        graph.addNode(EmptyNode(), by: .Main3D.endPass)
        graph.addNode(UpscaleNode())

        graph.addSlotEdge(
            fromNode: entryNode,
            outputSlot: InputNode.view,
            toNode: Main3DRenderNode.name,
            inputSlot: Main3DRenderNode.InputNode.view
        )

        graph.addNodeEdge(from: RenderNodeLabel.Main3D.beginPass, to: DirectionalShadow3DRenderNode.name)
        graph.addNodeEdge(from: DirectionalShadow3DRenderNode.name, to: LocalShadow3DRenderNode.name)
        graph.addNodeEdge(from: LocalShadow3DRenderNode.name, to: DynamicIrradiance3DRenderNode.name)
        graph.addNodeEdge(from: DynamicIrradiance3DRenderNode.name, to: GlobalIllumination3DRenderNode.name)
        graph.addNodeEdge(from: GlobalIllumination3DRenderNode.name, to: Main3DRenderNode.name)
        graph.addNodeEdge(from: Main3DRenderNode.name, to: PathTracing3DRenderNode.name)
        graph.addNodeEdge(from: PathTracing3DRenderNode.name, to: PathTracingOverlays3DRenderNode.name)
        graph.addNodeEdge(from: PathTracingOverlays3DRenderNode.name, to: ScreenSpaceGI3DRenderNode.name)
        graph.addNodeEdge(from: PathTracingOverlays3DRenderNode.name, to: Particles3DRenderNode.name)
        graph.addNodeEdge(from: PathTracingOverlays3DRenderNode.name, to: ScreenSpaceAO3DRenderNode.name)
        graph.addNodeEdge(from: PathTracingOverlays3DRenderNode.name, to: VolumetricFog3DRenderNode.name)
        graph.addNodeEdge(from: DirectionalShadow3DRenderNode.name, to: Main3DRenderNode.name)
        graph.addNodeEdge(from: Main3DRenderNode.name, to: ScreenSpaceReflectionRenderNode.name)
        graph.addNodeEdge(from: Main3DRenderNode.name, to: ScreenSpaceAO3DRenderNode.name)
        graph.addNodeEdge(from: Main3DRenderNode.name, to: VolumetricFog3DRenderNode.name)
        graph.addNodeEdge(from: Main3DRenderNode.name, to: Particles3DRenderNode.name)
        graph.addNodeEdge(from: Main3DRenderNode.name, to: ScreenSpaceGI3DRenderNode.name)
        graph.addNodeEdge(from: ScreenSpaceGI3DRenderNode.name, to: Particles3DRenderNode.name)
        graph.addNodeEdge(from: Particles3DRenderNode.name, to: ScreenSpaceAO3DRenderNode.name)
        graph.addNodeEdge(from: Particles3DRenderNode.name, to: VolumetricFog3DRenderNode.name)
        graph.addNodeEdge(from: VolumetricFog3DRenderNode.name, to: ScreenSpaceReflectionRenderNode.name)
        graph.addNodeEdge(from: Main3DRenderNode.name, to: Atmosphere3DRenderNode.name)
        graph.addNodeEdge(from: Particles3DRenderNode.name, to: Atmosphere3DRenderNode.name)
        graph.addNodeEdge(from: Atmosphere3DRenderNode.name, to: Clouds3DRenderNode.name)
        graph.addNodeEdge(from: Clouds3DRenderNode.name, to: ScreenSpaceReflectionRenderNode.name)
        graph.addNodeEdge(from: ScreenSpaceAO3DRenderNode.name, to: AutoExposure3DRenderNode.name)
        graph.addNodeEdge(from: AutoExposure3DRenderNode.name, to: Bloom3DRenderNode.name)
        graph.addNodeEdge(from: Bloom3DRenderNode.name, to: ScreenSpaceReflectionRenderNode.name)
        graph.addNodeEdge(from: ScreenSpaceReflectionRenderNode.name, to: AntiAliasing3DRenderNode.name)
        graph.addNodeEdge(from: AntiAliasing3DRenderNode.name, to: Temporal3DRenderNode.name)
        graph.addNodeEdge(from: Temporal3DRenderNode.name, to: DepthOfField3DRenderNode.name)
        graph.addNodeEdge(from: DepthOfField3DRenderNode.name, to: CameraEffects3DRenderNode.name)
        graph.addNodeEdge(from: CameraEffects3DRenderNode.name, to: DebugView3DRenderNode.name)
        graph.addNodeEdge(from: DebugView3DRenderNode.name, to: GlobalIlluminationDebug3DRenderNode.name)
        graph.addNodeEdge(from: GlobalIlluminationDebug3DRenderNode.name, to: DebugDraw3DRenderNode.name)
        if includes2D {
            app.insertResource(Scene2DPipelines())
            graph.addNode(Scene2DRenderNode())
            graph.addNodeEdge(from: DebugDraw3DRenderNode.name, to: Scene2DRenderNode.name)
            graph.addNodeEdge(from: Scene2DRenderNode.name, to: RenderNodeLabel.Main3D.endPass)
        } else {
            graph.addNodeEdge(from: DebugDraw3DRenderNode.name, to: RenderNodeLabel.Main3D.endPass)
        }
        graph.addNodeEdge(from: RenderNodeLabel.Main3D.endPass, to: UpscaleNode.name)

        app
            .insertResource(Render3DTemporalStatistics())
            .insertResource(Temporal3DViews())
            .insertResource(TemporalReconstructionStatuses())
            .insertResource(Temporal3DPipelines(device: renderDevice))
            .insertResource(ActiveMotion3DPass())
            .insertResource(RenderPipelines(configurator: Motion3DPipeline()))
            .insertResource(ExtractedEnvironment3D())
            .insertResource(GlobalIlluminationProjectDefault3D())
            .insertResource(Render3DGlobalIlluminationStatistics())
            .insertResource(SceneDistanceField3DViews())
            .insertResource(MeshDistanceFieldRegistry3D(cache: MeshDistanceFieldCache(directory: MeshDistanceFieldRegistry3D.defaultCacheDirectory)))
            .insertResource(SceneDistanceFieldResources3D())
            .insertResource(SurfaceCacheResources3D())
            .insertResource(SkyVisibility3DViews())
            .insertResource(ActiveSkyVisibility3DPass())
            .insertResource(ColorCorrection3DViews())
            .insertResource(ExtractedParticles3D())
            .insertResource(Particles3DResources())
            .insertResource(ExtractedLighting3D())
            .insertResource(LocalShadow3DViews())
            .insertResource(Render3DLightStatistics())
            .insertResource(LocalShadow3DScratch())
            .insertResource(LocalShadow3DClear(device: renderDevice))
            .insertResource(LocalLighting3DGPUScratch())
            .insertResource(LightTiles3DScratch())
            .insertResource(RenderPipelines(configurator: LocalShadow3DPipeline()))
            .insertResource(ExtractedMesh3DSources())
            .insertResource(VisibleMesh3DLists())
            .insertResource(ShadowCasterRegistry3D())
            .insertResource(GPUVisibility3DState())
            .insertResource(Meshlet3DState())
            .insertResource(MeshletMap3DResources())
            .insertResource(Render3DMeshletStatistics())
            .insertResource(Active3DInstanceBuffers())
            .insertResource(Render3DVisibilityStatistics())
            .insertResource(Lighting3DGPUScratch())
            .insertResource(View3DGPUScratch())
            .insertResource(IBL3DScratch())
            .insertResource(Skinning3DUniforms())
            .insertResource(DirectionalShadow3D())
            .insertResource(DirectionalShadow3DScratch())
            .insertResource(RenderPipelines(configurator: DirectionalShadow3DPipeline()))
            .insertResource(ScreenSpaceReflectionPipeline(device: renderDevice, pathTracingPresentation: pathTracingPresentation))
            .insertResource(ScreenSpaceReflectionScratch())
            .insertResource(ScreenQuality3DPipelines(device: renderDevice))
            .insertResource(ScreenQuality3DScratch())
            .insertResource(DebugView3DPipelines(device: renderDevice))
            .insertResource(GlobalIlluminationDebug3DPipelines())
            .insertResource(Wireframe3DResources())
            .insertResource(Bloom3DViews(device: renderDevice))
            .insertResource(AutoExposure3DViews(device: renderDevice))
            .insertResource(DepthOfField3DViews(device: renderDevice))
            .insertResource(CameraEffects3DViews(device: renderDevice))
            .insertResource(VolumetricFog3DViews(device: renderDevice))
            .insertResource(Atmosphere3DViews(device: renderDevice))
            .insertResource(Clouds3DViews(device: renderDevice))
            .insertResource(ScreenSpaceGI3DViews())
            .insertResource(PathTracing3DViews())
            .insertResource(Render3DPathTracingStatistics())
            .insertResource(DynamicIrradiance3DViews())
            .insertResource(Render3DDynamicGIStatistics())
            .insertResource(SurfaceLighting3DViews())
            .insertResource(ActiveContactDepth3DPass())
            .insertResource(RenderPipelines(configurator: ContactDepth3DPipeline()))
            .insertResource(ExtractedDebugLines3D())
            .insertResource(DebugDraw3DResources())
            .addSystem(ExtractDebugDraw3DSystem.self, on: .extract)
            .addSystem(ExtractEnvironment3DSystem.self, on: .extract)
            .addSystem(ExtractGlobalIlluminationProjectDefault3DSystem.self, on: .extract)
            .addSystem(PrepareEnvironment3DTexturesSystem.self, on: .prepare)
            .addSystem(PrepareTemporal3DSystem.self, on: .prepare)
            .getRefResource(RenderGraph.self)
            .wrappedValue
            .addSubgraph(graph, name: .main3D)
    }
}

public extension RenderGraph.Label {
    /// Render graph name.
    static let main3D: RenderGraph.Label = .camera3D
}

public extension RenderNodeLabel {
    enum Main3D {
        public static let beginPass: RenderNodeLabel = "Main3D.BeginPass"
        public static let endPass: RenderNodeLabel = "Main3D.EndPass"
    }
}

public extension RenderNodeLabel {
    static let screenSpaceReflection: RenderNodeLabel = "Main3D.ScreenSpaceReflection"
}
