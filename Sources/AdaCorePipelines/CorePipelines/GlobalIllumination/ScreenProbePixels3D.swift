import AdaRender
import AdaUtils
import Math

/// The screen probe light resolved at every half-resolution pixel and filtered over time there (research.md R14).
///
/// Each pixel holds the L1 harmonics of red, green, blue and the visible sky as four `rgba16f` texels in a 2x2 block,
/// so the light textures have twice the size of the half-resolution prepass. `light` holds the filtered result of
/// this frame and the previous one, alternating with the probes, and `depth` the prepass view
/// depth and normal of each, which tell the next frame where its history still lies on the same surface.
///
/// Unchecked for the same reason as ``ScreenProbeSet3D``, which owns it: only the render graph touches it.
final class ScreenProbePixels3D: @unchecked Sendable {
    /// The half-resolution size the textures were made for.
    let size: SizeInt
    let light: [RenderTexture]
    let depth: [RenderTexture]

    init(size: SizeInt) {
        self.size = size
        func texture(_ size: SizeInt, _ format: PixelFormat, _ label: String) -> RenderTexture {
            RenderTexture(size: size, scaleFactor: 1, format: format, debugLabel: label, usage: [.read, .storage])
        }
        let doubled = SizeInt(width: size.width * 2, height: size.height * 2)
        light = (0..<2).map { texture(doubled, .rgba_16f, "Filtered screen probe light \($0)") }
        depth = (0..<2).map { texture(size, .rgba_16f, "Screen probe light surface \($0)") }
    }

    /// GPU bytes for a half-resolution size: two textures of four `rgba16f` texels per pixel and two of one.
    static func bytes(size: SizeInt) -> Int {
        size.width * size.height * (2 * 4 * 8 + 2 * 8)
    }
}
