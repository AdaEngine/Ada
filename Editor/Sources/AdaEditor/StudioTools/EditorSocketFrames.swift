#if canImport(CStudioSystem)
import AdaScripting
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

/// RFC 6455 client framing over a single authorized stream. The parser
/// consumes bytes in arrival order, including frames after the HTTP header.
struct EditorSocketFrames {
    typealias Failure = EditorSystemError

    enum Output {
        case message(AdaScriptSystemValue)
        case reply(Data)
        case close(Data)
    }

    private static let maximum = 1_048_576
    private var bytes = Data()
    private var fragments = Data()
    private var type: UInt8?
    private let key = random(16).base64EncodedString()

    private static func random(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &generator) })
    }

    func request(_ peer: EditorSystemManifest.Peer) throws -> Data {
        guard let path = peer.path else { throw Failure.denied }
        let lines = [
            "GET \(path) HTTP/1.1", "Host: \(peer.host):\(peer.port)", "Connection: Upgrade",
            "Upgrade: websocket", "Sec-WebSocket-Key: \(key)", "Sec-WebSocket-Version: 13", "", ""
        ]
        return Data(lines.joined(separator: "\r\n").utf8)
    }

    mutating func upgrade(_ data: Data) throws -> Bool {
        bytes.append(data)
        guard let end = bytes.range(of: Data("\r\n\r\n".utf8)) else {
            guard bytes.count <= 8_192 else { throw Failure.limit }
            return false
        }
        let header = bytes[..<end.lowerBound]
        guard header.count <= 8_192, let text = String(data: header, encoding: .ascii) else { throw Failure.malformed }
        bytes.removeSubrange(..<end.upperBound)
        let lines = text.components(separatedBy: "\r\n")
        guard lines.first?.split(separator: " ").prefix(2) == ["HTTP/1.1", "101"] else { throw Failure.response }
        var values: [String: String] = [:]
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, values[parts[0].lowercased()] == nil else { throw Failure.malformed }
            values[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        // RFC 6455 section 4.2.2 uses a SHA-1 response to the client nonce.
        let challenge = Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8)
        let expected = Data(Insecure.SHA1.hash(data: challenge)).base64EncodedString()
        guard values["sec-websocket-accept"] == expected, values["upgrade"]?.lowercased() == "websocket",
              values["connection"]?.lowercased().split(separator: ",").contains(where: {
                  $0.trimmingCharacters(in: .whitespaces) == "upgrade"
              }) == true, values["sec-websocket-protocol"] == nil, values["sec-websocket-extensions"] == nil else {
            throw Failure.response
        }
        return true
    }

    static func encode(_ data: Data, opcode: UInt8) throws -> Data {
        guard data.count <= maximum else { throw Failure.limit }
        var result = Data([0x80 | opcode])
        if data.count < 126 {
            result.append(0x80 | UInt8(data.count))
        } else {
            let width = data.count <= 65_535 ? 2 : 8
            result.append(width == 2 ? 254 : 255)
            for offset in (0..<width).reversed() { result.append(UInt8(truncatingIfNeeded: data.count >> (8 * offset))) }
        }
        let mask = random(4)
        result.append(mask)
        result.reserveCapacity(result.count + data.count)
        for (index, byte) in data.enumerated() { result.append(byte ^ mask[index & 3]) }
        return result
    }

    mutating func append(_ data: Data) throws {
        guard data.count <= Self.maximum + 65_550 - bytes.count else { throw Failure.limit }
        bytes.append(data)
    }

    mutating func next() throws -> Output? {
        while let (opcode, final, data) = try frame() {
            switch opcode {
            case 8:
                guard data.count != 1 else { throw Failure.malformed }
                if data.count >= 2 {
                    let status = Int(data[0]) * 256 + Int(data[1])
                    guard ((1_000...1_014).contains(status) && ![1_004, 1_005, 1_006].contains(status)) || (3_000...4_999).contains(status),
                          String(data: data.dropFirst(2), encoding: .utf8) != nil else { throw Failure.malformed }
                }
                return .close(try Self.encode(data, opcode: 8))
            case 9: return .reply(try Self.encode(data, opcode: 10))
            case 10: continue
            case 0:
                guard type != nil else { throw Failure.malformed }
            case 1, 2:
                guard type == nil else { throw Failure.malformed }
                type = opcode
            default: throw Failure.malformed
            }
            guard data.count <= Self.maximum - fragments.count else { throw Failure.limit }
            fragments.append(data)
            if final {
                defer { fragments = Data(); type = nil }
                if type == 2 {
                    return .message(.bytes(fragments))
                }
                guard let text = String(data: fragments, encoding: .utf8) else { throw Failure.encoding }
                return .message(.string(text))
            }
        }
        return nil
    }

    private mutating func frame() throws -> (UInt8, Bool, Data)? {
        guard bytes.count >= 2 else {
            return nil
        }
        let start = bytes.startIndex
        let first = bytes[start]
        let code = Int(bytes[start + 1])
        let opcode = first & 15
        let final = first & 0x80 != 0
        guard first & 0x70 == 0, code < 128, opcode < 8 || (final && code <= 125) else { throw Failure.malformed }
        let width = code == 126 ? 2 : code == 127 ? 8 : 0
        let offset = start + 2 + width
        guard offset <= bytes.endIndex else {
            return nil
        }
        var length = width == 0 ? code : 0
        for byte in bytes[(start + 2)..<offset] {
            length = length * 256 + Int(byte)
            guard length <= Self.maximum else { throw Failure.limit }
        }
        guard width != 2 || length >= 126, width != 8 || length > 65_535 else { throw Failure.malformed }
        guard length <= bytes.endIndex - offset else {
            return nil
        }
        let payload = Data(bytes[offset..<(offset + length)])
        bytes.removeFirst(2 + width + length)
        return (opcode, final, payload)
    }
}
#endif
