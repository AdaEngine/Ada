import CImageDecoder
import Foundation

/// Bounded raw DEFLATE decoding (RFC 1951) for archive readers in Studio.
@_spi(Internal)
public enum RawDeflate {
    public struct Failure: Error, Sendable {}

    /// Decodes `data` into exactly `expectedSize` bytes or throws.
    public static func inflate(_ data: Data, expectedSize: Int) throws -> Data {
        guard expectedSize >= 0, expectedSize <= Int(Int32.max), data.count <= Int(Int32.max) else { throw Failure() }
        if expectedSize == 0 {
            return Data()
        }
        // One spare byte detects streams that decode beyond the declared size.
        var output = Data(count: expectedSize + 1)
        let decoded = output.withUnsafeMutableBytes { target in
            data.withUnsafeBytes { source in
                guard let input = source.bindMemory(to: UInt8.self).baseAddress,
                      let buffer = target.bindMemory(to: UInt8.self).baseAddress else { return Int32(-1) }
                return ada_inflate_raw(input, Int32(source.count), buffer, Int32(target.count))
            }
        }
        guard Int(decoded) == expectedSize else { throw Failure() }
        output.removeLast()
        return output
    }
}
