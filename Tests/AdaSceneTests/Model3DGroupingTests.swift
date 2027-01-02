import AdaAssets
@testable import AdaRender
@testable import AdaScene
import Math
import Testing

@MainActor
@Suite
struct Model3DGroupingTests {
    @Test
    func opaqueDrawsCanShareAnEncoderAcrossNormalMapChanges() {
        let device = HeadlessRenderBackend().renderDevice
        let texture = Texture2D(
            gpuTexture: device.createTexture(from: TextureDescriptor(width: 1, height: 1, textureUsage: .read, textureType: .texture2D)),
            sampler: device.createSampler(from: SamplerDescriptor()),
            size: SizeInt(width: 1, height: 1)
        )
        let material = PBRMaterial()
        func eligible(motion: Bool = false, edges: Bool = false) -> Bool {
            Model3DDrawPass.permitsGeometryGrouping(
                material,
                hasNormalMap: material.normalTexture != nil,
                motion: motion,
                edges: edges
            )
        }
        #expect(eligible())
        material.normalTexture = texture
        #expect(eligible())
        #expect(!eligible(motion: true))
        #expect(!eligible(edges: true))
        material.alphaMode = .blend
        #expect(!eligible())
        material.alphaMode = .mask
        #expect(!eligible())
        material.alphaMode = .opaque
        material.heightTexture = texture
        #expect(!eligible())
        material.heightTexture = nil
        material.clearcoatFactor = 0.6
        #expect(!eligible())
        material.clearcoatFactor = 0
        material.normalTexture = nil
        #expect(eligible(motion: true))
    }
}
