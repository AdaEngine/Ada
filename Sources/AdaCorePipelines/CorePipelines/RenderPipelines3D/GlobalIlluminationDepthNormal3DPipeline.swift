import AdaAssets
import AdaECS
import AdaRender

/// Marks the draws of the half-resolution prepass of dynamic global illumination, which writes depth and normals.
public struct ActiveGIDepthNormal3DPass: Resource {
    public var isEnabled = false
    public init() {}
}

/// The half-resolution prepass of dynamic global illumination: the depth of the contact shadow prepass and, in a second
/// target, the interpolated world normal of the surface, so that the screen probes do not rebuild normals from depth.
///
/// Reuses the vertex layout, skinning, morphing and alpha test of the directional shadow shader.
public struct GlobalIlluminationDepthNormal3DPipeline: RenderPipelineConfigurator {
    public typealias Configuration = Shadow3DConfiguration

    /// The pixel format of the normal target.
    public static let normalFormat = PixelFormat.rgba_16f

    private static let path = "Shaders/directional_shadow_3d.wesl"
    private let base = DirectionalShadow3DPipeline()
    private let shader: AssetHandle<ShaderModule>
    private let morphShader: AssetHandle<ShaderModule>

    public init() {
        shader = ShaderModule.loadRequiredBuiltinVariant(at: Self.path, from: .adaModule, defines: ["ADA_DEPTH_NORMAL"])
        morphShader = ShaderModule.loadRequiredBuiltinVariant(at: Self.path, from: .adaModule, defines: ["ADA_DEPTH_NORMAL", "ADA_MORPH"])
    }

    public func configurate(with configuration: Shadow3DConfiguration) -> RenderPipelineDescriptor {
        var descriptor = base.configurate(with: configuration)
        let module = configuration.morph ? morphShader : shader
        descriptor.vertex = module.asset.requiredShader(for: .vertex)
        descriptor.fragment = module.asset.getShader(for: .fragment)
        descriptor.colorAttachments = [.init(format: .r32f), .init(format: Self.normalFormat)]
        descriptor.debugName = "Global illumination depth and normals"
        return descriptor
    }
}
