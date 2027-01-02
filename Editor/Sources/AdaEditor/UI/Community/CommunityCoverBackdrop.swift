import AdaRender
import Foundation

/// A small, linearly sampled cover for the mobile loading surface.
/// Work on the artwork loader's actor once per cover, independently of download progress.
enum CommunityCoverBackdrop {
    private typealias Pixel = SIMD3<Float>

    static func make(from image: Image) -> Image? {
        guard image.format == .rgba8, image.width > 0, image.height > 0,
              image.width <= image.data.count / 4 / image.height else {
            return nil
        }

        let scale = min(1, 64.0 / Double(max(image.width, image.height)))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        var samples = [Pixel]()
        samples.reserveCapacity(width * height)
        for y in 0..<height {
            let row = (2 * y + 1) * image.height / (2 * height)
            for x in 0..<width {
                let column = (2 * x + 1) * image.width / (2 * width)
                let offset = image.data.startIndex + (row * image.width + column) * 4
                let color = Pixel(Float(image.data[offset]), Float(image.data[offset + 1]), Float(image.data[offset + 2]))
                // Composite onto the black player canvas before blurring transparent borders.
                samples.append(color * (Float(image.data[offset + 3]) / 255))
            }
        }

        // Three separable box passes approximate a soft Gaussian with clamped edges.
        for _ in 0..<3 {
            samples = blurredRows(samples, width: width, height: height)
            samples = blurredRows(samples, width: height, height: width)
        }
        var rgba = Data(capacity: width * height * 4)
        for color in samples {
            rgba.append(UInt8(clamping: Int(color.x.rounded())))
            rgba.append(UInt8(clamping: Int(color.y.rounded())))
            rgba.append(UInt8(clamping: Int(color.z.rounded())))
            rgba.append(255)
        }
        var result = Image(width: width, height: height, data: rgba)
        result.samplerDescription = SamplerDescriptor(minFilter: .linear, magFilter: .linear)
        return result
    }

    /// Transpose on write so the same pass also filters columns.
    private static func blurredRows(_ pixels: [Pixel], width: Int, height: Int) -> [Pixel] {
        var result = [Pixel](repeating: .zero, count: pixels.count)
        for y in 0..<height {
            for x in 0..<width {
                var sum = Pixel.zero
                for offset in -2...2 {
                    sum += pixels[y * width + min(width - 1, max(0, x + offset))]
                }
                result[x * height + y] = sum / 5
            }
        }
        return result
    }
}
