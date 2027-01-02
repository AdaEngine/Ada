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

        let packed = try await render(items, in: world, device: device)
        let separate = items.map { item in
            var standalone = item
            standalone.drawData.write(to: device)
            return standalone
        }
        let reference = try await render(separate, in: world, device: device)
        #expect(packed.data == reference.data)
        let colors = Set((0..<64).flatMap { y in (0..<64).map { packed.getPixel(x: $0, y: y) } })
        #expect(colors.contains(.red))
        #expect(colors.contains(.green))
        #expect(colors.contains(.blue))
        #expect(colors.contains(.yellow))
        #expect(colors.contains(.white))
        #expect(colors.contains { $0.red > 0.25 && $0.blue > 0.25 && $0.red > $0.green && $0.blue > $0.green })
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GOLDEN_SAGA"] == "1"))
    func interleavedTexturesKeepDrawOrderAndAtlasSampling() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        try RenderEngine.setupRenderEngine()
        let device = unsafe RenderEngine.shared.renderDevice
        let world = renderWorld(device: device)
        let swatches: [Color] = [.red, .green, .blue, .yellow, .white]
        let textures = swatches.map { Texture2D(image: Image(width: 2, height: 2, color: $0)) }
        var context = UIGraphicsContext()
        // The last rectangle overlaps a different texture. Sorting by atlas would change these pixels.
        let sequence = [textures[0], textures[1], textures[2], .whiteTexture, textures[0]]
        for (index, texture) in sequence.enumerated() {
            let rect = Rect(x: Float(index * 10), y: 1, width: 18, height: 12)
            context.drawRect(rect, texture: texture, color: .white)
        }
        let weights: [FontWeight] = [.regular, .bold, .italic, .regular]
        for (index, weight) in weights.enumerated() {
            var attributes = TextAttributeContainer()
            attributes.foregroundColor = .purple
            attributes.font = .system(size: 12, weight: weight)
            let layout = TextLayoutManager()
            layout.setTextContainer(TextContainer(text: AttributedText("A", attributes: attributes)))
            layout.fitToSize(Size(width: 14, height: 20))
            let glyph = try #require(layout.textLines.first?.first?.first)
            let position = glyph.position
            var local = context
            local.translateBy(
                x: Float(index * 14 + 8) - (position.x + position.z) * 0.5,
                y: -26 - (position.y + position.w) * 0.5
            )
            local.draw(glyph)
        }
        // Exceed the compact set and verify the ordinary per-texture fallback.
        context.pushClipRect(Rect(x: 0, y: 42, width: 52, height: 18))
        for (index, texture) in textures.enumerated() {
            let rect = Rect(x: Float(index * 10), y: 40, width: 18, height: 20)
            context.drawRect(rect, texture: texture, color: .white)
        }
        context.popClipRect()
        var pending = PendingUIGraphicsContext()
        pending.graphicContexts.append(context)
        world.insertResource(pending)
        await world.runScheduler(.update)
        let items = try #require(world.getResource(RenderItems<UITransparentRenderItem>.self)).items
        try #require(items.count == 2)
        try #require(items[0].drawData.textures.count == 4)
        try #require(items[0].drawData.glyphBatches.count == 4)
        try #require(items[0].drawData.fontAtlases.count == 3)
        let view = world.spawn()
        let encoder = UITextureRecordingEncoder()
        try UIDrawPass().render(with: encoder, world: world, view: view, item: items[0])
        #expect(encoder.drawCount == 2)
        #expect(encoder.indexCount == items[0].drawData.quadIndexBuffer.count + items[0].drawData.glyphIndexBuffer.count)
        let overflow = UITextureRecordingEncoder()
        try UIDrawPass().render(with: overflow, world: world, view: view, item: items[1])
        #expect(overflow.drawCount == 5)

        let packed = try await render(items, in: world, device: device)
        let standalone = items.map { item in
            var copy = item
            copy.drawData.write(to: device)
            return copy
        }
        let original = UITextureRecordingEncoder()
        try UIDrawPass().render(with: original, world: world, view: view, item: standalone[0])
        #expect(original.drawCount == 9)
        let reference = try await render(standalone, in: world, device: device)
        #expect(packed.data == reference.data)
        for x in [8, 22, 36, 50] {
            #expect((19...33).contains { y in packed.getPixel(x: x, y: y).blue > 0.1 })
        }
        #expect(packed.getPixel(x: 43, y: 6) == .red)
        #expect(packed.getPixel(x: 51, y: 48) == .white)
        #expect(packed.getPixel(x: 52, y: 48) == .black)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GOLDEN_SAGA"] == "1"))
    func colorChangesRetainOnlyUnchangedLayerGeometry() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        try RenderEngine.setupRenderEngine()
        let device = unsafe RenderEngine.shared.renderDevice
        let world = renderWorld(device: device)
        let bounds = Rect(x: 0, y: 0, width: 64, height: 64)

        func line(_ color: Color) throws -> TextRun {
            var attributes = TextAttributeContainer()
            attributes.foregroundColor = color
            attributes.font = .system(size: 12)
            let layout = TextLayoutManager()
            // Large enough to give the text its own GPU buffers.
            let value = AttributedText(String(repeating: "A", count: 320), attributes: attributes)
            layout.setTextContainer(TextContainer(text: value))
            layout.fitToSize(Size(width: 8_000, height: 20))
            return try #require(layout.textLines.first?.first)
        }

        var run = try line(.white)
        var tint = Color.red
        var clip = bounds
        var opacity: Float = 1
        let layer = UILayer(frame: bounds) { context, _ in
            context.pushClipRect(clip)
            context.drawRect(Rect(x: 0, y: 36, width: 18, height: 18), color: .green)
            context.draw(run)
            context.drawRect(Rect(x: 20, y: 36, width: 18, height: 18), color: tint)
            context.popClipRect()
        }
        func rebuild() async throws -> UITransparentRenderItem {
            layer.invalidate()
            var context = UIGraphicsContext()
            context.opacity = opacity
            layer.drawLayer(in: context)
            var pending = PendingUIGraphicsContext()
            pending.graphicContexts.append(context)
            world.insertResource(pending)
            world.getRefResource(UIRenderBuildState.self).needsRebuild = true
            await world.runScheduler(.update)
            let items = try #require(world.getResource(RenderItems<UITransparentRenderItem>.self)).items
            try #require(items.count == 1)
            return items[0]
        }

        let first = try await rebuild()
        let glyphBuffer = try #require(first.drawData.glyphVertexBuffer.buffer)
        let quadBuffer = try #require(first.drawData.quadVertexBuffer.buffer)
        #expect(first.drawData.geometryLeases.contains { $0.buffer === glyphBuffer })
        #expect(first.drawData.geometryLeases.contains { $0.buffer === quadBuffer })
        let same = try await rebuild()
        #expect(same.drawData.glyphVertexBuffer.buffer === glyphBuffer)
        #expect(same.drawData.quadVertexBuffer.buffer === quadBuffer)
        tint = .blue
        let changed = try await rebuild()
        #expect(changed.drawData.glyphVertexBuffer.buffer === glyphBuffer)
        #expect(changed.drawData.quadVertexBuffer.buffer !== quadBuffer)
        #expect(changed.drawData.quadIndexBuffer.buffer === first.drawData.quadIndexBuffer.buffer)
        #expect(changed.drawData.geometryLeases.contains { $0.buffer === glyphBuffer })
        #expect(!changed.drawData.geometryLeases.contains { $0.buffer === quadBuffer })
        #expect(changed.drawData.geometryLeases.count == first.drawData.geometryLeases.count)
        let oldFrame = try await render([first], in: world, device: device)
        let newFrame = try await render([changed], in: world, device: device)
        #expect(oldFrame.getPixel(x: 25, y: 45) == .red)
        #expect(newFrame.getPixel(x: 25, y: 45) == .blue)
        #expect(newFrame.getPixel(x: 8, y: 45) == .green)

        clip.size.width = 12
        let clipped = try await rebuild()
        #expect(clipped.drawData.glyphVertexBuffer.buffer !== glyphBuffer)
        let clippedFrame = try await render([clipped], in: world, device: device)
        #expect(clippedFrame.getPixel(x: 25, y: 45) == .black)
        opacity = 0.5
        let faded = try await rebuild()
        #expect(faded.drawData.glyphVertexBuffer.buffer !== clipped.drawData.glyphVertexBuffer.buffer)
        // The layout is geometrically equal. Its resolved foreground is different.
        run = try line(.purple)
        let restyled = try await rebuild()
        #expect(restyled.drawData.glyphVertexBuffer.buffer !== faded.drawData.glyphVertexBuffer.buffer)
        #expect(restyled.drawData.glyphVertexBuffer[0].foregroundColor == Color.purple.opacity(0.5))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GOLDEN_SAGA"] == "1"))
    func clippedRowsBatchWithoutChangingVisibleOrder() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        try RenderEngine.setupRenderEngine()
        let device = unsafe RenderEngine.shared.renderDevice
        let world = renderWorld(device: device)
        let bounds = Rect(x: 0, y: 0, width: 64, height: 64)
        var attributes = TextAttributeContainer()
        attributes.foregroundColor = .white
        attributes.font = .system(size: 9)
        let layout = TextLayoutManager()
        layout.setTextContainer(TextContainer(text: AttributedText("MMMMMMMMM", attributes: attributes), textAlignment: .leading))
        layout.fitToSize(Size(width: 150, height: 20))
        let run = try #require(layout.textLines.first?.first)
        let position = try #require(run.first).position
        let center = (position.y + position.w) * 0.5
        let colors: [Color] = [.red, .blue, .green]

        func build(
            retained: Bool,
            overlap: Bool,
            narrow: Bool = false,
            separator: Bool = false,
            emptyLastLabel: Bool = false
        ) async throws -> [UITransparentRenderItem] {
            let layer = UILayer(frame: bounds) { context, _ in
                context.pushClipRect(bounds)
                for row in 0..<3 {
                    let top = Float(row * 20 + 2)
                    let origin: Float = overlap && row == 1 ? 8 : top
                    context.drawRect(Rect(x: 0, y: origin, width: 64, height: top + 19 - origin), color: colors[row])
                    context.drawLine(start: [2, -top - 2], end: [2, -top - 16], lineWidth: 1, color: .yellow)
                    let width: Float = narrow && row == 1 ? 11 : 29.5
                    let textY: Float = emptyLastLabel && row == 2 ? 80 : top + 1.25
                    context.pushClipRect(Rect(x: 7.25, y: textY, width: width, height: 17.5))
                    var text = context
                    text.translateBy(x: 5, y: -top - 10 - center)
                    if retained {
                        text.draw(run)
                    } else {
                        for glyph in run {
                            text.draw(glyph)
                        }
                    }
                    context.popClipRect()
                }
                if separator {
                    context.drawLine(start: [0, -62], end: [64, -62], lineWidth: 1, color: .white)
                }
                context.popClipRect()
            }
            layer.allowsCaching = retained
            let context = UIGraphicsContext()
            layer.drawLayer(in: context)
            var pending = PendingUIGraphicsContext()
            pending.graphicContexts.append(context)
            world.insertResource(pending)
            world.getRefResource(UIRenderBuildState.self).needsRebuild = true
            await world.runScheduler(.update)
            return try #require(world.getResource(RenderItems<UITransparentRenderItem>.self)).items
        }

        func record(_ items: [UITransparentRenderItem], target: Bool, scale: Float = 1) throws -> UITextureRecordingEncoder {
            var output = RenderViewTarget()
            if target {
                output.mainTexture = RenderTexture(size: SizeInt(width: 64, height: 64), scaleFactor: scale, format: .bgra8)
            }
            let view = world.spawn { output }
            let encoder = UITextureRecordingEncoder()
            for item in items {
                try UIDrawPass().render(with: encoder, world: world, view: view, item: item)
            }
            return encoder
        }

        let ordinary = try await build(retained: false, overlap: false)
        let candidate = try await build(retained: true, overlap: false)
        let baseline = try record(ordinary, target: true)
        let combined = try record(candidate, target: true)
        #expect(baseline.drawCount == 9)
        #expect(combined.drawCount == 3)
        #expect(combined.indexCount == baseline.indexCount)
        let unbounded = try record(candidate, target: false)
        #expect(unbounded.drawCount == baseline.drawCount)
        #expect(unbounded.indexCount == baseline.indexCount)
        let scaled = try record(candidate, target: true, scale: 2)
        #expect(scaled.drawCount == baseline.drawCount)
        let custom = candidate.map { item in
            var changed = item
            changed.renderPipeline = item.renderPipeline
            return changed
        }
        let external = try record(custom, target: true)
        #expect(external.drawCount == baseline.drawCount)
        #expect(external.indexCount == baseline.indexCount)
        let reference = try await render(ordinary, in: world, device: device)
        let result = try await render(candidate, in: world, device: device)
        #expect(result.data == reference.data)
        #expect(result.getPixel(x: 40, y: 11) == .red)
        #expect((8...35).contains { x in result.getPixel(x: x, y: 12).green > 0.1 })

        for empty in [true, false] {
            let raw = try await build(retained: false, overlap: false, separator: true, emptyLastLabel: empty)
            let packed = try await build(retained: true, overlap: false, separator: true, emptyLastLabel: empty)
            // One set of buffers for the rows and trailing decorations. A
            // previously active label scissor must not cut off the separator.
            #expect(packed.count == 1)
            let plainDraw = try record(raw, target: true)
            let ordered = try record(packed, target: false)
            #expect(ordered.drawCount == plainDraw.drawCount)
            #expect(ordered.indexCount == plainDraw.indexCount)
            #expect(try record(packed, target: true).indexCount == plainDraw.indexCount)
            let expected = try await render(raw, in: world, device: device)
            let actual = try await render(packed, in: world, device: device)
            #expect(actual.data == expected.data)
            #expect((61...63).contains { y in actual.getPixel(x: 57, y: y).red > 0.8 })
        }

        for overlap in [false, true] {
            let base = try await build(retained: false, overlap: overlap, narrow: true)
            let other = try await build(retained: true, overlap: overlap, narrow: true)
            let expected = try await render(base, in: world, device: device)
            let actual = try await render(other, in: world, device: device)
            #expect(actual.data == expected.data)
            #expect(actual.getPixel(x: 24, y: 32) == .blue)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GOLDEN_SAGA"] == "1"))
    func repeatedFillsAndImagesUseOrderedTextureGroups() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        try RenderEngine.setupRenderEngine()
        let device = unsafe RenderEngine.shared.renderDevice
        let world = renderWorld(device: device)
        let swatches: [Color] = [.red, .green, .blue, .yellow, .white, .red, .blue]
        let textures = swatches.map { Texture2D(image: Image(width: 2, height: 2, color: $0)) }
        var context = UIGraphicsContext()
        context.pushClipRect(Rect(x: 0.25, y: 1, width: 58.5, height: 17))
        for (index, image) in textures.enumerated() {
            let x = Float(index * 8)
            context.drawRect(Rect(x: x, y: 0, width: 11, height: 14), color: .green)
            context.drawRect(Rect(x: x + 2, y: 4, width: 12, height: 16), texture: image, color: .white)
        }
        context.popClipRect()
        var pending = PendingUIGraphicsContext()
        pending.graphicContexts.append(context)
        world.insertResource(pending)
        await world.runScheduler(.update)
        let items = try #require(world.getResource(RenderItems<UITransparentRenderItem>.self)).items
        try #require(items.count == 1)
        let item = items[0]
        try #require(item.drawData.textures.count == 8)
        try #require(item.drawData.quadBatches.count == 14)
        let view = world.spawn()
        let combined = UITextureRecordingEncoder()
        try UIDrawPass().render(with: combined, world: world, view: view, item: item)
        #expect(combined.drawCount == 3)
        #expect(combined.indexCount == 84)

        var separate = item
        separate.drawData.write(to: device)
        let reference = UITextureRecordingEncoder()
        try UIDrawPass().render(with: reference, world: world, view: view, item: separate)
        #expect(reference.drawCount == 14)
        #expect(reference.indexCount == combined.indexCount)
        let packed = try await render([item], in: world, device: device)
        let ordinary = try await render([separate], in: world, device: device)
        #expect(packed.data == ordinary.data)
        for (index, color) in swatches.enumerated() {
            #expect(packed.getPixel(x: index * 8 + 4, y: 10) == color)
            #expect(packed.getPixel(x: index * 8 + 1, y: 10) == .green)
        }
        #expect(packed.getPixel(x: 58, y: 16) == .blue)
        #expect(packed.getPixel(x: 59, y: 16) == .black)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GOLDEN_SAGA"] == "1"))
    func retainedImagesAndLinesKeepPackedGlyphsAcrossTintChanges() async throws {
        unsafe RenderEngine.configurations.preferredBackend = .saga
        try RenderEngine.setupRenderEngine()
        let device = unsafe RenderEngine.shared.renderDevice
        let world = renderWorld(device: device)
        let bounds = Rect(x: 0, y: 0, width: 64, height: 64)
        var style = TextAttributeContainer()
        style.font = .system(size: 12)
        style.foregroundColor = .white
        let layout = TextLayoutManager()
        layout.setTextContainer(TextContainer(text: AttributedText("Image", attributes: style), textAlignment: .leading))
        layout.fitToSize(Size(width: 64, height: 22))
        let run = try #require(layout.textLines.first?.first)
        let green = Texture2D(image: Image(width: 2, height: 2, color: .green))
        var texture = green
        var tint = Color.red
        var line = Color.white
        func makeLayer() -> UILayer {
            UILayer(frame: bounds) { context, _ in
                context.drawRect(Rect(x: 0, y: 36, width: 18, height: 18), texture: texture, color: .white)
                context.drawRect(Rect(x: 20, y: 36, width: 18, height: 18), color: tint)
                context.drawLine(start: [0, -30], end: [64, -30], lineWidth: 1, color: line)
                context.draw(run)
            }
        }
        let layer = makeLayer()
        func rebuild(_ target: UILayer) async throws -> UITransparentRenderItem {
            target.invalidate()
            let context = UIGraphicsContext()
            target.drawLayer(in: context)
            var pending = PendingUIGraphicsContext()
            pending.graphicContexts.append(context)
            world.insertResource(pending)
            world.getRefResource(UIRenderBuildState.self).needsRebuild = true
            await world.runScheduler(.update)
            let items = try #require(world.getResource(RenderItems<UITransparentRenderItem>.self)).items
            try #require(items.count == 1)
            return items[0]
        }
        let first = try await rebuild(layer)
        let page = try #require(first.drawData.quadGlyphGeometry?.storage.buffer)
        let same = try await rebuild(layer)
        #expect(same.drawData.quadGlyphGeometry?.storage.buffer === page)
        tint = .blue
        let second = try await rebuild(layer)
        #expect(second.drawData.quadGlyphGeometry?.storage.buffer === page)
        let replacement = try #require(second.drawData.quadVertexBuffer.buffer)
        tint = .yellow
        let third = try await rebuild(layer)
        #expect(third.drawData.quadGlyphGeometry?.storage.buffer === page)
        #expect(third.drawData.quadVertexBuffer.buffer !== replacement)
        #expect(third.drawData.geometryLeases.contains { $0.buffer === page })
        #expect(!third.drawData.geometryLeases.contains { $0.buffer === replacement })

        let original = try await render([first], in: world, device: device)
        let blue = try await render([second], in: world, device: device)
        let yellow = try await render([third], in: world, device: device)
        #expect(original.getPixel(x: 25, y: 45) == .red)
        #expect(blue.getPixel(x: 25, y: 45) == .blue)
        #expect(yellow.getPixel(x: 25, y: 45) == .yellow)
        #expect(yellow.getPixel(x: 8, y: 45) == .green)

        line = .red
        let outlined = try await rebuild(layer)
        #expect(outlined.drawData.quadGlyphGeometry?.storage.buffer !== page)
        let different = try await render([outlined], in: world, device: device)
        #expect(different.data != yellow.data)
        texture = Texture2D(image: Image(width: 2, height: 2, color: .red))
        let modified = try await rebuild(layer)
        let red = try await render([modified], in: world, device: device)
        #expect(red.getPixel(x: 8, y: 45) == .red)
        texture = Texture2DProxy(source: texture)
        let before = try await rebuild(layer)
        let after = try await rebuild(layer)
        #expect(before.drawData.quadGlyphGeometry?.storage.buffer !== after.drawData.quadGlyphGeometry?.storage.buffer)

        texture = green
        line = .white
        let fresh = try await rebuild(makeLayer())
        let reference = try await render([fresh], in: world, device: device)
        #expect(yellow.data == reference.data)
    }

    private func render(_ items: [UITransparentRenderItem], in world: World, device: any RenderDevice) async throws -> Image {
        let bounds = Rect(x: 0, y: 0, width: 64, height: 64)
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
}

private final class UITextureRecordingEncoder: RenderCommandEncoder {
    var indexCount = 0
    var drawCount = 0
    func pushDebugName(_: String) {}
    func popDebugName() {}
    func setRenderPipelineState(_: RenderPipeline) {}
    func setVertexBuffer(_: UniformBuffer, offset _: Int, slot _: Int) {}
    func setVertexBuffer(_: VertexBuffer, offset _: Int, slot _: Int) {}
    func setFragmentBuffer(_: UniformBuffer, offset _: Int, slot _: Int) {}
    func setVertexBuffer<T>(_: BufferData<T>, offset _: Int, slot _: Int) {}
    func setFragmentBuffer<T>(_: BufferData<T>, offset _: Int, slot _: Int) {}
    func setIndexBuffer<T>(_: BufferData<T>, indexFormat _: IndexBufferFormat) {}
    func setVertexBytes(_: UnsafeRawPointer, length _: Int, slot _: Int) {}
    func setFragmentTexture(_: Texture, slot _: Int) {}
    func setFragmentSamplerState(_: Sampler, slot _: Int) {}
    func setResourceSet(_: RenderResourceSet, index _: Int) {}
    func setViewport(_: Rect) {}
    func setScissorRect(_: Rect) {}
    func setTriangleFillMode(_: TriangleFillMode) {}
    func setIndexBuffer(_: IndexBuffer, offset _: Int) {}
    func drawIndexed(indexCount: Int, indexBufferOffset _: Int, instanceCount _: Int) {
        drawCount += 1
        self.indexCount += indexCount
    }
    func drawIndexed(indexCount: Int, indexBufferOffset: Int, instanceCount: Int, firstInstance _: Int) {
        drawIndexed(indexCount: indexCount, indexBufferOffset: indexBufferOffset, instanceCount: instanceCount)
    }
    func draw(type _: IndexPrimitive, vertexStart _: Int, vertexCount _: Int, instanceCount _: Int) {}
    func endRenderPass() {}
}
#endif
