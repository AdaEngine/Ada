import AdaAssets
import AdaRender
import AdaSprite
import Foundation
import Testing

@Suite struct CanvasMaterialTests {
    @Test func rejectsInvalidArtifact() {
        #expect(throws: (any Error).self) { try ImportedCanvasMaterial(data: Data("{}".utf8)) }
    }

    @Test func independentValuesAndBindings() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("Examples/CanvasShaders/GameAssets/outline.canvasmaterial")
        let data = try Data(contentsOf: url)
        let asset = try await AssetsManager.loadFresh(CanvasMaterialAsset.self, at: url.path)
        let first = try ImportedCanvasMaterial(artifact: asset.artifact)
        let second = try ImportedCanvasMaterial(artifact: first.artifact)
        #expect(first.value(for: "color") == [1, 1, 1, 1])
        #expect(first.artifact.program.uniforms.last?.labels == ["Diamond", "Circle", "Square"])
        try first.setValue([8], for: "width")
        #expect(second.value(for: "width") == [1])
        for number: Float in [0, 9, 1.5, .nan] {
            #expect(throws: CanvasError.invalidParameter("width")) { try first.setValue([number], for: "width") }
        }
        #expect(first.value(for: "width") == [8])
        #expect(throws: CanvasError.invalidParameter("inside")) { try first.setValue([2], for: "inside") }
        #expect(throws: CanvasError.invalidParameter("pattern")) { try first.setValue([3], for: "pattern") }
        var sprite = Sprite(imageMode: .fit)
        #expect(throws: CanvasError.unsupportedLayout) { try sprite.setCanvasMaterial(first) }
        sprite.imageMode = .stretch
        try sprite.setCanvasMaterial(first)
        let decoded = try JSONDecoder().decode(Sprite.self, from: JSONEncoder().encode(sprite))
        #expect(decoded.canvasMaterial?.value(for: "width") == [8])
        let graph = ShaderGraph(target: .sprite, output: "output", nodes: [
            .init(id: "texture", operation: .spriteTexture, type: .color),
            .init(id: "output", operation: .output, inputs: ["color": .init("texture")])
        ])
        sprite.graphMaterial = try ShaderGraphMaterial(source: .init(graph: graph))
        #expect(throws: CanvasError.conflictingMaterials) { try sprite.validateMaterials() }
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var program = try #require(json["program"] as? [String: Any])
        program["version"] = 99
        json["program"] = program
        let invalid = try JSONSerialization.data(withJSONObject: json)
        #expect(throws: CanvasError.invalidArtifact) { try ImportedCanvasMaterial(data: invalid) }
    }
}
