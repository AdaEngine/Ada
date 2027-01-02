import AdaCorePipelines
import AdaRender
import AdaText
import AdaUtils

/// Proof of the inputs to a retained text layer. Restrict reuse to glyph
/// runs, lines, quads with stable UVs and balanced rectangular scissors.
/// A layer holds at most its most recent recording. The array shares storage
/// with the immutable recording, including the glyph arrays used for identity.
struct UIGlyphLayer: Sendable {
    private let commands: [UIGraphicsContext.RecordedCommand]
    private let device: any RenderDevice
    // Reserve only for the first text slice, never for a whole list of
    // independently clipped labels.
    private(set) var firstGlyphCount = 0
    private(set) var clippedLabelCount = 0
    private(set) var clippedGlyphCount = 0

    init?(_ commands: [UIGraphicsContext.RecordedCommand], device: any RenderDevice) {
        var depth = 0
        var hasText = false
        var firstSliceEnded = false
        for command in commands {
            switch command {
            case let .glyphs(glyphs, _, _):
                hasText = true
                if depth == 2 { clippedGlyphCount += glyphs.count }
                if !firstSliceEnded { firstGlyphCount += glyphs.count }
            case .draw(.pushClipRect):
                firstSliceEnded = hasText
                depth += 1
                if depth == 2 { clippedLabelCount += 1 }
            case .draw(.popClipRect):
                firstSliceEnded = hasText
                guard depth > 0 else {
                    return nil
                }
                depth -= 1
            case let .draw(.drawQuad(_, texture, _)):
                // A proxy or atlas subclass can change its coordinates in place.
                if let texture, type(of: texture) != Texture2D.self {
                    return nil
                }
            case .draw(.commit):
                firstSliceEnded = hasText
            case .draw(.drawLine):
                break
            default:
                return nil
            }
        }
        guard hasText, depth == 0 else {
            return nil
        }
        self.commands = commands
        self.device = device
    }

    /// Retain the geometry only if every recorded input except plain fills
    /// matches. Never write into a GPU buffer still owned by an earlier frame.
    func reusing(
        _ items: [UIDrawData],
        from old: Self,
        pool: UIGeometryBufferPool?
    ) -> [UIDrawData]? {
        guard device === old.device, commands.count == old.commands.count else {
            return nil
        }
        var changes: [(quad: Int, fill: Color)] = []
        var quadCount = 0
        for index in commands.indices {
            switch (commands[index], old.commands[index]) {
            case let (.glyphs(a, t, opacity), .glyphs(b, previous, alpha)):
                guard t == previous, opacity == alpha, Self.sameStorage(a, b) else {
                    return nil
                }
            case let (.draw(.drawLine(a, b, width, tint)), .draw(.drawLine(c, d, previousWidth, previousTint))):
                guard a == c, b == d, width == previousWidth, tint == previousTint else {
                    return nil
                }
            case let (.draw(.drawQuad(t, image, fill)), .draw(.drawQuad(previous, texture, color))):
                guard t == previous, image === texture else {
                    return nil
                }
                if fill != color { changes.append((quadCount, fill)) }
                quadCount += 1
            case let (.draw(.pushClipRect(a)), .draw(.pushClipRect(b))):
                guard a == b else {
                    return nil
                }
            case (.draw(.popClipRect), .draw(.popClipRect)), (.draw(.commit), .draw(.commit)):
                break
            default:
                return nil
            }
        }
        guard !changes.isEmpty else {
            return items
        }
        return replacingFills(in: items, changes: changes, quadCount: quadCount, pool: pool)
    }

    private func replacingFills(
        in items: [UIDrawData],
        changes: [(quad: Int, fill: Color)],
        quadCount: Int,
        pool: UIGeometryBufferPool?
    ) -> [UIDrawData]? {
        // An empty scissor can discard a slice. Never infer quad positions
        // across a skipped draw. Packing preserves the source quad order.
        guard items.reduce(0, { $0 + $1.quadVertexBuffer.count }) == quadCount * 4 else {
            return nil
        }
        var result = items
        var next = 0
        var offset = 0
        for index in items.indices {
            let item = items[index]
            let end = offset + item.quadVertexBuffer.count / 4
            defer { offset = end }
            guard next < changes.count, changes[next].quad < end else { continue }
            var vertices = item.quadVertexBuffer
            while next < changes.count, changes[next].quad < end {
                let (quad, fill) = changes[next]
                let first = (quad - offset) * 4
                for vertex in first..<(first + 4) {
                    let before = vertices[vertex]
                    vertices[vertex] = QuadVertexData(
                        position: before.position,
                        color: fill,
                        textureCoordinate: before.textureCoordinate,
                        textureIndex: before.textureIndex
                    )
                }
                next += 1
            }
            result[index].replaceQuadVertices(vertices, device: device, pool: pool)
        }
        return result
    }

    private static func sameStorage(_ lhs: [Glyph], _ rhs: [Glyph]) -> Bool {
        guard lhs.count == rhs.count else {
            return false
        }
        // Glyph equality only compares metrics. Both immutable arrays are alive
        // throughout the address comparison. Neither pointer escapes the closures.
        return unsafe lhs.withUnsafeBufferPointer { left in
            unsafe rhs.withUnsafeBufferPointer { right in
                unsafe left.baseAddress == right.baseAddress
            }
        }
    }
}
