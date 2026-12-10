import AdaAssets
@_spi(Internal) @testable import AdaRender
import Foundation
import Testing

/// Specification 013, research.md R2: the colour thumbnail captured next to the alpha of an uploaded image.
@Suite("Colour thumbnails")
struct ColourThumbnailTests {
    private func image(width: Int, height: Int, format: Image.Format = .rgba8, pixel: (Int, Int) -> [UInt8]) -> Image {
        var bytes: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                bytes.append(contentsOf: pixel(x, y))
            }
        }
        return Image(width: width, height: height, data: Data(bytes), format: format)
    }

    @Test
    func largeImagesAreAveragedIntoAtMostSixteenSquareTexels() throws {
        // Left half red, right half green.
        let source = image(width: 64, height: 48) { x, _ in x < 32 ? [255, 0, 0, 255] : [0, 255, 0, 255] }
        let thumbnail = try #require(ColourThumbnail(image: source))
        #expect(thumbnail.width == 16 && thumbnail.height == 16)
        #expect(thumbnail.texels[0] == 0xFF00_00FF)
        #expect(thumbnail.texels[15] == 0xFF00_FF00)
        #expect(!thumbnail.isSRGB)
    }

    @Test
    func smallImagesKeepTheirSizeAndAveragesAreExact() throws {
        let source = image(width: 2, height: 1) { x, _ in x == 0 ? [0, 0, 0, 255] : [255, 255, 255, 255] }
        let thumbnail = try #require(ColourThumbnail(image: source))
        #expect(thumbnail.width == 2 && thumbnail.height == 1)
        let wide = image(width: 32, height: 1) { x, _ in x % 2 == 0 ? [0, 0, 0, 255] : [200, 100, 50, 255] }
        let average = try #require(ColourThumbnail(image: wide))
        #expect(average.width == 16)
        #expect(average.texels[0] & 0xFF == 100)
    }

    @Test
    func channelOrderAndColourSpaceFollowTheFormat() throws {
        let bgra = image(width: 1, height: 1, format: .bgra8_sRGB) { _, _ in [10, 20, 30, 255] }
        let thumbnail = try #require(ColourThumbnail(image: bgra))
        #expect(thumbnail.isSRGB)
        #expect(thumbnail.texels[0] == 0xFF0A_141E)
        let gray = image(width: 1, height: 1, format: .gray) { _, _ in [77] }
        #expect(ColourThumbnail(image: gray)?.texels[0] == 0xFF4D_4D4D)
    }

    @Test
    func mismatchedDataHasNoThumbnail() {
        let broken = Image(width: 4, height: 4, data: Data([1, 2, 3]), format: .rgba8)
        #expect(ColourThumbnail(image: broken) == nil)
    }
}
