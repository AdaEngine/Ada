import AdaAssets
import Foundation

extension ColourThumbnail {
    /// Averages an image into at most 16x16 texels, so that surface colour can be baked without reading the GPU back.
    /// Nil when the image data does not match its size and format.
    package init?(image: Image) {
        let channels: Int
        switch image.format {
        case .rgba8, .bgra8, .bgra8_sRGB: channels = 4
        case .rgb8: channels = 3
        case .gray: channels = 1
        }
        let width = image.width
        let height = image.height
        let texelCount = width.multipliedReportingOverflow(by: height)
        let byteCount = texelCount.partialValue.multipliedReportingOverflow(by: channels)
        guard width > 0, height > 0, !texelCount.overflow, !byteCount.overflow, image.data.count == byteCount.partialValue else {
            return nil
        }
        let side = Self.maximumSide
        let targetWidth = min(width, side)
        let targetHeight = min(height, side)
        var sums = [UInt64](repeating: 0, count: targetWidth * targetHeight * 4)
        var counts = [UInt64](repeating: 0, count: targetWidth * targetHeight)
        let swapsRedAndBlue: Bool
        switch image.format {
        case .bgra8, .bgra8_sRGB: swapsRedAndBlue = true
        default: swapsRedAndBlue = false
        }
        unsafe image.data.withUnsafeBytes { raw in
            let bytes = unsafe raw.bindMemory(to: UInt8.self)
            for y in 0..<height {
                let row = (y * targetHeight / height) * targetWidth
                for x in 0..<width {
                    let cell = row + x * targetWidth / width
                    let offset = (y * width + x) * channels
                    var red = UInt64(unsafe bytes[offset])
                    var green = channels >= 3 ? UInt64(unsafe bytes[offset + 1]) : red
                    var blue = channels >= 3 ? UInt64(unsafe bytes[offset + 2]) : red
                    let alpha = channels == 4 ? UInt64(unsafe bytes[offset + 3]) : 255
                    if swapsRedAndBlue {
                        swap(&red, &blue)
                    }
                    if channels == 1 {
                        green = red
                        blue = red
                    }
                    sums[cell * 4] += red
                    sums[cell * 4 + 1] += green
                    sums[cell * 4 + 2] += blue
                    sums[cell * 4 + 3] += alpha
                    counts[cell] += 1
                }
            }
        }
        var texels: [UInt32] = []
        texels.reserveCapacity(targetWidth * targetHeight)
        for cell in 0..<(targetWidth * targetHeight) {
            let count = max(counts[cell], 1)
            var word: UInt32 = 0
            for channel in 0..<4 {
                word |= UInt32(sums[cell * 4 + channel] / count) << UInt32(channel * 8)
            }
            texels.append(word)
        }
        let isSRGB: Bool
        switch image.format {
        case .bgra8_sRGB: isSRGB = true
        default: isSRGB = false
        }
        self.init(width: targetWidth, height: targetHeight, texels: texels, isSRGB: isSRGB)
    }
}
