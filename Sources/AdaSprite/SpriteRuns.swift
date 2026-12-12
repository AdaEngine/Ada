import AdaRender
import AdaUtils
#if canImport(Dispatch) && !os(WASI)
import Dispatch
#endif
import Math

/// An ordered group of centered, axis-aligned sprites with a common texture and depth.
/// Supply already culled quads in painter order. Each run is an indivisible sort item.
public struct SpriteRun: Sendable {
    public struct Quad: Sendable {
        let x, y, width, height: Float
        let tint: Color

        var isValid: Bool {
            x.isFinite && y.isFinite && width.isFinite && height.isFinite && width > 0 && height > 0
        }

        public init(x: Float, y: Float, width: Float, height: Float, tint: Color = .white) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            self.tint = tint
        }
    }

    let texture: Texture2D
    let layer: Float
    public var quads: [Quad] = []

    public init(texture: Texture2D, layer: Float) {
        self.texture = texture
        self.layer = layer
    }

    /// Keep the common case allocation-free while matching SpriteGeometry on invalid sizes.
    var drawable: Self {
        guard !quads.allSatisfy(\.isValid) else {
            return self
        }
        var result = Self(texture: texture, layer: layer)
        result.quads = quads.filter(\.isValid)
        return result
    }

    // The pointer is scoped to withUnsafeMutableBufferPointer. Each synchronous
    // worker exclusively writes its own partition and joins before the scope ends.
    @unsafe private struct Output: @unchecked Sendable {
        let buffer: UnsafeMutableBufferPointer<SpriteInstanceData>
    }

    static func write(
        _ quads: [Quad],
        layer: Float,
        uv: [Vector2],
        into instances: inout [SpriteInstanceData],
        workers: Int = 8
    ) {
        guard let first = quads.first else {
            return
        }
        let bottom = Vector4(uv[0].x, uv[0].y, uv[1].x, uv[1].y)
        let top = Vector4(uv[3].x, uv[3].y, uv[2].x, uv[2].y)
        let start = instances.count
        instances.reserveCapacity(start + quads.count)
        #if canImport(Dispatch) && !os(WASI)
        let partitions = min(workers, quads.count / 8192)
        if partitions > 1 {
            let seed = SpriteInstanceData(quad: first, layer: layer, bottom: bottom, top: top)
            instances.append(contentsOf: repeatElement(seed, count: quads.count))
            unsafe instances.withUnsafeMutableBufferPointer { buffer in
                let output = unsafe Output(buffer: buffer)
                DispatchQueue.concurrentPerform(iterations: partitions) { part in
                    let lower = quads.count * part / partitions
                    let upper = quads.count * (part + 1) / partitions
                    for index in lower..<upper {
                        unsafe output.buffer[start + index] = SpriteInstanceData(quad: quads[index], layer: layer, bottom: bottom, top: top)
                    }
                }
            }
            return
        }
        #endif
        for quad in quads {
            instances.append(SpriteInstanceData(quad: quad, layer: layer, bottom: bottom, top: top))
        }
    }
}
