@testable import AdaCorePipelines
@_spi(Internal) @testable import AdaRender
import Math
import Testing

@Suite("Morph uniform reuse")
@MainActor
struct MorphUploadReuseTests {
    @Test
    func neutralMorphsSkipBuffersWithoutLosingMotionHistory() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let device = HeadlessRenderBackend().renderDevice
        let mesh = Mesh.generateSphere(radius: 0.5, renderDevice: device)
        var part = try #require(mesh.models.first?.parts.first)
        let vertexCount = part.meshDescriptor.positions.elements.count
        let targets: MorphTargetSet = try #require(
            MorphTargetSet(
                positionDeltas: [[Vector3](repeating: [0.6, 0, 0], count: vertexCount)],
                normalDeltas: [[]],
                tangentDeltas: [[]],
                vertexCount: vertexCount,
                targetNames: ["shift"]
            )
        )
        part.morphTargets = targets
        let morphed = Mesh(models: [.init(name: "Morphed", parts: [part])])
        var uniforms = Morph3DUniforms()

        func submit(_ weight: Float) -> Vector4? {
            uniforms.beginFrame()
            let buffers = uniforms.write(weights: [weight], mesh: morphed, for: 1, device: device)
            guard let buffer = buffers.values.first else {
                return nil
            }
            return unsafe buffer.contents().load(as: Vector4.self)
        }

        #expect(submit(0) == nil)
        #expect(submit(0) == nil)
        let leavingRest = try #require(submit(0.75))
        #expect(leavingRest.x == 1 && leavingRest.y == 0)
        let returningToRest = try #require(submit(0))
        #expect(returningToRest.x == 0 && returningToRest.y == 1)
        #expect(submit(0) == nil)
        #expect(uniforms.debugBuffers().isEmpty)
    }
}
