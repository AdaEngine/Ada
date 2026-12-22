import AdaRender
import Foundation
import Testing

@Suite struct CameraPostEffectTests {
    private func data(_ name: String) throws -> Data {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: root.appendingPathComponent("Examples/CanvasShaders/GameAssets/" + name))
    }

    @Test func isolatedParameters() throws {
        let effect = try CameraPostEffect(data: data("pixelate.cameraeffect"))
        let copy = effect.snapshot()
        try effect.setValue([12], for: "pixel_size")
        #expect(copy.value(for: "pixel_size") == [4])
        #expect(effect.value(for: "pixel_size") == [12])
        #expect(throws: CanvasError.self) { try effect.setValue([33], for: "pixel_size") }
        #expect(throws: CanvasError.self) { try effect.setValue([2], for: "dither") }
        #expect(effect.value(for: "pixel_size") == [12])
        var camera = Camera()
        try camera.setPostEffect(effect)
        #expect(camera.postEffect === effect)
        try camera.setPostEffect(nil)
        #expect(camera.postEffect == nil)
    }

    @Test func validatesArtifact() throws {
        let native = try CameraPostEffect(data: data("grayscale.cameraeffect"))
        #expect(native.value(for: "amount") == [1])
        #expect(throws: (any Error).self) { try CameraPostEffect(data: data("outline.canvasmaterial")) }
        #expect(throws: (any Error).self) { try ImportedCanvasMaterial(data: data("grayscale.cameraeffect")) }
    }
}
