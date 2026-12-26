#if os(Windows)
import AdaCorePipelines
import AdaECS
@_spi(Internal) @testable import AdaRender
import AdaText
@testable import AdaUI
import AdaUtils
import Foundation
import Math
import Testing

@MainActor
struct UIShapeGeometryTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GOLDEN_SAGA"] == "1"))
    func pagesSplitBetweenDrawsAndLargePathsKeepSeparateBuffers() throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        try RenderEngine.setupRenderEngine()
        let device = unsafe RenderEngine.shared.renderDevice
        var line = UIDrawData()
        line.lineVertexBuffer.elements = UITessellator().tessellateLine(start: .zero, end: .one, lineWidth: 1, color: .blue)
        line.lineIndexBuffer.elements = [0, 1]
        var longPath = line
        longPath.lineIndexBuffer.elements = Array(repeating: [0, 1] as [UInt32], count: 128).flatMap { $0 }
        let pageSize = line.lineVertexBuffer.count * MemoryLayout<LineVertexData>.stride + 32
        var items = [line, longPath, line]
        UIShapeGeometry.upload(&items, device: device, pool: nil, pageSize: pageSize)
        let first = try #require(items[0].shapeGeometry?.storage.buffer)
        let last = try #require(items[2].shapeGeometry?.storage.buffer)
        let standalone = try #require(items[1].lineIndexBuffer.buffer)
        #expect(first !== last)
        #expect(first.length <= pageSize)
        #expect(last.length <= pageSize)
        #expect(items[1].shapeGeometry == nil)
        UIShapeGeometry.upload(&items, device: device, pool: nil)
        #expect(items[0].shapeGeometry?.storage.buffer === first)
        #expect(items[1].shapeGeometry == nil)
        #expect(items[1].lineIndexBuffer.buffer === standalone)
    }

    private func renderWorld(device: any RenderDevice) -> World {
        let world = World(name: "Shape upload regression")
        world.setSchedulers([.update])
        world.insertResource(RenderDeviceHandler(renderDevice: device))
        world.insertResource(RenderPipelines(configurator: TextPipeline()))
        world.insertResource(RenderPipelines(configurator: QuadPipeline()))
        world.insertResource(RenderPipelines(configurator: CirclePipeline()))
        world.insertResource(RenderPipelines(configurator: LinePipeline()))
        world.insertResource(RenderPipelines(configurator: LinearGradientPipeline()))
        world.insertResource(RenderPipelines(configurator: GlassPipeline()))
        world.insertResource(UIRenderPipelines(from: world))
        world.insertResource(RenderItems<UITransparentRenderItem>())
        world.insertResource(UIDrawPass())
        world.insertResource(UILayerDrawCache())
        world.insertResource(UIRenderBuildState())
        world.insertResource(UIGeometryBufferPool())
        world.addSystem(UIRenderTesselationSystem.self)
        return world
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GOLDEN_SAGA"] == "1"))
    func retainedRowsSharePagesWithoutPinningWindowGeometry() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        try RenderEngine.setupRenderEngine()
        let world = renderWorld(device: unsafe RenderEngine.shared.renderDevice)
        let bounds = Rect(x: 0, y: 0, width: 12, height: 12)
        let layers = (0..<12).map { _ in
            UILayer(frame: bounds) { context, _ in
                context.drawEllipse(in: bounds, color: .green)
                context.drawRect(bounds, color: .red)
            }
        }

        func rebuild() async throws -> [UITransparentRenderItem] {
            var context = UIGraphicsContext()
            context.drawEllipse(in: bounds, color: .white)
            context.drawRect(bounds, color: .blue)
            for layer in layers { layer.drawLayer(in: context) }
            var pending = PendingUIGraphicsContext()
            pending.graphicContexts.append(context)
            world.insertResource(pending)
            world.getRefResource(UIRenderBuildState.self).needsRebuild = true
            await world.runScheduler(.update)
            let items = try #require(world.getResource(RenderItems<UITransparentRenderItem>.self)).items
            try #require(items.count == layers.count + 1)
            return items
        }

        let first = try await rebuild()
        let shapes = try #require(first[1].drawData.shapeGeometry?.storage.buffer)
        let quads = try #require(first[1].drawData.quadGlyphGeometry?.storage.buffer)
        #expect(shapes !== first[0].drawData.shapeGeometry?.storage.buffer)
        #expect(quads !== first[0].drawData.quadGlyphGeometry?.storage.buffer)
        let shapePages = Set(first.dropFirst().compactMap { $0.drawData.shapeGeometry?.storage.buffer.map(ObjectIdentifier.init) })
        #expect(shapePages.count == 1)
        layers[0].invalidate()
        let second = try await rebuild()
        #expect(second[1].drawData.shapeGeometry?.storage.buffer !== shapes)
        #expect(second[1].drawData.quadGlyphGeometry?.storage.buffer !== quads)
        for row in second.dropFirst(2) {
            #expect(row.drawData.shapeGeometry?.storage.buffer === shapes)
            #expect(row.drawData.quadGlyphGeometry?.storage.buffer === quads)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GOLDEN_SAGA"] == "1"))
    func textBatchesPreserveEachGlyphAcrossColorAndAtlasChanges() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        try RenderEngine.setupRenderEngine()
        let world = renderWorld(device: unsafe RenderEngine.shared.renderDevice)
        var first = TextAttributeContainer()
        first.font = .system(size: 16)
        first.foregroundColor = .green
        var accent = first
        accent.foregroundColor = .orange
        accent.outlineColor = .blue
        accent.outlineWidth = 0.75
        var code = first
        code.font = .monospaced(size: 18)
        let text = AttributedText("AB", attributes: first)
            + AttributedText("CD", attributes: accent)
            + AttributedText("12", attributes: code)
            + AttributedText("EF", attributes: first)
        let layout = TextLayoutManager()
        layout.setTextContainer(TextContainer(text: text, textAlignment: .leading, lineBreakMode: .byCharWrapping, lineSpacing: 0, allowsShaping: false))
        layout.fitToSize(Size(width: 350, height: 140))
        let run = try #require(layout.textLines.first?.first)
        try #require(run.count == 8)

        var context = UIGraphicsContext()
        context.concatenate(Transform3D(
            x: [1.5, 0.5, 0, 0.1],
            y: [-0.75, -1.25, 0.4, 0],
            z: [0, 0, 1, 0],
            w: [-3, 5, 0.5, 1]
        ))
        context.opacity = 0.35
        context.draw(run)
        var pending = PendingUIGraphicsContext()
        pending.graphicContexts.append(context)
        world.insertResource(pending)
        world.getRefResource(UIRenderBuildState.self).needsRebuild = true
        await world.runScheduler(.update)
        let items = try #require(world.getResource(RenderItems<UITransparentRenderItem>.self)).items
        let draw = try #require(items.first?.drawData)
        let vertices = draw.glyphVertexBuffer.elements
        try #require(vertices.count == 4 * run.count)
        #expect(draw.glyphIndexBuffer.count == 6 * run.count)
        #expect(draw.glyphBatches.reduce(0) { $0 + $1.indexCount } == 6 * run.count)
        #expect(draw.fontAtlases.count == Set(run.map { ObjectIdentifier($0.textureAtlas) }).count)
        for (index, glyph) in run.enumerated() {
            let slot = try #require(draw.fontAtlases.firstIndex { $0 === glyph.textureAtlas })
            let batch = try #require(draw.glyphBatches.first { $0.indexOffset + $0.indexCount > index * 6 })
            #expect(batch.textureIndex == slot)
            #expect(batch.indexOffset <= index * 6)
            let expected = UITessellator().tessellateGlyph(glyph, transform: context.transform, textureIndex: slot, opacity: context.opacity)
            for (actual, reference) in zip(vertices[(index * 4)...], expected) {
                #expect(actual.position == reference.position)
                #expect(actual.foregroundColor == reference.foregroundColor)
                #expect(actual.outlineColor == reference.outlineColor)
                #expect(actual.outlineWidth == reference.outlineWidth)
                #expect(actual.textureCoordinate == reference.textureCoordinate)
                #expect(actual.textureIndex == reference.textureIndex)
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GOLDEN_SAGA"] == "1"))
    func packedAndStandaloneGeometryRenderIdenticalPixelsOnVulkan() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        try RenderEngine.setupRenderEngine()
        let device = unsafe RenderEngine.shared.renderDevice
        let world = renderWorld(device: device)

        let bounds = Rect(x: 0, y: 0, width: 64, height: 64)
        var textAttributes = TextAttributeContainer()
        textAttributes.foregroundColor = .purple
        textAttributes.font = .system(size: 12)
        let label = AttributedText("Row", attributes: textAttributes)
        let layer = UILayer(frame: bounds) { context, _ in
            context.drawEllipse(in: Rect(x: 20, y: 20, width: 24, height: 24), color: .green)
            context.drawText(label, in: Rect(x: 12, y: 2, width: 40, height: 16))
        }
        var context = UIGraphicsContext()
        context.drawEllipse(in: Rect(x: 4, y: 4, width: 48, height: 48), color: .red)
        context.drawRect(Rect(x: 0, y: 0, width: 6, height: 6), color: .white)
        layer.drawLayer(in: context)
        context.pushClipRect(Rect(x: 8, y: 0, width: 40, height: 64))
        context.drawEllipse(in: Rect(x: 40, y: 8, width: 16, height: 16), color: .yellow)
        // Like AdaUI borders, lines use negative local Y below the top edge.
        context.drawLine(start: [0, -32], end: [64, -32], lineWidth: 1, color: .blue)
        context.popClipRect()
        var pending = PendingUIGraphicsContext()
        pending.graphicContexts.append(context)
        world.insertResource(pending)
        func rebuild() async throws -> [UITransparentRenderItem] {
            world.getRefResource(UIRenderBuildState.self).needsRebuild = true
            await world.runScheduler(.update)
            let items = try #require(world.getResource(RenderItems<UITransparentRenderItem>.self)).items
            try #require(items.count == 3)
            return items
        }

        let first = try await rebuild()
        let items = try await rebuild()
        try #require(!items[0].drawData.quadIndexBuffer.isEmpty)
        try #require(!items[1].drawData.glyphIndexBuffer.isEmpty)
        #expect(items[0].drawData.quadIndexBuffer.buffer == nil)
        #expect(items[1].drawData.glyphIndexBuffer.buffer == nil)
        let root = try #require(items[0].drawData.shapeGeometry?.storage.buffer)
        let leaf = try #require(items[1].drawData.shapeGeometry?.storage.buffer)
        #expect(items[2].drawData.shapeGeometry?.storage.buffer === root)
        #expect(first[1].drawData.shapeGeometry?.storage.buffer === leaf)
        #expect(leaf !== root)
        #expect(first[0].drawData.shapeGeometry?.storage.buffer !== root)

        func render(_ items: [UITransparentRenderItem]) async throws -> Image {
            let target = RenderTexture(size: SizeInt(width: 64, height: 64), scaleFactor: 1, format: .bgra8)
            var viewTarget = RenderViewTarget()
            viewTarget.mainTexture = target
            let view = world.spawn { viewTarget }
            let command = device.createCommandQueue().makeCommandBuffer()
            let pass = command.beginRenderPass(.init(colorAttachments: [
                .init(texture: target, operation: .init(loadAction: .clear, storeAction: .store), clearColor: .black)
            ]))
            let projection = Transform3D.createUIProjection(width: bounds.width, height: bounds.height)
            pass.setViewport(bounds)
            pass.setVertexBuffer(GlobalViewUniform(projectionMatrix: projection, viewProjectionMatrix: projection), slot: GlobalBufferIndex.viewUniform)
            for item in items {
                try UIDrawPass().render(with: pass, world: world, view: view, item: item)
            }
            pass.endRenderPass()
            command.commit()
            return try #require(try await device.readImage(from: target))
        }
        let packed = try await render(items)
        let reference = try await render(items.map { item in
            var standalone = item
            standalone.drawData.write(to: device)
            return standalone
        })
        #expect(packed.data == reference.data)
        let colors = Set((0..<64).flatMap { y in (0..<64).map { packed.getPixel(x: $0, y: y) } })
        #expect(colors.contains(.red))
        #expect(colors.contains(.green))
        #expect(colors.contains(.blue))
        #expect(colors.contains(.yellow))
        #expect(colors.contains(.white))
        #expect(colors.contains { $0.red > 0.25 && $0.blue > 0.25 && $0.red > $0.green && $0.blue > $0.green })
    }
}
#endif
