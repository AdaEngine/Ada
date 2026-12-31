@testable import AdaEditor
import AdaRender
import Foundation
import Testing

@Suite
struct CommunityCoverArtworkTests {
    @Test(arguments: ["MobileProjects", "MobileCommunity"])
    func libraryArtworkHasTransparentMargins(_ name: String) throws {
        let image = try #require(MobileLibraryIllustration.load(name))
        #expect(image.width == image.height)
        #expect(image.data[3] == 0)
        let middle = ((image.height / 2) * image.width + image.width / 2) * 4
        #expect(image.data[middle + 3] > 200)
    }

    @Test func backdropSoftensEdgesAndPreservesShape() throws {
        let width = 128
        let height = 64
        var data = Data()
        for _ in 0..<height {
            for x in 0..<width {
                data.append(contentsOf: x < width / 2 ? [255, 0, 0, 255] : [0, 0, 255, 255])
            }
        }
        let source = Image(width: width, height: height, data: data)
        let result = try #require(CommunityCoverBackdrop.make(from: source))
        #expect(result.width == result.height * 2)
        #expect(result.width < width)
        #expect(result.data.first == 255)
        let center = (result.width / 2) * 4
        #expect(result.data[center] > 0)
        #expect(result.data[center + 2] > 0)
        #expect(source.data == data)
    }

    @Test func transparentPixelsDoNotLeakColor() throws {
        let input = Image(width: 1, height: 1, data: Data([255, 0, 0, 0]))
        let result = try #require(CommunityCoverBackdrop.make(from: input))
        #expect(result.data[0] == 0)
        #expect(CommunityCoverBackdrop.make(from: Image()) == nil)
    }
}
