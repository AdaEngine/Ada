import Foundation

extension AdaScriptSystemValue {
    /// Fixed widths are unsigned for 1, 2 and 4 bytes, and two's complement for 8.
    static func convertBytes(_ operation: String, _ arguments: [Self]) -> Self {
        switch operation {
        case "bytes.of":
            guard let values = arguments[0].array else {
                return .null
            }
            let bytes = values.compactMap { $0.integer.flatMap(UInt8.init(exactly:)) }
            return values.count == bytes.count ? .bytes(Data(bytes)) : .null
        case "bytes.utf8":
            guard let text = arguments[0].string else {
                return .null
            }
            return .bytes(Data(text.utf8))
        case "bytes.pack": return pack(arguments)
        default:
            guard let data = arguments[0].data else {
                return .null
            }
            return data.operation(operation, arguments)
        }
    }

    private static func pack(_ arguments: [Self]) -> Self {
        guard let value = arguments[0].integer, let width = arguments[1].integer,
              [1, 2, 4, 8].contains(width), let order = arguments[2].string, ["le", "be"].contains(order),
              width == 8 || (value >= 0 && value < (1 << (width * 8))) else {
            return .null
        }
        var result = Data()
        for index in 0..<width {
            let shift = (order == "le" ? index : width - index - 1) * 8
            result.append(UInt8(truncatingIfNeeded: value >> shift))
        }
        return .bytes(result)
    }
}

private extension Data {
    func operation(_ operation: String, _ arguments: [AdaScriptSystemValue]) -> AdaScriptSystemValue {
        switch operation {
        case "bytes.text":
            guard let text = String(data: self, encoding: .utf8) else {
                return .null
            }
            return .string(text)
        case "bytes.size": return .integer(Int64(count))
        case "bytes.concat":
            guard let other = arguments[1].data, other.count <= AdaScriptSystemValue.maximumBytes - count else {
                return .null
            }
            return .bytes(self + other)
        case "bytes.find":
            guard let byte = arguments[1].integer.flatMap(UInt8.init(exactly:)),
                  let start = arguments[2].integer, (0...Int64(count)).contains(start) else {
                return .null
            }
            guard let found = self[(startIndex + Int(start))...].firstIndex(of: byte) else {
                return .integer(-1)
            }
            return .integer(Int64(found - startIndex))
        case "bytes.slice", "bytes.read":
            guard let offset = arguments[1].integer, let width = arguments[2].integer,
                  offset >= 0, width >= 0, width <= Int64(count), offset <= Int64(count) - width else {
                return .null
            }
            let start = startIndex + Int(offset)
            let slice = self[start..<(start + Int(width))]
            if operation == "bytes.slice" {
                return .bytes(Data(slice))
            }
            guard [1, 2, 4, 8].contains(width), let order = arguments[3].string, ["be", "le"].contains(order) else {
                return .null
            }
            var value: Int64 = 0
            for index in 0..<Int(width) {
                let shift = (order == "le" ? index : Int(width) - 1 - index) * 8
                value |= Int64(slice[start + index]) << shift
            }
            return .integer(value)
        default: return .null
        }
    }
}
