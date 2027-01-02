import AdaCorePipelines
import AdaRender
import AdaText
import Foundation
import Logging

/// Companion pipelines for UI geometry with an explicit image index on every vertex.
final class UITexturePipelines: Sendable {
    let quads: RenderPipeline
    let glyphs: RenderPipeline

    init?(device: any RenderDevice, quad: RenderPipeline, text: RenderPipeline) {
        guard device.supportsPackedUIShapeBuffers,
              let quadIndex = MemoryLayout<QuadVertexData>.offset(of: \.textureIndex),
              let glyphIndex = MemoryLayout<GlyphVertexData>.offset(of: \.textureIndex) else {
            return nil
        }

        do {
            let images = try ShaderModule.createBundled(at: "Shaders/ui_textures.wesl", from: .adaModule, defines: [])
            let atlases = try TextPipeline.uiAtlasShader()
            var quadDescriptor = quad.descriptor
            quadDescriptor.debugName = "UI textured quads"
            quadDescriptor.vertex = images.requiredShader(for: .vertex)
            quadDescriptor.fragment = images.requiredShader(for: .fragment)
            quadDescriptor.vertexDescriptor.attributes[3] = .attribute(.int, name: "a_TextureIndex", offset: quadIndex)
            self.quads = device.createRenderPipeline(from: quadDescriptor)

            var glyphDescriptor = text.descriptor
            glyphDescriptor.debugName = "UI atlas text"
            glyphDescriptor.vertex = atlases.requiredShader(for: .vertex)
            glyphDescriptor.fragment = atlases.requiredShader(for: .fragment)
            // Swift aligns the trailing Int independently of the preceding float attributes.
            glyphDescriptor.vertexDescriptor.attributes[5].offset = glyphIndex
            self.glyphs = device.createRenderPipeline(from: glyphDescriptor)
        } catch {
            Logger(label: "org.adaengine.UIRenderPlugin").warning("Using per-texture UI draws after shader error \(error)")
            return nil
        }
    }
}

/// Each run occupies consecutive indices. Only the shader's texture selection changes.
struct UITextureBatch {
    // Both UI shader variants reserve binding 2 for the view uniform.
    // Each image has its own sampler at the next binding.
    private static let imageBindings = [0, 3, 5, 7]
    static let textureLimit = 16

    let pipeline: RenderPipeline
    private let textures: [Texture2D]
    private let batches: [UIDrawData.IndexBatch]
    private let combined: Bool

    init(
        pipeline: RenderPipeline,
        indexed: RenderPipeline?,
        textures: [Texture2D],
        batches: [UIDrawData.IndexBatch],
        groupsImages: Bool = false
    ) {
        self.textures = textures
        self.batches = batches
        let fits = textures.count <= Self.imageBindings.count
        let usesFill = !fits && groupsImages && batches.contains { $0.textureIndex == 0 }
        if let indexed, batches.count > 1, (2...Self.textureLimit).contains(textures.count),
           fits || usesFill, indexed.isReady {
            self.pipeline = indexed
            combined = true
        } else {
            self.pipeline = pipeline
            combined = false
        }
    }

    func draw(with encoder: RenderCommandEncoder, count: Int, byteOffset: Int, range: Range<Int>? = nil) {
        let indices = range ?? 0..<count
        if combined {
            if textures.count > Self.imageBindings.count {
                drawImageGroups(with: encoder, indices: indices, byteOffset: byteOffset)
                return
            }
            encoder.setResourceSet(indexedResources(), index: 0)
            encoder.drawIndexed(
                indexCount: indices.count,
                indexBufferOffset: byteOffset + indices.lowerBound * MemoryLayout<UInt32>.stride,
                instanceCount: 1
            )
            return
        }

        for batch in batches where textures.indices.contains(batch.textureIndex) {
            let start = max(batch.indexOffset, indices.lowerBound)
            let end = min(batch.indexOffset + batch.indexCount, indices.upperBound)
            guard end > start else { continue }
            let texture = textures[batch.textureIndex]
            let resources = RenderResourceSet(bindings: [
                .init(binding: 0, shaderStages: .fragment, resource: .texture(texture)),
                .init(binding: 1, shaderStages: .fragment, resource: .sampler(texture.sampler))
            ])
            encoder.setResourceSet(resources, index: 0)
            encoder.drawIndexed(
                indexCount: end - start,
                indexBufferOffset: byteOffset + start * MemoryLayout<UInt32>.stride,
                instanceCount: 1
            )
        }
    }

    /// Keep the common fill in slot zero. Three other images can share a
    /// draw until the next run requires reusing an occupied binding. Match
    /// ui_textures.wesl's vertex mapping and never reorder the source indices.
    private func drawImageGroups(with encoder: RenderCommandEncoder, indices: Range<Int>, byteOffset: Int) {
        var images = [0, 0, 0, 0]
        var first = indices.lowerBound
        func submit(until end: Int) {
            encoder.setResourceSet(indexedResources(images), index: 0)
            encoder.drawIndexed(
                indexCount: end - first,
                indexBufferOffset: byteOffset + first * MemoryLayout<UInt32>.stride,
                instanceCount: 1
            )
        }
        for batch in batches {
            if batch.indexOffset >= indices.upperBound { break }
            guard batch.indexOffset + batch.indexCount > indices.lowerBound, batch.textureIndex > 0 else {
                continue
            }
            let slot = 1 + (batch.textureIndex - 1) % (Self.imageBindings.count - 1)
            if images[slot] != 0, images[slot] != batch.textureIndex {
                submit(until: batch.indexOffset)
                first = batch.indexOffset
                images = [0, 0, 0, 0]
            }
            images[slot] = batch.textureIndex
        }
        submit(until: indices.upperBound)
    }

    private func indexedResources(_ images: [Int]? = nil) -> RenderResourceSet {
        var bindings: [RenderResourceSet.Binding] = []
        bindings.reserveCapacity(Self.imageBindings.count * 2)
        // Fill unused slots with a valid texture. Resolve samplers here because
        // a proxy texture can switch its backing image between frames.
        for (slot, binding) in Self.imageBindings.enumerated() {
            let texture = textures[images?[slot] ?? (slot < textures.count ? slot : 0)]
            bindings.append(.init(binding: binding, shaderStages: .fragment, resource: .texture(texture)))
            bindings.append(.init(binding: binding + 1, shaderStages: .fragment, resource: .sampler(texture.sampler)))
        }
        return RenderResourceSet(bindings: bindings)
    }
}
