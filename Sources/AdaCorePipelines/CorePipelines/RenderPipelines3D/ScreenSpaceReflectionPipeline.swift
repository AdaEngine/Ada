//
//  ScreenSpaceReflectionPipeline.swift
//  AdaEngine
//

import AdaAssets
import AdaECS
import AdaRender
import AdaUtils
import Math

/// GPU resources used by the 3D environment composite pass.
public struct ScreenSpaceReflectionPipeline: Resource {
    public let renderPipeline: RenderPipeline
    public let sampler: Sampler
    public let hdrRenderPipeline: RenderPipeline
    #if ADA_OPENXR || os(WASI)
    let rgbaRenderPipeline: RenderPipeline
    #endif
    let nearest: Sampler
    let proceduralRenderPipeline: RenderPipeline?
    let supportsBentNormalLighting: Bool

    public init(device: RenderDevice) {
        self.init(device: device, pathTracingPresentation: false)
    }

    public init(device: RenderDevice, pathTracingPresentation: Bool) {
        supportsBentNormalLighting = !pathTracingPresentation && device.supportsComputePasses && device.supportsLightingSurfaceBuffer
        let shaderName = pathTracingPresentation ? "path_tracing_composite_3d" : "screen_space_reflection"
        let shader = ShaderModule.loadRequiredBuiltinVariant(
            at: "Shaders/\(shaderName).wesl",
            from: .adaModule,
            defines: supportsBentNormalLighting ? ["ADA_CORTAO_BENT_NORMALS"] : []
        )
        var descriptor = RenderPipelineDescriptor(
            vertex: shader.asset.requiredShader(for: .vertex),
            fragment: shader.asset.getShader(for: .fragment),
            debugName: "Screen Space Reflection Composite",
            backfaceCulling: false,
            depthPixelFormat: .none
        )
        descriptor.colorAttachments = [
            RenderPipelineColorAttachmentDescriptor(format: .bgra8, isBlendingEnabled: false),
        ]
        renderPipeline = device.createRenderPipeline(from: descriptor)
        #if ADA_OPENXR || os(WASI)
        descriptor.colorAttachments = [.init(format: .rgba8, isBlendingEnabled: false)]
        descriptor.debugName = "XR RGBA Environment Composite"
        rgbaRenderPipeline = device.createRenderPipeline(from: descriptor)
        #endif
        descriptor.colorAttachments = [.init(format: .rgba_16f)]
        descriptor.debugName = "HDR Environment Composite"
        hdrRenderPipeline = device.createRenderPipeline(from: descriptor)
        #if WASM
        if !pathTracingPresentation {
            let procedural = ShaderModule.loadRequiredBuiltinVariant(
                at: "Shaders/screen_space_reflection.wesl",
                from: .adaModule,
                defines: ["ADA_PROCEDURAL_COMPOSITE"]
            )
            descriptor.vertex = procedural.asset.requiredShader(for: .vertex)
            descriptor.fragment = procedural.asset.getShader(for: .fragment)
            descriptor.colorAttachments = [.init(format: .bgra8, isBlendingEnabled: false)]
            descriptor.debugName = "Procedural Environment Composite"
            proceduralRenderPipeline = device.createRenderPipeline(from: descriptor)
        } else {
            proceduralRenderPipeline = nil
        }
        #else
        proceduralRenderPipeline = nil
        #endif
        nearest = device.createSampler(from: .init(minFilter: .nearest, magFilter: .nearest, mipFilter: .notMipmapped))
        sampler = device.createSampler(
            from: SamplerDescriptor(
                minFilter: .linear,
                magFilter: .linear,
                mipFilter: .linear
            )
        )
    }
}

struct Environment3DUniform: Sendable {
    var projection: Transform3D
    var inverseProjection: Transform3D
    var inverseView: Transform3D
    var zenithColor: Vector4
    var horizonColor: Vector4
    var groundColor: Vector4
    var clearColor: Vector4
    var reflection: Vector4
    var reflectionQuality: Vector4
    var environmentFlags: Vector4
    var starfield: Vector4
    var ibl: Vector4
    var quality: Vector4
    var postProcess: Vector4
    var grading: Vector4
    var vignette: Vector4
    var fogColor: Vector4
    var fogShape: Vector4
    var fogRange: Vector4
    var fogSun: Vector4
    var fogSunColor: Vector4
    var probePosition: Vector4 = .zero
    var probeMinimum: Vector4 = .zero
    var probeMaximum: Vector4 = .zero
    var diffuseGI: Vector4 = .zero
    /// x: atmosphere active, y: aerial-perspective scale, z: sun-disc radiance scale, w: sun-disc angular radius.
    var atmosphere: Vector4 = .zero
    /// xyz: unit vector toward the sun.
    var atmosphereSun: Vector4 = .zero
    /// x: ground radius, y: top radius, z: camera radius, w: aerial-perspective range.
    var atmospherePlanet: Vector4 = .zero
    /// rgb: sun illuminance, w: aerial depth slice count.
    var atmosphereIlluminance: Vector4 = .zero
    /// x: the cloud layer is drawn over the sky.
    var clouds: Vector4 = .zero

    /// The specialized shader assumes the procedural sky and regular SSR
    /// path. Match the exact off values before dropping any optional effect.
    var supportsProceduralComposite: Bool {
        environmentFlags.x == 1 && environmentFlags.y == 0 && environmentFlags.w == 0
            && reflection.x == 1 && ibl.x == 0
            && quality.x == 0 && quality.z == 0 && quality.w == 0
            && postProcess.y == 0 && postProcess.w == 0 && grading.z == 0 && vignette.y == 0
            && fogColor.w == 0 && fogRange.z == 0
            && diffuseGI.x == 0 && diffuseGI.z == 0 && diffuseGI.w == 0
            && atmosphere.x == 0 && clouds.x == 0
    }
}

public struct ScreenSpaceReflectionScratch: Resource, Sendable {
    var cache = FrameUniformCache3D<Environment3DUniform>()
    var uniform = BufferData<Environment3DUniform>(label: "Environment 3D Uniform", elements: [])

    public init() {}
}
