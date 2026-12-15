import Foundation

/// Checks Ogg page boundaries and checksums before decoding. The decoder may
/// otherwise return a successful partial clip when its final page is missing.
enum OggContainer {
    private static let signature: [UInt8] = [0x4F, 0x67, 0x67, 0x53]
    private static let checksumTable: [UInt32] = (0...255).map { index in
        var value = UInt32(index) << 24
        for _ in 0..<8 {
            let polynomial: UInt32 = value & 0x8000_0000 == 0 ? 0 : 0x04C1_1DB7
            value = (value << 1) ^ polynomial
        }
        return value
    }

    static func hasSignature(_ data: Data) -> Bool {
        data.starts(with: signature)
    }

    static func isComplete(_ data: Data) -> Bool {
        unsafe data.withUnsafeBytes { bytes in
            var page = 0
            var endsStream = false
            while page < bytes.count {
                guard page <= bytes.count - 27,
                      unsafe bytes[page..<(page + 4)].elementsEqual(signature),
                      unsafe bytes[page + 4] == 0 else {
                    return false
                }
                let flags = unsafe bytes[page + 5]
                if page == 0 && flags & 0x02 == 0 {
                    return false
                }
                let tableStart = page + 27
                let segmentCount = unsafe Int(bytes[page + 26])
                guard segmentCount <= bytes.count - tableStart else {
                    return false
                }
                let tableEnd = tableStart + segmentCount
                let payloadSize = unsafe bytes[tableStart..<tableEnd].reduce(0) { $0 + Int($1) }
                guard payloadSize <= bytes.count - tableEnd else {
                    return false
                }
                let end = tableEnd + payloadSize
                var checksum: UInt32 = 0
                var storedChecksum: UInt32 = 0
                for index in page..<end {
                    let byte: UInt8
                    if (page + 22...page + 25).contains(index) {
                        unsafe storedChecksum |= UInt32(bytes[index]) << (8 * (index - page - 22))
                        byte = 0
                    } else {
                        unsafe byte = bytes[index]
                    }
                    checksum = (checksum << 8) ^ checksumTable[Int((checksum >> 24) ^ UInt32(byte))]
                }
                guard checksum == storedChecksum else {
                    return false
                }
                endsStream = flags & 0x04 != 0
                page = end
            }
            return endsStream
        }
    }
}
